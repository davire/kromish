"""Async Unix-socket daemon orchestrating PipeWire capture, ASR, glossary, and injection."""

from __future__ import annotations

from datetime import datetime
import asyncio
import collections
import threading
import json
import os
import shutil
import signal
import subprocess
from typing import Any

from .audio import AudioCapture
from .engines import AsrEngine, StreamingAsrEngine, create_engine_registry, default_engine_for_tier, engines_for_tier
from .glossary import Glossary
from .hardware import HardwareProfile, probe_hardware
from .injector import TextInjector
from .corrector import SentenceCorrector
from .installer import corrector_paths, install_engine_by_id


MAX_LINE_BYTES = 1024 * 1024  # 1 MiB
STREAM_BACKLOG_CHUNKS = 600  # one minute of audio kept while a lost engine restarts
LOG_MAX_BYTES = 512 * 1024
DEFAULT_IDLE_UNLOAD_S = 900.0  # engines are stopped after this long without dictating, 0 to keep them
CORRECTOR_WAIT_S = 8.0  # how long, from its start, sentences wait for the corrector before going as heard


def default_socket_path() -> str:
    runtime_dir = os.environ.get("XDG_RUNTIME_DIR")
    if runtime_dir and os.path.isdir(runtime_dir):
        return os.path.join(runtime_dir, "kromish-dictation.sock")
    return f"/tmp/kromish-dictation-{os.getuid()}.sock"


def default_log_path() -> str:
    state_dir = os.environ.get("XDG_STATE_HOME") or os.path.expanduser("~/.local/state")
    return os.path.join(state_dir, "kromish", "dictation.log")


def _append_log(line: str) -> None:
    """Write one line to the daemon's own log: readable by the user alone, and never growing past 2 × 512 KiB."""
    path = default_log_path()
    try:
        os.makedirs(os.path.dirname(path), exist_ok=True)
        try:
            if os.path.getsize(path) > LOG_MAX_BYTES:
                os.replace(path, path + ".1")
        except OSError:
            pass
        stamp = datetime.now().isoformat(timespec="seconds")
        fd = os.open(path, os.O_WRONLY | os.O_APPEND | os.O_CREAT, 0o600)
        with os.fdopen(fd, "a", encoding="utf-8") as f:
            os.fchmod(f.fileno(), 0o600)  # a log written before this rule was readable by all
            f.write(f"[{stamp}] {line}\n")
    except OSError:
        pass


def _transcript_for_log(text: str) -> str:
    """What was dictated stays out of the log, unless asked for: only its length is written."""
    if os.environ.get("KROMISH_DICTATION_LOG_TEXT") == "1":
        return f"text={text!r}"
    return f"chars={len(text)}"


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
    def __init__(
        self,
        socket_path: str | None = None,
        glossary_path: str | None = None,
        injector: TextInjector | None = None,
        registry: list[AsrEngine] | None = None,
        corrector: SentenceCorrector | None = None,
    ) -> None:
        self.socket_path = socket_path or default_socket_path()
        # A small model that fixes each sentence before it is written (corrector.py)
        self.corrector = corrector or SentenceCorrector(*corrector_paths())
        self.correct_sentences: bool = True
        self._corrector_task: asyncio.Task[None] | None = None
        self._corrector_ready_by: float = 0.0  # loop time: past it, sentences no longer wait for it
        self._previous_sentence: str = ""  # context for the corrector
        self.glossary = Glossary(glossary_path)
        self.registry: list[AsrEngine] = registry or create_engine_registry()
        self.hardware: HardwareProfile = probe_hardware()

        self.language: str = "fr"  # "fr", "en", "auto"
        self.tier_mode: str = "auto"  # "auto", "0", "1", "2", "3"
        self.auto_inject: bool = True
        self.selected_engine_id: str = ""
        # The four choices above are the user's: kept in a file beside the glossary.
        self.settings_path = os.path.join(os.path.dirname(self.glossary.path), "dictation.json")
        self._load_settings()
        self._recording_engine: AsrEngine | None = None
        self._idle_task: asyncio.Task[None] | None = None
        default_idle = 180.0 if 0 < self.hardware.ram_mb <= 8192 else DEFAULT_IDLE_UNLOAD_S
        try:
            self.idle_unload_s = float(os.environ.get("KROMISH_DICTATION_IDLE_S", default_idle))
        except ValueError:
            self.idle_unload_s = default_idle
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
        self._injector = injector or TextInjector()
        # (engine, text, whole): whole when the text is a sentence of its own, which the corrector
        # may then read; not when it ends a sentence whose first words were already typed.
        self._emit_queue: asyncio.Queue[tuple[AsrEngine, str, bool]] = asyncio.Queue()
        self._emit_task: asyncio.Task[None] | None = None
        # The input method of Kromish (kromish-input-method), when KWin runs it: the words still
        # changing show in the text field as text being composed, and only the final sentence is
        # written. It says whether the field that has the keyboard accepts it.
        self._im_writer: asyncio.StreamWriter | None = None
        self._im_active: bool = False
        # Shown in the field while composed: the sentences waiting to be written (their correction
        # may take a moment), then the words still changing. Changed on the loop only.
        self._im_pending: list[str] = []
        self._im_partial: str = ""
        # The streaming engine of the recording in progress, and what its loss needs:
        # the audio kept meanwhile, and a number that tells this recording from the next.
        self._stream_engine: StreamingAsrEngine | None = None
        self._stream_generation: int = 0
        self._stream_lock = threading.Lock()
        self._stream_recovering: bool = False
        self._stream_backlog: collections.deque[bytes] = collections.deque(maxlen=STREAM_BACKLOG_CHUNKS)
        self._partial_prev_words: list[str] = []
        self._partial_committed_count: int = 0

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

    def _load_settings(self) -> None:
        try:
            with open(self.settings_path, "r", encoding="utf-8") as f:
                data = json.load(f)
        except (OSError, ValueError):
            return
        if not isinstance(data, dict):
            return
        if data.get("language") in ("fr", "en", "auto"):
            self.language = data["language"]
        if data.get("tier_mode") in ("auto", "0", "1", "2", "3"):
            self.tier_mode = data["tier_mode"]
        if isinstance(data.get("auto_inject"), bool):
            self.auto_inject = data["auto_inject"]
        if isinstance(data.get("correct_sentences"), bool):
            self.correct_sentences = data["correct_sentences"]
        if any(e.id == data.get("engine_id") for e in self.registry):
            self.selected_engine_id = data["engine_id"]

    def _save_settings(self) -> None:
        data = {
            "language": self.language,
            "tier_mode": self.tier_mode,
            "auto_inject": self.auto_inject,
            "correct_sentences": self.correct_sentences,
            "engine_id": self.selected_engine_id,
        }
        tmp_path = self.settings_path + ".tmp"
        try:
            os.makedirs(os.path.dirname(self.settings_path), exist_ok=True)
            with open(tmp_path, "w", encoding="utf-8") as f:
                json.dump(data, f, indent=2)
                f.write("\n")
            os.replace(tmp_path, self.settings_path)
        except OSError as exc:
            _append_log(f"SETTINGS_ERROR {exc}")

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
            language=self.language,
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
            "correct_sentences": self.correct_sentences,
            "corrector_installed": self.corrector.available(),
            "corrector_device": self.corrector.device.name if self.corrector.device and self.corrector.running() else "",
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

    # --- The input method of Kromish ---

    def _im_ready(self) -> bool:
        """Text goes through the input method: it runs, and the focused field accepts it."""
        return self.auto_inject and self._im_writer is not None and self._im_active

    def _spaced(self, text: str) -> str:
        return f" {text}" if self._emitted_any_segment else text

    async def _im_send(self, payload: dict[str, Any]) -> bool:
        writer = self._im_writer
        if writer is None:
            return False
        try:
            await self._send(writer, payload)
            return True
        except (ConnectionError, OSError):
            self._im_writer = None
            self._im_active = False
            return False

    def _im_compose(self, partial: str, final: str | None) -> None:
        """On the loop: a sentence that ends (final), or the words still changing (partial)."""
        if final is not None:
            self._im_pending.append(final)
            self._im_partial = ""
        else:
            self._im_partial = partial
        self._im_show()

    def _im_show(self) -> None:
        text = " ".join(self._im_pending + ([self._im_partial] if self._im_partial else []))
        asyncio.create_task(self._im_send({"event": "im_preedit", "text": self._spaced(text) if text else ""}))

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

    # --- Streaming: audio goes to the engine as it comes, from the capture thread ---

    def _consume_stream_output(
        self, engine: StreamingAsrEngine, partial: str, finals: list[str], *, on_loop: bool = False
    ) -> None:
        def on_loop_do(callback: Any, *args: Any) -> None:
            if on_loop:
                callback(*args)
            else:
                self._call_on_loop(callback, *args)

        def enqueue(text: str, whole: bool) -> None:
            on_loop_do(self._emit_queue.put_nowait, (engine, text, whole))

        # Through the input method, nothing is written before the sentence ends: the words show in
        # the field, and are replaced at will. (A sentence already begun by pasting goes on that way.)
        composing = self._im_ready() and self._partial_committed_count == 0
        if partial and composing:
            self._schedule_broadcast({"event": "partial", "text": partial})
            on_loop_do(self._im_compose, partial, None)
            self._partial_prev_words = []
            partial = ""
        if composing:
            for text in finals:
                if text.strip():
                    on_loop_do(self._im_compose, "", text.strip())
                    enqueue(text.strip(), True)
            return
        if partial:
            self._schedule_broadcast({"event": "partial", "text": partial})
            words = partial.split()
            common = 0
            for a, b in zip(self._partial_prev_words, words):
                if a != b:
                    break
                common += 1
            # Hold back the newest matched word so a word still forming is not emitted half-baked.
            stable = max(0, common - 1)
            if stable > self._partial_committed_count:
                chunk = " ".join(words[self._partial_committed_count : stable])
                self._partial_committed_count = stable
                if chunk:
                    enqueue(chunk, False)
            self._partial_prev_words = words
        for text in finals:
            # The words typed from the partials cannot be taken back: the final sentence only
            # adds what follows them. Comparing them would retype the whole sentence as soon as
            # the engine changes one of them (a comma, a capital, a corrected word).
            whole = self._partial_committed_count == 0
            remaining = " ".join(text.split()[self._partial_committed_count :])
            self._partial_prev_words = []
            self._partial_committed_count = 0
            if remaining:
                enqueue(remaining, whole)

    def _on_audio_chunk(self, pcm: bytes) -> None:
        engine = self._stream_engine
        if not self._streaming_active or engine is None or not pcm:
            return
        with self._stream_lock:
            if self._stream_recovering:
                self._stream_backlog.append(pcm)  # sent once the engine is back
                return
        try:
            partial, finals = engine.push_pcm16(pcm)
        except Exception as exc:
            # The engine died, closed the connection or stopped reading. Keep the audio and
            # bring the engine back, rather than recording into the void.
            with self._stream_lock:
                if self._stream_recovering:
                    return
                self._stream_recovering = True
                self._stream_backlog.append(pcm)
            self._call_on_loop(self._start_stream_recovery, self._stream_generation, str(exc))
            return
        self._consume_stream_output(engine, partial, finals)

    def _call_on_loop(self, callback: Any, *args: Any) -> None:
        loop = self._loop
        if loop is not None and not loop.is_closed():
            loop.call_soon_threadsafe(callback, *args)

    def _start_stream_recovery(self, generation: int, reason: str) -> None:
        asyncio.create_task(self._recover_stream(generation, reason))

    def _replay_backlog(self, engine: StreamingAsrEngine) -> None:
        """Send the audio kept while the engine was away, then let the capture thread feed it again."""
        while True:
            with self._stream_lock:
                if not self._stream_backlog:
                    self._stream_recovering = False
                    return
                pcm = self._stream_backlog.popleft()
            _, finals = engine.push_pcm16(pcm)
            self._consume_stream_output(engine, "", finals)

    async def _recover_stream(self, generation: int, reason: str) -> None:
        engine = self._stream_engine
        if engine is None:
            return

        def current() -> bool:
            return self._streaming_active and generation == self._stream_generation

        _append_log(f"STREAM_LOST engine={engine.id} reason={reason}")
        await self.broadcast({"event": "error", "message": "Speech engine lost, restarting…"})
        last_error = reason
        # First a new connection; if that fails the server itself is restarted, in case it is stuck.
        for hard in (False, True):
            if not current():
                return
            try:
                await asyncio.to_thread(engine.restart_stream, hard)
                if not current():
                    engine.drop_stream()  # the user stopped meanwhile
                    return
                await asyncio.to_thread(self._replay_backlog, engine)
            except Exception as exc:
                last_error = str(exc)
                continue
            _append_log(f"STREAM_BACK engine={engine.id} server_restarted={hard}")
            self.error_message = ""
            await self.broadcast({"event": "state", "state": self.state, "error": ""})
            return
        if current():
            await self._abort_recording(f"Speech engine stopped: {last_error}")

    async def _abort_recording(self, message: str) -> None:
        """Stop a recording that cannot go on, and say why: never leave it 'recording' with nobody listening."""
        async with self._lock:
            if self.state != "recording":
                return
            engine = self._stream_engine
            self._streaming_active = False
            await asyncio.to_thread(self._capture.stop)
            if engine is not None:
                engine.drop_stream()
            await self._finish_emitting()
            self.error_message = message
            self.state = "idle"
            self._schedule_idle_unload()
            _append_log(f"RECORDING_ABORTED {message}")
            _notify_error(message)
            await self.broadcast({"event": "error", "message": message})
            await self.broadcast({"event": "state", "state": self.state, "error": message})

    # --- Text out: one worker, so words reach the window one at a time and in order ---

    async def _emit_worker(self) -> None:
        while True:
            batch = [await self._emit_queue.get()]
            while not self._emit_queue.empty():
                batch.append(self._emit_queue.get_nowait())  # words that came meanwhile go out together
            try:
                await self._emit_batch(batch)
            except Exception as exc:
                _append_log(f"EMIT_ERROR {exc}")
            finally:
                for _ in batch:
                    self._emit_queue.task_done()

    async def _emit_batch(self, batch: list[tuple[AsrEngine, str, bool]]) -> None:
        engine = batch[0][0]
        raw_clean = " ".join(text.strip() for _, text, _ in batch if text.strip())
        if not raw_clean:
            return
        parts = []
        for _, text, whole in batch:
            text = text.strip()
            if not text:
                continue
            text = self.glossary.apply(text) if engine.uses_glossary_map else text
            parts.append(await self._corrected(text) if whole else text)
        final_text = " ".join(parts)
        append_space = self._emitted_any_segment
        to_inject = f" {final_text}" if append_space else final_text

        # The sentences of the batch are no longer waiting: the field shows what follows them
        for _, text, _ in batch:
            if self._im_pending and self._im_pending[0] == text.strip():
                self._im_pending.pop(0)

        injected_via = "none"
        if self._im_ready() and await self._im_send({"event": "im_commit", "text": to_inject}):
            injected_via = "input-method"
            self._emitted_any_segment = True  # what follows is spaced from it
            if self._im_pending or self._im_partial:
                self._im_show()
        elif self.auto_inject:
            result = await asyncio.to_thread(self._injector.inject, to_inject)
            if result.ok:
                injected_via = result.backend
                if result.error:
                    _append_log(f"INJECT_FALLBACK via={injected_via} reason={result.error}")
            else:
                self.error_message = result.error
                _append_log(f"INJECT_ERROR {result.error}")

        _append_log(f"TRANSCRIPT engine={engine.id} lang={self.language} via={injected_via} {_transcript_for_log(final_text)}")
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

    async def _finish_emitting(self) -> None:
        """Wait until every word is typed, then give the clipboard back."""
        await self._emit_queue.join()
        if self._im_writer is not None:
            await self._im_send({"event": "im_preedit", "text": ""})  # nothing left being composed
        await asyncio.to_thread(self._injector.end)

    async def _transcribe_segment(self, pcm: bytes) -> None:
        engine = self._recording_engine or self._active_engine()
        prompt = self.glossary.prompt_text(self.language) if engine.supports_prompt else ""
        try:
            raw_text = await asyncio.to_thread(engine.transcribe, pcm, self.language, prompt)
        except Exception as exc:
            self.error_message = str(exc)
            await self.broadcast({"event": "error", "message": self.error_message})
            return
        self._emit_queue.put_nowait((engine, raw_text, True))

    async def _segment_worker(self) -> None:
        while True:
            item = await self._segment_queue.get()
            if item is None:
                break
            await self._transcribe_segment(item)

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

    def _ensure_corrector(self, engine: AsrEngine, engine_loaded: bool) -> None:
        """Start the corrector unless it runs or starts: with the daemon, when the view opens, and
        at the start of a dictation, so that it is mostly ready before the first sentence."""
        if not (self.correct_sentences and self.corrector.available()):
            return
        if self.corrector.running() or self._corrector_task is not None:
            return
        uses_gpu = engine.tier >= 1
        # Before the engine is loaded, the graphics card keeps the room the engine will need
        reserve = 500 if engine_loaded or not uses_gpu else getattr(engine, "VRAM_NEEDED_MB", 0) + 500
        self._corrector_ready_by = asyncio.get_running_loop().time() + CORRECTOR_WAIT_S
        self._corrector_task = asyncio.create_task(self._start_corrector(uses_gpu, reserve))

    async def _start_corrector(self, speech_uses_gpu: bool, reserve_mb: int) -> None:
        try:
            await asyncio.to_thread(self.corrector.start, speech_uses_gpu, reserve_mb)
            device = self.corrector.device.name if self.corrector.device else "processor"
            _append_log(f"CORRECTOR_STARTED on {device}")
        except Exception as exc:
            _append_log(f"CORRECTOR_ERROR {exc}")
        finally:
            self._corrector_task = None
        await self.broadcast({"event": "status", **self.status_payload()})

    async def _corrected(self, sentence: str) -> str:
        """The sentence, corrected if the corrector runs (it falls back on the sentence itself).

        While the corrector starts, the sentence waits for it, shown underlined through the input
        method; at most until CORRECTOR_WAIT_S after it began to start.
        """
        task = self._corrector_task
        if self.correct_sentences and task is not None and not task.done():
            remaining = self._corrector_ready_by - asyncio.get_running_loop().time()
            if remaining > 0:
                try:
                    await asyncio.wait_for(asyncio.shield(task), remaining)
                except asyncio.TimeoutError:
                    pass
        if not (self.correct_sentences and self.corrector.running()):
            return sentence
        protected = self.glossary.terms + list(self.glossary.replacements.values())
        started = asyncio.get_running_loop().time()
        corrected = await asyncio.to_thread(
            self.corrector.correct, sentence, self.language, self._previous_sentence, protected
        )
        elapsed_ms = (asyncio.get_running_loop().time() - started) * 1000
        _append_log(f"CORRECTION {'changed' if corrected != sentence else 'unchanged'} in {elapsed_ms:.0f} ms")
        self._previous_sentence = corrected
        return corrected

    def _schedule_idle_unload(self) -> None:
        """Engines stay loaded between two dictations, for a start without delay, but not for ever:
        a model left in memory keeps gigabytes of it, video memory included."""
        if self._idle_task is not None:
            self._idle_task.cancel()
            self._idle_task = None
        if self.idle_unload_s > 0:
            self._idle_task = asyncio.create_task(self._unload_when_idle())

    async def _unload_when_idle(self) -> None:
        await asyncio.sleep(self.idle_unload_s)
        async with self._lock:
            if self.state != "idle":
                return
            for engine in self.registry:
                await asyncio.to_thread(engine.close)
            await asyncio.to_thread(self.corrector.stop)
            _append_log(f"ENGINES_UNLOADED after {self.idle_unload_s:.0f} s without dictation")

    async def _start_recording(self) -> dict[str, Any]:
        if self._idle_task is not None:
            self._idle_task.cancel()
            self._idle_task = None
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
            await asyncio.to_thread(self._injector.begin)
            self._stream_generation += 1
            self._partial_prev_words = []
            self._partial_committed_count = 0
            with self._stream_lock:
                self._stream_recovering = False
                self._stream_backlog.clear()
            # In automatic mode, an engine that will not start gives way to the next one that fits:
            # better a slower dictation than none.
            candidates = [engine]
            if self.tier_mode == "auto" and not self.selected_engine_id:
                candidates += [
                    e
                    for e in engines_for_tier(self.registry, self._effective_tier(), True, self.language)
                    if e is not engine
                ]
            start_error = ""
            for candidate in candidates:
                self._stream_engine = candidate if isinstance(candidate, StreamingAsrEngine) else None
                # "starting" until the engine can hear: the widget shows it, so nobody speaks to a
                # model still loading. An engine that takes whole sentences loads its server now too.
                self.state = "starting"
                await self.broadcast({"event": "state", "state": self.state, "error": start_error})
                try:
                    await asyncio.to_thread(self._stream_engine.start_stream if self._stream_engine else candidate.prepare)
                    break
                except Exception as exc:
                    start_error = f"{candidate.name}: {exc}"
                    _append_log(f"START_ERROR {start_error}")
                    self._stream_engine = None
            else:
                self.state = "idle"
                self.error_message = start_error
                _notify_error(self.error_message)
                await self.broadcast({"event": "error", "message": self.error_message})
                await self.broadcast({"event": "state", "state": self.state, "error": self.error_message})
                raise RuntimeError(start_error)
            self._recording_engine = candidate
            self._streaming_active = self._stream_engine is not None
            notice = f"{start_error}. Using {candidate.name} instead." if candidate is not engine else ""
            if notice:
                _append_log(f"START_FALLBACK engine={candidate.id}")
            try:
                self._capture.start()
                if hasattr(self._capture, "wait_ready"):
                    await asyncio.to_thread(self._capture.wait_ready, 1.0)
            except Exception as exc:
                self._streaming_active = False
                if self._stream_engine is not None:
                    self._stream_engine.drop_stream()
                await asyncio.to_thread(self._injector.end)
                self.state = "error"
                self.error_message = str(exc)
                await self.broadcast({"event": "state", "state": self.state, "error": self.error_message})
                raise
            if not self._streaming_active:
                self._worker_task = asyncio.create_task(self._segment_worker())
            self._previous_sentence = ""
            self._im_pending = []
            self._im_partial = ""
            # The engine is loaded: its memory is counted out already
            self._ensure_corrector(candidate, engine_loaded=True)
            self.state = "recording"
            await self.broadcast({"event": "state", "state": self.state, "error": notice})
            return self.status_payload()

    async def _stop_and_transcribe(self) -> dict[str, Any]:
        async with self._lock:
            if self.state != "recording":
                return self.status_payload()
            self.state = "transcribing"
            await self.broadcast({"event": "state", "state": self.state, "error": ""})
            # The capture stops first: its last piece of audio still goes to the engine.
            pcm = await asyncio.to_thread(self._capture.stop)
            engine = self._stream_engine if self._streaming_active else None
            self._streaming_active = False
            if engine is not None:
                try:
                    _, finals = await asyncio.to_thread(engine.stop_stream)
                except Exception as exc:
                    finals = []
                    self.error_message = str(exc)
                    _append_log(f"STOP_ERROR {self.error_message}")
                self._consume_stream_output(engine, "", finals, on_loop=True)
            else:
                if pcm:
                    self._segment_queue.put_nowait(pcm)
                self._segment_queue.put_nowait(None)
                worker = self._worker_task
                self._worker_task = None
                if worker is not None:
                    await worker
            await self._finish_emitting()

            if not self._emitted_any_segment and not self.error_message:
                self.error_message = "No speech detected"
                await self.broadcast({"event": "error", "message": self.error_message})

            self.state = "idle"
            self._schedule_idle_unload()
            await self.broadcast({"event": "state", "state": self.state, "error": self.error_message})
            return self.status_payload()

    async def handle_request(self, req: dict[str, Any]) -> dict[str, Any]:
        cmd = str(req.get("cmd", "")).strip()
        if cmd == "prepare":
            # The view opened: a dictation may follow
            if self.state == "idle" and not self.installing:
                self._ensure_corrector(self._active_engine(), engine_loaded=False)
                if self._corrector_task is not None:
                    self._schedule_idle_unload()
            return {"ok": True}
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
            self._save_settings()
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
            self._save_settings()
            payload = self.status_payload()
            await self.broadcast({"event": "status", **payload})
            return {"ok": True, **payload}
        if cmd == "set_engine":
            engine_id = str(req.get("engine_id", "")).strip()
            if engine_id and not any(e.id == engine_id for e in self.registry):
                return {"ok": False, "error": f"Unknown engine: {engine_id}"}
            self.selected_engine_id = engine_id
            self.error_message = ""
            self._save_settings()
            payload = self.status_payload()
            await self.broadcast({"event": "status", **payload})
            return {"ok": True, **payload}
        if cmd == "set_auto_inject":
            self.auto_inject = bool(req.get("enabled", True))
            self._save_settings()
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
        if cmd == "set_correct_sentences":
            self.correct_sentences = bool(req.get("enabled", True))
            self._save_settings()
            if not self.correct_sentences:
                await asyncio.to_thread(self.corrector.stop)
            payload = self.status_payload()
            await self.broadcast({"event": "status", **payload})
            return {"ok": True, **payload}
        if cmd == "install_corrector":
            if self.installing:
                return {"ok": False, "error": "Another installation is already running"}
            if self.state in ("recording", "transcribing"):
                return {"ok": False, "error": f"Busy ({self.state})"}
            self._install_task = asyncio.create_task(self._run_install("corrector"))
            return {"ok": True, "started": True}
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
                if req.get("cmd") == "input_method":
                    # The input method says, at each change of focus, whether the field takes text
                    self._im_writer = writer
                    self._im_active = bool(req.get("active"))
                    continue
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
            if writer is self._im_writer:
                self._im_writer = None
                self._im_active = False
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

        self._emit_task = asyncio.create_task(self._emit_worker())
        # Ready before the first dictation; stopped like the engines if none comes
        self._ensure_corrector(self._active_engine(), engine_loaded=False)
        if self._corrector_task is not None:
            self._schedule_idle_unload()
        try:
            await self._stop_event.wait()
        finally:
            self._streaming_active = False
            self._capture.stop()
            self._emit_task.cancel()
            if self._idle_task is not None:
                self._idle_task.cancel()
            self._injector.close()
            self.corrector.stop()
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
