"""Minimal stdlib RFC 6455 WebSocket client for localhost ASR servers."""

from __future__ import annotations

import base64
import hashlib
import os
import select
import socket
import struct
import time


_WS_MAGIC = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"


def _recv_exact(sock: socket.socket, n: int) -> bytes:
    chunks = bytearray()
    while len(chunks) < n:
        part = sock.recv(n - len(chunks))
        if not part:
            raise ConnectionError("WebSocket closed unexpectedly")
        chunks.extend(part)
    return bytes(chunks)


def _xor_mask(data: bytes, mask_key: bytes) -> bytes:
    """XOR bytes with a 4-byte repeating mask using integer arithmetic (stdlib, fast)."""
    length = len(data)
    if length == 0:
        return b""
    repeated = (mask_key * ((length + 3) // 4))[:length]
    val = int.from_bytes(data, "big") ^ int.from_bytes(repeated, "big")
    return val.to_bytes(length, "big")


def _send_frame(sock: socket.socket, opcode: int, payload: bytes) -> None:
    mask_key = os.urandom(4)
    header = bytearray([0x80 | (opcode & 0x0F)])
    length = len(payload)
    if length < 126:
        header.append(0x80 | length)
    elif length < 65536:
        header.append(0x80 | 126)
        header.extend(struct.pack("!H", length))
    else:
        header.append(0x80 | 127)
        header.extend(struct.pack("!Q", length))
    header.extend(mask_key)
    masked = _xor_mask(payload, mask_key)
    sock.sendall(bytes(header) + masked)


def _recv_frame(sock: socket.socket) -> tuple[int, bytes]:
    b0, b1 = _recv_exact(sock, 2)
    opcode = b0 & 0x0F
    masked = bool(b1 & 0x80)
    length = b1 & 0x7F
    if length == 126:
        length = struct.unpack("!H", _recv_exact(sock, 2))[0]
    elif length == 127:
        length = struct.unpack("!Q", _recv_exact(sock, 8))[0]
    mask_key = _recv_exact(sock, 4) if masked else b""
    data = _recv_exact(sock, length) if length > 0 else b""
    if masked:
        data = _xor_mask(data, mask_key)
    return opcode, data


def ws_round_trip(
    host: str,
    port: int,
    binary_payload: bytes,
    done_text: str = "Done",
    timeout: float = 30.0,
) -> str:
    """Connect to ws://host:port/, send one binary message, read text reply, close."""
    with socket.create_connection((host, port), timeout=timeout) as sock:
        sock.settimeout(timeout)
        key = base64.b64encode(os.urandom(16)).decode("ascii")
        expected_accept = base64.b64encode(
            hashlib.sha1((key + _WS_MAGIC).encode("ascii")).digest()
        ).decode("ascii")

        handshake = (
            f"GET / HTTP/1.1\r\n"
            f"Host: {host}:{port}\r\n"
            f"Upgrade: websocket\r\n"
            f"Connection: Upgrade\r\n"
            f"Sec-WebSocket-Key: {key}\r\n"
            f"Sec-WebSocket-Version: 13\r\n\r\n"
        )
        sock.sendall(handshake.encode("ascii"))

        resp = b""
        while b"\r\n\r\n" not in resp:
            chunk = sock.recv(4096)
            if not chunk:
                raise ConnectionError("WebSocket handshake failed: empty response")
            resp += chunk
            if len(resp) > 16384:
                raise ConnectionError("WebSocket handshake response too large")

        header_text = resp.split(b"\r\n\r\n", 1)[0].decode("latin-1")
        if " 101 " not in header_text.splitlines()[0]:
            raise ConnectionError(f"WebSocket handshake rejected: {header_text.splitlines()[0]}")
        if expected_accept.lower() not in header_text.lower():
            raise ConnectionError("Invalid Sec-WebSocket-Accept header")

        # Send binary payload (opcode 2)
        _send_frame(sock, 2, binary_payload)

        reply_text = ""
        while True:
            opcode, data = _recv_frame(sock)
            if opcode == 1:  # text
                reply_text = data.decode("utf-8", errors="replace").strip()
                break
            if opcode == 9:  # ping -> pong
                _send_frame(sock, 10, data)
            elif opcode == 8:  # close
                break

        try:
            _send_frame(sock, 1, done_text.encode("utf-8"))
            _send_frame(sock, 8, b"")
        except OSError:
            pass
        return reply_text


class OnlineWsSession:
    """Bidirectional RFC 6455 WebSocket session for localhost streaming ASR servers."""

    def __init__(
        self,
        host: str,
        port: int,
        path: str = "/",
        extra_headers: dict[str, str] | None = None,
        timeout: float = 10.0,
    ) -> None:
        self.sock = socket.create_connection((host, port), timeout=timeout)
        self.sock.settimeout(timeout)
        key = base64.b64encode(os.urandom(16)).decode("ascii")
        expected_accept = base64.b64encode(
            hashlib.sha1((key + _WS_MAGIC).encode("ascii")).digest()
        ).decode("ascii")
        extra_lines = "".join(f"{k}: {v}\r\n" for k, v in (extra_headers or {}).items())
        handshake = (
            f"GET {path} HTTP/1.1\r\n"
            f"Host: {host}:{port}\r\n"
            f"Upgrade: websocket\r\n"
            f"Connection: Upgrade\r\n"
            f"Sec-WebSocket-Key: {key}\r\n"
            f"Sec-WebSocket-Version: 13\r\n"
            f"{extra_lines}\r\n"
        )
        self.sock.sendall(handshake.encode("ascii"))
        resp = b""
        while b"\r\n\r\n" not in resp:
            chunk = self.sock.recv(4096)
            if not chunk:
                self.close()
                raise ConnectionError("WebSocket handshake failed: empty response")
            resp += chunk
            if len(resp) > 16384:
                self.close()
                raise ConnectionError("WebSocket handshake response too large")
        header_text = resp.split(b"\r\n\r\n", 1)[0].decode("latin-1")
        if " 101 " not in header_text.splitlines()[0]:
            self.close()
            raise ConnectionError(f"WebSocket handshake rejected: {header_text.splitlines()[0]}")
        if expected_accept.lower() not in header_text.lower():
            self.close()
            raise ConnectionError("Invalid Sec-WebSocket-Accept header")
        self._closed = False
        # A server that stops reading must not hold the audio thread for long: the caller
        # takes the error for a lost engine and recovers.
        self.sock.settimeout(self.IO_TIMEOUT_S)

    IO_TIMEOUT_S = 2.0

    @property
    def closed(self) -> bool:
        return self._closed

    def send_binary(self, payload: bytes) -> None:
        """Send one binary message. Raises once the server is gone, never drops audio in silence."""
        if self._closed:
            raise ConnectionError("The speech engine closed the connection")
        try:
            _send_frame(self.sock, 2, payload)
        except OSError:
            self._closed = True
            raise

    def poll_until(self, is_last, timeout_s: float) -> list[tuple[int, bytes]]:
        """Collect frames until ``is_last(opcode, data)``, the end of the connection or the timeout."""
        frames: list[tuple[int, bytes]] = []
        deadline = time.monotonic() + timeout_s
        while not self._closed:
            remaining = deadline - time.monotonic()
            if remaining <= 0:
                break
            batch = self.poll_frames(wait_s=remaining)
            frames.extend(batch)
            if any(is_last(opcode, data) for opcode, data in batch):
                break
        return frames

    def poll_frames(self, wait_s: float = 0.0) -> list[tuple[int, bytes]]:
        if self._closed:
            return []
        frames: list[tuple[int, bytes]] = []
        deadline = wait_s
        while True:
            readable, _, _ = select.select([self.sock], [], [], deadline)
            if not readable:
                break
            deadline = 0.0
            try:
                opcode, data = _recv_frame(self.sock)
            except (ConnectionError, OSError):
                self._closed = True
                break
            if opcode in (1, 2):
                frames.append((opcode, data))
            elif opcode == 9:
                try:
                    _send_frame(self.sock, 10, data)
                except OSError:
                    self._closed = True
                    break
            elif opcode == 8:
                self._closed = True
                break
        return frames

    def poll_texts(self, wait_s: float = 0.0) -> list[str]:
        return [
            data.decode("utf-8", errors="replace")
            for opcode, data in self.poll_frames(wait_s=wait_s)
            if opcode == 1
        ]

    def finish(self, done_text: str = "Done", drain_s: float = 3.0) -> list[str]:
        """Tell the server the audio is over and collect what it still has to say.

        The server answers with its last results, then with "Done!" (observed with sherpa-onnx
        1.12): waiting for that, rather than for a fixed time, keeps the end of the sentence,
        and that word must not be taken for dictated text.
        """
        if self._closed:
            return []
        try:
            _send_frame(self.sock, 1, done_text.encode("utf-8"))
        except OSError:
            self.close()
            return []

        def is_done(opcode: int, data: bytes) -> bool:
            return opcode == 1 and data.strip().rstrip(b"!") == done_text.encode("utf-8")

        frames = self.poll_until(is_done, drain_s)
        self.close()
        return [data.decode("utf-8", errors="replace") for opcode, data in frames if opcode == 1 and not is_done(opcode, data)]

    def close(self) -> None:
        if not self._closed:
            self._closed = True
            try:
                _send_frame(self.sock, 8, b"")
            except OSError:
                pass
            try:
                self.sock.close()
            except OSError:
                pass
