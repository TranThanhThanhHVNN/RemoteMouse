"""Protocol validation, constant-time auth, rate limiting, and command dispatch."""

from __future__ import annotations

import hmac
import struct
import time
from collections import defaultdict, deque
from typing import Any, Deque, Dict, Optional, Protocol

from . import FRAME_TYPE_JPEG

FRAME_HEADER_STRUCT = struct.Struct(">BHHI")


def encode_screen_frame(width: int, height: int, sequence: int, jpeg_bytes: bytes) -> bytes:
    """Pack a binary JPEG screen frame: [type:1][w:2][h:2][seq:4][jpeg...]."""
    clamped_w = max(0, min(65535, int(width)))
    clamped_h = max(0, min(65535, int(height)))
    seq = int(sequence) & 0xFFFFFFFF
    return FRAME_HEADER_STRUCT.pack(FRAME_TYPE_JPEG, clamped_w, clamped_h, seq) + jpeg_bytes


def verify_token(provided: Optional[str], expected: str) -> bool:
    if not provided or not expected:
        return False
    return hmac.compare_digest(provided.encode("utf-8"), expected.encode("utf-8"))


class AuthRateLimiter:
    """Sliding-window brute-force protection keyed by remote client IP."""

    def __init__(self, max_attempts: int = 5, window_seconds: int = 60, block_seconds: int = 120) -> None:
        self.max_attempts = max(1, int(max_attempts))
        self.window_seconds = max(1, int(window_seconds))
        self.block_seconds = max(1, int(block_seconds))
        self._failures: Dict[str, Deque[float]] = defaultdict(deque)
        self._blocked_until: Dict[str, float] = {}

    def is_blocked(self, client_ip: str, now: Optional[float] = None) -> bool:
        t = time.monotonic() if now is None else now
        until = self._blocked_until.get(client_ip, 0.0)
        if until <= t:
            self._blocked_until.pop(client_ip, None)
            return False
        return True

    def remaining_block_seconds(self, client_ip: str, now: Optional[float] = None) -> int:
        t = time.monotonic() if now is None else now
        until = self._blocked_until.get(client_ip, 0.0)
        return max(0, int(round(until - t)))

    def record_failure(self, client_ip: str, now: Optional[float] = None) -> bool:
        """Record a failed attempt. Returns True if client is now blocked."""
        t = time.monotonic() if now is None else now
        bucket = self._failures[client_ip]
        cutoff = t - self.window_seconds
        while bucket and bucket[0] < cutoff:
            bucket.popleft()
        bucket.append(t)
        if len(bucket) >= self.max_attempts:
            self._blocked_until[client_ip] = t + self.block_seconds
            bucket.clear()
            return True
        return False

    def record_success(self, client_ip: str) -> None:
        self._failures.pop(client_ip, None)
        self._blocked_until.pop(client_ip, None)


class InputBackend(Protocol):
    def move_mouse_relative(self, dx: float, dy: float) -> None: ...
    def move_mouse_absolute(self, norm_x: float, norm_y: float, monitor_rect: Optional[Dict[str, int]] = None) -> None: ...
    def mouse_click(self, button: str = "left", count: int = 1) -> None: ...
    def mouse_down(self, button: str = "left") -> None: ...
    def mouse_up(self, button: str = "left") -> None: ...
    def mouse_scroll(self, dx: float = 0.0, dy: float = 0.0) -> None: ...
    def type_text(self, text: str) -> None: ...
    def key_press(self, key: str, modifiers: Optional[list[str]] = None) -> None: ...
    def key_down(self, key: str) -> None: ...
    def key_up(self, key: str) -> None: ...
    def run_action(self, name: str, delay: int = 5, allow_power_actions: bool = True) -> tuple[bool, str]: ...


ALLOWED_BUTTONS = {"left", "right", "middle"}
ALLOWED_ACTIONS = {
    "volume_up",
    "volume_down",
    "volume_mute",
    "media_play_pause",
    "media_next",
    "media_prev",
    "media_stop",
    "lock",
    "sleep",
    "screen_off",
    "restart",
    "shutdown",
    "abort_shutdown",
    "task_manager",
    "show_desktop",
    "switch_window",
    "screenshot",
}
POWER_ACTIONS = {"sleep", "restart", "shutdown"}


def _to_float(value: Any, default: float = 0.0, limit: float = 10000.0) -> float:
    try:
        num = float(value)
    except (TypeError, ValueError):
        return default
    if num != num:  # NaN check
        return default
    return max(-limit, min(limit, num))


def _to_int(value: Any, default: int = 0, min_val: int = 0, max_val: int = 1000) -> int:
    try:
        num = int(value)
    except (TypeError, ValueError):
        return default
    return max(min_val, min(max_val, num))


def dispatch_input_command(
    msg: Dict[str, Any],
    backend: InputBackend,
    allow_power_actions: bool = True,
    get_monitor_rect=None,
) -> Optional[Dict[str, Any]]:
    """Handle one authenticated JSON input/action message.

    Returns an optional JSON response dict (None for high-frequency events like mouse_move).
    """
    msg_type = msg.get("type")
    if not isinstance(msg_type, str):
        return {"type": "error", "message": "Missing message type"}

    if msg_type == "ping":
        return {"type": "pong", "t": msg.get("t")}

    if msg_type == "mouse_move":
        dx = _to_float(msg.get("dx"), 0.0, limit=5000.0)
        dy = _to_float(msg.get("dy"), 0.0, limit=5000.0)
        backend.move_mouse_relative(dx, dy)
        return None

    if msg_type == "mouse_abs":
        x = max(0.0, min(1.0, _to_float(msg.get("x"), 0.5, limit=1.0)))
        y = max(0.0, min(1.0, _to_float(msg.get("y"), 0.5, limit=1.0)))
        monitor_idx = _to_int(msg.get("monitor"), 0, 0, 16)
        rect = get_monitor_rect(monitor_idx) if callable(get_monitor_rect) else None
        backend.move_mouse_absolute(x, y, rect)
        return None

    if msg_type == "mouse_click":
        button = str(msg.get("button", "left")).lower()
        if button not in ALLOWED_BUTTONS:
            return {"type": "error", "message": f"Invalid mouse button: {button}"}
        count = _to_int(msg.get("count"), 1, 1, 3)
        backend.mouse_click(button, count)
        return None

    if msg_type == "mouse_down":
        button = str(msg.get("button", "left")).lower()
        if button not in ALLOWED_BUTTONS:
            return {"type": "error", "message": f"Invalid mouse button: {button}"}
        backend.mouse_down(button)
        return None

    if msg_type == "mouse_up":
        button = str(msg.get("button", "left")).lower()
        if button not in ALLOWED_BUTTONS:
            return {"type": "error", "message": f"Invalid mouse button: {button}"}
        backend.mouse_up(button)
        return None

    if msg_type == "mouse_scroll":
        dx = _to_float(msg.get("dx"), 0.0, limit=2400.0)
        dy = _to_float(msg.get("dy"), 0.0, limit=2400.0)
        backend.mouse_scroll(dx, dy)
        return None

    if msg_type == "key_text":
        text = msg.get("text", "")
        if not isinstance(text, str):
            return {"type": "error", "message": "key_text requires string 'text'"}
        if text:
            # Cap single message size to avoid blocking UI thread.
            backend.type_text(text[:2000])
        return None

    if msg_type == "key_press":
        key = str(msg.get("key", "")).strip().lower()
        if not key:
            return {"type": "error", "message": "key_press requires 'key'"}
        raw_mods = msg.get("modifiers") or []
        mods = [str(m).strip().lower() for m in raw_mods if isinstance(m, str)] if isinstance(raw_mods, list) else []
        try:
            backend.key_press(key, mods)
        except ValueError as exc:
            return {"type": "error", "message": str(exc)}
        return None

    if msg_type == "key_down":
        key = str(msg.get("key", "")).strip().lower()
        if not key:
            return {"type": "error", "message": "key_down requires 'key'"}
        try:
            backend.key_down(key)
        except ValueError as exc:
            return {"type": "error", "message": str(exc)}
        return None

    if msg_type == "key_up":
        key = str(msg.get("key", "")).strip().lower()
        if not key:
            return {"type": "error", "message": "key_up requires 'key'"}
        try:
            backend.key_up(key)
        except ValueError as exc:
            return {"type": "error", "message": str(exc)}
        return None

    if msg_type == "action":
        name = str(msg.get("name", "")).strip().lower()
        if name not in ALLOWED_ACTIONS:
            return {"type": "error", "message": f"Unknown action: {name}"}
        if name in POWER_ACTIONS and not allow_power_actions:
            return {"type": "error", "message": "Power actions are disabled in config.json"}
        delay = _to_int(msg.get("delay"), 5, 0, 300)
        ok, detail = backend.run_action(name, delay=delay, allow_power_actions=allow_power_actions)
        if ok:
            return {"type": "status", "action": name, "ok": True, "message": detail}
        return {"type": "error", "action": name, "message": detail}

    return {"type": "error", "message": f"Unknown message type: {msg_type}"}
