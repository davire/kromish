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

import dataclasses
import hashlib
import platform
import shutil
import time

from kromish_dictation import daemon as daemon_module
from kromish_dictation import engines as engines_module
from kromish_dictation import injector as injector_module
from kromish_dictation import installer as installer_module
from kromish_dictation.audio import SpeechSegmenter, compute_rms
from kromish_dictation.corrector import Device as CorrectorDevice
from kromish_dictation.corrector import accept_correction, choose_device, parse_devices
from kromish_dictation.daemon import DictationDaemon
from kromish_dictation.engines import (
    AsrEngine,
    KyutaiSttEngine,
    SherpaStreamingFrEngine,
    StreamingAsrEngine,
    create_engine_registry,
    default_engine_for_tier,
)
from kromish_dictation.glossary import Glossary
from kromish_dictation.hardware import GpuInfo, parse_vulkaninfo_summary, select_tiers, tier_for_vram_mb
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

    def test_vulkan_igpu_stays_tier_0_and_reports_gpu(self) -> None:
        summary = """
Devices:
========
GPU0:
\tvendorID           = 0x8086
\tdeviceType         = PHYSICAL_DEVICE_TYPE_INTEGRATED_GPU
\tdeviceName         = Intel(R) Arc(tm) Graphics (MTL)
\tdriverName         = Intel open-source Mesa driver
GPU1:
\tvendorID           = 0x10005
\tdeviceType         = PHYSICAL_DEVICE_TYPE_CPU
\tdeviceName         = llvmpipe (LLVM 20.1.2, 256 bits)
\tdriverName         = llvmpipe
"""
        ok, vendor, name, dev_type, driver = parse_vulkaninfo_summary(summary)
        self.assertTrue(ok)
        self.assertEqual(vendor, "intel")
        self.assertEqual(name, "Intel(R) Arc(tm) Graphics (MTL)")
        self.assertEqual(dev_type, "integrated")
        self.assertEqual(driver, "Intel open-source Mesa driver")
        gpu = GpuInfo(name=name, vendor=vendor, vulkan_available=ok, vulkan_device_type=dev_type, vulkan_driver=driver)
        hw_tier, eff_tier, reason = select_tiers(gpu)
        self.assertEqual((hw_tier, eff_tier), (0, 0))
        self.assertIn("Vulkan integrated GPU", reason)
        self.assertIn("Intel(R) Arc(tm) Graphics", reason)

    def test_vulkan_ignores_cpu_only(self) -> None:
        summary = """
Devices:
========
GPU0:
\tvendorID           = 0x10005
\tdeviceType         = PHYSICAL_DEVICE_TYPE_CPU
\tdeviceName         = llvmpipe
"""
        ok, vendor, name, dev_type, driver = parse_vulkaninfo_summary(summary)
        self.assertFalse(ok)
        self.assertEqual((vendor, name, dev_type, driver), ("", "", "", ""))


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


class TestCorrector(unittest.TestCase):
    """What the corrector keeps of a model's answer, and where it runs."""

    def test_a_correction_is_kept(self) -> None:
        self.assertEqual(accept_correction("Voici le fichier si jointe.", "Voici le fichier ci-joint."), "Voici le fichier ci-joint.")
        self.assertEqual(accept_correction("il son partis", "Ils sont partis."), "Ils sont partis.")

    def test_quotes_and_thoughts_around_the_answer_are_removed(self) -> None:
        self.assertEqual(accept_correction("il son partis", "« Ils sont partis. »"), "Ils sont partis.")
        self.assertEqual(accept_correction("il son partis", "<think>\nhmm\n</think>\nIls sont partis."), "Ils sont partis.")

    def test_a_rewrite_is_thrown_away(self) -> None:
        heard = "je pense qu'on devrait livrer vendredi"
        self.assertEqual(accept_correction(heard, "Nous livrerons le produit en fin de semaine."), heard)
        self.assertEqual(accept_correction(heard, "Voici la phrase corrigée :\nJe pense qu'on devrait livrer vendredi."), heard)
        self.assertEqual(accept_correction(heard, ""), heard)

    def test_a_question_is_not_answered(self) -> None:
        # Seen with Luth-2 0.8B on a real run
        heard = "Est-ce que tu peux redémarrer le pod Kubernetes sur le cluster de prod ?"
        self.assertEqual(accept_correction(heard, "Oui, tu peux redémarrer le pod Kubernetes sur le cluster de prod."), heard)
        self.assertEqual(accept_correction("tu viens demain ?", "Tu viens demain ?"), "Tu viens demain ?")

    def test_numbers_and_vocabulary_are_not_the_models_to_change(self) -> None:
        self.assertEqual(accept_correction("rendez-vous à 15 heures", "Rendez-vous à 16 heures."), "rendez-vous à 15 heures")
        heard = "on déploie sur Kubernetes demain"
        self.assertEqual(accept_correction(heard, "On déploie sur Kubernète demain.", ["Kubernetes"]), heard)
        self.assertEqual(accept_correction(heard, "On déploie sur Kubernetes demain.", ["Kubernetes"]), "On déploie sur Kubernetes demain.")

    def test_devices_are_read_from_llama_server(self) -> None:
        listing = (
            "Available devices:\n"
            "  Vulkan0: Intel(R) Iris(R) Xe Graphics (ADL GT2) (31890 MiB, 28000 MiB free)\n"
            "  Vulkan1: NVIDIA GeForce RTX 3050 Ti Laptop GPU (4096 MiB, 3900 MiB free)\n"
            "  Vulkan2: llvmpipe (LLVM 20.1.2, 256 bits) (64000 MiB, 64000 MiB free)\n"
        )
        devices = parse_devices(listing)
        self.assertEqual([d.id for d in devices], ["Vulkan0", "Vulkan1"], "a software renderer is not a GPU")
        self.assertTrue(devices[0].integrated)
        self.assertFalse(devices[1].integrated)

    def test_the_corrector_leaves_the_graphics_card_to_the_speech_engine(self) -> None:
        intel = CorrectorDevice("Vulkan0", "Intel(R) Iris(R) Xe Graphics", 31890, 28000)
        nvidia = CorrectorDevice("Vulkan1", "NVIDIA GeForce RTX 3050 Ti Laptop GPU", 4096, 3900)
        amd = CorrectorDevice("Vulkan0", "AMD Radeon RX 7600 (RADV NAVI33)", 8192, 8000)
        self.assertIs(choose_device([intel, nvidia], speech_uses_gpu=False, needed_mb=900), nvidia)
        self.assertIs(choose_device([intel, nvidia], speech_uses_gpu=True, needed_mb=900), intel)
        # Kyutai loaded on a 4 GB card: 1.3 GB left
        nvidia_with_kyutai = dataclasses.replace(nvidia, free_mb=1300)
        self.assertIsNone(choose_device([nvidia_with_kyutai], speech_uses_gpu=True, needed_mb=900), "no room: the processor")
        self.assertIs(choose_device([nvidia], speech_uses_gpu=True, needed_mb=900), nvidia, "room enough beside the engine")
        self.assertIs(choose_device([amd], speech_uses_gpu=False, needed_mb=900), amd)
        self.assertIs(choose_device([intel], speech_uses_gpu=False, needed_mb=900), intel)
        self.assertIsNone(choose_device([], speech_uses_gpu=False, needed_mb=900))


class TestAudioRms(unittest.TestCase):
    def test_silence_and_signal(self) -> None:
        self.assertEqual(compute_rms(b"\x00\x00" * 160), 0.0)
        loud = struct.pack("<" + "h" * 160, *([16000] * 160))
        self.assertGreater(compute_rms(loud), 0.5)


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


class FakeCorrector:
    """Stands in for llama-server: knows a few corrections, and can take its time."""

    device = None

    def __init__(
        self, fixes: dict[str, str] | None = None, delay: float = 0.0, installed: bool = True, start_delay: float = 0.0
    ) -> None:
        self.fixes = fixes or {}
        self.delay = delay
        self.start_delay = start_delay
        self.installed = installed
        self.started_with: list[bool] = []
        self.reserves: list[int] = []
        self.asked: list[tuple[str, str]] = []  # (sentence, context)

    def available(self) -> bool:
        return self.installed

    def running(self) -> bool:
        return bool(self.started_with)

    def start(self, speech_uses_gpu: bool, reserve_mb: int = 500) -> None:
        time.sleep(self.start_delay)
        self.reserves.append(reserve_mb)
        self.started_with.append(speech_uses_gpu)

    def stop(self) -> None:
        self.started_with = []

    def correct(self, sentence: str, language: str, context: str = "", protected=None) -> str:
        self.asked.append((sentence, context))
        time.sleep(self.delay)
        return self.fixes.get(sentence, sentence)


class FakeInputMethod:
    """The connection of kromish-input-method to the daemon: keeps what it is sent."""

    def __init__(self) -> None:
        self.sent: list[dict] = []

    def write(self, raw: bytes) -> None:
        self.sent.extend(json.loads(line) for line in raw.decode().splitlines())

    async def drain(self) -> None:
        pass

    def commits(self) -> list[str]:
        return [m["text"] for m in self.sent if m.get("event") == "im_commit"]

    def preedits(self) -> list[str]:
        return [m["text"] for m in self.sent if m.get("event") == "im_preedit"]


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

    def make_daemon(self, engine: AsrEngine, corrector: FakeCorrector | None = None) -> DictationDaemon:
        daemon = DictationDaemon(
            socket_path=os.path.join(self.tmp.name, "dict.sock"),
            glossary_path=os.path.join(self.tmp.name, "glossary.json"),
            injector=self.injector,
            registry=[engine],
            corrector=corrector or FakeCorrector(installed=False),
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

    async def test_stable_partials_type_words_live_without_duplicates(self) -> None:
        engine = FakeStreamingEngine()
        daemon = self.make_daemon(engine)
        await daemon._start_recording()
        # Simulate progressive partials where the newest word is held back until stable
        daemon._consume_stream_output(engine, "Vérifier", [], on_loop=True)
        await asyncio.sleep(0.01)
        daemon._consume_stream_output(engine, "Vérifier la", [], on_loop=True)
        await asyncio.sleep(0.01)
        daemon._consume_stream_output(engine, "Vérifier la PR", [], on_loop=True)
        await asyncio.sleep(0.01)
        daemon._consume_stream_output(engine, "Vérifier la PR et", [], on_loop=True)
        await asyncio.sleep(0.01)
        daemon._consume_stream_output(engine, "", ["Vérifier la PR et donne moi"], on_loop=True)
        await daemon._finish_emitting()
        self.assertEqual(daemon.last_text, "Vérifier la PR et donne moi")
        self.assertEqual("".join(self.injector.typed), "Vérifier la PR et donne moi")
        self.assertGreater(len(self.injector.typed), 1, "words should be emitted incrementally")
        await daemon._stop_and_transcribe()

    async def test_a_word_changed_after_it_was_typed_is_not_typed_again(self) -> None:
        engine = FakeStreamingEngine()
        daemon = self.make_daemon(engine)
        await daemon._start_recording()
        for partial in ("Bonjour", "Bonjour tout", "Bonjour tout le", "Bonjour tout le monde"):
            daemon._consume_stream_output(engine, partial, [], on_loop=True)
        # The engine punctuates the sentence once it is over, words already typed included
        daemon._consume_stream_output(engine, "", ["Bonjour, tout le monde."], on_loop=True)
        for partial in ("je vais", "je vais au", "je vais au marcher"):
            daemon._consume_stream_output(engine, partial, [], on_loop=True)
        daemon._consume_stream_output(engine, "", ["Je vais au marché demain."], on_loop=True)
        await daemon._finish_emitting()
        self.assertEqual("".join(self.injector.typed), "Bonjour tout le monde. je vais au marché demain.")
        await daemon._stop_and_transcribe()

    async def test_through_the_input_method_the_sentence_is_written_once_corrected(self) -> None:
        engine = FakeStreamingEngine()
        daemon = self.make_daemon(engine)
        input_method = FakeInputMethod()
        daemon._im_writer, daemon._im_active = input_method, True
        await daemon._start_recording()
        for partial in ("Bonjour", "Bonjour tout", "Bonjour tout le monde"):
            daemon._consume_stream_output(engine, partial, [], on_loop=True)
        daemon._consume_stream_output(engine, "", ["Bonjour, tout le monde."], on_loop=True)
        await daemon._emit_queue.join()  # the next words come once the sentence is written
        daemon._consume_stream_output(engine, "je vais", [], on_loop=True)
        daemon._consume_stream_output(engine, "", ["Je vais."], on_loop=True)
        await daemon._finish_emitting()
        await asyncio.sleep(0)  # the drafts are sent from the loop

        self.assertEqual(self.injector.typed, [], "nothing is pasted")
        self.assertEqual(input_method.commits(), ["Bonjour, tout le monde.", " Je vais."])
        self.assertIn("Bonjour tout le monde", input_method.preedits())
        self.assertIn(" je vais", input_method.preedits(), "a draft after a sentence is spaced from it")
        self.assertEqual(input_method.preedits()[-1], "", "nothing stays composed")
        await daemon._stop_and_transcribe()

    async def test_a_field_without_the_input_method_is_pasted_into(self) -> None:
        engine = FakeStreamingEngine()
        daemon = self.make_daemon(engine)
        input_method = FakeInputMethod()
        daemon._im_writer, daemon._im_active = input_method, False  # e.g. an XWayland window
        await daemon._start_recording()
        daemon._consume_stream_output(engine, "", ["Bonjour."], on_loop=True)
        await daemon._finish_emitting()
        self.assertEqual(self.injector.typed, ["Bonjour."])
        self.assertEqual(input_method.commits(), [])
        await daemon._stop_and_transcribe()

    async def test_the_corrector_fixes_the_sentence_before_it_is_written(self) -> None:
        engine = FakeStreamingEngine()
        corrector = FakeCorrector({"Voici le fichier si jointe.": "Voici le fichier ci-joint."}, delay=0.2)
        daemon = self.make_daemon(engine, corrector)
        input_method = FakeInputMethod()
        daemon._im_writer, daemon._im_active = input_method, True
        await daemon._start_recording()
        await asyncio.sleep(0.05)  # the corrector starts beside the recording
        self.assertEqual(corrector.started_with, [False], "the engine runs on the processor")
        daemon._consume_stream_output(engine, "", ["Voici le fichier si jointe."], on_loop=True)
        await asyncio.sleep(0.05)
        # The next words come while the sentence is being corrected: it stays shown before them
        daemon._consume_stream_output(engine, "merci", [], on_loop=True)
        await asyncio.sleep(0)
        self.assertEqual(input_method.preedits()[-1], "Voici le fichier si jointe. merci")
        daemon._consume_stream_output(engine, "", ["Merci."], on_loop=True)
        await daemon._finish_emitting()
        await asyncio.sleep(0)

        self.assertEqual("".join(input_method.commits()), "Voici le fichier ci-joint. Merci.")
        self.assertEqual(corrector.asked[1], ("Merci.", "Voici le fichier ci-joint."), "the sentence before is its context")
        self.assertEqual(self.injector.typed, [])
        await daemon._stop_and_transcribe()

    async def test_a_sentence_waits_for_the_corrector_that_starts(self) -> None:
        engine = FakeStreamingEngine()
        corrector = FakeCorrector({"il son partis.": "Ils sont partis."}, start_delay=0.4)
        daemon = self.make_daemon(engine, corrector)
        input_method = FakeInputMethod()
        daemon._im_writer, daemon._im_active = input_method, True
        await daemon._start_recording()
        daemon._consume_stream_output(engine, "", ["il son partis."], on_loop=True)  # said at once
        await asyncio.sleep(0.2)
        self.assertEqual(input_method.commits(), [], "it waits, shown underlined")
        self.assertEqual(input_method.preedits()[-1], "il son partis.")
        await daemon._finish_emitting()
        self.assertEqual(input_method.commits(), ["Ils sont partis."])
        await daemon._stop_and_transcribe()

    async def test_a_sentence_does_not_wait_for_ever(self) -> None:
        engine = FakeStreamingEngine()
        corrector = FakeCorrector({"il son partis.": "Ils sont partis."}, start_delay=0.5)
        daemon = self.make_daemon(engine, corrector)
        original_wait = daemon_module.CORRECTOR_WAIT_S
        daemon_module.CORRECTOR_WAIT_S = 0.1
        self.addCleanup(setattr, daemon_module, "CORRECTOR_WAIT_S", original_wait)
        await daemon._start_recording()
        daemon._consume_stream_output(engine, "", ["il son partis."], on_loop=True)
        await daemon._finish_emitting()
        self.assertEqual(self.injector.typed, ["il son partis."], "written as heard")
        await daemon._stop_and_transcribe()

    async def test_the_corrector_starts_when_the_view_opens(self) -> None:
        engine = FakeStreamingEngine()
        engine.tier = 1  # on the graphics card, not loaded yet
        engine.VRAM_NEEDED_MB = 2700
        corrector = FakeCorrector()
        daemon = self.make_daemon(engine, corrector)
        await daemon.handle_request({"cmd": "prepare"})
        await asyncio.sleep(0.05)
        self.assertEqual(corrector.started_with, [True])
        self.assertEqual(corrector.reserves, [3200], "the card keeps the room the engine will need")
        self.assertIsNotNone(daemon._idle_task, "stopped like the engines if no dictation comes")
        daemon._idle_task.cancel()

    async def test_words_already_typed_are_not_sent_to_the_corrector(self) -> None:
        engine = FakeStreamingEngine()
        corrector = FakeCorrector()
        daemon = self.make_daemon(engine, corrector)  # no input method: the words are pasted
        await daemon._start_recording()
        await asyncio.sleep(0.05)
        for partial in ("il son", "il son partis", "il son partis hier"):
            daemon._consume_stream_output(engine, partial, [], on_loop=True)
        daemon._consume_stream_output(engine, "", ["Il son partis hier."], on_loop=True)
        daemon._consume_stream_output(engine, "", ["À demain."], on_loop=True)
        await daemon._finish_emitting()
        self.assertEqual([sentence for sentence, _ in corrector.asked], ["À demain."], "only a sentence of its own")
        await daemon._stop_and_transcribe()

    async def test_without_the_corrector_the_sentence_goes_as_heard(self) -> None:
        engine = FakeStreamingEngine()
        corrector = FakeCorrector({"bonjour": "Bonjour."})
        daemon = self.make_daemon(engine, corrector)
        daemon.correct_sentences = False
        await daemon._start_recording()
        daemon._consume_stream_output(engine, "", ["bonjour"], on_loop=True)
        await daemon._finish_emitting()
        self.assertEqual(corrector.started_with, [])
        self.assertEqual(self.injector.typed, ["bonjour"])
        await daemon._stop_and_transcribe()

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


class FakeSentenceEngine(AsrEngine):
    """Takes whole sentences, as Parakeet or Whisper do."""

    id = "fake-sentences"
    name = "Fake sentences"
    uses_glossary_map = False

    def __init__(self) -> None:
        self.closed = 0
        self.prepared = 0

    def check_availability(self) -> tuple[bool, str]:
        return True, ""

    def prepare(self) -> None:
        self.prepared += 1

    def transcribe(self, pcm16_bytes: bytes, language: str = "auto", prompt: str = "") -> str:
        return "phrase"

    def close(self) -> None:
        self.closed += 1


class BrokenStreamingEngine(FakeStreamingEngine):
    id = "fake-broken"
    name = "Fake broken"
    tier = 1

    def start_stream(self) -> None:
        raise RuntimeError("not enough video memory")


class TestEngineChoice(unittest.IsolatedAsyncioTestCase):
    async def asyncSetUp(self) -> None:
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        os.environ["XDG_STATE_HOME"] = os.path.join(self.tmp.name, "state")
        self.notified: list[str] = []
        daemon_module._notify_error = lambda message: self.notified.append(message)

    def make_daemon(self, registry: list[AsrEngine]) -> DictationDaemon:
        daemon = DictationDaemon(
            socket_path=os.path.join(self.tmp.name, "dict.sock"),
            glossary_path=os.path.join(self.tmp.name, "glossary.json"),
            injector=FakeInjector(),
            registry=registry,
            corrector=FakeCorrector(installed=False),
        )
        daemon._capture = FakeCapture()
        daemon._loop = asyncio.get_running_loop()
        daemon._emit_task = asyncio.create_task(daemon._emit_worker())
        self.addCleanup(daemon._emit_task.cancel)
        return daemon

    def test_a_french_only_engine_is_not_chosen_for_english(self) -> None:
        french, both = FakeStreamingEngine(), FakeSentenceEngine()
        french.languages = ("fr",)
        self.assertIs(default_engine_for_tier([french, both], 0, language="fr"), french)
        self.assertIs(default_engine_for_tier([french, both], 0, language="en"), both)
        self.assertIs(default_engine_for_tier([french, both], 0, language="auto"), both)
        self.assertIs(default_engine_for_tier([french], 0, language="en"), french, "better than no dictation")

    def test_no_engine_claims_to_stream_without_doing_it(self) -> None:
        for engine in create_engine_registry():
            self.assertEqual(engine.supports_streaming, isinstance(engine, StreamingAsrEngine), engine.id)

    async def test_an_engine_that_will_not_start_gives_way_to_the_next(self) -> None:
        broken, sentences = BrokenStreamingEngine(), FakeSentenceEngine()
        daemon = self.make_daemon([broken, sentences])
        daemon.hardware = dataclasses.replace(daemon.hardware, effective_tier=1)
        events: list[dict] = []

        async def record(payload: dict) -> None:
            events.append(payload)

        daemon.broadcast = record
        await daemon._start_recording()
        self.assertEqual(daemon.state, "recording")
        self.assertIs(daemon._recording_engine, sentences)
        self.assertIn("not enough video memory", events[-1]["error"])
        self.assertIn("Fake sentences", events[-1]["error"])
        daemon._segment_queue.put_nowait(b"\0" * 3200)
        await daemon._stop_and_transcribe()
        self.assertEqual(daemon.last_text, "phrase")

    async def test_a_chosen_engine_that_will_not_start_says_so(self) -> None:
        broken, sentences = BrokenStreamingEngine(), FakeSentenceEngine()
        daemon = self.make_daemon([broken, sentences])
        daemon.selected_engine_id = broken.id
        with self.assertRaises(RuntimeError):
            await daemon._start_recording()
        self.assertEqual(daemon.state, "idle")
        self.assertIn("not enough video memory", daemon.error_message)

    def test_kyutai_is_not_loaded_without_the_video_memory(self) -> None:
        engine = KyutaiSttEngine()
        os.environ.pop("KROMISH_MOSHI_URL", None)
        engine._find_bin = lambda: "/bin/true"
        saved = engines_module.free_vram_mb
        engines_module.free_vram_mb = lambda: 1200
        self.addCleanup(setattr, engines_module, "free_vram_mb", saved)
        os.environ["XDG_DATA_HOME"] = os.path.join(self.tmp.name, "data")
        with self.assertRaisesRegex(RuntimeError, "1200 MiB free"):
            engine._ensure_server()
        self.assertIsNone(engine._proc)

    async def test_engines_are_stopped_after_a_while_without_dictation(self) -> None:
        sentences = FakeSentenceEngine()
        daemon = self.make_daemon([sentences])
        daemon.idle_unload_s = 0.05
        states: list[str] = []

        async def record(payload: dict) -> None:
            states.append(payload.get("state", ""))

        daemon.broadcast = record
        await daemon._start_recording()
        self.assertEqual(sentences.prepared, 1, "the engine loads at the start, not at the first sentence")
        self.assertEqual(states[:2], ["starting", "recording"], "the widget must show the loading")
        await daemon._stop_and_transcribe()
        self.assertEqual(sentences.closed, 0, "kept for the next dictation")
        await asyncio.sleep(0.2)
        self.assertEqual(sentences.closed, 1)

    async def test_choices_and_log_are_kept_private_and_survive_a_restart(self) -> None:
        daemon = self.make_daemon([FakeSentenceEngine(), FakeStreamingEngine()])
        await daemon.handle_request({"cmd": "set_language", "language": "auto"})
        await daemon.handle_request({"cmd": "set_auto_inject", "enabled": False})
        await daemon.handle_request({"cmd": "set_engine", "engine_id": "fake-streaming"})

        again = self.make_daemon([FakeSentenceEngine(), FakeStreamingEngine()])
        self.assertEqual((again.language, again.auto_inject, again.selected_engine_id), ("auto", False, "fake-streaming"))

        await again._start_recording()
        again._on_audio_chunk(b"secret")
        await asyncio.sleep(0.05)
        await again._stop_and_transcribe()
        self.assertEqual(again.last_text, "secret")
        log_path = daemon_module.default_log_path()
        with open(log_path, encoding="utf-8") as log:
            written = log.read()
        self.assertIn("TRANSCRIPT", written)
        self.assertNotIn("secret", written, "what is dictated must not be written to the log")
        self.assertEqual(os.stat(log_path).st_mode & 0o777, 0o600)


def loud(level: float) -> tuple[bytes, float]:
    return bytes([int(level * 100)]) * 4, level


class TestSpeechSegmenter(unittest.TestCase):
    def test_a_sentence_starts_before_its_first_loud_sound(self) -> None:
        seg = SpeechSegmenter()
        for _ in range(5):
            self.assertIsNone(seg.feed(*loud(0.01)))
        out = None
        for level in [0.3] * 6 + [0.01] * 8:
            out = out or seg.feed(*loud(level))
        self.assertIsNotNone(out)
        self.assertEqual(out[:12], loud(0.01)[0] * 3, "the 300 ms before the voice are missing")
        self.assertEqual(out[12:16], loud(0.3)[0])

    def test_a_noisy_room_is_not_a_voice_that_never_stops(self) -> None:
        seg = SpeechSegmenter(max_segment_s=3.0)
        for _ in range(40):  # a fan: well above the quiet-room level
            seg.feed(*loud(0.08))
        self.assertGreater(seg.threshold, 0.08)
        sentences = []
        for level in [0.08] * 5 + [0.5] * 8 + [0.08] * 10:
            sentence = seg.feed(*loud(level))
            if sentence:
                sentences.append(sentence)
        self.assertEqual(len(sentences), 1)
        self.assertEqual(sentences[0].count(loud(0.5)[0]), 8)

    def test_a_long_sentence_is_cut_at_its_quietest_moment(self) -> None:
        seg = SpeechSegmenter(max_segment_s=4.0)
        levels = [0.4] * 30 + [0.05] + [0.4] * 9  # one breath, one second before the limit
        cut = [seg.feed(*loud(level)) for level in levels]
        head = cut[-1]
        self.assertIsNotNone(head)
        self.assertEqual(len(head), 31 * 4, "cut somewhere else than at the breath")
        self.assertEqual(len(seg.flush()), 9 * 4, "what follows the cut is lost")


class TestInstaller(unittest.TestCase):
    def test_a_download_that_is_not_the_published_file_is_thrown_away(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            source = os.path.join(tmp, "published.bin")
            with open(source, "wb") as f:
                f.write(b"model" * 1000)
            good = hashlib.sha256(b"model" * 1000).hexdigest()
            url = "file://" + source
            dest = os.path.join(tmp, "dest.bin")

            installer_module._download_file(url, dest, "ok", lambda pct, msg: None, 0, 100, sha256=good, size=5000)
            self.assertTrue(os.path.exists(dest))

            for wrong in ({"sha256": "0" * 64}, {"size": 4999}):
                bad = os.path.join(tmp, "bad.bin")
                with self.assertRaises(RuntimeError):
                    installer_module._download_file(url, bad, "bad", lambda pct, msg: None, 0, 100, **wrong)
                self.assertEqual([n for n in os.listdir(tmp) if n.startswith("bad")], [])

    def test_the_runtime_follows_the_machine(self) -> None:
        saved = platform.machine
        self.addCleanup(setattr, platform, "machine", saved)
        platform.machine = lambda: "aarch64"
        self.assertIn("aarch64", installer_module.sherpa_runtime()[0])
        platform.machine = lambda: "mips"
        self.assertIsNone(installer_module.sherpa_runtime())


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
            # A real corrector, if installed on the machine, is no test's to start
            daemon = DictationDaemon(socket_path=sock_path, glossary_path=glossary_path, corrector=FakeCorrector(installed=False))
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
                self.assertEqual(len(init["engines"]), 3)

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

                r2 = await rpc({"id": 2, "cmd": "set_tier", "tier_mode": "1"})
                self.assertTrue(r2["ok"])
                self.assertEqual(r2["effective_tier"], 1)
                self.assertEqual(r2["engine"]["id"], "kyutai-stt-1b-en-fr")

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
