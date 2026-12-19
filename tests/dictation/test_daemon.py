#!/usr/bin/env python3
"""Unit and Unix-socket integration tests for kromish-dictationd."""

from __future__ import annotations

import asyncio
import json
import os
import struct
import sys
import tarfile
import tempfile
import unittest

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
sys.path.insert(0, os.path.join(REPO_ROOT, "dictation"))

import shutil
import time

from kromish_dictation import daemon as daemon_module
from kromish_dictation import injector as injector_module
from kromish_dictation.audio import compute_rms
from kromish_dictation.daemon import DictationDaemon
from kromish_dictation.engines import KyutaiSttEngine, SherpaParakeetEngine, SherpaStreamingFrEngine, StreamingAsrEngine
from kromish_dictation.glossary import Glossary
from kromish_dictation.hardware import GpuInfo, select_tiers, tier_for_vram_mb
from kromish_dictation.injector import InjectionResult
from kromish_dictation.installer import _safe_extract_tar
from kromish_dictation.msgpack_min import pack_audio_message, pack_marker_message, unpack_message
from kromish_dictation.ws_client import OnlineWsSession


class TestHardwareTierSelection(unittest.TestCase):
    def test_vram_tier_thresholds(self) -> None:
        self.assertEqual(tier_for_vram_mb(0), 0)
        self.assertEqual(tier_for_vram_mb(1536), 0)
        self.assertEqual(tier_for_vram_mb(2048), 1)
        self.assertEqual(tier_for_vram_mb(4096), 1)
        self.assertEqual(tier_for_vram_mb(6144), 2)
        self.assertEqual(tier_for_vram_mb(10240), 2)
        self.assertEqual(tier_for_vram_mb(12288), 3)
        self.assertEqual(tier_for_vram_mb(24576), 3)

    def test_nvml_mismatch_falls_back_to_tier_0(self) -> None:
        gpu = GpuInfo(
            name="GeForce RTX 3050 Ti Mobile",
            vram_mb=4096,
            vendor="nvidia",
            cuda_status="nvml_mismatch",
            cuda_detail="NVML driver/library mismatch (580.196)",
        )
        hw_tier, eff_tier, reason = select_tiers(gpu)
        self.assertEqual(hw_tier, 1)
        self.assertEqual(eff_tier, 0)
        self.assertIn("reboot", reason.lower())

    def test_cuda_ok_uses_hardware_tier(self) -> None:
        gpu = GpuInfo(
            name="GeForce RTX 3050 Ti Mobile",
            vram_mb=4096,
            vendor="nvidia",
            cuda_status="ok",
            cuda_detail="NVIDIA driver 580.196",
        )
        hw_tier, eff_tier, _ = select_tiers(gpu)
        self.assertEqual(hw_tier, 1)
        self.assertEqual(eff_tier, 1)


class TestGlossary(unittest.TestCase):
    def test_replacement_and_prompt(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            path = os.path.join(tmp, "glossary.json")
            g = Glossary(path)
            raw = "J'ai ouvert une poule request sur kubernetis avec pie pe wire et cuda"
            fixed = g.apply(raw)
            self.assertEqual(fixed, "J'ai ouvert une pull request sur Kubernetes avec PipeWire et CUDA")
            prompt = g.prompt_text("fr")
            self.assertIn("Kubernetes", prompt)
            self.assertIn("Frenglish", prompt)


class TestAudioRms(unittest.TestCase):
    def test_silence_and_signal(self) -> None:
        self.assertEqual(compute_rms(b"\x00\x00" * 160), 0.0)
        loud = struct.pack("<" + "h" * 160, *([16000] * 160))
        self.assertGreater(compute_rms(loud), 0.5)


class TestSherpaJsonParsing(unittest.TestCase):
    def test_extracts_text_field_from_websocket_json(self) -> None:
        raw = '{"lang": "", "emotion": "", "text": " C\'est un nouveau test de dictée.", "tokens": []}'
        self.assertEqual(SherpaParakeetEngine._extract_sherpa_text(raw), "C'est un nouveau test de dictée.")
        self.assertEqual(SherpaParakeetEngine._extract_sherpa_text('{"text": ""}'), "")


class TestKyutaiHelpers(unittest.TestCase):
    def test_msgpack_round_trip(self) -> None:
        packed = pack_audio_message([0.0, 0.25, -0.5])
        msg = unpack_message(packed)
        self.assertEqual(msg["type"], "Audio")
        self.assertEqual(len(msg["pcm"]), 3)
        self.assertAlmostEqual(msg["pcm"][1], 0.25, places=5)
        self.assertAlmostEqual(msg["pcm"][2], -0.5, places=5)

    def test_resample_16k_to_24k_length(self) -> None:
        pcm16 = struct.pack("<" + "h" * 160, *([1000] * 160))
        out = KyutaiSttEngine._resample_16k_to_24k(pcm16)
        self.assertEqual(len(out), 240)


class TestInstallerSafety(unittest.TestCase):
    def test_rejects_path_traversal(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            archive = os.path.join(tmp, "evil.tar")
            dest = os.path.join(tmp, "out")
            with tarfile.open(archive, "w") as tf:
                info = tarfile.TarInfo(name="../escape.txt")
                info.size = 4
                import io
                tf.addfile(info, io.BytesIO(b"nope"))
            with self.assertRaises(RuntimeError):
                _safe_extract_tar(archive, dest)


class FakeInjector:
    """Stands in for the real one, which would type into the user's own windows."""

    def __init__(self) -> None:
        self.typed: list[str] = []
        self.running = 0
        self.overlapped = False
        self.ended = 0

    def begin(self) -> None:
        self.typed.clear()

    def inject(self, text: str) -> InjectionResult:
        self.running += 1
        self.overlapped = self.overlapped or self.running > 1
        time.sleep(0.03 if len(self.typed) % 2 == 0 else 0.005)  # uneven, as real pastes are
        self.typed.append(text)
        self.running -= 1
        return InjectionResult(ok=True, backend="fake")

    def end(self) -> None:
        self.ended += 1

    def close(self) -> None:
        pass


class FakeCapture:
    backend = "fake"

    def __init__(self) -> None:
        self.running = False

    def start(self) -> None:
        self.running = True

    def stop(self) -> bytes:
        self.running = False
        return b""


class FakeStreamingEngine(StreamingAsrEngine):
    """Says back each chunk it hears as one word; its connection can be made to fail."""

    id = "fake-streaming"
    name = "Fake"
    uses_glossary_map = False

    def __init__(self, fail_at: int = -1, restarts_that_fail: int = 0) -> None:
        self.heard: list[str] = []
        self.fail_at = fail_at
        self.restarts_that_fail = restarts_that_fail
        self.restarts: list[bool] = []
        self.connected = False
        self.tail: list[str] = []

    def check_availability(self) -> tuple[bool, str]:
        return True, ""

    def start_stream(self) -> None:
        self.connected = True

    def push_pcm16(self, pcm16_bytes: bytes) -> tuple[str, list[str]]:
        if not self.connected:
            raise ConnectionError("not connected")
        if len(self.heard) == self.fail_at:
            self.fail_at = -1
            self.connected = False
            raise ConnectionError("engine died")
        word = pcm16_bytes.decode("ascii")
        self.heard.append(word)
        return "", [word]

    def stop_stream(self) -> tuple[str, list[str]]:
        self.connected = False
        return "", list(self.tail)

    def drop_stream(self) -> None:
        self.connected = False

    def restart_stream(self, hard: bool = False) -> None:
        self.restarts.append(hard)
        if self.restarts_that_fail > 0:
            self.restarts_that_fail -= 1
            raise RuntimeError("engine does not come back")
        self.connected = True


class TestRecording(unittest.IsolatedAsyncioTestCase):
    """A whole recording, with a fake engine, a fake microphone and a fake keyboard."""

    async def asyncSetUp(self) -> None:
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        os.environ["XDG_STATE_HOME"] = os.path.join(self.tmp.name, "state")  # the log stays in the test
        daemon_module._notify_error = lambda message: self.notified.append(message)
        self.notified: list[str] = []
        self.injector = FakeInjector()

    def make_daemon(self, engine: FakeStreamingEngine) -> DictationDaemon:
        daemon = DictationDaemon(
            socket_path=os.path.join(self.tmp.name, "dict.sock"),
            glossary_path=os.path.join(self.tmp.name, "glossary.json"),
            injector=self.injector,
            registry=[engine],
        )
        daemon.selected_engine_id = engine.id
        daemon._capture = FakeCapture()
        daemon._loop = asyncio.get_running_loop()
        daemon._emit_task = asyncio.create_task(daemon._emit_worker())
        self.addCleanup(daemon._emit_task.cancel)
        return daemon

    @staticmethod
    async def speak(daemon: DictationDaemon, words: list[str]) -> None:
        def microphone() -> None:
            for word in words:
                daemon._on_audio_chunk(word.encode("ascii"))
                time.sleep(0.002)

        await asyncio.to_thread(microphone)

    async def test_words_are_typed_once_and_in_order(self) -> None:
        engine = FakeStreamingEngine()
        engine.tail = ["fin"]
        daemon = self.make_daemon(engine)
        words = [f"mot{i}" for i in range(40)]
        await daemon._start_recording()
        await self.speak(daemon, words)
        await daemon._stop_and_transcribe()

        self.assertEqual("".join(self.injector.typed), " ".join(words + ["fin"]))
        self.assertFalse(self.injector.overlapped, "two pastes ran at the same time")
        self.assertLess(len(self.injector.typed), len(words), "words that wait go out together")
        self.assertEqual(daemon.last_text, " ".join(words + ["fin"]))
        self.assertEqual(self.injector.ended, 1)
        self.assertEqual(daemon.state, "idle")

    async def test_a_lost_engine_comes_back_and_no_audio_is_lost(self) -> None:
        engine = FakeStreamingEngine(fail_at=5)
        daemon = self.make_daemon(engine)
        words = [f"mot{i}" for i in range(20)]
        await daemon._start_recording()
        await self.speak(daemon, words)
        for _ in range(100):
            if len(engine.heard) == len(words):
                break
            await asyncio.sleep(0.01)
        self.assertEqual(daemon.state, "recording")
        await daemon._stop_and_transcribe()

        self.assertEqual(engine.restarts, [False])
        self.assertEqual(engine.heard, words)
        self.assertEqual("".join(self.injector.typed), " ".join(words))
        self.assertEqual(daemon.error_message, "")

    async def test_a_stuck_server_is_restarted(self) -> None:
        engine = FakeStreamingEngine(fail_at=2, restarts_that_fail=1)
        daemon = self.make_daemon(engine)
        words = [f"mot{i}" for i in range(8)]
        await daemon._start_recording()
        await self.speak(daemon, words)
        for _ in range(100):
            if len(engine.heard) == len(words):
                break
            await asyncio.sleep(0.01)
        await daemon._stop_and_transcribe()

        self.assertEqual(engine.restarts, [False, True])
        self.assertEqual(engine.heard, words)

    async def test_an_engine_that_stays_away_ends_the_recording(self) -> None:
        engine = FakeStreamingEngine(fail_at=3, restarts_that_fail=2)
        daemon = self.make_daemon(engine)
        await daemon._start_recording()
        await self.speak(daemon, [f"mot{i}" for i in range(10)])
        for _ in range(100):
            if daemon.state == "idle":
                break
            await asyncio.sleep(0.01)

        self.assertEqual(daemon.state, "idle")
        self.assertFalse(daemon._capture.running, "the microphone is still open")
        self.assertIn("does not come back", daemon.error_message)
        self.assertEqual(len(self.notified), 1)
        self.assertEqual("".join(self.injector.typed), "mot0 mot1 mot2")


class FakeSession:
    """A connection to moshi-server that answers the marker after two last words."""

    def __init__(self) -> None:
        self.sent: list[dict] = []
        self.closed = False

    def send_binary(self, payload: bytes) -> None:
        self.sent.append(unpack_message(payload))

    def poll_until(self, is_last, timeout_s: float) -> list[tuple[int, bytes]]:
        def word(text: str) -> bytes:
            raw = text.encode("utf-8")
            return b"\x82\xa4type\xa4Word\xa4text" + bytes([0xA0 | len(raw)]) + raw

        frames = [(2, word("derniers")), (2, word("mots")), (2, pack_marker_message(1)), (2, word("trop tard"))]
        last = next(i for i, frame in enumerate(frames) if is_last(*frame))
        return frames[: last + 1]

    def close(self) -> None:
        self.closed = True


class TestEndOfSpeech(unittest.TestCase):
    def test_kyutai_is_flushed_before_the_stream_ends(self) -> None:
        engine = KyutaiSttEngine()
        session = FakeSession()
        engine._session = session
        _, finals = engine.stop_stream()

        self.assertEqual(finals, ["derniers mots"])
        self.assertEqual(session.sent[0], {"type": "Marker", "id": 1})
        self.assertEqual(session.sent[1]["type"], "Audio")
        self.assertGreaterEqual(len(session.sent[1]["pcm"]), 1920 * 12, "less silence than the model's delay")
        self.assertTrue(session.closed)

    def test_sherpa_done_is_not_dictated(self) -> None:
        engine = SherpaStreamingFrEngine()
        partial, finals = engine._parse_messages(['{"text": "BONJOUR", "is_final": true}'])
        self.assertEqual((partial, finals), ("", ["Bonjour"]))

    def test_a_closed_connection_raises_instead_of_dropping_audio(self) -> None:
        session = OnlineWsSession.__new__(OnlineWsSession)
        session._closed = True
        with self.assertRaises(ConnectionError):
            session.send_binary(b"audio")


@unittest.skipUnless(
    os.environ.get("WAYLAND_DISPLAY") == "kromish-test" and shutil.which("wl-copy") and shutil.which("wl-paste"),
    "needs the private test session: never the user's own clipboard",
)
class TestClipboard(unittest.TestCase):
    def test_the_text_is_in_the_clipboard_when_wl_copy_returns(self) -> None:
        for i in range(25):
            ok, err = injector_module._run_wl_copy(f"mot{i} é")
            self.assertTrue(ok, err)
            self.assertEqual(injector_module.read_clipboard_text(), f"mot{i} é")


class TestDaemonSocket(unittest.IsolatedAsyncioTestCase):
    async def test_socket_round_trip(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            sock_path = os.path.join(tmp, "dict.sock")
            glossary_path = os.path.join(tmp, "glossary.json")
            daemon = DictationDaemon(socket_path=sock_path, glossary_path=glossary_path)
            task = asyncio.create_task(daemon.run())
            try:
                for _ in range(50):
                    if os.path.exists(sock_path):
                        break
                    await asyncio.sleep(0.02)
                self.assertTrue(os.path.exists(sock_path))

                reader, writer = await asyncio.open_unix_connection(sock_path)
                # Initial status event pushed on connect
                init = json.loads((await reader.readline()).decode("utf-8"))
                self.assertEqual(init["event"], "status")
                self.assertIn("hardware", init)
                self.assertIn("engines", init)
                self.assertEqual(len(init["engines"]), 8)

                async def rpc(payload: dict) -> dict:
                    writer.write((json.dumps(payload) + "\n").encode("utf-8"))
                    await writer.drain()
                    while True:
                        line = await reader.readline()
                        msg = json.loads(line.decode("utf-8"))
                        if msg.get("id") == payload["id"]:
                            return msg

                r1 = await rpc({"id": 1, "cmd": "set_language", "language": "en"})
                self.assertTrue(r1["ok"])
                self.assertEqual(r1["language"], "en")

                r2 = await rpc({"id": 2, "cmd": "set_tier", "tier_mode": "2"})
                self.assertTrue(r2["ok"])
                self.assertEqual(r2["effective_tier"], 2)
                self.assertEqual(r2["engine"]["id"], "qwen3-asr-1.7b")

                r3 = await rpc({"id": 3, "cmd": "set_auto_inject", "enabled": False})
                self.assertTrue(r3["ok"])
                self.assertFalse(r3["auto_inject"])

                r4 = await rpc(
                    {
                        "id": 4,
                        "cmd": "set_glossary",
                        "terms": ["Kromish", "Wayland", "PyTorch"],
                        "replacements": {"pie torch": "PyTorch"},
                    }
                )
                self.assertTrue(r4["ok"])
                self.assertIn("PyTorch", r4["glossary"]["terms"])
                self.assertEqual(daemon.glossary.apply("use pie torch"), "use PyTorch")

                # When no engine is installed, start must fail fast and stay idle
                if not daemon._active_engine().check_availability()[0]:
                    r_start = await rpc({"id": 5, "cmd": "start"})
                    self.assertFalse(r_start["ok"])
                    self.assertEqual(daemon.state, "idle")

                r_stop = await rpc({"id": 6, "cmd": "shutdown"})
                self.assertTrue(r_stop["ok"])

                writer.close()
                await writer.wait_closed()
            finally:
                await asyncio.wait_for(task, timeout=3.0)


if __name__ == "__main__":
    unittest.main(verbosity=2)
