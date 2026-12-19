"""Pluggable native-binary & local-server ASR engine registry (Tiers 0–3).

No Python venv or pip ML wheels are required: each engine drives a native
C++/Rust binary in PATH or an explicitly configured local HTTP endpoint.
"""

from __future__ import annotations

from dataclasses import dataclass
import array
import json
import os
import re
import shutil
import socket
import struct
import subprocess
import tempfile
import threading
import time
import urllib.error
import urllib.request
import uuid
import wave
from typing import Any

from .installer import kyutai_config_path, write_kyutai_config
from .msgpack_min import pack_audio_message, pack_marker_message, unpack_message
from .ws_client import OnlineWsSession, ws_round_trip


def _data_dir() -> str:
    xdg = os.environ.get("XDG_DATA_HOME") or os.path.expanduser("~/.local/share")
    return os.path.join(xdg, "kromish", "dictation")


def _models_dir() -> str:
    return os.path.join(_data_dir(), "models")


def _local_bin(name: str) -> str | None:
    candidate = os.path.join(_data_dir(), "bin", name)
    if os.path.isfile(candidate) and os.access(candidate, os.X_OK):
        return candidate
    return shutil.which(name)


def free_vram_mb() -> int | None:
    """Free memory of the first NVIDIA card, in MiB; None when it cannot be told."""
    if not shutil.which("nvidia-smi"):
        return None
    try:
        proc = subprocess.run(
            ["nvidia-smi", "--query-gpu=memory.free", "--format=csv,noheader,nounits"],
            capture_output=True,
            text=True,
            timeout=2.0,
            check=False,
        )
    except (OSError, subprocess.TimeoutExpired):
        return None
    first = proc.stdout.strip().splitlines()[0].strip() if proc.returncode == 0 and proc.stdout.strip() else ""
    return int(first) if first.isdigit() else None


def _write_wav(path: str, pcm16_bytes: bytes, sample_rate: int = 16000) -> None:
    with wave.open(path, "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(sample_rate)
        wf.writeframes(pcm16_bytes)


def _post_multipart_audio(
    url: str,
    wav_bytes: bytes,
    fields: dict[str, str],
    timeout: float = 60.0,
) -> dict[str, Any]:
    """Send WAV audio via multipart/form-data using Python stdlib only."""
    boundary = f"----kromish-{uuid.uuid4().hex}"
    parts: list[bytes] = []
    for key, value in fields.items():
        if not value:
            continue
        parts.append(
            (
                f"--{boundary}\r\n"
                f'Content-Disposition: form-data; name="{key}"\r\n\r\n'
                f"{value}\r\n"
            ).encode("utf-8")
        )
    parts.append(
        (
            f"--{boundary}\r\n"
            'Content-Disposition: form-data; name="file"; filename="audio.wav"\r\n'
            "Content-Type: audio/wav\r\n\r\n"
        ).encode("utf-8")
        + wav_bytes
        + f"\r\n--{boundary}--\r\n".encode("utf-8")
    )
    body = b"".join(parts)
    req = urllib.request.Request(
        url,
        data=body,
        headers={"Content-Type": f"multipart/form-data; boundary={boundary}"},
        method="POST",
    )
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            raw = resp.read().decode("utf-8", errors="replace")
            return json.loads(raw)
    except urllib.error.HTTPError as exc:
        detail = exc.read().decode("utf-8", errors="replace").strip()
        raise RuntimeError(f"ASR server HTTP {exc.code}: {detail}") from exc
    except urllib.error.URLError as exc:
        raise RuntimeError(f"ASR server unreachable ({url}): {exc.reason}") from exc


def _pcm_to_wav_bytes(pcm16_bytes: bytes, sample_rate: int = 16000) -> bytes:
    with tempfile.NamedTemporaryFile(suffix=".wav", delete=False) as tf:
        wav_path = tf.name
    try:
        _write_wav(wav_path, pcm16_bytes, sample_rate=sample_rate)
        with open(wav_path, "rb") as f:
            return f.read()
    finally:
        try:
            os.unlink(wav_path)
        except OSError:
            pass


@dataclass
class EngineStatus:
    id: str
    name: str
    tier: int
    backend: str
    supports_streaming: bool
    supports_prompt: bool
    uses_glossary_map: bool
    available: bool
    hint: str
    description: str
    can_auto_install: bool = False
    install_size_hint: str = ""
    languages: tuple[str, ...] = ("fr", "en")
    _log_file = None

    def to_dict(self) -> dict[str, Any]:
        return {
            "languages": list(self.languages),
            "id": self.id,
            "name": self.name,
            "tier": self.tier,
            "backend": self.backend,
            "supports_streaming": self.supports_streaming,
            "supports_prompt": self.supports_prompt,
            "uses_glossary_map": self.uses_glossary_map,
            "available": self.available,
            "hint": self.hint,
            "description": self.description,
            "can_auto_install": self.can_auto_install,
            "install_size_hint": self.install_size_hint,
        }


class AsrEngine:
    id: str = ""
    name: str = ""
    tier: int = 0
    backend: str = ""
    supports_streaming: bool = False
    supports_prompt: bool = False
    uses_glossary_map: bool = True
    description: str = ""
    can_auto_install: bool = False
    install_size_hint: str = ""
    languages: tuple[str, ...] = ("fr", "en")
    _log_file = None

    def check_availability(self) -> tuple[bool, str]:
        raise NotImplementedError

    def understands(self, language: str) -> bool:
        """Whether the engine can take this language; "auto" asks for all of them."""
        wanted = ("fr", "en") if language == "auto" else (language,)
        return all(lang in self.languages for lang in wanted)

    def status(self) -> EngineStatus:
        available, hint = self.check_availability()
        return EngineStatus(
            id=self.id,
            name=self.name,
            tier=self.tier,
            backend=self.backend,
            supports_streaming=self.supports_streaming,
            supports_prompt=self.supports_prompt,
            uses_glossary_map=self.uses_glossary_map,
            available=available,
            hint=hint,
            description=self.description,
            can_auto_install=self.can_auto_install,
            install_size_hint=self.install_size_hint,
            languages=self.languages,
        )

    def transcribe(self, pcm16_bytes: bytes, language: str = "auto", prompt: str = "") -> str:
        available, hint = self.check_availability()
        if not available:
            raise RuntimeError(hint or f"Engine '{self.id}' is not installed")
        raise NotImplementedError

    def prepare(self) -> None:
        """Load what the first sentence would otherwise wait for (a server and its model)."""

    def close(self) -> None:
        """Release any persistent background server process."""


class StreamingAsrEngine(AsrEngine):
    """An engine fed while the user speaks, which returns words as they come."""

    def start_stream(self) -> None:
        raise NotImplementedError

    def push_pcm16(self, pcm16_bytes: bytes) -> tuple[str, list[str]]:
        """Send 16 kHz audio; return (text still changing, texts that are final)."""
        raise NotImplementedError

    def stop_stream(self) -> tuple[str, list[str]]:
        """End the stream and return what the engine had not said yet."""
        raise NotImplementedError

    def drop_stream(self) -> None:
        """Forget the stream without waiting for anything: its connection is lost."""
        raise NotImplementedError

    def restart_stream(self, hard: bool = False) -> None:
        """Open a new stream after a failure. ``hard`` also stops the engine's server: it may be stuck."""
        self.drop_stream()
        if hard:
            self.close()
        self.start_stream()


class SherpaParakeetEngine(AsrEngine):
    """Tier 0: parakeet-tdt-0.6b-v3 INT8 via persistent sherpa-onnx WebSocket server (or CLI fallback)."""

    id = "parakeet-tdt-0.6b-v3"
    name = "Parakeet TDT 0.6B v3 (INT8)"
    tier = 0
    backend = "sherpa-onnx-server"
    supports_streaming = False  # it transcribes each sentence once it is said
    supports_prompt = False
    uses_glossary_map = True
    description = "Fast CPU INT8 EN/FR model kept warm in memory via native C++ sherpa-onnx server; types at each pause."
    can_auto_install = True
    install_size_hint = "~670 MB"

    def __init__(self) -> None:
        self._proc: subprocess.Popen[bytes] | None = None
        self._port: int = 0
        self._lock = threading.Lock()

    @staticmethod
    def _find_server_bin() -> str | None:
        return _local_bin("sherpa-onnx-offline-websocket-server")

    @staticmethod
    def _find_bin() -> str | None:
        return _local_bin("sherpa-onnx-offline")

    def model_dir(self) -> str:
        return os.environ.get(
            "KROMISH_PARAKEET_DIR",
            os.path.join(_models_dir(), "sherpa-onnx-nemo-parakeet-tdt-0.6b-v3-int8"),
        )

    def _sherpa_env(self) -> dict[str, str]:
        env = dict(os.environ)
        local_lib = os.path.join(_data_dir(), "lib")
        if os.path.isdir(local_lib):
            prev = env.get("LD_LIBRARY_PATH", "")
            env["LD_LIBRARY_PATH"] = f"{local_lib}:{prev}" if prev else local_lib
        return env

    @staticmethod
    def _pick_free_port() -> int:
        with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
            s.bind(("127.0.0.1", 0))
            return int(s.getsockname()[1])

    def _ensure_server(self) -> tuple[str, int]:
        with self._lock:
            if self._proc is not None and self._proc.poll() is None and self._port > 0:
                return "127.0.0.1", self._port
            server_bin = self._find_server_bin()
            if not server_bin:
                raise RuntimeError("sherpa-onnx-offline-websocket-server not found")
            mdir = self.model_dir()
            port = self._pick_free_port()
            cmd = [
                server_bin,
                f"--encoder={os.path.join(mdir, 'encoder.int8.onnx')}",
                f"--decoder={os.path.join(mdir, 'decoder.int8.onnx')}",
                f"--joiner={os.path.join(mdir, 'joiner.int8.onnx')}",
                f"--tokens={os.path.join(mdir, 'tokens.txt')}",
                "--model-type=nemo_transducer",
                f"--num-threads={min(8, os.cpu_count() or 4)}",
                f"--port={port}",
            ]
            self._proc = subprocess.Popen(
                cmd,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
                env=self._sherpa_env(),
            )
            self._port = port

        # Wait until the TCP port accepts connections (model loads once).
        deadline = time.monotonic() + 30.0
        while time.monotonic() < deadline:
            if self._proc is None or self._proc.poll() is not None:
                raise RuntimeError("sherpa-onnx-offline-websocket-server exited during startup")
            try:
                with socket.create_connection(("127.0.0.1", port), timeout=0.3):
                    return "127.0.0.1", port
            except OSError:
                time.sleep(0.15)
        self.close()
        raise RuntimeError("Timed out waiting for sherpa-onnx-offline-websocket-server to load model")

    def prepare(self) -> None:
        if self._find_server_bin():  # without it, a program is run for each sentence: nothing to load
            self._ensure_server()

    def close(self) -> None:
        with self._lock:
            proc = self._proc
            self._proc = None
            self._port = 0
        if proc is not None and proc.poll() is None:
            try:
                proc.terminate()
                proc.wait(timeout=2.0)
            except subprocess.TimeoutExpired:
                proc.kill()
                proc.wait(timeout=1.0)
            except OSError:
                pass
        if self._log_file is not None:
            try:
                self._log_file.close()
            except OSError:
                pass
            self._log_file = None

    def check_availability(self) -> tuple[bool, str]:
        if not self._find_server_bin() and not self._find_bin():
            return False, "Install native sherpa-onnx-offline-websocket-server (or sherpa-onnx-offline)"
        mdir = self.model_dir()
        required = ("encoder.int8.onnx", "decoder.int8.onnx", "joiner.int8.onnx", "tokens.txt")
        missing = [f for f in required if not os.path.exists(os.path.join(mdir, f))]
        if missing:
            return False, f"Missing model files in {mdir}: {', '.join(missing)}"
        return True, ""

    @staticmethod
    def _pcm16_to_sherpa_packet(pcm16_bytes: bytes, sample_rate: int = 16000) -> bytes:
        samples_i16 = array.array("h")
        samples_i16.frombytes(pcm16_bytes[: (len(pcm16_bytes) // 2) * 2])
        samples_f32 = array.array("f", (s / 32768.0 for s in samples_i16))
        f32_bytes = samples_f32.tobytes()
        return struct.pack("<ii", sample_rate, len(f32_bytes)) + f32_bytes

    @staticmethod
    def _extract_sherpa_text(raw: str) -> str:
        text = raw.strip()
        if not text:
            return ""
        if text.startswith("{"):
            try:
                data = json.loads(text)
                if isinstance(data, dict) and "text" in data:
                    return str(data["text"]).strip()
            except ValueError:
                pass
            m = re.search(r'"text"\s*:\s*"((?:\\.|[^"\\])*)"', text)
            if m:
                try:
                    return str(json.loads(f'"{m.group(1)}"')).strip()
                except ValueError:
                    return m.group(1).strip()
        return text

    def transcribe(self, pcm16_bytes: bytes, language: str = "auto", prompt: str = "") -> str:
        available, hint = self.check_availability()
        if not available:
            raise RuntimeError(hint)

        if self._find_server_bin():
            host, port = self._ensure_server()
            packet = self._pcm16_to_sherpa_packet(pcm16_bytes, 16000)
            raw = ws_round_trip(host, port, packet, timeout=60.0)
            return self._extract_sherpa_text(raw)

        binary = self._find_bin()
        assert binary is not None
        mdir = self.model_dir()
        with tempfile.NamedTemporaryFile(suffix=".wav", delete=False) as tf:
            wav_path = tf.name
        try:
            _write_wav(wav_path, pcm16_bytes)
            cmd = [
                binary,
                f"--encoder={os.path.join(mdir, 'encoder.int8.onnx')}",
                f"--decoder={os.path.join(mdir, 'decoder.int8.onnx')}",
                f"--joiner={os.path.join(mdir, 'joiner.int8.onnx')}",
                f"--tokens={os.path.join(mdir, 'tokens.txt')}",
                "--model-type=nemo_transducer",
                f"--num-threads={min(8, os.cpu_count() or 4)}",
                wav_path,
            ]
            proc = subprocess.run(cmd, capture_output=True, text=True, timeout=120.0, env=self._sherpa_env(), check=False)
            if proc.returncode != 0:
                raise RuntimeError((proc.stderr or proc.stdout).strip() or "sherpa-onnx-offline failed")
            combined = (proc.stdout or "") + "\n" + (proc.stderr or "")
            m = re.search(r'"text"\s*:\s*"((?:\\.|[^"\\])*)"', combined)
            if m:
                return json.loads(f'"{m.group(1)}"').strip()
            lines = [ln.strip() for ln in proc.stdout.splitlines() if ln.strip() and not ln.strip().startswith("{")]
            return lines[-1] if lines else ""
        finally:
            try:
                os.unlink(wav_path)
            except OSError:
                pass


class WhisperCppEngine(AsrEngine):
    """Tier 0: whisper-large-v3-turbo Q5 via native whisper.cpp (whisper-cli or whisper-server)."""

    id = "whisper-large-v3-turbo-q5"
    name = "Whisper Large v3 Turbo (Q5)"
    tier = 0
    backend = "whisper.cpp"
    supports_streaming = False
    supports_prompt = True
    uses_glossary_map = True
    description = "Native C++/GGML model with Frenglish --prompt (whisper-cli or KROMISH_WHISPER_URL)."

    @staticmethod
    def _find_bin() -> str | None:
        return shutil.which("whisper-cli") or shutil.which("whisper-cpp")

    @staticmethod
    def _server_url() -> str:
        return os.environ.get("KROMISH_WHISPER_URL", "").strip()

    def model_path(self) -> str:
        return os.environ.get(
            "KROMISH_WHISPER_MODEL",
            os.path.join(_models_dir(), "ggml-large-v3-turbo-q5_0.bin"),
        )

    def check_availability(self) -> tuple[bool, str]:
        if self._server_url():
            return True, ""
        if not self._find_bin():
            return (
                False,
                "Install whisper.cpp (whisper-cli) or set KROMISH_WHISPER_URL to a running whisper-server",
            )
        mpath = self.model_path()
        if not os.path.exists(mpath):
            return False, f"Missing model file: {mpath}"
        return True, ""

    def status(self) -> EngineStatus:
        st = super().status()
        if self._find_bin() and not os.path.exists(self.model_path()):
            st.can_auto_install = True
            st.install_size_hint = "~574 MB"
        return st

    def transcribe(self, pcm16_bytes: bytes, language: str = "auto", prompt: str = "") -> str:
        server_url = self._server_url()
        if server_url:
            wav_bytes = _pcm_to_wav_bytes(pcm16_bytes)
            fields = {"response_format": "json"}
            if language in ("fr", "en"):
                fields["language"] = language
            if prompt:
                fields["prompt"] = prompt
            data = _post_multipart_audio(server_url, wav_bytes, fields)
            return str(data.get("text", "")).strip()

        available, hint = self.check_availability()
        if not available:
            raise RuntimeError(hint)
        binary = self._find_bin()
        assert binary is not None
        with tempfile.NamedTemporaryFile(suffix=".wav", delete=False) as tf:
            wav_path = tf.name
        try:
            _write_wav(wav_path, pcm16_bytes)
            cmd = [
                binary,
                "-m",
                self.model_path(),
                "-f",
                wav_path,
                "-nt",
                "-np",
                "-t",
                str(min(8, os.cpu_count() or 4)),
            ]
            if language in ("fr", "en"):
                cmd.extend(["-l", language])
            if prompt:
                cmd.extend(["--prompt", prompt])
            env = dict(os.environ)
            local_lib = os.path.join(_data_dir(), "lib")
            if os.path.isdir(local_lib):
                prev = env.get("LD_LIBRARY_PATH", "")
                env["LD_LIBRARY_PATH"] = f"{local_lib}:{prev}" if prev else local_lib
            proc = subprocess.run(cmd, capture_output=True, text=True, timeout=120.0, env=env, check=False)
            if proc.returncode != 0:
                raise RuntimeError((proc.stderr or proc.stdout).strip() or "whisper-cli failed")
            return proc.stdout.strip()
        finally:
            try:
                os.unlink(wav_path)
            except OSError:
                pass


class Qwen3AsrEngine(AsrEngine):
    """Tier 1 (0.6B) and Tier 2 (1.7B) Qwen3-ASR via local HTTP server."""

    backend = "local-server"
    supports_streaming = False
    supports_prompt = True
    uses_glossary_map = True

    def __init__(self, model_size: str, tier: int, description: str) -> None:
        self.model_size = model_size
        self.id = f"qwen3-asr-{model_size.lower()}"
        self.name = f"Qwen3-ASR-{model_size}"
        self.tier = tier
        self.description = description
        self.hf_repo = f"Qwen/Qwen3-ASR-{model_size}"

    @staticmethod
    def _server_url() -> str:
        return os.environ.get("KROMISH_QWEN_URL", "").strip()

    def check_availability(self) -> tuple[bool, str]:
        if not self._server_url():
            return (
                False,
                f"Point KROMISH_QWEN_URL to a local OpenAI-compatible server serving {self.hf_repo}",
            )
        return True, ""

    def transcribe(self, pcm16_bytes: bytes, language: str = "auto", prompt: str = "") -> str:
        url = self._server_url()
        if not url:
            raise RuntimeError(self.check_availability()[1])
        wav_bytes = _pcm_to_wav_bytes(pcm16_bytes)
        fields = {"model": self.hf_repo, "response_format": "json"}
        if language in ("fr", "en"):
            fields["language"] = language
        if prompt:
            fields["prompt"] = prompt
        data = _post_multipart_audio(url, wav_bytes, fields)
        return str(data.get("text", "")).strip()


class KyutaiSttEngine(StreamingAsrEngine):
    """Tier 1: kyutai/stt-1b-en_fr via Rust moshi-server (candle + CUDA)."""

    id = "kyutai-stt-1b-en-fr"
    name = "Kyutai STT 1B EN/FR"
    tier = 1
    backend = "moshi-server (Rust/candle)"
    supports_streaming = True
    supports_prompt = False
    uses_glossary_map = True
    description = "500 ms native EN/FR streaming via Rust moshi-server (candle + CUDA)."
    VRAM_NEEDED_MB = 2700  # the loaded model takes 2574 MiB (measured on an RTX 3050 Ti)

    def __init__(self) -> None:
        self._proc: subprocess.Popen[bytes] | None = None
        self._port: int = 8089
        self._lock = threading.Lock()
        self._session: OnlineWsSession | None = None
        self._log_path: str = ""
        self._log_file = None

    @staticmethod
    def _find_bin() -> str | None:
        local = _local_bin("moshi-server")
        if local:
            return local
        cargo_bin = os.path.expanduser("~/.cargo/bin/moshi-server")
        if os.path.isfile(cargo_bin) and os.access(cargo_bin, os.X_OK):
            return cargo_bin
        return None

    def check_availability(self) -> tuple[bool, str]:
        if os.environ.get("KROMISH_MOSHI_URL", "").strip():
            return True, ""
        if self._find_bin():
            return True, ""
        if not shutil.which("cargo"):
            return False, "Install Rust toolchain first: sudo apt install cargo rustc"
        if not shutil.which("nvcc"):
            return False, "Install CUDA compiler to build moshi-server: sudo apt install nvidia-cuda-toolkit"
        return False, "Click Download & install to compile moshi-server (Rust + CUDA)"

    def status(self) -> EngineStatus:
        st = super().status()
        has_nvcc = bool(shutil.which("nvcc"))
        can_install_nvcc = bool(shutil.which("pkexec") and shutil.which("apt-get"))
        if not st.available and shutil.which("cargo") and (has_nvcc or can_install_nvcc):
            st.can_auto_install = True
            st.install_size_hint = "~2.2 GB"
        return st

    @staticmethod
    def _pick_free_port() -> int:
        with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
            s.bind(("127.0.0.1", 0))
            return int(s.getsockname()[1])

    def _ensure_server(self) -> tuple[str, int]:
        url = os.environ.get("KROMISH_MOSHI_URL", "").strip()
        if url:
            # Expected format: ws://host:port
            clean = url.replace("ws://", "").replace("wss://", "").split("/")[0]
            host, _, port_str = clean.partition(":")
            return host or "127.0.0.1", int(port_str or "8080")

        with self._lock:
            if self._proc is not None and self._proc.poll() is None and self._port > 0:
                return "127.0.0.1", self._port
            binary = self._find_bin()
            if not binary:
                raise RuntimeError("moshi-server not found")
            cfg = kyutai_config_path()
            if not os.path.exists(cfg):
                cfg = write_kyutai_config()
            else:
                try:
                    with open(cfg, "r", encoding="utf-8") as cf:
                        raw_cfg = cf.read()
                        if (
                            "rms_norm_f32" in raw_cfg
                            or '"rope"' in raw_cfg
                            or "embedding_dim" in raw_cfg
                            or "audio_codebooks" not in raw_cfg
                            or "layer_scale" in raw_cfg
                        ):
                            cfg = write_kyutai_config()
                except OSError:
                    cfg = write_kyutai_config()
            # Loading the model without the memory for it ends in a crash, or takes the desktop's.
            free_mb = free_vram_mb()
            if free_mb is not None and free_mb < self.VRAM_NEEDED_MB:
                raise RuntimeError(
                    f"Not enough free video memory for {self.name}: {free_mb} MiB free, {self.VRAM_NEEDED_MB} needed"
                )
            port = self._pick_free_port()
            log_dir = os.path.join(os.environ.get("XDG_STATE_HOME") or os.path.expanduser("~/.local/state"), "kromish")
            os.makedirs(log_dir, exist_ok=True)
            self._log_path = os.path.join(log_dir, "moshi-server.log")
            # The server may log what it hears: its log is for the user alone.
            log_fd = os.open(self._log_path, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
            os.fchmod(log_fd, 0o600)
            self._log_file = os.fdopen(log_fd, "w", encoding="utf-8")
            cmd = [binary, "worker", "--config", cfg, "--port", str(port)]
            self._proc = subprocess.Popen(
                cmd,
                stdout=self._log_file,
                stderr=subprocess.STDOUT,
            )
            self._port = port

        deadline = time.monotonic() + 180.0
        while time.monotonic() < deadline:
            if self._proc is None or self._proc.poll() is not None:
                detail = ""
                try:
                    with open(self._log_path, "r", encoding="utf-8", errors="replace") as lf:
                        lines = [ln.strip() for ln in lf if ln.strip()]
                        if lines:
                            detail = lines[-1][:220]
                except OSError:
                    pass
                msg = f"moshi-server exited: {detail}" if detail else "moshi-server exited during startup (see ~/.local/state/kromish/moshi-server.log)"
                raise RuntimeError(msg)
            try:
                with socket.create_connection(("127.0.0.1", port), timeout=0.3):
                    return "127.0.0.1", port
            except OSError:
                time.sleep(0.25)
        self.close()
        raise RuntimeError("Timed out waiting for moshi-server to start")

    @staticmethod
    def _resample_16k_to_24k(pcm16_bytes: bytes) -> list[float]:
        """Linearly resample 16 kHz s16le mono PCM to 24 kHz float32 (factor 1.5)."""
        src = array.array("h")
        src.frombytes(pcm16_bytes[: (len(pcm16_bytes) // 2) * 2])
        n = len(src)
        if n == 0:
            return []
        inv = 1.0 / 32768.0
        out_len = int(n * 1.5)
        out: list[float] = []
        for i in range(out_len):
            pos = i * (2.0 / 3.0)
            idx = int(pos)
            frac = pos - idx
            s0 = src[idx] * inv
            s1 = src[min(idx + 1, n - 1)] * inv
            out.append(s0 + (s1 - s0) * frac)
        return out

    def start_stream(self) -> None:
        host, port = self._ensure_server()
        self.drop_stream()
        self._session = OnlineWsSession(
            host,
            port,
            path="/api/asr-streaming",
            extra_headers={"kyutai-api-key": "public_token"},
            timeout=15.0,
        )

    def drop_stream(self) -> None:
        sess = self._session
        self._session = None
        if sess is not None:
            sess.close()

    @staticmethod
    def _message(data: bytes) -> dict[str, Any]:
        try:
            msg = unpack_message(data)
        except (ValueError, IndexError, struct.error):
            return {}
        return msg if isinstance(msg, dict) else {}

    def _parse_frames(self, frames: list[tuple[int, bytes]]) -> tuple[str, list[str]]:
        words: list[str] = []
        for opcode, data in frames:
            if opcode != 2:
                continue
            msg = self._message(data)
            if msg.get("type") == "Word":
                w = str(msg.get("text", "")).strip()
                if w:
                    words.append(w)
        if words:
            return "", [" ".join(words)]
        return "", []

    def push_pcm16(self, pcm16_bytes: bytes) -> tuple[str, list[str]]:
        sess = self._session
        if sess is None:
            return "", []
        samples_24k = self._resample_16k_to_24k(pcm16_bytes)
        if samples_24k:
            sess.send_binary(pack_audio_message(samples_24k))
        return self._parse_frames(sess.poll_frames(wait_s=0.0))

    def stop_stream(self) -> tuple[str, list[str]]:
        sess = self._session
        self._session = None
        if sess is None:
            return "", []
        # The model answers some 500 ms late. A marker comes back once everything before it is
        # transcribed, provided audio keeps coming: silence pushes the last words out.
        # (moshi-server, batched_asr.rs: the marker waits for asr_delay_in_tokens more frames.)
        frames: list[tuple[int, bytes]] = []
        try:
            sess.send_binary(pack_marker_message(self._FLUSH_MARKER))
            sess.send_binary(pack_audio_message([0.0] * (self._FRAME_SAMPLES * self._FLUSH_FRAMES)))
            frames = sess.poll_until(
                lambda opcode, data: opcode == 2 and self._message(data).get("type") == "Marker",
                self._FLUSH_TIMEOUT_S,
            )
        except (ConnectionError, OSError):
            pass  # the engine is gone: keep what it said before
        sess.close()
        return self._parse_frames(frames)

    _FLUSH_MARKER = 1
    _FRAME_SAMPLES = 1920  # 80 ms at 24 kHz, the model's step
    _FLUSH_FRAMES = 25  # 2 s of silence: well past the model's delay
    _FLUSH_TIMEOUT_S = 4.0

    def close(self) -> None:
        sess = self._session
        self._session = None
        if sess is not None:
            sess.close()
        with self._lock:
            proc = self._proc
            self._proc = None
        if proc is not None and proc.poll() is None:
            try:
                proc.terminate()
                proc.wait(timeout=2.0)
            except subprocess.TimeoutExpired:
                proc.kill()
                proc.wait(timeout=1.0)
            except OSError:
                pass
        if self._log_file is not None:
            try:
                self._log_file.close()
            except OSError:
                pass
            self._log_file = None

    def transcribe(self, pcm16_bytes: bytes, language: str = "auto", prompt: str = "") -> str:
        self.start_stream()
        try:
            _, finals1 = self.push_pcm16(pcm16_bytes)
            _, finals2 = self.stop_stream()
            return " ".join(finals1 + finals2).strip()
        finally:
            self.drop_stream()


class VoxtralRealtimeEngine(AsrEngine):
    """Tier 3: Voxtral-Mini-4B-Realtime via external local vLLM endpoint."""

    id = "voxtral-mini-4b-realtime"
    name = "Voxtral Mini 4B Realtime"
    tier = 3
    backend = "vllm-server"
    supports_streaming = False  # the model can stream, this client sends it whole sentences
    supports_prompt = True
    uses_glossary_map = True
    description = "High-accuracy multilingual model via KROMISH_VLLM_URL; types at each pause."

    @staticmethod
    def _server_url() -> str:
        return os.environ.get("KROMISH_VLLM_URL", "").strip()

    def check_availability(self) -> tuple[bool, str]:
        if not self._server_url():
            return False, "Set KROMISH_VLLM_URL to a local vLLM server serving Voxtral-Mini-4B-Realtime"
        return True, ""

    def transcribe(self, pcm16_bytes: bytes, language: str = "auto", prompt: str = "") -> str:
        url = self._server_url()
        if not url:
            raise RuntimeError(self.check_availability()[1])
        wav_bytes = _pcm_to_wav_bytes(pcm16_bytes)
        fields = {"model": "mistralai/Voxtral-Mini-4B-Realtime", "response_format": "json"}
        if language in ("fr", "en"):
            fields["language"] = language
        if prompt:
            fields["prompt"] = prompt
        data = _post_multipart_audio(url, wav_bytes, fields)
        return str(data.get("text", "")).strip()


class Qwen3VllmEngine(AsrEngine):
    """Tier 3: Qwen3-ASR-1.7B via external local vLLM endpoint."""

    id = "qwen3-asr-1.7b-vllm"
    name = "Qwen3-ASR-1.7B (vLLM)"
    tier = 3
    backend = "vllm-server"
    supports_streaming = False
    supports_prompt = True
    uses_glossary_map = True
    description = "Local vLLM endpoint serving Qwen/Qwen3-ASR-1.7B; types at each pause."

    @staticmethod
    def _server_url() -> str:
        return os.environ.get("KROMISH_VLLM_URL", "").strip()

    def check_availability(self) -> tuple[bool, str]:
        if not self._server_url():
            return False, "Set KROMISH_VLLM_URL to a local vLLM server serving Qwen/Qwen3-ASR-1.7B"
        return True, ""

    def transcribe(self, pcm16_bytes: bytes, language: str = "auto", prompt: str = "") -> str:
        url = self._server_url()
        if not url:
            raise RuntimeError(self.check_availability()[1])
        wav_bytes = _pcm_to_wav_bytes(pcm16_bytes)
        fields = {"model": "Qwen/Qwen3-ASR-1.7B", "response_format": "json"}
        if language in ("fr", "en"):
            fields["language"] = language
        if prompt:
            fields["prompt"] = prompt
        data = _post_multipart_audio(url, wav_bytes, fields)
        return str(data.get("text", "")).strip()


class SherpaStreamingFrEngine(StreamingAsrEngine):
    """Tier 0: True streaming French Zipformer INT8 via sherpa-onnx-online-websocket-server."""

    id = "zipformer-fr-streaming"
    name = "Zipformer FR (Streaming)"
    tier = 0
    backend = "sherpa-onnx-online-server"
    supports_streaming = True
    supports_prompt = False
    uses_glossary_map = True
    description = "CPU streaming French model via sherpa-onnx-online-websocket-server; shows words as said, types at each short pause."
    can_auto_install = True
    install_size_hint = "~400 MB"
    languages = ("fr",)

    def __init__(self) -> None:
        self._proc: subprocess.Popen[bytes] | None = None
        self._port: int = 0
        self._lock = threading.Lock()
        self._session: OnlineWsSession | None = None
        self._last_partial: str = ""
        self._last_emitted: str = ""

    @staticmethod
    def _find_server_bin() -> str | None:
        return _local_bin("sherpa-onnx-online-websocket-server")

    def model_dir(self) -> str:
        return os.environ.get(
            "KROMISH_ZIPFORMER_FR_DIR",
            os.path.join(_models_dir(), "sherpa-onnx-streaming-zipformer-fr-2023-04-14"),
        )

    def _sherpa_env(self) -> dict[str, str]:
        env = dict(os.environ)
        local_lib = os.path.join(_data_dir(), "lib")
        if os.path.isdir(local_lib):
            prev = env.get("LD_LIBRARY_PATH", "")
            env["LD_LIBRARY_PATH"] = f"{local_lib}:{prev}" if prev else local_lib
        return env

    @staticmethod
    def _pick_free_port() -> int:
        with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
            s.bind(("127.0.0.1", 0))
            return int(s.getsockname()[1])

    def check_availability(self) -> tuple[bool, str]:
        if not self._find_server_bin():
            return False, "Missing sherpa-onnx-online-websocket-server binary in bin/"
        mdir = self.model_dir()
        required = (
            "encoder-epoch-29-avg-9-with-averaged-model.int8.onnx",
            "decoder-epoch-29-avg-9-with-averaged-model.int8.onnx",
            "joiner-epoch-29-avg-9-with-averaged-model.int8.onnx",
            "tokens.txt",
        )
        missing = [f for f in required if not os.path.exists(os.path.join(mdir, f))]
        if missing:
            return False, f"Missing streaming model files in {mdir}"
        return True, ""

    def _ensure_server(self) -> tuple[str, int]:
        with self._lock:
            if self._proc is not None and self._proc.poll() is None and self._port > 0:
                return "127.0.0.1", self._port
            server_bin = self._find_server_bin()
            if not server_bin:
                raise RuntimeError("sherpa-onnx-online-websocket-server not found")
            mdir = self.model_dir()
            port = self._pick_free_port()
            cmd = [
                server_bin,
                f"--encoder={os.path.join(mdir, 'encoder-epoch-29-avg-9-with-averaged-model.int8.onnx')}",
                f"--decoder={os.path.join(mdir, 'decoder-epoch-29-avg-9-with-averaged-model.int8.onnx')}",
                f"--joiner={os.path.join(mdir, 'joiner-epoch-29-avg-9-with-averaged-model.int8.onnx')}",
                f"--tokens={os.path.join(mdir, 'tokens.txt')}",
                f"--num-threads={min(6, os.cpu_count() or 4)}",
                f"--port={port}",
                # A sentence is final, and typed, after this long a pause (1.2 s by default).
                "--rule2-min-trailing-silence=0.6",
            ]
            self._proc = subprocess.Popen(
                cmd,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
                env=self._sherpa_env(),
            )
            self._port = port

        deadline = time.monotonic() + 20.0
        while time.monotonic() < deadline:
            if self._proc is None or self._proc.poll() is not None:
                raise RuntimeError("sherpa-onnx-online-websocket-server exited during startup")
            try:
                with socket.create_connection(("127.0.0.1", port), timeout=0.3):
                    return "127.0.0.1", port
            except OSError:
                time.sleep(0.1)
        self.close()
        raise RuntimeError("Timed out waiting for sherpa-onnx-online-websocket-server")

    def start_stream(self) -> None:
        host, port = self._ensure_server()
        self.drop_stream()
        self._last_emitted = ""
        self._session = OnlineWsSession(host, port, timeout=10.0)

    def drop_stream(self) -> None:
        sess = self._session
        self._session = None
        self._last_partial = ""
        if sess is not None:
            sess.close()

    def _parse_messages(self, raw_list: list[str]) -> tuple[str, list[str]]:
        finals: list[str] = []
        partial = self._last_partial
        for raw in raw_list:
            text = ""
            is_final = False
            try:
                data = json.loads(raw)
                if isinstance(data, dict):
                    text = str(data.get("text", "")).strip()
                    is_final = bool(data.get("is_final", False))
            except ValueError:
                text = raw.strip()
            if not text:
                continue
            # sherpa-onnx streaming French Zipformer emits ALL CAPS without punctuation.
            if text.isupper() and len(text) > 1:
                text = text.lower()
                if not self._last_emitted:
                    text = text[0].upper() + text[1:]
            partial = text
            if is_final:
                finals.append(text)
                self._last_emitted = text
                partial = ""
        self._last_partial = partial
        return partial, finals

    def push_pcm16(self, pcm16_bytes: bytes) -> tuple[str, list[str]]:
        sess = self._session
        if sess is None:
            return "", []
        samples_i16 = array.array("h")
        samples_i16.frombytes(pcm16_bytes[: (len(pcm16_bytes) // 2) * 2])
        samples_f32 = array.array("f", (s / 32768.0 for s in samples_i16))
        sess.send_binary(samples_f32.tobytes())
        return self._parse_messages(sess.poll_texts(wait_s=0.0))

    def stop_stream(self) -> tuple[str, list[str]]:
        sess = self._session
        self._session = None
        if sess is None:
            return "", []
        partial, finals = self._parse_messages(sess.finish())
        if partial:
            finals.append(partial)
        self._last_partial = ""
        return "", finals

    def close(self) -> None:
        sess = self._session
        self._session = None
        if sess is not None:
            sess.close()
        with self._lock:
            proc = self._proc
            self._proc = None
            self._port = 0
        if proc is not None and proc.poll() is None:
            try:
                proc.terminate()
                proc.wait(timeout=2.0)
            except subprocess.TimeoutExpired:
                proc.kill()
                proc.wait(timeout=1.0)
            except OSError:
                pass
        if self._log_file is not None:
            try:
                self._log_file.close()
            except OSError:
                pass
            self._log_file = None


def create_engine_registry() -> list[AsrEngine]:
    return [
        SherpaStreamingFrEngine(),
        SherpaParakeetEngine(),
        WhisperCppEngine(),
        Qwen3AsrEngine(
            "0.6B",
            tier=1,
            description="Best Frenglish code-switching with contextual prompting for 2–6 GB VRAM.",
        ),
        KyutaiSttEngine(),
        Qwen3AsrEngine(
            "1.7B",
            tier=2,
            description="Higher-accuracy EN/FR technical dictation for 6–12 GB VRAM.",
        ),
        VoxtralRealtimeEngine(),
        Qwen3VllmEngine(),
    ]


def engines_for_tier(
    registry: list[AsrEngine], tier: int, allow_lower_fallback: bool = False, language: str = "fr"
) -> list[AsrEngine]:
    """The installed engines that fit, best first: this tier, then lower ones if allowed.

    An engine that understands the language comes before one that does not, whatever its tier:
    a French-only model must not be the choice for English.
    """
    tiers = range(tier, -1, -1) if allow_lower_fallback else (tier,)
    usable = [e for t in tiers for e in registry if e.tier == t and e.check_availability()[0]]
    return [e for e in usable if e.understands(language)] + [e for e in usable if not e.understands(language)]


def default_engine_for_tier(
    registry: list[AsrEngine], tier: int, allow_lower_fallback: bool = False, language: str = "fr"
) -> AsrEngine:
    usable = engines_for_tier(registry, tier, allow_lower_fallback, language)
    if usable:
        return usable[0]
    # Nothing installed: show the engine to install, one for this language if there is one.
    tier_engines = [e for e in registry if e.tier == tier] or registry
    return next((e for e in tier_engines if e.understands(language)), tier_engines[0])
