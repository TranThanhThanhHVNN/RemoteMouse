"""Multi-monitor screen capture and JPEG encoding for remote viewing."""

from __future__ import annotations

import io
import threading
from typing import Dict, List, Optional, Tuple

try:
    import mss  # type: ignore
except ImportError:
    mss = None

try:
    from PIL import Image  # type: ignore
except ImportError:
    Image = None


class ScreenCapturer:
    """Thread-safe screen capturer using mss + Pillow JPEG encoder."""

    def __init__(self) -> None:
        self._local = threading.local()

    @property
    def encoder_name(self) -> str:
        if mss is not None and Image is not None:
            return "mss+pillow"
        return "none"

    @property
    def available(self) -> bool:
        return mss is not None and Image is not None

    @staticmethod
    def _create_mss():
        factory = getattr(mss, "MSS", None) or mss.mss
        return factory()

    def _get_sct(self):
        sct = getattr(self._local, "sct", None)
        if sct is None:
            sct = self._create_mss()
            self._local.sct = sct
        return sct

    def list_monitors(self) -> List[Dict[str, int]]:
        """Return individual monitors (0-indexed; skips mss virtual combined monitor[0])."""
        if mss is None:
            return [{"index": 0, "left": 0, "top": 0, "width": 1920, "height": 1080, "primary": 1}]
        with self._create_mss() as sct:
            raw = sct.monitors
            monitors = raw[1:] if len(raw) > 1 else raw
            result: List[Dict[str, int]] = []
            for idx, m in enumerate(monitors):
                result.append(
                    {
                        "index": idx,
                        "left": int(m["left"]),
                        "top": int(m["top"]),
                        "width": int(m["width"]),
                        "height": int(m["height"]),
                        "primary": 1 if (m["left"] == 0 and m["top"] == 0) else 0,
                    }
                )
            return result

    def get_monitor_rect(self, monitor_index: int = 0) -> Optional[Dict[str, int]]:
        monitors = self.list_monitors()
        if not monitors:
            return None
        safe_idx = max(0, min(len(monitors) - 1, int(monitor_index)))
        return monitors[safe_idx]

    def capture_jpeg(
        self,
        monitor_index: int = 0,
        scale: float = 0.75,
        quality: int = 60,
    ) -> Optional[Tuple[int, int, bytes]]:
        """Capture one monitor frame and return (width, height, jpeg_bytes)."""
        if not self.available:
            return None

        sct = self._get_sct()
        raw_monitors = sct.monitors
        # mss monitors[0] is all screens combined; monitors[1..] are physical monitors.
        physical = raw_monitors[1:] if len(raw_monitors) > 1 else raw_monitors
        if not physical:
            return None
        safe_idx = max(0, min(len(physical) - 1, int(monitor_index)))
        target = physical[safe_idx]

        shot = sct.grab(target)
        img = Image.frombytes("RGB", shot.size, shot.bgra, "raw", "BGRX")

        clamped_scale = max(0.25, min(1.0, float(scale)))
        if clamped_scale < 0.999:
            new_w = max(160, int(img.width * clamped_scale))
            new_h = max(90, int(img.height * clamped_scale))
            img = img.resize((new_w, new_h), Image.Resampling.BILINEAR)

        clamped_quality = max(20, min(95, int(quality)))
        buf = io.BytesIO()
        img.save(buf, format="JPEG", quality=clamped_quality, optimize=False)
        return img.width, img.height, buf.getvalue()
