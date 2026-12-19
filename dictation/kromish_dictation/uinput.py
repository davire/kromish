"""Direct /dev/uinput virtual keyboard paste helper (zero external daemons)."""

from __future__ import annotations

import fcntl
import os
import struct
import threading
import time


_UI_SET_EVBIT = 0x40045564
_UI_SET_KEYBIT = 0x40045565
_UI_DEV_CREATE = 0x5501
_UI_DEV_DESTROY = 0x5502
_UI_DEV_SETUP = 0x405C5503

_EV_SYN = 0x00
_EV_KEY = 0x01
_SYN_REPORT = 0x00

KEY_LEFTCTRL = 29
KEY_LEFTSHIFT = 42
KEY_V = 47
KEY_INSERT = 110


def uinput_accessible() -> bool:
    try:
        fd = os.open("/dev/uinput", os.O_WRONLY | os.O_NONBLOCK)
        os.close(fd)
        return True
    except OSError:
        return False


def _pack_event(ev_type: int, code: int, value: int) -> bytes:
    # struct input_event: long tv_sec, long tv_usec, uint16 type, uint16 code, int32 value.
    # "l" is the machine's own long, 8 bytes on 64-bit systems and 4 on 32-bit ones.
    return struct.pack("llHHi", 0, 0, ev_type, code, value)


class UInputKeyboard:
    """Persistent virtual keyboard emitting Shift+Insert / Ctrl+V via /dev/uinput."""

    def __init__(self) -> None:
        self._fd: int | None = None
        self._lock = threading.Lock()

    def _ensure_open(self) -> int:
        if self._fd is not None:
            return self._fd
        fd = os.open("/dev/uinput", os.O_WRONLY | os.O_NONBLOCK)
        try:
            fcntl.ioctl(fd, _UI_SET_EVBIT, _EV_KEY)
            for keycode in (KEY_LEFTCTRL, KEY_LEFTSHIFT, KEY_V, KEY_INSERT):
                fcntl.ioctl(fd, _UI_SET_KEYBIT, keycode)
            setup = struct.pack(
                "<HHHH80sI",
                0x03,  # BUS_USB
                0x1234,
                0x5678,
                1,
                b"Kromish Dictation Keyboard",
                0,
            )
            fcntl.ioctl(fd, _UI_DEV_SETUP, setup)
            fcntl.ioctl(fd, _UI_DEV_CREATE)
            # Give libinput / KWin a short moment to register the new virtual device.
            time.sleep(0.15)
        except Exception:
            os.close(fd)
            raise
        self._fd = fd
        return fd

    def _emit(self, fd: int, ev_type: int, code: int, value: int) -> None:
        os.write(fd, _pack_event(ev_type, code, value))

    def send_chord(self, keys: tuple[int, ...]) -> None:
        with self._lock:
            fd = self._ensure_open()
            for k in keys:
                self._emit(fd, _EV_KEY, k, 1)
                self._emit(fd, _EV_SYN, _SYN_REPORT, 0)
            time.sleep(0.02)
            for k in reversed(keys):
                self._emit(fd, _EV_KEY, k, 0)
                self._emit(fd, _EV_SYN, _SYN_REPORT, 0)

    def paste(self, use_shift_insert: bool = False) -> None:
        """Send Ctrl+V (or Shift+Insert) to paste UTF-8 text from the clipboard."""
        if use_shift_insert:
            self.send_chord((KEY_LEFTSHIFT, KEY_INSERT))
        else:
            self.send_chord((KEY_LEFTCTRL, KEY_V))

    def close(self) -> None:
        with self._lock:
            fd = self._fd
            self._fd = None
        if fd is not None:
            try:
                fcntl.ioctl(fd, _UI_DEV_DESTROY)
            except OSError:
                pass
            try:
                os.close(fd)
            except OSError:
                pass
