"""Main application orchestrator for RemoteMouse Windows 11 Server."""

from __future__ import annotations

import asyncio
import json
import logging
import socket
import time
from pathlib import Path
from typing import Dict, Optional, Set, Tuple

from . import __version__
from .config import (
    DEFAULT_CONFIG_PATH,
    ServerConfig,
    build_pairing_uri,
    detect_network_info,
    load_or_create_config,
)
from .mdns import MdnsAdvertiser
from .protocol import (
    AuthRateLimiter,
    dispatch_input_command,
    encode_screen_frame,
    verify_token,
)
from .screen_capture import ScreenCapturer
from .win_input import create_input_backend
from .ws_server import AsyncHttpWsServer, HttpRequest, OP_TEXT, WebSocketClosed, WebSocketConnection

logger = logging.getLogger("remotemouse")


class StreamState:
    def __init__(self, cfg: ServerConfig) -> None:
        self.active: bool = False
        self.monitor: int = 0
        self.fps: int = cfg.default_fps
        self.quality: int = cfg.default_quality
        self.scale: float = cfg.default_scale
        self.seq: int = 0


class RemoteMouseApp:
    def __init__(
        self,
        config: Optional[ServerConfig] = None,
        config_path: Optional[Path] = None,
        input_backend=None,
        screen_capturer: Optional[ScreenCapturer] = None,
        enable_mdns: Optional[bool] = None,
    ) -> None:
        self.config_path = Path(config_path) if config_path else DEFAULT_CONFIG_PATH
        self.config = config.normalized() if config else load_or_create_config(self.config_path)
        self.input_backend = input_backend if input_backend is not None else create_input_backend()
        self.screen = screen_capturer if screen_capturer is not None else ScreenCapturer()
        self.rate_limiter = AuthRateLimiter(
            max_attempts=self.config.auth_max_attempts,
            window_seconds=self.config.auth_window_seconds,
            block_seconds=self.config.auth_block_seconds,
        )
        self.net_info = detect_network_info()
        self._enable_mdns = self.config.mdns_enabled if enable_mdns is None else enable_mdns
        self._mdns: Optional[MdnsAdvertiser] = None
        self._clients: Set[WebSocketConnection] = set()
        self._server = AsyncHttpWsServer(
            host=self.config.host,
            port=self.config.port,
            http_handler=self._handle_http,
            ws_handler=self._handle_ws,
            ws_path="/ws",
        )
        self._loop: Optional[asyncio.AbstractEventLoop] = None
        self._stop_event: Optional[asyncio.Event] = None

    @property
    def port(self) -> int:
        return self._server.actual_port

    @property
    def pairing_uri(self) -> str:
        lan_ip = self.net_info["lan_ips"][0] if self.net_info["lan_ips"] else None
        return build_pairing_uri(self.config, lan_ip=lan_ip, tailscale_ip=self.net_info["tailscale_ip"])

    @property
    def client_count(self) -> int:
        return len(self._clients)

    def _public_info(self) -> dict:
        net = detect_network_info()
        self.net_info = net
        return {
            "name": self.config.server_name,
            "hostname": socket.gethostname(),
            "version": __version__,
            "port": self.port,
            "os": "windows",
            "lan_ips": net["lan_ips"],
            "tailscale_ip": net["tailscale_ip"],
            "auth_required": True,
            "screen_available": bool(self.config.screen_stream_enabled and self.screen.available),
            "jpeg_encoder": self.screen.encoder_name,
            "power_actions_enabled": self.config.allow_power_actions,
        }

    async def _handle_http(self, req: HttpRequest) -> Tuple[int, str, dict]:
        if req.method == "GET" and req.path == "/api/health":
            return 200, "OK", {"status": "ok", "name": self.config.server_name, "version": __version__}
        if req.method == "GET" and req.path == "/api/info":
            # Never expose secret token over HTTP!
            return 200, "OK", self._public_info()
        return 404, "Not Found", {"error": "Not found"}

    @staticmethod
    def _extract_handshake_token(req: HttpRequest) -> Optional[str]:
        tokens = req.query.get("token")
        if tokens and tokens[0]:
            return tokens[0].strip()
        auth_header = req.headers.get("authorization", "")
        if auth_header.lower().startswith("bearer "):
            return auth_header[7:].strip()
        return None

    async def _authenticate(self, ws: WebSocketConnection, req: HttpRequest) -> bool:
        ip = ws.client_ip
        if self.rate_limiter.is_blocked(ip):
            wait_s = self.rate_limiter.remaining_block_seconds(ip)
            await ws.send_json({"type": "auth_error", "message": f"Quá nhiều lần sai Token. Thử lại sau {wait_s}s."})
            await ws.close(4003, "Too many failed attempts")
            return False

        token = self._extract_handshake_token(req)
        if token is not None:
            if verify_token(token, self.config.token):
                self.rate_limiter.record_success(ip)
                return True
            blocked = self.rate_limiter.record_failure(ip)
            logger.warning("Sai Token từ %s (blocked=%s)", ip, blocked)
            await ws.send_json({"type": "auth_error", "message": "Token không hợp lệ"})
            await ws.close(4001, "Invalid token")
            return False

        # Wait up to 5 seconds for first-frame {"type":"auth","token":"..."}
        try:
            opcode, payload = await asyncio.wait_for(ws.recv(), timeout=5.0)
        except asyncio.TimeoutError:
            await ws.send_json({"type": "auth_error", "message": "Hết thời gian xác thực"})
            await ws.close(4001, "Auth timeout")
            return False

        if opcode != OP_TEXT:
            await ws.send_json({"type": "auth_error", "message": "Cần gửi thông điệp xác thực JSON"})
            await ws.close(4001, "Auth required")
            return False

        try:
            msg = json.loads(payload.decode("utf-8"))
        except (UnicodeDecodeError, json.JSONDecodeError):
            await ws.send_json({"type": "auth_error", "message": "JSON không hợp lệ"})
            await ws.close(4001, "Invalid auth payload")
            return False

        if isinstance(msg, dict) and msg.get("type") == "auth" and verify_token(msg.get("token"), self.config.token):
            self.rate_limiter.record_success(ip)
            return True

        blocked = self.rate_limiter.record_failure(ip)
        logger.warning("Xác thực frame đầu thất bại từ %s (blocked=%s)", ip, blocked)
        await ws.send_json({"type": "auth_error", "message": "Token không hợp lệ"})
        await ws.close(4001, "Invalid token")
        return False

    async def _stream_loop(self, ws: WebSocketConnection, state: StreamState) -> None:
        loop = asyncio.get_running_loop()
        while not ws.closed:
            if not state.active or not self.config.screen_stream_enabled or not self.screen.available:
                await asyncio.sleep(0.1)
                continue

            started = time.monotonic()
            try:
                frame = await loop.run_in_executor(
                    None,
                    self.screen.capture_jpeg,
                    state.monitor,
                    state.scale,
                    state.quality,
                )
            except Exception as exc:
                logger.debug("Screen capture error: %s", exc)
                await asyncio.sleep(0.3)
                continue

            if frame is not None and state.active and not ws.closed:
                width, height, jpeg_bytes = frame
                state.seq += 1
                packet = encode_screen_frame(width, height, state.seq, jpeg_bytes)
                try:
                    await ws.send_bytes(packet)
                except WebSocketClosed:
                    break

            target_interval = 1.0 / max(1, min(self.config.max_fps, state.fps))
            elapsed = time.monotonic() - started
            await asyncio.sleep(max(0.005, target_interval - elapsed))

    def _update_stream_state(self, state: StreamState, msg: Dict) -> None:
        if "monitor" in msg:
            try:
                state.monitor = max(0, int(msg["monitor"]))
            except (TypeError, ValueError):
                pass
        if "fps" in msg:
            try:
                state.fps = max(1, min(self.config.max_fps, int(msg["fps"])))
            except (TypeError, ValueError):
                pass
        if "quality" in msg:
            try:
                state.quality = max(20, min(95, int(msg["quality"])))
            except (TypeError, ValueError):
                pass
        if "scale" in msg:
            try:
                state.scale = max(0.25, min(1.0, float(msg["scale"])))
            except (TypeError, ValueError):
                pass

    async def _handle_ws(self, ws: WebSocketConnection, req: HttpRequest) -> None:
        try:
            authed = await self._authenticate(ws, req)
            if not authed:
                return

            self._clients.add(ws)
            logger.info("Thiết bị iOS đã kết nối: %s (đang kết nối: %d)", ws.client_ip, len(self._clients))
            monitors = self.screen.list_monitors()
            await ws.send_json(
                {
                    "type": "auth_ok",
                    "server_name": self.config.server_name,
                    "version": __version__,
                    "monitors": monitors,
                    "screen_available": bool(self.config.screen_stream_enabled and self.screen.available),
                    "jpeg_encoder": self.screen.encoder_name,
                    "power_actions_enabled": self.config.allow_power_actions,
                }
            )

            stream_state = StreamState(self.config)
            stream_task = asyncio.create_task(self._stream_loop(ws, stream_state))
            try:
                while True:
                    opcode, payload = await ws.recv()
                    if opcode != OP_TEXT:
                        continue
                    try:
                        msg = json.loads(payload.decode("utf-8"))
                    except (UnicodeDecodeError, json.JSONDecodeError):
                        await ws.send_json({"type": "error", "message": "Invalid JSON message"})
                        continue
                    if not isinstance(msg, dict):
                        continue

                    mtype = msg.get("type")
                    if mtype == "list_monitors":
                        await ws.send_json({"type": "monitors", "monitors": self.screen.list_monitors()})
                        continue
                    if mtype == "stream_start":
                        self._update_stream_state(stream_state, msg)
                        stream_state.active = True
                        if not (self.config.screen_stream_enabled and self.screen.available):
                            await ws.send_json(
                                {
                                    "type": "error",
                                    "message": "Chưa cài mss/Pillow trên Windows server để truyền màn hình.",
                                }
                            )
                        continue
                    if mtype == "stream_config":
                        self._update_stream_state(stream_state, msg)
                        continue
                    if mtype == "stream_stop":
                        stream_state.active = False
                        continue

                    response = dispatch_input_command(
                        msg,
                        self.input_backend,
                        allow_power_actions=self.config.allow_power_actions,
                        get_monitor_rect=self.screen.get_monitor_rect,
                    )
                    if response is not None:
                        await ws.send_json(response)
            finally:
                stream_state.active = False
                stream_task.cancel()
                try:
                    await stream_task
                except (asyncio.CancelledError, WebSocketClosed):
                    pass
        except WebSocketClosed:
            pass
        finally:
            self._clients.discard(ws)
            logger.info("Đã ngắt kết nối: %s (còn lại: %d)", ws.client_ip, len(self._clients))

    async def start(self) -> None:
        self._loop = asyncio.get_running_loop()
        self._stop_event = asyncio.Event()
        await self._server.start()
        self.net_info = detect_network_info()
        if self._enable_mdns:
            self._mdns = MdnsAdvertiser(
                server_name=self.config.server_name,
                port=self.port,
                lan_ips=self.net_info["lan_ips"],
                tailscale_ip=self.net_info["tailscale_ip"],
            )
            self._mdns.start()

    async def stop(self) -> None:
        if self._mdns:
            self._mdns.stop()
            self._mdns = None
        for ws in list(self._clients):
            await ws.close(1001, "Server shutting down")
        self._clients.clear()
        await self._server.stop()

    def request_stop(self) -> None:
        if self._loop and self._stop_event:
            self._loop.call_soon_threadsafe(self._stop_event.set)

    async def run_forever(self) -> None:
        await self.start()
        try:
            assert self._stop_event is not None
            await self._stop_event.wait()
        finally:
            await self.stop()

    def print_banner(self) -> None:
        lan_ips = self.net_info["lan_ips"]
        ts_ip = self.net_info["tailscale_ip"]
        print("=" * 64)
        print(f"  RemoteMouse Windows Server v{__version__}")
        print("=" * 64)
        print(f"  Tên máy       : {self.config.server_name}")
        print(f"  Cổng          : {self.port}")
        print(f"  File cấu hình : {self.config_path}")
        print(f"  Wi-Fi / LAN   : {', '.join(lan_ips) if lan_ips else '(không phát hiện)'}")
        print(f"  Tailscale IP  : {ts_ip or '(chưa bật Tailscale)'}")
        if self._mdns is not None and self._mdns.available:
            mdns_status = "Bật (_remotemouse._tcp)"
        elif not self._enable_mdns:
            mdns_status = "Tắt (config)"
        else:
            from .mdns import Zeroconf as _Zc
            mdns_status = "Sẵn sàng (_remotemouse._tcp)" if _Zc is not None else "Tắt (cài zeroconf)"
        print(f"  mDNS Wi-Fi    : {mdns_status}")
        print(f"  Xem màn hình  : {'Bật (' + self.screen.encoder_name + ')' if self.screen.available else 'Tắt (cài mss + Pillow)'}")
        print(f"  Token bảo mật : {self.config.token}")
        print("-" * 64)
        print("  Link ghép đôi nhanh (dán vào app iOS):")
        print(f"  {self.pairing_uri}")
        print("=" * 64)
        try:
            import qrcode  # type: ignore

            qr = qrcode.QRCode(border=1)
            qr.add_data(self.pairing_uri)
            qr.make(fit=True)
            print("  Quét mã hoặc sao chép link trên để ghép đôi:")
            qr.print_ascii(invert=True)
        except Exception:
            pass
