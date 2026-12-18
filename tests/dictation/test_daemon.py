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

from kromish_dictation.audio import compute_rms
from kromish_dictation.daemon import DictationDaemon
from kromish_dictation.engines import KyutaiSttEngine, SherpaParakeetEngine
from kromish_dictation.glossary import Glossary
from kromish_dictation.hardware import GpuInfo, select_tiers, tier_for_vram_mb
from kromish_dictation.installer import _safe_extract_tar
from kromish_dictation.msgpack_min import pack_audio_message, unpack_message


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
