"""PipeWire 16 kHz mono PCM capture with live RMS metering."""

from __future__ import annotations

import array
import collections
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


class SpeechSegmenter:
    """Cuts the audio into sentences, at the pauses, for the engines that take whole sentences.

    - The level that counts as speech follows the room, heard between the words: a fan or a
      noisy office does not pass for a voice that never stops.
    - A sentence starts a little before its first loud chunk: the first sound of a word is soft.
    - A sentence that grows too long is cut at its quietest recent moment, not in a word.
    """

    PRE_ROLL_CHUNKS = 3  # 300 ms kept before the voice is heard
    CUT_SEARCH_CHUNKS = 20  # a too long sentence is cut somewhere in its last 2 s
    KEEP_TRAILING_SILENCE_CHUNKS = 2  # keep ~200 ms of trailing pause for offline ASR

    def __init__(
        self,
        speech_threshold: float = 0.03,
        silence_s: float = 0.8,
        min_segment_s: float = 0.5,
        max_segment_s: float = 10.0,
    ) -> None:
        self._floor = speech_threshold
        self._silence_chunks = max(1, int(round(silence_s * 10)))
        self._min_chunks = max(1, int(round(min_segment_s * 10)))
        self._max_chunks = max(self._min_chunks, int(round(max_segment_s * 10)))
        self._pre_roll: collections.deque[bytes] = collections.deque(maxlen=self.PRE_ROLL_CHUNKS)
        self.reset()

    def reset(self) -> None:
        self._chunks: list[bytes] = []
        self._chunk_levels: list[float] = []
        self._trailing_silence = 0
        self._noise = 0.0
        self._pre_roll.clear()

    @property
    def threshold(self) -> float:
        return min(0.5, max(self._floor, self._noise * 2.5 + 0.01))

    def feed(self, chunk: bytes, level: float) -> bytes | None:
        """Take 100 ms of audio and its level; return a sentence when one is complete."""
        is_speech = level >= self.threshold
        if not is_speech:
            self._noise += 0.1 * (level - self._noise)  # the room, heard between the words
        if not self._chunks:
            if not is_speech:
                self._pre_roll.append(chunk)
                return None
            self._chunks = list(self._pre_roll)
            self._chunk_levels = [0.0] * len(self._chunks)
            self._pre_roll.clear()
        self._chunks.append(chunk)
        self._chunk_levels.append(level)
        self._trailing_silence = 0 if is_speech else self._trailing_silence + 1

        if self._trailing_silence >= self._silence_chunks and len(self._chunks) >= self._min_chunks:
            trim = max(0, self._trailing_silence - self.KEEP_TRAILING_SILENCE_CHUNKS)
            if trim > 0 and len(self._chunks) > trim:
                self._chunks = self._chunks[:-trim]
            return self.flush()
        if len(self._chunks) >= self._max_chunks:
            # Cut after the quietest of the last chunks; what follows starts the next sentence.
            first = len(self._chunks) - self.CUT_SEARCH_CHUNKS
            recent = self._chunk_levels[first:]
            cut = first + recent.index(min(recent)) + 1
            if min(self._chunk_levels[self.PRE_ROLL_CHUNKS :]) >= self.threshold:
                # Not one quiet moment in all that time: this is the room, louder than thought.
                self._noise = min(self._chunk_levels[self.PRE_ROLL_CHUNKS :])
            head = b"".join(self._chunks[:cut])
            self._chunks, self._chunk_levels = self._chunks[cut:], self._chunk_levels[cut:]
            self._trailing_silence = 0
            return head
        return None

    def flush(self) -> bytes:
        """The sentence in progress, when the recording stops."""
        pcm = b"".join(self._chunks)
        self._chunks, self._chunk_levels, self._trailing_silence = [], [], 0
        return pcm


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
        self._segmenter = SpeechSegmenter(speech_threshold, silence_s, min_segment_s, max_segment_s)
        self._proc: subprocess.Popen[bytes] | None = None
        self._thread: threading.Thread | None = None
        self._stop_event = threading.Event()
        self._ready = threading.Event()
        self._lock = threading.Lock()
        self._chunks: list[bytes] = []  # everything, when nobody asked for sentences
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
        self._ready.clear()
        with self._lock:
            self._chunks = []
            self._segmenter.reset()
        self._proc = subprocess.Popen(
            cmd,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
        )
        self._thread = threading.Thread(target=self._reader_loop, daemon=True)
        self._thread.start()

    def wait_ready(self, timeout: float = 1.0) -> bool:
        """Wait until the microphone delivers its first PCM chunk (or exits)."""
        return self._ready.wait(timeout=timeout)

    def _reader_loop(self) -> None:
        proc = self._proc
        if proc is None or proc.stdout is None:
            self._ready.set()
            return
        try:
            while not self._stop_event.is_set():
                data = proc.stdout.read(CHUNK_BYTES)
                if not data:
                    break
                if not self._ready.is_set():
                    self._ready.set()
                rms = compute_rms(data)
                if self._on_level is not None:
                    self._on_level(rms)
                if self._on_chunk is not None:
                    self._on_chunk(data)
                emit: bytes | None = None
                with self._lock:
                    if self._on_segment is not None:
                        emit = self._segmenter.feed(data, rms)
                    else:
                        self._chunks.append(data)
                if emit and self._on_segment is not None:
                    self._on_segment(emit)
        except OSError as exc:
            if self._on_error is not None:
                self._on_error(str(exc))
        finally:
            self._ready.set()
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
            pcm = b"".join(self._chunks) if self._on_segment is None else self._segmenter.flush()
            self._chunks = []
        if self._on_level is not None:
            self._on_level(0.0)
        return pcm
