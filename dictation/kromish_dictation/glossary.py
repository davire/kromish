"""User-editable EN/FR tech glossary for prompting and post-ASR replacement."""

from __future__ import annotations

import json
import os
import re
import tempfile
from typing import Any


DEFAULT_TERMS: list[str] = [
    "Kubernetes",
    "Docker",
    "PostgreSQL",
    "TypeScript",
    "JavaScript",
    "Python",
    "WebSocket",
    "GraphQL",
    "FastAPI",
    "PipeWire",
    "WirePlumber",
    "Wayland",
    "Plasma",
    "Kromish",
    "QML",
    "CUDA",
    "NVML",
    "ONNX",
    "sherpa-onnx",
    "whisper.cpp",
    "vLLM",
    "pull request",
    "commit",
    "rebase",
    "merge",
    "branch",
    "endpoint",
    "pipeline",
    "backend",
    "frontend",
    "deploy",
    "rollback",
    "container",
    "worktree",
    "symlink",
    "systemctl",
]

DEFAULT_REPLACEMENTS: dict[str, str] = {
    "poule request": "pull request",
    "poules request": "pull request",
    "pie pe wire": "PipeWire",
    "pipe wire": "PipeWire",
    "weyland": "Wayland",
    "kubernetis": "Kubernetes",
    "post gre sql": "PostgreSQL",
    "post gres": "Postgres",
    "fast api": "FastAPI",
    "web socket": "WebSocket",
    "type script": "TypeScript",
    "java script": "JavaScript",
    "system ctl": "systemctl",
    "whisper cpp": "whisper.cpp",
    "sherpa onnx": "sherpa-onnx",
    "nvml": "NVML",
    "cuda": "CUDA",
    "qml": "QML",
    "vllm": "vLLM",
    "comit": "commit",
}


def default_glossary_path() -> str:
    xdg = os.environ.get("XDG_CONFIG_HOME") or os.path.expanduser("~/.config")
    return os.path.join(xdg, "kromish", "dictation-glossary.json")


class Glossary:
    """Loads, persists, formats prompt context, and applies replacement rules."""

    def __init__(self, path: str | None = None) -> None:
        self.path = path or default_glossary_path()
        self.terms: list[str] = list(DEFAULT_TERMS)
        self.replacements: dict[str, str] = dict(DEFAULT_REPLACEMENTS)
        self._mtime: float = 0.0
        self._compiled: list[tuple[re.Pattern[str], str]] = []
        self._ensure_loaded(create_if_missing=True)

    def _compile(self) -> None:
        # Longest pattern first so multi-word phrases win over single words.
        items = sorted(self.replacements.items(), key=lambda kv: len(kv[0]), reverse=True)
        compiled: list[tuple[re.Pattern[str], str]] = []
        for src, dst in items:
            src_clean = src.strip()
            if not src_clean:
                continue
            pattern = re.compile(rf"(?<!\w){re.escape(src_clean)}(?!\w)", re.IGNORECASE)
            compiled.append((pattern, dst))
        self._compiled = compiled

    def _ensure_loaded(self, create_if_missing: bool = False) -> None:
        if not os.path.exists(self.path):
            self._compile()
            if create_if_missing:
                try:
                    self.save(self.terms, self.replacements)
                except OSError:
                    pass
            return
        try:
            mtime = os.path.getmtime(self.path)
            if mtime == self._mtime and self._compiled:
                return
            with open(self.path, "r", encoding="utf-8") as f:
                data = json.load(f)
            if isinstance(data, dict):
                raw_terms = data.get("terms")
                raw_repl = data.get("replacements")
                if isinstance(raw_terms, list):
                    self.terms = [str(t).strip() for t in raw_terms if str(t).strip()]
                if isinstance(raw_repl, dict):
                    self.replacements = {
                        str(k).strip(): str(v)
                        for k, v in raw_repl.items()
                        if str(k).strip()
                    }
            self._mtime = mtime
        except (OSError, ValueError):
            pass
        self._compile()

    def reload_if_changed(self) -> None:
        self._ensure_loaded(create_if_missing=False)

    def save(self, terms: list[str], replacements: dict[str, str]) -> None:
        clean_terms = list(dict.fromkeys(str(t).strip() for t in terms if str(t).strip()))
        clean_repl = {
            str(k).strip(): str(v)
            for k, v in replacements.items()
            if str(k).strip()
        }
        directory = os.path.dirname(self.path)
        if directory:
            os.makedirs(directory, exist_ok=True)
        payload = {"terms": clean_terms, "replacements": clean_repl}
        fd, tmp_path = tempfile.mkstemp(dir=directory or ".", prefix=".glossary-", suffix=".tmp")
        try:
            with os.fdopen(fd, "w", encoding="utf-8") as f:
                json.dump(payload, f, ensure_ascii=False, indent=2)
                f.write("\n")
            os.replace(tmp_path, self.path)
        except Exception:
            try:
                os.unlink(tmp_path)
            except OSError:
                pass
            raise
        self.terms = clean_terms
        self.replacements = clean_repl
        try:
            self._mtime = os.path.getmtime(self.path)
        except OSError:
            self._mtime = 0.0
        self._compile()

    def prompt_text(self, language: str = "fr", max_chars: int = 400) -> str:
        """Build a concise contextual prompt for Whisper / Qwen3-ASR / Voxtral."""
        self.reload_if_changed()
        if not self.terms:
            return ""
        if language == "fr":
            prefix = "Dictée en français avec termes techniques anglais (Frenglish) : "
        elif language == "en":
            prefix = "Technical English dictation glossary: "
        else:
            prefix = "Bilingual EN/FR technical dictation glossary: "
        result = prefix
        for term in self.terms:
            sep = "" if result == prefix else ", "
            if len(result) + len(sep) + len(term) > max_chars:
                break
            result += sep + term
        return result

    def apply(self, text: str) -> str:
        """Apply word-boundary replacement rules to transcribed text."""
        self.reload_if_changed()
        out = text
        for pattern, replacement in self._compiled:
            out = pattern.sub(replacement, out)
        return out

    def to_dict(self) -> dict[str, Any]:
        self.reload_if_changed()
        return {
            "path": self.path,
            "terms": list(self.terms),
            "replacements": dict(self.replacements),
        }
