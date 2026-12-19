#!/usr/bin/env python3
"""The dictation daemon with nothing real behind it, for the tests of the widget.

No microphone, no speech engine, no keyboard: it only speaks the daemon's protocol on its socket.
On SIGUSR2 it behaves as an engine that is loading. On SIGUSR1 it behaves as in the middle of a dictation that is not typed: a first sentence is final,
and the next words are still changing.
"""

from __future__ import annotations

import asyncio
import json
import os
import signal
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "dictation"))

from kromish_dictation.daemon import DictationDaemon  # noqa: E402
from kromish_dictation.engines import StreamingAsrEngine  # noqa: E402
from kromish_dictation.injector import InjectionResult  # noqa: E402


class NoKeyboard:
    def begin(self) -> None:
        pass

    def inject(self, text: str) -> InjectionResult:
        return InjectionResult(ok=True, backend="none")

    def end(self) -> None:
        pass

    def close(self) -> None:
        pass


class NoMicrophone:
    backend = "pw-record"

    def start(self) -> None:
        pass

    def stop(self) -> bytes:
        return b""


class NoEngine(StreamingAsrEngine):
    id = "fake-engine"
    name = "Fake engine"

    def check_availability(self) -> tuple[bool, str]:
        return True, ""

    def start_stream(self) -> None:
        pass

    def push_pcm16(self, pcm16_bytes: bytes) -> tuple[str, list[str]]:
        return "", []

    def stop_stream(self) -> tuple[str, list[str]]:
        return "", []

    def drop_stream(self) -> None:
        pass


async def main() -> None:
    daemon = DictationDaemon(injector=NoKeyboard(), registry=[NoEngine()])
    daemon._capture = NoMicrophone()
    daemon.auto_inject = False

    async def mid_dictation() -> None:
        daemon.state = "recording"
        daemon.last_text = daemon.last_raw = "Bonjour tout le monde."
        await daemon.broadcast({"event": "status", **daemon.status_payload()})
        await daemon.broadcast({"event": "partial", "text": "ceci peut encore changer"})

    async def loading() -> None:
        daemon.state = "starting"
        await daemon.broadcast({"event": "state", "state": daemon.state, "error": ""})

    asyncio.get_running_loop().add_signal_handler(signal.SIGUSR2, lambda: asyncio.create_task(loading()))
    handle = daemon.handle_request

    async def logged(req: dict) -> dict:
        print(json.dumps({"cmd": req.get("cmd")}), flush=True)  # what the widget asks, for the test
        if str(req.get("cmd", "")).startswith("install_"):
            return {"ok": True, "started": False}  # nothing is downloaded in a test
        return await handle(req)

    daemon.handle_request = logged
    asyncio.get_running_loop().add_signal_handler(signal.SIGUSR1, lambda: asyncio.create_task(mid_dictation()))
    await daemon.run()


asyncio.run(main())
