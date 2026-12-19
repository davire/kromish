#!/usr/bin/env python3
"""The side of the dictation daemon that speaks to kromish-input-method, with nothing real behind it.

When the input method says that a text field has the keyboard, it dictates there: words still
changing (shown as text being composed, then replaced), then the final sentence, written.
Every message received is logged on stdout.
"""

import asyncio
import json
import os
import sys

SOCKET = os.path.join(os.environ["XDG_RUNTIME_DIR"], "kromish-dictation.sock")


async def send(writer: asyncio.StreamWriter, payload: dict) -> None:
    writer.write((json.dumps(payload, ensure_ascii=False) + "\n").encode())
    await writer.drain()


async def dictate(writer: asyncio.StreamWriter) -> None:
    """A sentence, as the engine gives it: two drafts, then the corrected final text."""
    await send(writer, {"event": "im_preedit", "text": "bonjour tout"})
    await asyncio.sleep(1.5)
    await send(writer, {"event": "im_preedit", "text": "bonjour tout le monde"})
    await asyncio.sleep(1.5)
    print("PREEDIT_DONE", flush=True)
    await asyncio.sleep(1.5)
    await send(writer, {"event": "im_commit", "text": "Bonjour, tout le monde."})
    await send(writer, {"event": "im_preedit", "text": ""})
    print("COMMIT_DONE", flush=True)


async def client(reader: asyncio.StreamReader, writer: asyncio.StreamWriter) -> None:
    dictated = False
    while line := await reader.readline():
        message = json.loads(line)
        print("RECEIVED", json.dumps(message), flush=True)
        if message.get("cmd") == "input_method" and message.get("active") and not dictated:
            dictated = True
            asyncio.create_task(dictate(writer))


async def main() -> None:
    server = await asyncio.start_unix_server(client, path=SOCKET)
    async with server:
        await server.serve_forever()


if __name__ == "__main__":
    try:
        asyncio.run(main())
    except KeyboardInterrupt:
        sys.exit(0)
