"""Minimal stdlib MessagePack codec for Kyutai moshi-server /api/asr-streaming."""

from __future__ import annotations

import struct
from typing import Any


def pack_audio_message(pcm_floats: list[float]) -> bytes:
    """Encode {"type": "Audio", "pcm": [...]} as MessagePack."""
    out = bytearray()
    out.append(0x82)  # fixmap of 2 entries
    # "type": "Audio"
    out.extend(b"\xa4type\xa5Audio")
    # "pcm": float32 array
    out.extend(b"\xa3pcm")
    n = len(pcm_floats)
    if n < 16:
        out.append(0x90 | n)
    elif n < 65536:
        out.append(0xDC)
        out.extend(struct.pack("!H", n))
    else:
        out.append(0xDD)
        out.extend(struct.pack("!I", n))
    for v in pcm_floats:
        out.append(0xCA)  # float32
        out.extend(struct.pack("!f", v))
    return bytes(out)


def pack_marker_message(marker_id: int = 0) -> bytes:
    """Encode {"type": "Marker", "id": n}: the server sends it back once all audio before it is transcribed."""
    if not 0 <= marker_id < 128:
        raise ValueError("marker id must fit a positive fixint")
    return b"\x82\xa4type\xa6Marker\xa2id" + bytes([marker_id])


def _unpack_one(buf: bytes, pos: int) -> tuple[Any, int]:
    b = buf[pos]
    pos += 1
    if b <= 0x7F:
        return b, pos
    if b >= 0xE0:
        return b - 0x100, pos
    if 0x80 <= b <= 0x8F:
        return _unpack_map(buf, pos, b & 0x0F)
    if 0x90 <= b <= 0x9F:
        return _unpack_array(buf, pos, b & 0x0F)
    if 0xA0 <= b <= 0xBF:
        n = b & 0x1F
        return buf[pos : pos + n].decode("utf-8", errors="replace"), pos + n
    if b == 0xC0:
        return None, pos
    if b == 0xC2:
        return False, pos
    if b == 0xC3:
        return True, pos
    if b == 0xCA:
        return struct.unpack_from("!f", buf, pos)[0], pos + 4
    if b == 0xCB:
        return struct.unpack_from("!d", buf, pos)[0], pos + 8
    if b == 0xCC:
        return buf[pos], pos + 1
    if b == 0xCD:
        return struct.unpack_from("!H", buf, pos)[0], pos + 2
    if b == 0xCE:
        return struct.unpack_from("!I", buf, pos)[0], pos + 4
    if b == 0xCF:
        return struct.unpack_from("!Q", buf, pos)[0], pos + 8
    if b == 0xD0:
        return struct.unpack_from("!b", buf, pos)[0], pos + 1
    if b == 0xD1:
        return struct.unpack_from("!h", buf, pos)[0], pos + 2
    if b == 0xD2:
        return struct.unpack_from("!i", buf, pos)[0], pos + 4
    if b == 0xD3:
        return struct.unpack_from("!q", buf, pos)[0], pos + 8
    if b == 0xD9:
        n = buf[pos]
        pos += 1
        return buf[pos : pos + n].decode("utf-8", errors="replace"), pos + n
    if b == 0xDA:
        n = struct.unpack_from("!H", buf, pos)[0]
        pos += 2
        return buf[pos : pos + n].decode("utf-8", errors="replace"), pos + n
    if b == 0xDB:
        n = struct.unpack_from("!I", buf, pos)[0]
        pos += 4
        return buf[pos : pos + n].decode("utf-8", errors="replace"), pos + n
    if b == 0xDC:
        n = struct.unpack_from("!H", buf, pos)[0]
        pos += 2
        return _unpack_array(buf, pos, n)
    if b == 0xDD:
        n = struct.unpack_from("!I", buf, pos)[0]
        pos += 4
        return _unpack_array(buf, pos, n)
    if b == 0xDE:
        n = struct.unpack_from("!H", buf, pos)[0]
        pos += 2
        return _unpack_map(buf, pos, n)
    if b == 0xDF:
        n = struct.unpack_from("!I", buf, pos)[0]
        pos += 4
        return _unpack_map(buf, pos, n)
    if b == 0xC4:
        n = buf[pos]
        pos += 1
        return buf[pos : pos + n], pos + n
    if b == 0xC5:
        n = struct.unpack_from("!H", buf, pos)[0]
        pos += 2
        return buf[pos : pos + n], pos + n
    raise ValueError(f"Unsupported msgpack tag: 0x{b:02x}")


def _unpack_array(buf: bytes, pos: int, n: int) -> tuple[list[Any], int]:
    arr = []
    for _ in range(n):
        val, pos = _unpack_one(buf, pos)
        arr.append(val)
    return arr, pos


def _unpack_map(buf: bytes, pos: int, n: int) -> tuple[dict[Any, Any], int]:
    m: dict[Any, Any] = {}
    for _ in range(n):
        k, pos = _unpack_one(buf, pos)
        v, pos = _unpack_one(buf, pos)
        m[k] = v
    return m, pos


def unpack_message(buf: bytes) -> Any:
    val, _ = _unpack_one(buf, 0)
    return val
