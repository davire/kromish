#!/usr/bin/env python3
"""Minimal gettext .po -> .mo compiler (used when msgfmt is not installed)."""
import ast
import os
import struct
import sys


def parse_po(path):
    entries = {}
    ctx = None
    msgid = None
    msgstr = None
    mode = None

    def flush():
        nonlocal ctx, msgid, msgstr, mode
        if msgid is not None and msgstr is not None:
            key = f"{ctx}\x04{msgid}" if ctx is not None else msgid
            entries[key] = msgstr
        ctx = msgid = msgstr = mode = None

    with open(path, "r", encoding="utf-8") as f:
        for raw in f:
            line = raw.strip()
            if not line or line.startswith("#"):
                flush()
                continue
            if line.startswith("msgctxt "):
                flush()
                ctx = ast.literal_eval(line[8:])
                mode = "ctx"
            elif line.startswith("msgid "):
                if msgid is not None:
                    flush()
                msgid = ast.literal_eval(line[6:])
                mode = "id"
            elif line.startswith("msgstr "):
                msgstr = ast.literal_eval(line[7:])
                mode = "str"
            elif line.startswith('"'):
                s = ast.literal_eval(line)
                if mode == "ctx":
                    ctx = (ctx or "") + s
                elif mode == "id":
                    msgid = (msgid or "") + s
                elif mode == "str":
                    msgstr = (msgstr or "") + s
    flush()
    return entries


def write_mo(entries, out_path):
    keys = sorted(entries.keys())
    ids = b""
    strs = b""
    offsets = []
    for k in keys:
        kb = k.encode("utf-8")
        vb = entries[k].encode("utf-8")
        offsets.append((len(ids), len(kb), len(strs), len(vb)))
        ids += kb + b"\x00"
        strs += vb + b"\x00"

    n = len(keys)
    kstart = 28
    vstart = kstart + n * 8
    dstart = vstart + n * 8
    kblocks = b"".join(struct.pack("II", kl, dstart + ko) for ko, kl, _, _ in offsets)
    vblocks = b"".join(struct.pack("II", vl, dstart + len(ids) + vo) for _, _, vo, vl in offsets)
    header = struct.pack("Iiiiiii", 0x950412DE, 0, n, kstart, vstart, 0, 0)

    os.makedirs(os.path.dirname(out_path), exist_ok=True)
    with open(out_path, "wb") as f:
        f.write(header + kblocks + vblocks + ids + strs)


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit(f"Usage: {sys.argv[0]} <input.po> <output.mo>")
    write_mo(parse_po(sys.argv[1]), sys.argv[2])
