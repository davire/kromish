"""Text injection via wtype, ydotool, xdotool, or wl-copy fallback."""

from __future__ import annotations

import os
import shutil
import subprocess
import time
from dataclasses import dataclass

from .hardware import detect_injection_backends
from .uinput import UInputKeyboard, uinput_accessible


@dataclass(frozen=True)
class InjectionResult:
    ok: bool
    backend: str
    error: str = ""


_wtype_unsupported = False
_last_ydotoold_restart = 0.0
_uinput_kbd = UInputKeyboard()


def close_injector() -> None:
    _uinput_kbd.close()


def _run(args: list[str], stdin_text: str | None = None, env: dict[str, str] | None = None) -> tuple[bool, str]:
    try:
        proc = subprocess.run(
            args,
            input=stdin_text,
            capture_output=True,
            text=True,
            timeout=5.0,
            env=env,
            check=False,
        )
        if proc.returncode == 0:
            return True, ""
        return False, (proc.stderr or proc.stdout).strip() or f"exit {proc.returncode}"
    except (OSError, subprocess.TimeoutExpired) as exc:
        return False, str(exc)


_wl_copy_sensitive: bool | None = None


def _wl_copy_args() -> list[str]:
    """wl-copy, marked as sensitive where it can be: clipboard managers then keep it out of their history."""
    global _wl_copy_sensitive
    if _wl_copy_sensitive is None:
        try:
            out = subprocess.run(["wl-copy", "--help"], capture_output=True, text=True, timeout=2.0, check=False)
            _wl_copy_sensitive = "--sensitive" in (out.stdout + out.stderr)
        except (OSError, subprocess.TimeoutExpired):
            _wl_copy_sensitive = False
    return ["wl-copy", "--sensitive", "--"] if _wl_copy_sensitive else ["wl-copy", "--"]


def _run_wl_copy(text: str) -> tuple[bool, str]:
    """Put ``text`` in the clipboard, and return once it is there.

    wl-copy offers the selection, then leaves a child behind to serve it: the process started
    here ends when the clipboard holds the text (checked by ``tests/dictation``). Waiting for
    that end is what lets the paste follow at once, without a pause chosen by hand.
    """
    try:
        proc = subprocess.Popen(
            _wl_copy_args(),
            stdin=subprocess.PIPE,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            text=True,
            start_new_session=True,
        )
        assert proc.stdin is not None
        proc.stdin.write(text)
        proc.stdin.close()
        try:
            proc.wait(timeout=COPY_TIMEOUT_S)  # some 30 ms, measured; a busy session can take much longer
        except subprocess.TimeoutExpired:
            time.sleep(0.1)  # still at it: go on rather than lose the words, as before this wait existed
        return True, ""
    except OSError as exc:
        return False, str(exc)


def read_clipboard_text() -> str | None:
    """The clipboard as text, or None when it is empty, holds something else, or cannot be read."""
    if not shutil.which("wl-paste"):
        return None
    try:
        proc = subprocess.run(
            ["wl-paste", "--no-newline", "--type", "text/plain;charset=utf-8"],
            capture_output=True,
            text=True,
            timeout=COPY_TIMEOUT_S,
            check=False,
        )
    except (OSError, subprocess.TimeoutExpired):
        return None
    return proc.stdout if proc.returncode == 0 else None


COPY_TIMEOUT_S = 2.0
PASTE_BACKEND = "uinput+wl-copy"


class TextInjector:
    """Types the dictated text into the focused window, for one recording at a time.

    On KWin the text goes through the clipboard and a paste: no virtual keyboard there can
    type text whatever the keyboard layout. So the user's own clipboard is put back when the
    recording ends, unless they copied something else meanwhile.
    """

    def __init__(self) -> None:
        self._saved: str | None = None
        self._last_pasted: str | None = None

    def begin(self) -> None:
        self._last_pasted = None
        self._saved = read_clipboard_text() if os.environ.get("XDG_SESSION_TYPE", "").lower() == "wayland" else None

    def inject(self, text: str) -> InjectionResult:
        result = inject_text(text)
        if result.ok and result.backend == PASTE_BACKEND:
            self._last_pasted = text
        return result

    def end(self) -> None:
        pasted, saved = self._last_pasted, self._saved
        self._last_pasted = self._saved = None
        if pasted is None or saved is None:
            return
        # The focused window may still be reading the last paste.
        time.sleep(0.15)
        if read_clipboard_text() == pasted:
            _run_wl_copy(saved)

    def close(self) -> None:
        close_injector()


def inject_text(text: str, preferred: str | None = None) -> InjectionResult:
    """Type text into the focused window, falling back to clipboard copy."""
    global _wtype_unsupported
    if not text:
        return InjectionResult(ok=True, backend="none")

    session = os.environ.get("XDG_SESSION_TYPE", "").lower()
    detected, available, ydotool_sock = detect_injection_backends()
    order: list[str] = []
    if preferred and preferred != "auto":
        order.append(preferred)
    if detected != "none" and detected not in order:
        order.append(detected)
    # On Wayland, KWin 6 rejects wtype's virtual-keyboard protocol and Ubuntu 24.04's
    # ydotool 0.1.8 hits EPROTOTYPE ("Protocol wrong type for socket"). Direct /dev/uinput
    # + wl-copy (Shift+Insert) handles UTF-8 / French accents reliably with zero extra daemon.
    if session == "wayland" and (not preferred or preferred == "auto"):
        if uinput_accessible() and shutil.which("wl-copy"):
            ok, err = _run_wl_copy(text)
            if ok:
                try:
                    # The clipboard holds the text by now (see _run_wl_copy); the short pause
                    # lets the focused window hear of it before Shift+Insert reaches it.
                    time.sleep(0.03)
                    _uinput_kbd.paste(use_shift_insert=True)
                    # The window now asks the clipboard for the text: leave it the time to read,
                    # before the next words replace it.
                    time.sleep(0.04)
                    return InjectionResult(ok=True, backend=PASTE_BACKEND)
                except OSError as uexc:
                    errors_pre = [f"uinput: {uexc}"]
            else:
                errors_pre = [f"wl-copy: {err}"]
        else:
            errors_pre = []
    else:
        errors_pre = []

    fallback_order = ("ydotool", "wtype", "wl-copy", "xdotool") if session == "wayland" else ("xdotool", "ydotool", "wtype", "wl-copy")
    for name in fallback_order:
        if name in available and name not in order:
            order.append(name)

    errors: list[str] = list(errors_pre)
    for backend in order:
        if backend == "wtype" and shutil.which("wtype"):
            if _wtype_unsupported:
                continue
            ok, err = _run(["wtype", "--", text])
            if ok:
                return InjectionResult(ok=True, backend="wtype")
            if "does not support the virtual keyboard protocol" in err.lower():
                _wtype_unsupported = True
            errors.append(f"wtype: {err}")
        elif backend == "ydotool" and shutil.which("ydotool"):
            if not ydotool_sock:
                errors.append("ydotool: ydotoold socket not running")
                continue
            env = dict(os.environ)
            env["YDOTOOL_SOCKET"] = ydotool_sock
            ok, err = _run(["ydotool", "type", "--key-delay", "0", "--", text], env=env)
            if not ok and "connection refused" in err.lower():
                global _last_ydotoold_restart
                now = time.monotonic()
                if now - _last_ydotoold_restart > 15.0:
                    _last_ydotoold_restart = now
                    _run(["systemctl", "--user", "restart", "ydotoold.service"])
                    time.sleep(0.3)
                    ok, err = _run(["ydotool", "type", "--key-delay", "0", "--", text], env=env)
            if ok:
                return InjectionResult(ok=True, backend="ydotool")
            errors.append(f"ydotool: {err}")
        elif backend == "xdotool" and shutil.which("xdotool"):
            ok, err = _run(["xdotool", "type", "--clearmodifiers", "--delay", "0", "--", text])
            if ok:
                return InjectionResult(ok=True, backend="xdotool", error="; ".join(errors))
            errors.append(f"xdotool: {err}")
        elif backend == "wl-copy" and shutil.which("wl-copy"):
            ok, err = _run_wl_copy(text)
            if ok:
                return InjectionResult(ok=True, backend="wl-copy", error="; ".join(errors))
            errors.append(f"wl-copy: {err}")

    last_err = "; ".join(errors) if errors else "No text injection tool available"
    return InjectionResult(ok=False, backend="none", error=last_err)
