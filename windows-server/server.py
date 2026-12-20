"""CLI entrypoint for RemoteMouse Windows 11 Server."""

from __future__ import annotations

import argparse
import asyncio
import logging
import signal
import sys
import threading
from pathlib import Path

from remotemouse_server.app import RemoteMouseApp
from remotemouse_server.config import DEFAULT_CONFIG_PATH, load_or_create_config
from remotemouse_server.tray import run_tray_loop, tray_available


def _parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="RemoteMouse Windows 11 Server")
    parser.add_argument("--config", type=Path, default=DEFAULT_CONFIG_PATH, help="Đường dẫn tới file config.json")
    parser.add_argument("--port", type=int, default=None, help="Ghi đè cổng lắng nghe (mặc định 8765)")
    parser.add_argument("--regen-token", action="store_true", help="Sinh mã Token bảo mật mới và lưu vào config.json")
    parser.add_argument("--show-token", action="store_true", help="In mã Token + link ghép đôi rồi thoát")
    parser.add_argument("--tray", action="store_true", help="Chạy kèm biểu tượng System Tray (tự động nếu có pystray)")
    parser.add_argument("--no-tray", action="store_true", help="Chạy chế độ console/headless không mở Tray")
    parser.add_argument("--no-mdns", action="store_true", help="Tắt quảng bá mDNS Wi-Fi")
    parser.add_argument("--verbose", action="store_true", help="Hiển thị log chi tiết")
    return parser.parse_args()


def _configure_logging(verbose: bool) -> None:
    handlers = [logging.StreamHandler(sys.stdout)] if sys.stdout is not None else []
    if sys.stdout is None:
        log_path = Path(__file__).resolve().parent / "remotemouse.log"
        handlers = [logging.FileHandler(log_path, encoding="utf-8")]
    logging.basicConfig(
        level=logging.DEBUG if verbose else logging.INFO,
        format="%(asctime)s [%(levelname)s] %(name)s: %(message)s",
        handlers=handlers,
    )


def main() -> int:
    args = _parse_args()
    _configure_logging(args.verbose)

    cfg = load_or_create_config(path=args.config, force_new_token=args.regen_token)
    if args.port is not None:
        cfg.port = max(1, min(65535, args.port))
    if args.no_mdns:
        cfg.mdns_enabled = False

    app = RemoteMouseApp(config=cfg, config_path=args.config)
    if args.show_token:
        app.print_banner()
        return 0

    use_tray = (args.tray or sys.stdout is None) and not args.no_tray and tray_available()

    if use_tray:
        server_error = []

        def _server_thread() -> None:
            try:
                asyncio.run(app.run_forever())
            except Exception as exc:
                server_error.append(exc)

        thread = threading.Thread(target=_server_thread, daemon=True)
        thread.start()
        if sys.stdout is not None:
            app.print_banner()
        run_tray_loop(
            server_name=app.config.server_name,
            port=app.config.port,
            token=app.config.token,
            pairing_uri=app.pairing_uri,
            config_path=app.config_path,
            on_quit=app.request_stop,
            on_status=lambda: f"Cổng {app.config.port} • {app.client_count} thiết bị",
        )
        app.request_stop()
        thread.join(timeout=3.0)
        return 1 if server_error else 0

    async def _run_console() -> None:
        loop = asyncio.get_running_loop()
        for sig in (signal.SIGINT, signal.SIGTERM):
            try:
                loop.add_signal_handler(sig, app.request_stop)
            except (NotImplementedError, ValueError):
                pass
        await app.start()
        if sys.stdout is not None:
            app.print_banner()
        try:
            assert app._stop_event is not None
            await app._stop_event.wait()
        finally:
            await app.stop()

    try:
        asyncio.run(_run_console())
    except KeyboardInterrupt:
        pass
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
