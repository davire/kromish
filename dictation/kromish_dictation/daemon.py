"""Async Unix-socket daemon orchestrating PipeWire capture, ASR, glossary, and injection."""

from __future__ import annotations

from datetime import datetime
import asyncio
import json
import os
import shutil
import signal
import subprocess
from typing import Any

from .audio import AudioCapture
from .engines import AsrEngine, KyutaiSttEngine, SherpaStreamingFrEngine, create_engine_registry, default_engine_for_tier
from .glossary import Glossary
from .hardware import HardwareProfile, probe_hardware
from .injector import close_injector, inject_text
from .installer import install_engine_by_id


MAX_LINE_BYTES = 1024 * 1024  # 1 MiB


def default_socket_path() -> str:
    runtime_dir = os.environ.get("XDG_RUNTIME_DIR")
    if runtime_dir and os.path.isdir(runtime_dir):
        return os.path.join(runtime_dir, "kromish-dictation.sock")
    return f"/tmp/kromish-dictation-{os.getuid()}.sock"


def default_log_path() -> str:
    state_dir = os.environ.get("XDG_STATE_HOME") or os.path.expanduser("~/.local/state")
    return os.path.join(state_dir, "kromish", "dictation.log")


def _append_log(line: str) -> None:
    path = default_log_path()
    try:
        os.makedirs(os.path.dirname(path), exist_ok=True)
        stamp = datetime.now().isoformat(timespec="seconds")
        with open(path, "a", encoding="utf-8") as f:
            f.write(f"[{stamp}] {line}\n")
    except OSError:
        pass


def _notify_error(message: str) -> None:
    notify = shutil.which("notify-send")
    if not notify or not message:
        return
    try:
        subprocess.Popen(
            [notify, "-a", "Kromish Dictation", "-i", "audio-input-microphone-muted", "Dictation error", message[:240]],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            start_new_session=True,
        )
    except OSError:
        pass


class DictationDaemon:
    def __init__(self, socket_path: str | None = None, glossary_path: str | None = None) -> None:
        self.socket_path = socket_path or default_socket_path()
        self.glossary = Glossary(glossary_path)
        self.registry: list[AsrEngine] = create_engine_registry()
        self.hardware: HardwareProfile = probe_hardware()

        self.language: str = "fr"  # "fr", "en", "auto"
        self.tier_mode: str = "auto"  # "auto", "0", "1", "2", "3"
        self.auto_inject: bool = True
        self.selected_engine_id: str = ""
        self.state: str = "idle"  # "idle", "recording", "transcribing", "error"
        self.error_message: str = ""
        self.last_raw: str = ""
        self.last_text: str = ""
        self.last_injected_via: str = ""
        self.mic_level: float = 0.0
        self.installing: bool = False
        self.install_progress: int = 0
        self.install_message: str = ""
        self._install_task: asyncio.Task[None] | None = None
        self._segment_queue: asyncio.Queue[bytes | None] = asyncio.Queue()
        self._worker_task: asyncio.Task[None] | None = None
        self._emitted_any_segment: bool = False
        self._streaming_active: bool = False

        self._loop: asyncio.AbstractEventLoop | None = None
        self._lock = asyncio.Lock()
        self._clients: set[asyncio.StreamWriter] = set()
        self._server: asyncio.AbstractServer | None = None
        self._stop_event = asyncio.Event()
        self._capture = AudioCapture(
            on_level=self._on_audio_level,
            on_error=self._on_audio_error,
            on_segment=self._on_audio_segment,
            on_chunk=self._on_audio_chunk,
        )

    def _effective_tier(self) -> int:
        if self.tier_mode in ("0", "1", "2", "3"):
            return int(self.tier_mode)
        return self.hardware.effective_tier

    def _active_engine(self) -> AsrEngine:
        if self.selected_engine_id:
            for e in self.registry:
                if e.id == self.selected_engine_id:
                    return e
        return default_engine_for_tier(
            self.registry,
            self._effective_tier(),
            allow_lower_fallback=(self.tier_mode == "auto"),
        )

    def status_payload(self) -> dict[str, Any]:
        engine = self._active_engine()
        engine_status = engine.status().to_dict()
        return {
            "state": self.state,
            "error": self.error_message,
            "language": self.language,
            "tier_mode": self.tier_mode,
            "effective_tier": self._effective_tier(),
            "auto_inject": self.auto_inject,
            "mic_level": self.mic_level,
            "installing": self.installing,
            "install_progress": self.install_progress,
            "install_message": self.install_message,
            "last_raw": self.last_raw,
            "last_text": self.last_text,
            "last_injected_via": self.last_injected_via,
            "hardware": self.hardware.to_dict(),
            "engine": engine_status,
            "engines": [e.status().to_dict() for e in self.registry],
            "glossary": self.glossary.to_dict(),
        }

    def _schedule_broadcast(self, payload: dict[str, Any]) -> None:
        loop = self._loop
        if loop is None or loop.is_closed():
            return
        loop.call_soon_threadsafe(lambda: asyncio.create_task(self.broadcast(payload)))

    def _on_audio_level(self, rms: float) -> None:
        self.mic_level = round(rms, 4)
        self._schedule_broadcast({"event": "level", "rms": self.mic_level})

    def _on_audio_error(self, message: str) -> None:
        self.error_message = message
        self.state = "error"
        self._schedule_broadcast({"event": "error", "message": message})
        self._schedule_broadcast({"event": "state", "state": self.state, "error": message})

    def _on_audio_segment(self, pcm: bytes) -> None:
        if self._streaming_active:
            return
        loop = self._loop
        if loop is None or loop.is_closed() or not pcm:
            return
        loop.call_soon_threadsafe(self._segment_queue.put_nowait, pcm)

    def _on_audio_chunk(self, pcm: bytes) -> None:
        if not self._streaming_active or not pcm:
            return
        engine = self._active_engine()
        if not isinstance(engine, (SherpaStreamingFrEngine, KyutaiSttEngine)):
            return
        try:
            partial, finals = engine.push_pcm16(pcm)
        except Exception as exc:
            self.error_message = str(exc)
            self._schedule_broadcast({"event": "error", "message": self.error_message})
            return
        if partial:
            self._schedule_broadcast({"event": "partial", "text": partial})
        for text in finals:
            self._schedule_emit_text(engine, text)

    def _schedule_emit_text(self, engine: AsrEngine, raw_text: str) -> None:
        loop = self._loop
        if loop is None or loop.is_closed():
            return
        loop.call_soon_threadsafe(lambda: asyncio.create_task(self._emit_text(engine, raw_text)))

    async def _emit_text(self, engine: AsrEngine, raw_text: str) -> bool:
        raw_clean = raw_text.strip()
        if not raw_clean:
            return False
        final_text = self.glossary.apply(raw_clean) if engine.uses_glossary_map else raw_clean
        append_space = self._emitted_any_segment
        to_inject = f" {final_text}" if append_space else final_text

        injected_via = "none"
        if self.auto_inject and to_inject:
            result = await asyncio.to_thread(inject_text, to_inject)
            if result.ok:
                injected_via = result.backend
                if result.error:
                    _append_log(f"INJECT_FALLBACK via={injected_via} reason={result.error}")
            else:
                self.error_message = result.error
                _append_log(f"INJECT_ERROR {result.error}")

        _append_log(f"TRANSCRIPT engine={engine.id} lang={self.language} via={injected_via} text={final_text!r}")
        self.last_raw = f"{self.last_raw} {raw_clean}".strip() if append_space else raw_clean
        self.last_text = f"{self.last_text} {final_text}".strip() if append_space else final_text
        self.last_injected_via = injected_via
        self._emitted_any_segment = True
        await self.broadcast(
            {
                "event": "transcript",
                "raw": self.last_raw,
                "text": self.last_text,
                "engine": engine.id,
                "language": self.language,
                "injected_via": injected_via,
            }
        )
        return True

    async def _transcribe_and_emit(self, pcm: bytes, append_space: bool) -> bool:
        engine = self._active_engine()
        prompt = self.glossary.prompt_text(self.language) if engine.supports_prompt else ""
        try:
            raw_text = await asyncio.to_thread(engine.transcribe, pcm, self.language, prompt)
        except Exception as exc:
            self.error_message = str(exc)
            await self.broadcast({"event": "error", "message": self.error_message})
            return False

        raw_clean = raw_text.strip()
        if not raw_clean:
            return False
        final_text = self.glossary.apply(raw_clean) if engine.uses_glossary_map else raw_clean
        to_inject = f" {final_text}" if append_space else final_text

        injected_via = "none"
        if self.auto_inject and to_inject:
            result = await asyncio.to_thread(inject_text, to_inject)
            if result.ok:
                injected_via = result.backend
                if result.error:
                    _append_log(f"INJECT_FALLBACK via={injected_via} reason={result.error}")
            else:
                self.error_message = result.error
                _append_log(f"INJECT_ERROR {result.error}")

        _append_log(f"TRANSCRIPT engine={engine.id} lang={self.language} via={injected_via} text={final_text!r}")

        self.last_raw = f"{self.last_raw} {raw_clean}".strip() if append_space else raw_clean
        self.last_text = f"{self.last_text} {final_text}".strip() if append_space else final_text
        self.last_injected_via = injected_via
        await self.broadcast(
            {
                "event": "transcript",
                "raw": self.last_raw,
                "text": self.last_text,
                "engine": engine.id,
                "language": self.language,
                "injected_via": injected_via,
            }
        )
        return True

    async def _segment_worker(self) -> None:
        while True:
            item = await self._segment_queue.get()
            if item is None:
                break
            emitted = await self._transcribe_and_emit(item, append_space=self._emitted_any_segment)
            if emitted:
                self._emitted_any_segment = True

    async def broadcast(self, payload: dict[str, Any]) -> None:
        raw = (json.dumps(payload, ensure_ascii=False) + "\n").encode("utf-8")
        dead: list[asyncio.StreamWriter] = []
        for writer in list(self._clients):
            try:
                writer.write(raw)
                await writer.drain()
            except (ConnectionError, OSError):
                dead.append(writer)
        for writer in dead:
            self._clients.discard(writer)
            try:
                writer.close()
            except OSError:
                pass

    async def _send(self, writer: asyncio.StreamWriter, payload: dict[str, Any]) -> None:
        raw = (json.dumps(payload, ensure_ascii=False) + "\n").encode("utf-8")
        writer.write(raw)
        await writer.drain()

    def _on_install_progress(self, engine_id: str, pct: int, message: str) -> None:
        self.install_progress = max(0, min(100, int(pct)))
        self.install_message = message
        self._schedule_broadcast(
            {
                "event": "install_progress",
                "engine_id": engine_id,
                "progress": self.install_progress,
                "message": self.install_message,
            }
        )

    async def _run_install(self, engine_id: str) -> None:
        self.installing = True
        self.state = "installing"
        self.error_message = ""
        self.install_progress = 0
        self.install_message = "Starting download…"
        await self.broadcast({"event": "state", "state": self.state, "error": ""})
        await self.broadcast(
            {
                "event": "install_progress",
                "engine_id": engine_id,
                "progress": 0,
                "message": self.install_message,
            }
        )
        try:
            await asyncio.to_thread(
                install_engine_by_id,
                engine_id,
                lambda pct, msg: self._on_install_progress(engine_id, pct, msg),
            )
            self.install_progress = 100
            self.install_message = "Installed"
        except Exception as exc:
            self.error_message = str(exc)
            await self.broadcast({"event": "error", "message": self.error_message})
        finally:
            self.installing = False
            self.state = "idle"
            self._install_task = None
            await self.broadcast({"event": "status", **self.status_payload()})

    async def _start_recording(self) -> dict[str, Any]:
        async with self._lock:
            if self.state == "recording":
                return self.status_payload()
            if self.state in ("transcribing", "installing"):
                raise RuntimeError(f"Busy ({self.state})")
            if self._capture.backend == "none":
                self.state = "idle"
                self.error_message = "No PipeWire capture tool found (install pipewire-bin)"
                await self.broadcast({"event": "error", "message": self.error_message})
                await self.broadcast({"event": "state", "state": self.state, "error": self.error_message})
                raise RuntimeError(self.error_message)
            engine = self._active_engine()
            available, hint = engine.check_availability()
            if not available:
                self.state = "idle"
                self.error_message = hint or f"Engine '{engine.id}' is not installed"
                await self.broadcast({"event": "error", "message": self.error_message})
                await self.broadcast({"event": "state", "state": self.state, "error": self.error_message})
                raise RuntimeError(self.error_message)
            self.error_message = ""
            self.last_raw = ""
            self.last_text = ""
            self._emitted_any_segment = False
            while not self._segment_queue.empty():
                try:
                    self._segment_queue.get_nowait()
                except asyncio.QueueEmpty:
                    break
            self._streaming_active = isinstance(engine, (SherpaStreamingFrEngine, KyutaiSttEngine))
            if self._streaming_active:
                assert isinstance(engine, (SherpaStreamingFrEngine, KyutaiSttEngine))
                self.state = "starting"
                await self.broadcast({"event": "state", "state": self.state, "error": ""})
                try:
                    await asyncio.to_thread(engine.start_stream)
                except Exception as exc:
                    self._streaming_active = False
                    self.state = "idle"
                    self.error_message = str(exc)
                    _append_log(f"START_ERROR {self.error_message}")
                    _notify_error(self.error_message)
                    await self.broadcast({"event": "error", "message": self.error_message})
                    await self.broadcast({"event": "state", "state": self.state, "error": self.error_message})
                    raise
            try:
                self._capture.start()
            except Exception as exc:
                self._streaming_active = False
                self.state = "error"
                self.error_message = str(exc)
                await self.broadcast({"event": "state", "state": self.state, "error": self.error_message})
                raise
            if not self._streaming_active:
                self._worker_task = asyncio.create_task(self._segment_worker())
            self.state = "recording"
            await self.broadcast({"event": "state", "state": self.state, "error": ""})
            return self.status_payload()

    async def _stop_and_transcribe(self) -> dict[str, Any]:
        async with self._lock:
            if self.state != "recording":
                return self.status_payload()
            self.state = "transcribing"
            await self.broadcast({"event": "state", "state": self.state, "error": ""})
            was_streaming = self._streaming_active
            self._streaming_active = False
            pcm = await asyncio.to_thread(self._capture.stop)
            if was_streaming:
                engine = self._active_engine()
                if isinstance(engine, (SherpaStreamingFrEngine, KyutaiSttEngine)):
                    _, finals = await asyncio.to_thread(engine.stop_stream)
                    for text in finals:
                        await self._emit_text(engine, text)
            else:
                if pcm:
                    self._segment_queue.put_nowait(pcm)
                self._segment_queue.put_nowait(None)
                worker = self._worker_task
                self._worker_task = None
                if worker is not None:
                    await worker

            if not self._emitted_any_segment and not self.error_message:
                self.error_message = "No speech detected"
                await self.broadcast({"event": "error", "message": self.error_message})

            self.state = "idle"
            await self.broadcast({"event": "state", "state": self.state, "error": self.error_message})
            return self.status_payload()

    async def handle_request(self, req: dict[str, Any]) -> dict[str, Any]:
        cmd = str(req.get("cmd", "")).strip()
        if cmd == "status":
            return {"ok": True, **self.status_payload()}
        if cmd == "start":
            data = await self._start_recording()
            return {"ok": True, **data}
        if cmd == "stop":
            data = await self._stop_and_transcribe()
            return {"ok": True, **data}
        if cmd == "toggle":
            if self.state == "recording":
                data = await self._stop_and_transcribe()
            else:
                data = await self._start_recording()
            return {"ok": True, **data}
        if cmd == "set_language":
            lang = str(req.get("language", "fr")).lower()
            if lang not in ("fr", "en", "auto"):
                return {"ok": False, "error": f"Unsupported language: {lang}"}
            self.language = lang
            payload = self.status_payload()
            await self.broadcast({"event": "status", **payload})
            return {"ok": True, **payload}
        if cmd == "set_tier":
            mode = str(req.get("tier_mode", "auto")).lower()
            if mode not in ("auto", "0", "1", "2", "3"):
                return {"ok": False, "error": f"Unsupported tier_mode: {mode}"}
            self.tier_mode = mode
            self.selected_engine_id = ""
            self.error_message = ""
            payload = self.status_payload()
            await self.broadcast({"event": "status", **payload})
            return {"ok": True, **payload}
        if cmd == "set_engine":
            engine_id = str(req.get("engine_id", "")).strip()
            if engine_id and not any(e.id == engine_id for e in self.registry):
                return {"ok": False, "error": f"Unknown engine: {engine_id}"}
            self.selected_engine_id = engine_id
            self.error_message = ""
            payload = self.status_payload()
            await self.broadcast({"event": "status", **payload})
            return {"ok": True, **payload}
        if cmd == "set_auto_inject":
            self.auto_inject = bool(req.get("enabled", True))
            payload = self.status_payload()
            await self.broadcast({"event": "status", **payload})
            return {"ok": True, **payload}
        if cmd == "get_glossary":
            return {"ok": True, "glossary": self.glossary.to_dict()}
        if cmd == "set_glossary":
            terms = req.get("terms")
            repl = req.get("replacements")
            if not isinstance(terms, list) or not isinstance(repl, dict):
                return {"ok": False, "error": "Expected 'terms' list and 'replacements' dict"}
            self.glossary.save([str(t) for t in terms], {str(k): str(v) for k, v in repl.items()})
            payload = self.status_payload()
            await self.broadcast({"event": "status", **payload})
            return {"ok": True, **payload}
        if cmd == "reload_hardware":
            self.hardware = await asyncio.to_thread(probe_hardware)
            payload = self.status_payload()
            await self.broadcast({"event": "status", **payload})
            return {"ok": True, **payload}
        if cmd == "install_engine":
            if self.installing:
                return {"ok": False, "error": "Another installation is already running"}
            if self.state in ("recording", "transcribing"):
                return {"ok": False, "error": f"Busy ({self.state})"}
            engine_id = str(req.get("engine_id", "")).strip() or self._active_engine().id
            engine = next((e for e in self.registry if e.id == engine_id), None)
            if engine is None:
                return {"ok": False, "error": f"Unknown engine: {engine_id}"}
            if not engine.status().can_auto_install:
                return {"ok": False, "error": engine.status().hint or f"Cannot auto-install '{engine_id}'"}
            self._install_task = asyncio.create_task(self._run_install(engine_id))
            return {"ok": True, "started": True, "engine_id": engine_id}
        if cmd == "shutdown":
            self._stop_event.set()
            return {"ok": True, "shutting_down": True}
        return {"ok": False, "error": f"Unknown command: {cmd}"}

    async def _handle_client(
        self,
        reader: asyncio.StreamReader,
        writer: asyncio.StreamWriter,
    ) -> None:
        self._clients.add(writer)
        try:
            await self._send(writer, {"event": "status", **self.status_payload()})
            while not self._stop_event.is_set():
                line = await reader.readline()
                if not line:
                    break
                if len(line) > MAX_LINE_BYTES:
                    await self._send(writer, {"ok": False, "error": "Request too large"})
                    continue
                try:
                    req = json.loads(line.decode("utf-8"))
                    if not isinstance(req, dict):
                        raise ValueError("Request must be a JSON object")
                except (UnicodeDecodeError, ValueError) as exc:
                    await self._send(writer, {"ok": False, "error": f"Invalid JSON: {exc}"})
                    continue
                req_id = req.get("id")
                try:
                    resp = await self.handle_request(req)
                except Exception as exc:
                    resp = {"ok": False, "error": str(exc)}
                if req_id is not None:
                    resp["id"] = req_id
                await self._send(writer, resp)
        except (ConnectionError, OSError):
            pass
        finally:
            self._clients.discard(writer)
            try:
                writer.close()
                await writer.wait_closed()
            except (ConnectionError, OSError):
                pass

    async def run(self) -> None:
        self._loop = asyncio.get_running_loop()
        sock_dir = os.path.dirname(self.socket_path)
        if sock_dir:
            os.makedirs(sock_dir, exist_ok=True)
        if os.path.exists(self.socket_path):
            try:
                os.unlink(self.socket_path)
            except OSError:
                pass

        self._server = await asyncio.start_unix_server(
            self._handle_client,
            path=self.socket_path,
            limit=MAX_LINE_BYTES,
        )
        try:
            os.chmod(self.socket_path, 0o600)
        except OSError:
            pass

        for sig in (signal.SIGINT, signal.SIGTERM):
            try:
                self._loop.add_signal_handler(sig, self._stop_event.set)
            except NotImplementedError:
                pass

        try:
            await self._stop_event.wait()
        finally:
            self._capture.stop()
            close_injector()
            for engine in self.registry:
                try:
                    engine.close()
                except Exception:
                    pass
            # Close connected clients BEFORE wait_closed(): Python 3.12+ waits for active
            # client transports to close inside server.wait_closed(), which hangs systemd stop.
            for writer in list(self._clients):
                try:
                    writer.close()
                    if writer.transport is not None:
                        writer.transport.abort()
                except OSError:
                    pass
            self._clients.clear()
            if self._server is not None:
                self._server.close()
                try:
                    await asyncio.wait_for(self._server.wait_closed(), timeout=1.0)
                except (asyncio.TimeoutError, OSError):
                    pass
            if os.path.exists(self.socket_path):
                try:
                    os.unlink(self.socket_path)
                except OSError:
                    pass
