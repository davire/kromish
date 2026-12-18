"""PipeWire 16 kHz mono PCM capture with live RMS metering."""

from __future__ import annotations

import array
import math
import shutil
import subprocess
import threading
from typing import Callable


SAMPLE_RATE = 16000
CHANNELS = 1
CHUNK_BYTES = 3200  # 100 ms of 16 kHz mono 16-bit PCM


def compute_rms(pcm16_bytes: bytes) -> float:
    """Return normalized RMS level in [0.0, 1.0] for 16-bit signed LE PCM."""
    sample_count = len(pcm16_bytes) // 2
    if sample_count <= 0:
        return 0.0
    samples = array.array("h")
    samples.frombytes(pcm16_bytes[: sample_count * 2])
    total = 0.0
    for s in samples:
        total += float(s) * float(s)
    rms = math.sqrt(total / sample_count) / 32768.0
    return max(0.0, min(1.0, rms * 2.5))


class AudioCapture:
    """Captures 16 kHz mono s16le audio from PipeWire (pw-record) or parecord.

    When ``on_segment`` is provided, utterances are emitted incrementally on
    short pauses (VAD) or after ``max_segment_s`` so the daemon can transcribe
    and inject text while the user is still speaking.
    """

    def __init__(
        self,
        on_level: Callable[[float], None] | None = None,
        on_error: Callable[[str], None] | None = None,
        on_segment: Callable[[bytes], None] | None = None,
        on_chunk: Callable[[bytes], None] | None = None,
        speech_threshold: float = 0.03,
        silence_s: float = 0.8,
        min_segment_s: float = 0.5,
        max_segment_s: float = 10.0,
    ) -> None:
        self._on_level = on_level
        self._on_error = on_error
        self._on_segment = on_segment
        self._on_chunk = on_chunk
        self._speech_threshold = speech_threshold
        self._silence_chunks = max(1, int(round(silence_s * 10)))
        self._min_chunks = max(1, int(round(min_segment_s * 10)))
        self._max_chunks = max(self._min_chunks, int(round(max_segment_s * 10)))
        self._proc: subprocess.Popen[bytes] | None = None
        self._thread: threading.Thread | None = None
        self._stop_event = threading.Event()
        self._lock = threading.Lock()
        self._chunks: list[bytes] = []
        self._has_speech = False
        self._trailing_silence = 0
        self.backend = self._detect_backend()

    @staticmethod
    def _detect_backend() -> str:
        if shutil.which("pw-record"):
            return "pw-record"
        if shutil.which("parecord"):
            return "parecord"
        return "none"

    def _build_cmd(self) -> list[str]:
        if self.backend == "pw-record":
            return [
                "pw-record",
                "--format=s16",
                f"--rate={SAMPLE_RATE}",
                f"--channels={CHANNELS}",
                "--latency=50ms",
                "--raw",
                "-",
            ]
        if self.backend == "parecord":
            return [
                "parecord",
                "--format=s16le",
                f"--rate={SAMPLE_RATE}",
                f"--channels={CHANNELS}",
                "--raw",
            ]
        raise RuntimeError("No PipeWire capture tool found (install pipewire-utils or pulseaudio-utils)")

    def start(self) -> None:
        self.stop()
        cmd = self._build_cmd()
        self._stop_event.clear()
        with self._lock:
            self._chunks = []
            self._has_speech = False
            self._trailing_silence = 0
        self._proc = subprocess.Popen(
            cmd,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
        )
        self._thread = threading.Thread(target=self._reader_loop, daemon=True)
        self._thread.start()

    def _reader_loop(self) -> None:
        proc = self._proc
        if proc is None or proc.stdout is None:
            return
        try:
            while not self._stop_event.is_set():
                data = proc.stdout.read(CHUNK_BYTES)
                if not data:
                    break
                rms = compute_rms(data)
                if self._on_level is not None:
                    self._on_level(rms)
                if self._on_chunk is not None:
                    self._on_chunk(data)
                emit: bytes | None = None
                with self._lock:
                    if self._on_segment is not None:
                        is_speech = rms >= self._speech_threshold
                        if is_speech:
                            self._has_speech = True
                            self._trailing_silence = 0
                            self._chunks.append(data)
                        elif self._has_speech:
                            self._chunks.append(data)
                            self._trailing_silence += 1
                        if self._has_speech and (
                            (self._trailing_silence >= self._silence_chunks and len(self._chunks) >= self._min_chunks)
                            or len(self._chunks) >= self._max_chunks
                        ):
                            emit = b"".join(self._chunks)
                            self._chunks = []
                            self._has_speech = False
                            self._trailing_silence = 0
                    else:
                        self._chunks.append(data)
                if emit and self._on_segment is not None:
                    self._on_segment(emit)
        except OSError as exc:
            if self._on_error is not None:
                self._on_error(str(exc))
        finally:
            if not self._stop_event.is_set() and proc.poll() not in (None, 0):
                stderr_text = ""
                if proc.stderr is not None:
                    try:
                        stderr_text = proc.stderr.read().decode("utf-8", errors="replace").strip()
                    except OSError:
                        pass
                if self._on_error is not None and stderr_text:
                    self._on_error(f"{self.backend}: {stderr_text}")

    def stop(self) -> bytes:
        self._stop_event.set()
        proc = self._proc
        self._proc = None
        if proc is not None:
            try:
                proc.terminate()
                proc.wait(timeout=1.5)
            except subprocess.TimeoutExpired:
                proc.kill()
                proc.wait(timeout=1.0)
            except OSError:
                pass
        thread = self._thread
        self._thread = None
        if thread is not None and thread.is_alive():
            thread.join(timeout=1.0)
        with self._lock:
            pcm = b"".join(self._chunks) if (self._on_segment is None or self._has_speech) else b""
            self._chunks = []
            self._has_speech = False
            self._trailing_silence = 0
        if self._on_level is not None:
            self._on_level(0.0)
        return pcm
