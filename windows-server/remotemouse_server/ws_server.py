"""Minimal, zero-dependency RFC 6455 WebSocket + HTTP server built on asyncio."""

from __future__ import annotations

import asyncio
import base64
import hashlib
import json
import struct
import urllib.parse
from dataclasses import dataclass
from typing import Awaitable, Callable, Dict, Optional, Tuple

WS_GUID = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"

OP_CONT = 0x0
OP_TEXT = 0x1
OP_BINARY = 0x2
OP_CLOSE = 0x8
OP_PING = 0x9
OP_PONG = 0xA


class WebSocketClosed(Exception):
    """Raised when the remote peer closes the WebSocket connection."""


@dataclass
class HttpRequest:
    method: str
    raw_path: str
    path: str
    query: Dict[str, list[str]]
    headers: Dict[str, str]
    client_ip: str


class WebSocketConnection:
    """Async WebSocket connection wrapping asyncio StreamReader/StreamWriter."""

    def __init__(
        self,
        reader: asyncio.StreamReader,
        writer: asyncio.StreamWriter,
        client_ip: str,
        max_frame_size: int = 2 * 1024 * 1024,
    ) -> None:
        self._reader = reader
        self._writer = writer
        self.client_ip = client_ip
        self.max_frame_size = max_frame_size
        self._write_lock = asyncio.Lock()
        self.closed = False

    async def recv(self) -> Tuple[int, bytes]:
        """Receive one complete WebSocket message (handling fragmentation & pings)."""
        fragments: list[bytes] = []
        message_opcode: Optional[int] = None

        while True:
            opcode, fin, payload = await self._read_frame()
            if opcode == OP_CLOSE:
                self.closed = True
                code = 1000
                if len(payload) >= 2:
                    code = struct.unpack(">H", payload[:2])[0]
                try:
                    await self.close(code)
                except OSError:
                    pass
                raise WebSocketClosed(f"Peer closed ({code})")
            if opcode == OP_PING:
                await self._send_frame(OP_PONG, payload[:125])
                continue
            if opcode == OP_PONG:
                continue

            if opcode in (OP_TEXT, OP_BINARY):
                message_opcode = opcode
                fragments = [payload]
            elif opcode == OP_CONT and message_opcode is not None:
                fragments.append(payload)
            else:
                continue

            if sum(len(x) for x in fragments) > self.max_frame_size:
                await self.close(1009, "Message too big")
                raise WebSocketClosed("Message too big")

            if fin and message_opcode is not None:
                return message_opcode, b"".join(fragments)

    async def _read_frame(self) -> Tuple[int, bool, bytes]:
        try:
            header = await self._reader.readexactly(2)
        except (asyncio.IncompleteReadError, ConnectionError, OSError) as exc:
            self.closed = True
            raise WebSocketClosed(str(exc)) from exc

        b1, b2 = header[0], header[1]
        fin = bool(b1 & 0x80)
        opcode = b1 & 0x0F
        masked = bool(b2 & 0x80)
        length = b2 & 0x7F

        try:
            if length == 126:
                length = struct.unpack(">H", await self._reader.readexactly(2))[0]
            elif length == 127:
                length = struct.unpack(">Q", await self._reader.readexactly(8))[0]

            if length > self.max_frame_size:
                await self.close(1009, "Frame too big")
                raise WebSocketClosed("Frame too big")

            mask_key = await self._reader.readexactly(4) if masked else b""
            payload = await self._reader.readexactly(length) if length else b""
        except (asyncio.IncompleteReadError, ConnectionError, OSError) as exc:
            self.closed = True
            raise WebSocketClosed(str(exc)) from exc

        if masked and payload:
            # Fast XOR unmasking using bytes translation / bytearray.
            unmasked = bytearray(payload)
            for i in range(len(unmasked)):
                unmasked[i] ^= mask_key[i & 3]
            payload = bytes(unmasked)

        return opcode, fin, payload

    async def _send_frame(self, opcode: int, payload: bytes) -> None:
        if self.closed:
            raise WebSocketClosed("Connection already closed")

        first = 0x80 | (opcode & 0x0F)
        length = len(payload)
        if length < 126:
            header = struct.pack(">BB", first, length)
        elif length < 65536:
            header = struct.pack(">BBH", first, 126, length)
        else:
            header = struct.pack(">BBQ", first, 127, length)

        async with self._write_lock:
            if self.closed:
                raise WebSocketClosed("Connection already closed")
            try:
                self._writer.write(header + payload)
                await self._writer.drain()
            except (ConnectionError, OSError) as exc:
                self.closed = True
                raise WebSocketClosed(str(exc)) from exc

    async def send_text(self, text: str) -> None:
        await self._send_frame(OP_TEXT, text.encode("utf-8"))

    async def send_json(self, data: dict) -> None:
        await self.send_text(json.dumps(data, separators=(",", ":"), ensure_ascii=False))

    async def send_bytes(self, data: bytes) -> None:
        await self._send_frame(OP_BINARY, data)

    async def close(self, code: int = 1000, reason: str = "") -> None:
        if self.closed:
            return
        payload = struct.pack(">H", code) + reason.encode("utf-8")[:123]
        try:
            await self._send_frame(OP_CLOSE, payload)
        except WebSocketClosed:
            pass
        finally:
            self.closed = True
            self._writer.close()
            try:
                await self._writer.wait_closed()
            except (OSError, ConnectionError):
                pass


def build_http_response(
    status_code: int,
    reason: str,
    body: bytes = b"",
    content_type: str = "application/json; charset=utf-8",
    extra_headers: Optional[Dict[str, str]] = None,
) -> bytes:
    lines = [
        f"HTTP/1.1 {status_code} {reason}",
        f"Content-Type: {content_type}",
        f"Content-Length: {len(body)}",
        "Connection: close",
        "Access-Control-Allow-Origin: *",
    ]
    if extra_headers:
        for k, v in extra_headers.items():
            lines.append(f"{k}: {v}")
    return ("\r\n".join(lines) + "\r\n\r\n").encode("ascii") + body


def compute_accept_key(sec_websocket_key: str) -> str:
    digest = hashlib.sha1((sec_websocket_key.strip() + WS_GUID).encode("ascii")).digest()
    return base64.b64encode(digest).decode("ascii")


HttpHandler = Callable[[HttpRequest], Awaitable[Tuple[int, str, dict]]]
WsHandler = Callable[[WebSocketConnection, HttpRequest], Awaitable[None]]


class AsyncHttpWsServer:
    """Combined HTTP JSON + WebSocket server on a single TCP port."""

    def __init__(
        self,
        host: str,
        port: int,
        http_handler: HttpHandler,
        ws_handler: WsHandler,
        ws_path: str = "/ws",
    ) -> None:
        self.host = host
        self.port = port
        self.http_handler = http_handler
        self.ws_handler = ws_handler
        self.ws_path = ws_path
        self._server: Optional[asyncio.AbstractServer] = None
        self._active_tasks: set[asyncio.Task] = set()

    @property
    def actual_port(self) -> int:
        if not self._server or not self._server.sockets:
            return self.port
        return self._server.sockets[0].getsockname()[1]

    async def start(self) -> None:
        self._server = await asyncio.start_server(self._on_connect, self.host, self.port)

    def _on_connect(self, reader: asyncio.StreamReader, writer: asyncio.StreamWriter) -> None:
        task = asyncio.create_task(self._handle_client(reader, writer))
        self._active_tasks.add(task)
        task.add_done_callback(self._active_tasks.discard)

    async def stop(self) -> None:
        if self._server:
            self._server.close()
            for task in list(self._active_tasks):
                task.cancel()
            if self._active_tasks:
                await asyncio.gather(*list(self._active_tasks), return_exceptions=True)
            if hasattr(self._server, "close_clients"):
                self._server.close_clients()
            try:
                await asyncio.wait_for(self._server.wait_closed(), timeout=2.0)
            except asyncio.TimeoutError:
                pass
            self._server = None

    async def _handle_client(self, reader: asyncio.StreamReader, writer: asyncio.StreamWriter) -> None:
        peer = writer.get_extra_info("peername")
        client_ip = peer[0] if isinstance(peer, tuple) and peer else "unknown"
        sock = writer.get_extra_info("socket")
        if sock is not None:
            try:
                import socket

                sock.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
            except OSError:
                pass

        try:
            raw_header = await asyncio.wait_for(reader.readuntil(b"\r\n\r\n"), timeout=10.0)
        except (asyncio.TimeoutError, asyncio.IncompleteReadError, asyncio.LimitOverrunError, OSError):
            writer.close()
            return

        header_text = raw_header.decode("latin-1", errors="replace")
        lines = header_text.split("\r\n")
        if not lines:
            writer.close()
            return

        parts = lines[0].split(" ")
        if len(parts) < 2:
            writer.write(build_http_response(400, "Bad Request", b'{"error":"bad request"}'))
            await writer.drain()
            writer.close()
            return

        method, raw_path = parts[0].upper(), parts[1]
        parsed = urllib.parse.urlsplit(raw_path)
        headers: Dict[str, str] = {}
        for line in lines[1:]:
            if ":" in line:
                k, v = line.split(":", 1)
                headers[k.strip().lower()] = v.strip()

        req = HttpRequest(
            method=method,
            raw_path=raw_path,
            path=parsed.path or "/",
            query=urllib.parse.parse_qs(parsed.query),
            headers=headers,
            client_ip=client_ip,
        )

        # WebSocket upgrade detection
        upgrade = headers.get("upgrade", "").lower()
        ws_key = headers.get("sec-websocket-key")
        if method == "GET" and req.path == self.ws_path and upgrade == "websocket" and ws_key:
            accept = compute_accept_key(ws_key)
            response = (
                "HTTP/1.1 101 Switching Protocols\r\n"
                "Upgrade: websocket\r\n"
                "Connection: Upgrade\r\n"
                f"Sec-WebSocket-Accept: {accept}\r\n"
                "\r\n"
            ).encode("ascii")
            writer.write(response)
            await writer.drain()
            ws = WebSocketConnection(reader, writer, client_ip)
            try:
                await self.ws_handler(ws, req)
            finally:
                if not ws.closed:
                    await ws.close()
            return

        # Plain HTTP request handling
        try:
            status_code, reason, payload = await self.http_handler(req)
        except Exception as exc:  # pragma: no cover - defensive error guard
            status_code, reason, payload = 500, "Internal Server Error", {"error": str(exc)}

        body = json.dumps(payload, ensure_ascii=False).encode("utf-8")
        writer.write(build_http_response(status_code, reason, body))
        try:
            await writer.drain()
        except OSError:
            pass
        writer.close()
        try:
            await writer.wait_closed()
        except OSError:
            pass
