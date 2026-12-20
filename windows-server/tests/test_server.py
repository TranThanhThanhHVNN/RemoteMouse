"""Automated unit and integration tests for RemoteMouse Windows Server."""

from __future__ import annotations

import asyncio
import base64
import json
import os
import struct
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

from remotemouse_server.app import RemoteMouseApp
from remotemouse_server.config import (
    ServerConfig,
    build_pairing_uri,
    detect_network_info,
    is_private_lan_ip,
    is_tailscale_ip,
    load_or_create_config,
)
from remotemouse_server.protocol import (
    AuthRateLimiter,
    FRAME_HEADER_STRUCT,
    dispatch_input_command,
    encode_screen_frame,
    verify_token,
)
from remotemouse_server.win_input import NoopInputBackend
from remotemouse_server.ws_server import OP_TEXT, compute_accept_key


class TestConfigAndNetwork(unittest.TestCase):
    def test_token_generated_and_persisted(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            cfg_path = Path(tmp) / "config.json"
            cfg1 = load_or_create_config(cfg_path)
            self.assertTrue(len(cfg1.token) >= 16)
            cfg2 = load_or_create_config(cfg_path)
            self.assertEqual(cfg1.token, cfg2.token)
            cfg3 = load_or_create_config(cfg_path, force_new_token=True)
            self.assertNotEqual(cfg1.token, cfg3.token)

    def test_ip_classification(self) -> None:
        self.assertTrue(is_tailscale_ip("100.64.0.1"))
        self.assertTrue(is_tailscale_ip("100.115.92.44"))
        self.assertFalse(is_tailscale_ip("192.168.1.10"))
        self.assertTrue(is_private_lan_ip("192.168.1.10"))
        self.assertTrue(is_private_lan_ip("10.0.0.5"))
        self.assertFalse(is_private_lan_ip("100.64.0.1"))

        info = detect_network_info(["192.168.1.25", "100.88.12.34"])
        self.assertEqual(info["lan_ips"], ["192.168.1.25"])
        self.assertEqual(info["tailscale_ip"], "100.88.12.34")

    def test_pairing_uri(self) -> None:
        cfg = ServerConfig(server_name="MY-PC", port=8765, token="abc_123")
        uri = build_pairing_uri(cfg, lan_ip="192.168.1.10", tailscale_ip="100.70.1.2")
        self.assertTrue(uri.startswith("remotemouse://pair?"))
        self.assertIn("token=abc_123", uri)
        self.assertIn("lan=192.168.1.10", uri)
        self.assertIn("ts=100.70.1.2", uri)


class TestProtocol(unittest.TestCase):
    def test_token_and_rate_limit(self) -> None:
        self.assertTrue(verify_token("secret123", "secret123"))
        self.assertFalse(verify_token("secret124", "secret123"))
        self.assertFalse(verify_token("", "secret123"))

        limiter = AuthRateLimiter(max_attempts=3, window_seconds=60, block_seconds=120)
        self.assertFalse(limiter.is_blocked("1.2.3.4", now=10.0))
        self.assertFalse(limiter.record_failure("1.2.3.4", now=10.0))
        self.assertFalse(limiter.record_failure("1.2.3.4", now=11.0))
        self.assertTrue(limiter.record_failure("1.2.3.4", now=12.0))
        self.assertTrue(limiter.is_blocked("1.2.3.4", now=50.0))
        self.assertFalse(limiter.is_blocked("1.2.3.4", now=135.0))

    def test_frame_encoding(self) -> None:
        jpeg = b"\xff\xd8\xff\xe0test\xff\xd9"
        packet = encode_screen_frame(1280, 720, 42, jpeg)
        ftype, w, h, seq = FRAME_HEADER_STRUCT.unpack(packet[:9])
        self.assertEqual(ftype, 0x01)
        self.assertEqual(w, 1280)
        self.assertEqual(h, 720)
        self.assertEqual(seq, 42)
        self.assertEqual(packet[9:], jpeg)

    def test_dispatch_commands(self) -> None:
        backend = NoopInputBackend()
        self.assertIsNone(dispatch_input_command({"type": "mouse_move", "dx": 5.5, "dy": -3.2}, backend))
        self.assertIsNone(dispatch_input_command({"type": "mouse_click", "button": "right", "count": 1}, backend))
        self.assertIsNone(dispatch_input_command({"type": "key_text", "text": "Xin chào!"}, backend))
        self.assertIsNone(dispatch_input_command({"type": "key_press", "key": "c", "modifiers": ["ctrl"]}, backend))

        resp = dispatch_input_command({"type": "action", "name": "shutdown", "delay": 5}, backend, allow_power_actions=False)
        self.assertEqual(resp["type"], "error")

        resp_ok = dispatch_input_command({"type": "action", "name": "volume_up"}, backend, allow_power_actions=False)
        self.assertEqual(resp_ok["type"], "status")
        self.assertTrue(resp_ok["ok"])

        self.assertEqual(backend.events[0], ("mouse_move", 5.5, -3.2))
        self.assertEqual(backend.events[1], ("mouse_click", "right", 1))
        self.assertEqual(backend.events[2], ("key_text", "Xin chào!"))
        self.assertEqual(backend.events[3], ("key_press", "c", ["ctrl"]))


class TestEndToEndAsyncServer(unittest.IsolatedAsyncioTestCase):
    async def asyncSetUp(self) -> None:
        self.backend = NoopInputBackend()
        self.cfg = ServerConfig(server_name="TEST-PC", host="127.0.0.1", port=0, token="unit-test-token", mdns_enabled=False)
        self.app = RemoteMouseApp(config=self.cfg, input_backend=self.backend, enable_mdns=False)
        await self.app.start()

    async def asyncTearDown(self) -> None:
        await self.app.stop()

    @staticmethod
    def _build_masked_client_text_frame(text: str) -> bytes:
        payload = text.encode("utf-8")
        mask = os.urandom(4)
        length = len(payload)
        if length < 126:
            header = struct.pack(">BB", 0x80 | OP_TEXT, 0x80 | length)
        else:
            header = struct.pack(">BBH", 0x80 | OP_TEXT, 0x80 | 126, length)
        masked = bytes(b ^ mask[i & 3] for i, b in enumerate(payload))
        return header + mask + masked

    @staticmethod
    async def _read_server_ws_frame(reader: asyncio.StreamReader) -> tuple[int, bytes]:
        b1, b2 = await reader.readexactly(2)
        opcode = b1 & 0x0F
        length = b2 & 0x7F
        if length == 126:
            length = struct.unpack(">H", await reader.readexactly(2))[0]
        elif length == 127:
            length = struct.unpack(">Q", await reader.readexactly(8))[0]
        return opcode, await reader.readexactly(length)

    async def test_http_info_hides_token(self) -> None:
        reader, writer = await asyncio.open_connection("127.0.0.1", self.app.port)
        writer.write(b"GET /api/info HTTP/1.1\r\nHost: localhost\r\n\r\n")
        await writer.drain()
        raw = await reader.read()
        writer.close()
        await writer.wait_closed()
        body = raw.decode("utf-8").split("\r\n\r\n", 1)[1]
        data = json.loads(body)
        self.assertEqual(data["name"], "TEST-PC")
        self.assertTrue(data["auth_required"])
        self.assertNotIn("unit-test-token", body)

    async def test_ws_auth_and_commands(self) -> None:
        key = base64.b64encode(os.urandom(16)).decode("ascii")
        reader, writer = await asyncio.open_connection("127.0.0.1", self.app.port)
        req = (
            f"GET /ws HTTP/1.1\r\n"
            f"Host: 127.0.0.1:{self.app.port}\r\n"
            "Upgrade: websocket\r\n"
            "Connection: Upgrade\r\n"
            f"Sec-WebSocket-Key: {key}\r\n"
            "Sec-WebSocket-Version: 13\r\n\r\n"
        )
        writer.write(req.encode("ascii"))
        await writer.drain()
        header = (await reader.readuntil(b"\r\n\r\n")).decode("ascii")
        self.assertIn("101 Switching Protocols", header)
        self.assertIn(compute_accept_key(key), header)

        # Send auth as first frame
        writer.write(self._build_masked_client_text_frame(json.dumps({"type": "auth", "token": "unit-test-token"})))
        await writer.drain()
        op, data = await self._read_server_ws_frame(reader)
        self.assertEqual(op, OP_TEXT)
        auth_ok = json.loads(data.decode("utf-8"))
        self.assertEqual(auth_ok["type"], "auth_ok")

        # Send ping + mouse_move + key_text
        writer.write(self._build_masked_client_text_frame(json.dumps({"type": "mouse_move", "dx": 10, "dy": 20})))
        writer.write(self._build_masked_client_text_frame(json.dumps({"type": "key_text", "text": "Tiếng Việt"})))
        writer.write(self._build_masked_client_text_frame(json.dumps({"type": "ping", "t": 123.45})))
        await writer.drain()

        op, data = await self._read_server_ws_frame(reader)
        self.assertEqual(op, OP_TEXT)
        pong = json.loads(data.decode("utf-8"))
        self.assertEqual(pong["type"], "pong")
        self.assertEqual(pong["t"], 123.45)

        writer.close()
        await writer.wait_closed()

        self.assertIn(("mouse_move", 10.0, 20.0), self.backend.events)
        self.assertIn(("key_text", "Tiếng Việt"), self.backend.events)

    async def test_ws_rejects_bad_token(self) -> None:
        key = base64.b64encode(os.urandom(16)).decode("ascii")
        reader, writer = await asyncio.open_connection("127.0.0.1", self.app.port)
        req = (
            "GET /ws?token=wrong HTTP/1.1\r\n"
            f"Host: 127.0.0.1:{self.app.port}\r\n"
            "Upgrade: websocket\r\n"
            "Connection: Upgrade\r\n"
            f"Sec-WebSocket-Key: {key}\r\n"
            "Sec-WebSocket-Version: 13\r\n\r\n"
        )
        writer.write(req.encode("ascii"))
        await writer.drain()
        await reader.readuntil(b"\r\n\r\n")
        op, data = await self._read_server_ws_frame(reader)
        self.assertEqual(op, OP_TEXT)
        msg = json.loads(data.decode("utf-8"))
        self.assertEqual(msg["type"], "auth_error")
        writer.close()
        await writer.wait_closed()


if __name__ == "__main__":
    unittest.main()
