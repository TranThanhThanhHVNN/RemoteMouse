"""Optional Windows system tray icon for RemoteMouse server."""

from __future__ import annotations

import logging
import subprocess
import sys
from pathlib import Path
from typing import Callable, Optional

logger = logging.getLogger("remotemouse.tray")

try:
    import pystray  # type: ignore
    from PIL import Image, ImageDraw  # type: ignore
except ImportError:
    pystray = None
    Image = None
    ImageDraw = None


def _build_icon_image():
    size = 64
    img = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    draw = ImageDraw.Draw(img)
    draw.rounded_rectangle((4, 4, 60, 60), radius=16, fill=(17, 24, 39, 255), outline=(59, 130, 246, 255), width=3)
    draw.rounded_rectangle((20, 14, 44, 50), radius=12, fill=(248, 250, 252, 255))
    draw.line((32, 16, 32, 30), fill=(17, 24, 39, 255), width=3)
    draw.rounded_rectangle((29, 20, 35, 29), radius=3, fill=(59, 130, 246, 255))
    return img


def _copy_to_clipboard(text: str) -> None:
    if sys.platform == "win32":
        try:
            subprocess.run(["clip"], input=text.encode("utf-16-le"), check=False)
        except Exception:
            pass


def tray_available() -> bool:
    return pystray is not None and Image is not None


def run_tray_loop(
    server_name: str,
    port: int,
    token: str,
    pairing_uri: str,
    config_path: Path,
    on_quit: Callable[[], None],
    on_status: Optional[Callable[[], str]] = None,
) -> bool:
    """Block current thread running the Windows tray icon. Returns False if unavailable."""
    if not tray_available():
        return False

    def _copy_token(icon, item):
        _copy_to_clipboard(token)

    def _copy_pair_link(icon, item):
        _copy_to_clipboard(pairing_uri)

    def _open_config(icon, item):
        if sys.platform == "win32":
            try:
                subprocess.Popen(["notepad.exe", str(config_path)])
            except Exception as exc:
                logger.warning("Cannot open config: %s", exc)

    def _quit(icon, item):
        icon.stop()
        on_quit()

    status_label = on_status() if callable(on_status) else f"Cổng {port}"
    menu = pystray.Menu(
        pystray.MenuItem(f"RemoteMouse — {server_name}", None, enabled=False),
        pystray.MenuItem(status_label, None, enabled=False),
        pystray.Menu.SEPARATOR,
        pystray.MenuItem("Sao chép mã Token", _copy_token),
        pystray.MenuItem("Sao chép link ghép đôi iOS", _copy_pair_link),
        pystray.MenuItem("Mở config.json", _open_config),
        pystray.Menu.SEPARATOR,
        pystray.MenuItem("Thoát", _quit),
    )

    icon = pystray.Icon("RemoteMouse", _build_icon_image(), f"RemoteMouse ({port})", menu)
    icon.run()
    return True
