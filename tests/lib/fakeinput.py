#!/usr/bin/env python3
"""Send real key presses and clicks to the virtual KWin of a test session.

Usage: fakeinput.py STEP...
Steps: key:125+47   move:40,870   click   rclick   wheel:2 (notches, positive upwards)   sleep:0.5
       swipe:X1,Y1,X2,Y2 (a finger on the touchscreen)   drag:X1,Y1,X2,Y2 (the left button held)
       hold:X,Y,SECONDS (a finger held still)   hwheel:5 (sideways steps, positive to the right)
Key codes are Linux evdev codes: 125 Meta, 47 V, 28 Enter, 103 Up, 108 Down, 105 Left, 106 Right.

Minimal client of the org_kde_kwin_fake_input Wayland protocol, without any dependency.
"""

import os
import socket
import struct
import sys
import time

REGISTRY, CALLBACK, FAKE_INPUT = 2, 3, 4
BUTTONS = {"click": 0x110, "rclick": 0x111}


def wayland_string(text):
    """Encode a string the Wayland way: length, NUL-terminated bytes, padding."""
    raw = text.encode() + b"\0"
    return struct.pack("=I", len(raw)) + raw + b"\0" * (-len(raw) % 4)


class FakeInput:
    """Connection to the fake input interface of the test compositor."""

    def __init__(self):
        runtime = os.environ["XDG_RUNTIME_DIR"]
        if runtime != os.path.join(os.environ.get("KROMISH_SESSION", ""), "runtime"):
            raise SystemExit("Refusing to send input outside a test session")
        self.sock = socket.socket(socket.AF_UNIX)
        self.sock.connect(os.path.join(runtime, os.environ["WAYLAND_DISPLAY"]))
        self.send(1, 1, struct.pack("=I", REGISTRY))  # wl_display.get_registry
        self.send(1, 0, struct.pack("=I", CALLBACK))  # wl_display.sync
        name = self.find_global(b"org_kde_kwin_fake_input")
        self.send(
            REGISTRY,
            0,
            struct.pack("=I", name)
            + wayland_string("org_kde_kwin_fake_input")
            + struct.pack("=II", 4, FAKE_INPUT),
        )
        self.send(FAKE_INPUT, 0, wayland_string("kromish-tests") + wayland_string("automated test"))

    def send(self, target, opcode, payload=b""):
        """Send one request."""
        self.sock.sendall(struct.pack("=IHH", target, opcode, 8 + len(payload)) + payload)

    def find_global(self, interface):
        """Return the registry name of an interface, reading events until the sync callback."""
        found, buffer = None, b""
        while True:
            while len(buffer) < 8 or len(buffer) < struct.unpack("=H", buffer[6:8])[0]:
                buffer += self.sock.recv(65536)
            target, opcode, size = struct.unpack("=IHH", buffer[:8])
            data, buffer = buffer[8:size], buffer[size:]
            if target == REGISTRY and opcode == 0:
                name, length = struct.unpack("=II", data[:8])
                if data[8 : 8 + length - 1] == interface:
                    found = name
            elif target == CALLBACK:
                if found is None:
                    raise SystemExit("The compositor does not offer fake input")
                return found

    def move(self, x, y):
        """Move the pointer to an absolute position."""
        self.send(FAKE_INPUT, 9, struct.pack("=ii", int(x * 256), int(y * 256)))
        time.sleep(0.15)

    def wheel(self, distance):
        """Turn the vertical wheel: one notch is 10 units."""
        self.send(FAKE_INPUT, 3, struct.pack("=Ii", 0, distance * 256))
        time.sleep(0.15)

    def slide(self, x1, y1, x2, y2, touch):
        """Press, move in small steps, release: a finger (touch) or the left button."""
        steps = 12
        # As the wheel, a finger reaches a popup only once the pointer has moved over it
        self.move(x1, y1)
        self.move(x1 + 2, y1 + 2)
        time.sleep(0.2)
        if touch:
            self.send(FAKE_INPUT, 4, struct.pack("=Iii", 0, int(x1 * 256), int(y1 * 256)))  # touch_down
            self.send(FAKE_INPUT, 8)  # touch_frame
        else:
            self.move(x1, y1)
            self.send(FAKE_INPUT, 2, struct.pack("=II", BUTTONS["click"], 1))
        time.sleep(0.05)
        for step in range(1, steps + 1):
            x, y = x1 + (x2 - x1) * step / steps, y1 + (y2 - y1) * step / steps
            if touch:
                self.send(FAKE_INPUT, 5, struct.pack("=Iii", 0, int(x * 256), int(y * 256)))  # touch_motion
                self.send(FAKE_INPUT, 8)
            else:
                self.send(FAKE_INPUT, 9, struct.pack("=ii", int(x * 256), int(y * 256)))
            time.sleep(0.02)
        if touch:
            self.send(FAKE_INPUT, 6, struct.pack("=I", 0))  # touch_up
            self.send(FAKE_INPUT, 8)
        else:
            self.send(FAKE_INPUT, 2, struct.pack("=II", BUTTONS["click"], 0))
        time.sleep(0.15)

    def hold(self, x, y, seconds):
        """A finger held still on the touchscreen."""
        self.move(x, y)
        self.move(x + 2, y + 2)
        time.sleep(0.2)
        self.send(FAKE_INPUT, 4, struct.pack("=Iii", 0, int(x * 256), int(y * 256)))
        self.send(FAKE_INPUT, 8)
        time.sleep(seconds)
        self.send(FAKE_INPUT, 6, struct.pack("=I", 0))
        self.send(FAKE_INPUT, 8)
        time.sleep(0.15)

    def hwheel(self, distance):
        """Scroll sideways, as two fingers on a touchpad: 10 units a step."""
        self.send(FAKE_INPUT, 3, struct.pack("=Ii", 1, distance * 256))
        time.sleep(0.03)

    def press(self, opcode, codes):
        """Press codes in order, then release them in reverse order."""
        for code, state in [(c, 1) for c in codes] + [(c, 0) for c in reversed(codes)]:
            self.send(FAKE_INPUT, opcode, struct.pack("=II", code, state))
            time.sleep(0.05)


def main():
    """Run the steps given on the command line."""
    fake = FakeInput()
    for step in sys.argv[1:]:
        kind, _, value = step.partition(":")
        if kind == "sleep":
            time.sleep(float(value))
        elif kind == "move":
            fake.move(*(float(v) for v in value.split(",")))
        elif kind == "key":
            fake.press(10, [int(code) for code in value.split("+")])
        elif kind == "wheel":
            for _ in range(abs(int(value))):
                fake.wheel(-10 if int(value) > 0 else 10)
        elif kind == "hold":
            x, y, seconds = (float(v) for v in value.split(","))
            fake.hold(x, y, seconds)
        elif kind == "hwheel":
            for _ in range(abs(int(value))):
                fake.hwheel(10 if int(value) > 0 else -10)
        elif kind in ("swipe", "drag"):
            fake.slide(*(float(v) for v in value.split(",")), touch=kind == "swipe")
        elif kind in BUTTONS:
            fake.press(2, [BUTTONS[kind]])
        else:
            raise SystemExit(f"Unknown step: {step}")
    time.sleep(0.2)


if __name__ == "__main__":
    main()
