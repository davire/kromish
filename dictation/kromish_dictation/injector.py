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


def _run_wl_copy(text: str) -> tuple[bool, str]:
    """Run wl-copy without waiting for the background Wayland selection daemon."""
    try:
        proc = subprocess.Popen(
            ["wl-copy", "--"],
            stdin=subprocess.PIPE,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            text=True,
            start_new_session=True,
        )
        assert proc.stdin is not None
        proc.stdin.write(text)
        proc.stdin.close()
        return True, ""
    except OSError as exc:
        return False, str(exc)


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
                    # Give wl-copy enough time to publish the new Wayland selection
                    # before Shift+Insert fires, otherwise the previous segment is pasted twice.
                    time.sleep(0.10)
                    _uinput_kbd.paste(use_shift_insert=True)
                    return InjectionResult(ok=True, backend="uinput+wl-copy")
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
