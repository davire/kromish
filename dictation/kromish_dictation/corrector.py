"""Corrects each dictated sentence with a small language model before it is written.

The speech engine hears sounds: it writes "si jointe" for "ci-jointe", "il son partis" for
"ils sont partis". A small model (llama.cpp's llama-server, through Vulkan: NVIDIA, AMD and Intel
cards alike, or the processor) reads the whole sentence and fixes such mistakes.

It may correct, never rewrite: a correction too far from what was said is thrown away, and so is
one that drops a word of the vocabulary or changes a number. The sentence then goes out as heard.
It never holds a sentence for long either: past its time, the sentence goes out as heard.
"""

from __future__ import annotations

import difflib
import http.client
import json
import os
import re
import shutil
import socket
import subprocess
import threading
import time
from dataclasses import dataclass

# The device llama-server lists, as "  Vulkan0: NVIDIA GeForce RTX 3050 Ti (4096 MiB, 3900 MiB free)"
_DEVICE_LINE = re.compile(r"^\s*(\w+\d+):\s*(.+?)\s*\((\d+) MiB,\s*(\d+) MiB free\)\s*$")

# How far a correction may go from the sentence heard (difflib ratio of the lowercased texts)
MIN_SIMILARITY = 0.8
# The longest a sentence waits for its correction: past it, it goes out as heard
DEFAULT_TIMEOUT_S = 2.5

SYSTEM_PROMPT = {
    "fr": (
        "Tu corriges des phrases dictées à voix haute et mal transcrites. Corrige uniquement "
        "l'orthographe, les accords, les homophones (si/ci, a/à, et/est, son/sont…), les traits "
        "d'union, les majuscules et la ponctuation. Ne reformule pas, ne traduis pas, n'ajoute "
        "et ne retire aucune idée, garde les mots anglais tels quels. Si la phrase est correcte, "
        "rends-la telle quelle. Réponds uniquement par la phrase corrigée, sans guillemets."
    ),
    "en": (
        "You correct sentences dictated aloud and transcribed with mistakes. Correct only "
        "spelling, agreement, homophones (their/there, its/it's…), capitals and punctuation. Do "
        "not rephrase, translate, add or remove anything; keep French words as they are. If the "
        "sentence is correct, give it back unchanged. Answer with the corrected sentence only, "
        "without quotes."
    ),
}


# Worked examples, given to the model as earlier exchanges: small models follow examples far better
# than instructions. A question stays a question: the model is not to answer it.
EXAMPLES = {
    "fr": [
        ("la réunion a était déplacé a demain matin", "La réunion a été déplacée à demain matin."),
        ("quand à moi je préfère attendre la prochaine version", "Quant à moi, je préfère attendre la prochaine version."),
        ("Est-ce que tu as pu lancer le build sur la CI ?", "Est-ce que tu as pu lancer le build sur la CI ?"),
        ("ses fichiers sont trop gros pour être envoyer par mail", "Ces fichiers sont trop gros pour être envoyés par mail."),
        ("Je passerai te voir demain.", "Je passerai te voir demain."),
    ],
    "en": [
        ("their going to ship it tomorrow", "They're going to ship it tomorrow."),
        ("Can you restart the build on the CI?", "Can you restart the build on the CI?"),
        ("its to late for that release", "It's too late for that release."),
    ],
}


@dataclass
class Device:
    """A device llama-server can run on."""

    id: str  # "Vulkan0"
    name: str
    total_mb: int
    free_mb: int

    @property
    def integrated(self) -> bool:
        return bool(re.search(r"\b(Intel|Iris|UHD|Radeon\(TM\) Graphics|Radeon Graphics|Vega \d+ Graphics)\b", self.name))


def parse_devices(output: str) -> list[Device]:
    """The devices of ``llama-server --list-devices``, software renderers left out."""
    devices = []
    for line in output.splitlines():
        m = _DEVICE_LINE.match(line)
        if m and not re.search(r"llvmpipe|lavapipe|SwiftShader", m.group(2), re.IGNORECASE):
            devices.append(Device(m.group(1), m.group(2), int(m.group(3)), int(m.group(4))))
    return devices


def choose_device(
    devices: list[Device], speech_uses_gpu: bool, needed_mb: int, reserve_mb: int = 500
) -> Device | None:
    """Where the corrector runs; None for the processor.

    The speech engine comes first: when it runs on the graphics card, the corrector goes to an
    integrated GPU if there is one, so as not to take the memory the engine needs; on the card, it
    leaves ``reserve_mb`` free (the engine's whole need when it is not loaded yet). Otherwise it
    goes where the most memory is free, as long as it fits.
    """
    fitting = [d for d in devices if d.free_mb >= needed_mb]
    if not fitting:
        return None
    if speech_uses_gpu:
        integrated = [d for d in fitting if d.integrated]
        if integrated:
            return integrated[0]
        fitting = [d for d in fitting if d.free_mb >= needed_mb + reserve_mb]
        if not fitting:
            return None
    return max(fitting, key=lambda d: (not d.integrated, d.free_mb))


def _words(text: str) -> list[str]:
    return re.findall(r"[\w'’-]+", text.lower())


def accept_correction(heard: str, corrected: str, protected: list[str] | None = None) -> str:
    """The correction, if it only corrects; otherwise the sentence as heard."""
    text = corrected.strip()
    # Small models sometimes quote their answer, or think aloud first
    text = re.sub(r"(?s)<think>.*?</think>", "", text).strip()
    if len(text) >= 2 and text[0] in "\"«“'" and text[-1] in "\"»”'":
        text = text[1:-1].strip()
    if not text or "\n" in text:
        return heard
    if difflib.SequenceMatcher(None, heard.lower(), text.lower()).ratio() < MIN_SIMILARITY:
        return heard  # rewritten, not corrected
    if re.findall(r"\d+", heard) != re.findall(r"\d+", text):
        return heard  # a number is never the model's to change
    if heard.rstrip().endswith("?") != text.endswith("?"):
        return heard  # a question answered, or a sentence turned into one
    answer = re.match(r"(oui|non|yes|no)\b", text, re.IGNORECASE)
    if answer and not re.match(rf"{answer.group(1)}\b", heard.strip(), re.IGNORECASE):
        return heard  # the model answered instead of correcting
    heard_words, corrected_words = set(_words(heard)), set(_words(text))
    for term in protected or []:
        term_words = _words(term)
        if term_words and all(w in heard_words for w in term_words):
            if not all(w in corrected_words for w in term_words):
                return heard  # a word of the vocabulary was lost
    return text


class SentenceCorrector:
    """Runs llama-server with the model, and asks it for each sentence."""

    def __init__(self, server: str, model: str, needed_mb: int = 1200) -> None:
        self.server = server
        self.model = model
        self.needed_mb = needed_mb
        self.device: Device | None = None
        self._proc: subprocess.Popen[bytes] | None = None
        self._port = 0
        self._lock = threading.Lock()

    def available(self) -> bool:
        return os.access(self.server, os.X_OK) and os.path.isfile(self.model)

    def running(self) -> bool:
        return self._proc is not None and self._proc.poll() is None

    def list_devices(self) -> list[Device]:
        try:
            proc = subprocess.run(
                [self.server, "--list-devices"], capture_output=True, text=True, timeout=15.0, check=False
            )
        except (OSError, subprocess.TimeoutExpired):
            return []
        return parse_devices(proc.stdout + "\n" + proc.stderr)

    def start(self, speech_uses_gpu: bool, reserve_mb: int = 500, timeout: float = 60.0) -> None:
        """Start llama-server, on the device chosen for it. Blocks until it answers."""
        with self._lock:
            if self.running():
                return
            self.device = choose_device(self.list_devices(), speech_uses_gpu, self.needed_mb, reserve_mb)
            with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
                s.bind(("127.0.0.1", 0))
                self._port = int(s.getsockname()[1])
            cmd = [
                self.server, "--model", self.model, "--host", "127.0.0.1", "--port", str(self._port),
                "--ctx-size", "2048", "--parallel", "1", "--no-webui",
                "--device", self.device.id if self.device else "none",
                "--n-gpu-layers", "99" if self.device else "0",
            ]
            # Its output tells what it was asked, that is what was dictated: nowhere to keep it
            self._proc = subprocess.Popen(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            if not self.running():
                raise RuntimeError("The corrector stopped while starting")
            try:
                if self._get("/health") == 200:
                    # The first request prepares the GPU (Vulkan pipelines, up to 10 s on NVIDIA):
                    # better now than on the first sentence dictated
                    self.correct("ceci est une phrase d'essai", "fr", timeout=max(1.0, deadline - time.monotonic()))
                    return
            except OSError:
                pass
            time.sleep(0.2)
        self.stop()
        raise RuntimeError("The corrector did not start in time")

    def stop(self) -> None:
        with self._lock:
            proc, self._proc = self._proc, None
        if proc is not None and proc.poll() is None:
            proc.terminate()
            try:
                proc.wait(timeout=3.0)
            except subprocess.TimeoutExpired:
                proc.kill()

    def _get(self, path: str) -> int:
        conn = http.client.HTTPConnection("127.0.0.1", self._port, timeout=1.0)
        try:
            conn.request("GET", path)
            return conn.getresponse().status
        finally:
            conn.close()

    def correct(
        self,
        sentence: str,
        language: str,
        context: str = "",
        protected: list[str] | None = None,
        timeout: float = DEFAULT_TIMEOUT_S,
    ) -> str:
        """The sentence corrected; as heard if the corrector is not there, too slow, or rewrites it."""
        if not self.running() or not sentence.strip():
            return sentence
        lang = "en" if language == "en" else "fr"
        prompt = SYSTEM_PROMPT[lang]
        user = sentence if not context else f"{context}\n\n{sentence}"
        if context:
            prompt += (
                " Le premier paragraphe est la phrase d'avant, pour le contexte : ne la répète pas."
                if lang == "fr"
                else " The first paragraph is the sentence before, for context: do not repeat it."
            )
        messages = [{"role": "system", "content": prompt}]
        for heard, fixed in EXAMPLES[lang]:
            messages += [{"role": "user", "content": heard}, {"role": "assistant", "content": fixed}]
        messages.append({"role": "user", "content": user})
        body = json.dumps(
            {
                "messages": messages,
                "temperature": 0,
                "max_tokens": 32 + 3 * len(sentence.split()),
                "chat_template_kwargs": {"enable_thinking": False},
            }
        )
        conn = http.client.HTTPConnection("127.0.0.1", self._port, timeout=timeout)
        try:
            conn.request("POST", "/v1/chat/completions", body, {"Content-Type": "application/json"})
            resp = conn.getresponse()
            if resp.status != 200:
                return sentence
            answer = json.loads(resp.read())["choices"][0]["message"]["content"]
        except (OSError, ValueError, KeyError, IndexError, TypeError):
            return sentence  # too slow, or gone: the sentence goes as heard
        finally:
            conn.close()
        return accept_correction(sentence, str(answer), protected)


def find_server(data_dir: str) -> str:
    """llama-server: Kromish's own copy, or one in the PATH."""
    own = os.path.join(data_dir, "llama", "llama-server")
    if os.access(own, os.X_OK):
        return own
    return shutil.which("llama-server") or own
