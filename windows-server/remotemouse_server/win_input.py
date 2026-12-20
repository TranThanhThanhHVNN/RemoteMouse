"""Native Win32 SendInput backend for Windows 11 (mouse, Unicode keyboard, media, power)."""

from __future__ import annotations

import ctypes
import subprocess
import sys
import time
from ctypes import wintypes
from typing import Dict, List, Optional, Tuple

IS_WINDOWS = sys.platform == "win32"

# Windows constants
INPUT_MOUSE = 0
INPUT_KEYBOARD = 1

MOUSEEVENTF_MOVE = 0x0001
MOUSEEVENTF_LEFTDOWN = 0x0002
MOUSEEVENTF_LEFTUP = 0x0004
MOUSEEVENTF_RIGHTDOWN = 0x0008
MOUSEEVENTF_RIGHTUP = 0x0010
MOUSEEVENTF_MIDDLEDOWN = 0x0020
MOUSEEVENTF_MIDDLEUP = 0x0040
MOUSEEVENTF_WHEEL = 0x0800
MOUSEEVENTF_HWHEEL = 0x01000
MOUSEEVENTF_ABSOLUTE = 0x8000
MOUSEEVENTF_VIRTUALDESK = 0x4000

KEYEVENTF_EXTENDEDKEY = 0x0001
KEYEVENTF_KEYUP = 0x0002
KEYEVENTF_UNICODE = 0x0004

SM_XVIRTUALSCREEN = 76
SM_YVIRTUALSCREEN = 77
SM_CXVIRTUALSCREEN = 78
SM_CYVIRTUALSCREEN = 79

WM_SYSCOMMAND = 0x0112
SC_MONITORPOWER = 0xF170
HWND_BROADCAST = 0xFFFF

# Virtual-Key map
VK_MAP: Dict[str, int] = {
    # Modifiers
    "ctrl": 0x11,
    "control": 0x11,
    "lctrl": 0xA2,
    "rctrl": 0xA3,
    "alt": 0x12,
    "lalt": 0xA4,
    "ralt": 0xA5,
    "shift": 0x10,
    "lshift": 0xA0,
    "rshift": 0xA1,
    "win": 0x5B,
    "meta": 0x5B,
    "cmd": 0x5B,
    "lwin": 0x5B,
    "rwin": 0x5C,
    # Navigation & editing
    "esc": 0x1B,
    "escape": 0x1B,
    "tab": 0x09,
    "enter": 0x0D,
    "return": 0x0D,
    "space": 0x20,
    "backspace": 0x08,
    "delete": 0x2E,
    "del": 0x2E,
    "insert": 0x2D,
    "home": 0x24,
    "end": 0x23,
    "pageup": 0x21,
    "pgup": 0x21,
    "pagedown": 0x22,
    "pgdn": 0x22,
    "left": 0x25,
    "up": 0x26,
    "right": 0x27,
    "down": 0x28,
    "capslock": 0x14,
    "numlock": 0x90,
    "scrolllock": 0x91,
    "printscreen": 0x2C,
    "prtsc": 0x2C,
    "pause": 0x13,
    "apps": 0x5D,
    # Media & Volume
    "volume_mute": 0xAD,
    "volume_down": 0xAE,
    "volume_up": 0xAF,
    "media_next": 0xB0,
    "media_prev": 0xB1,
    "media_stop": 0xB2,
    "media_play_pause": 0xB3,
    # Function keys F1-F12
    **{f"f{i}": 0x6F + i for i in range(1, 13)},
    # Letters A-Z
    **{chr(c): c - 32 for c in range(ord("a"), ord("z") + 1)},
    # Digits 0-9
    **{str(d): 0x30 + d for d in range(10)},
    # Punctuation
    ";": 0xBA,
    "=": 0xBB,
    ",": 0xBC,
    "-": 0xBD,
    ".": 0xBE,
    "/": 0xBF,
    "`": 0xC0,
    "[": 0xDB,
    "\\": 0xDC,
    "]": 0xDD,
    "'": 0xDE,
}

EXTENDED_VKS = {
    0x21, 0x22, 0x23, 0x24,  # PgUp, PgDn, End, Home
    0x25, 0x26, 0x27, 0x28,  # Arrow keys
    0x2D, 0x2E,              # Insert, Delete
    0x5B, 0x5C, 0x5D,        # LWin, RWin, Apps
    0xA3, 0xA5,              # RCtrl, RAlt
    0xAD, 0xAE, 0xAF,        # Volume keys
    0xB0, 0xB1, 0xB2, 0xB3,  # Media keys
}


if IS_WINDOWS:
    ULONG_PTR = ctypes.c_uint64 if ctypes.sizeof(ctypes.c_void_p) == 8 else ctypes.c_uint32

    class MOUSEINPUT(ctypes.Structure):
        _fields_ = [
            ("dx", wintypes.LONG),
            ("dy", wintypes.LONG),
            ("mouseData", wintypes.DWORD),
            ("dwFlags", wintypes.DWORD),
            ("time", wintypes.DWORD),
            ("dwExtraInfo", ULONG_PTR),
        ]

    class KEYBDINPUT(ctypes.Structure):
        _fields_ = [
            ("wVk", wintypes.WORD),
            ("wScan", wintypes.WORD),
            ("dwFlags", wintypes.DWORD),
            ("time", wintypes.DWORD),
            ("dwExtraInfo", ULONG_PTR),
        ]

    class HARDWAREINPUT(ctypes.Structure):
        _fields_ = [
            ("uMsg", wintypes.DWORD),
            ("wParamL", wintypes.WORD),
            ("wParamH", wintypes.WORD),
        ]

    class _INPUT_UNION(ctypes.Union):
        _fields_ = [
            ("mi", MOUSEINPUT),
            ("ki", KEYBDINPUT),
            ("hi", HARDWAREINPUT),
        ]

    class INPUT(ctypes.Structure):
        _anonymous_ = ("u",)
        _fields_ = [
            ("type", wintypes.DWORD),
            ("u", _INPUT_UNION),
        ]

    _user32 = ctypes.windll.user32
    _user32.SendInput.argtypes = (wintypes.UINT, ctypes.POINTER(INPUT), ctypes.c_int)
    _user32.SendInput.restype = wintypes.UINT


def enable_dpi_awareness() -> None:
    """Enable per-monitor DPI awareness on Windows 11 for accurate multi-monitor coordinates."""
    if not IS_WINDOWS:
        return
    try:
        # DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2 = -4
        ctypes.windll.user32.SetProcessDpiAwarenessContext(ctypes.c_void_p(-4))
    except Exception:
        try:
            ctypes.windll.shcore.SetProcessDpiAwareness(2)
        except Exception:
            try:
                ctypes.windll.user32.SetProcessDPIAware()
            except Exception:
                pass


class WindowsInputBackend:
    """Direct Win32 SendInput implementation for low-latency Windows 11 control."""

    def __init__(self) -> None:
        if not IS_WINDOWS:
            raise RuntimeError("WindowsInputBackend requires Windows.")
        enable_dpi_awareness()
        self._rem_dx = 0.0
        self._rem_dy = 0.0
        self._rem_scroll_x = 0.0
        self._rem_scroll_y = 0.0

    @staticmethod
    def _send_inputs(items: List["INPUT"]) -> None:
        if not items:
            return
        arr = (INPUT * len(items))(*items)
        _user32.SendInput(len(items), arr, ctypes.sizeof(INPUT))

    @staticmethod
    def _mouse_event(flags: int, dx: int = 0, dy: int = 0, mouse_data: int = 0) -> "INPUT":
        inp = INPUT()
        inp.type = INPUT_MOUSE
        inp.mi = MOUSEINPUT(
            dx=int(dx),
            dy=int(dy),
            mouseData=int(mouse_data) & 0xFFFFFFFF,
            dwFlags=flags,
            time=0,
            dwExtraInfo=0,
        )
        return inp

    @staticmethod
    def _key_event(vk: int, key_up: bool = False) -> "INPUT":
        flags = KEYEVENTF_KEYUP if key_up else 0
        if vk in EXTENDED_VKS:
            flags |= KEYEVENTF_EXTENDEDKEY
        inp = INPUT()
        inp.type = INPUT_KEYBOARD
        inp.ki = KEYBDINPUT(wVk=vk, wScan=0, dwFlags=flags, time=0, dwExtraInfo=0)
        return inp

    @staticmethod
    def _unicode_events(code_unit: int) -> List["INPUT"]:
        down = INPUT()
        down.type = INPUT_KEYBOARD
        down.ki = KEYBDINPUT(wVk=0, wScan=code_unit, dwFlags=KEYEVENTF_UNICODE, time=0, dwExtraInfo=0)

        up = INPUT()
        up.type = INPUT_KEYBOARD
        up.ki = KEYBDINPUT(wVk=0, wScan=code_unit, dwFlags=KEYEVENTF_UNICODE | KEYEVENTF_KEYUP, time=0, dwExtraInfo=0)
        return [down, up]

    @staticmethod
    def _resolve_vk(key: str) -> int:
        vk = VK_MAP.get(key.lower())
        if vk is None:
            raise ValueError(f"Unsupported key: {key}")
        return vk

    def move_mouse_relative(self, dx: float, dy: float) -> None:
        self._rem_dx += dx
        self._rem_dy += dy
        ix = int(self._rem_dx)
        iy = int(self._rem_dy)
        if ix == 0 and iy == 0:
            return
        self._rem_dx -= ix
        self._rem_dy -= iy
        self._send_inputs([self._mouse_event(MOUSEEVENTF_MOVE, dx=ix, dy=iy)])

    def move_mouse_absolute(
        self,
        norm_x: float,
        norm_y: float,
        monitor_rect: Optional[Dict[str, int]] = None,
    ) -> None:
        vx = _user32.GetSystemMetrics(SM_XVIRTUALSCREEN)
        vy = _user32.GetSystemMetrics(SM_YVIRTUALSCREEN)
        vw = max(1, _user32.GetSystemMetrics(SM_CXVIRTUALSCREEN))
        vh = max(1, _user32.GetSystemMetrics(SM_CYVIRTUALSCREEN))

        if monitor_rect:
            px = monitor_rect["left"] + norm_x * monitor_rect["width"]
            py = monitor_rect["top"] + norm_y * monitor_rect["height"]
        else:
            px = vx + norm_x * vw
            py = vy + norm_y * vh

        # Map onto [0, 65535] across the virtual desktop for MOUSEEVENTF_VIRTUALDESK.
        abs_x = int(max(0, min(65535, ((px - vx) / max(1, vw - 1)) * 65535)))
        abs_y = int(max(0, min(65535, ((py - vy) / max(1, vh - 1)) * 65535)))
        self._send_inputs(
            [self._mouse_event(MOUSEEVENTF_MOVE | MOUSEEVENTF_ABSOLUTE | MOUSEEVENTF_VIRTUALDESK, abs_x, abs_y)]
        )

    @staticmethod
    def _button_flags(button: str) -> Tuple[int, int]:
        if button == "right":
            return MOUSEEVENTF_RIGHTDOWN, MOUSEEVENTF_RIGHTUP
        if button == "middle":
            return MOUSEEVENTF_MIDDLEDOWN, MOUSEEVENTF_MIDDLEUP
        return MOUSEEVENTF_LEFTDOWN, MOUSEEVENTF_LEFTUP

    def mouse_down(self, button: str = "left") -> None:
        down_flag, _ = self._button_flags(button)
        self._send_inputs([self._mouse_event(down_flag)])

    def mouse_up(self, button: str = "left") -> None:
        _, up_flag = self._button_flags(button)
        self._send_inputs([self._mouse_event(up_flag)])

    def mouse_click(self, button: str = "left", count: int = 1) -> None:
        down_flag, up_flag = self._button_flags(button)
        for i in range(max(1, min(3, count))):
            self._send_inputs([self._mouse_event(down_flag), self._mouse_event(up_flag)])
            if i < count - 1:
                time.sleep(0.03)

    def mouse_scroll(self, dx: float = 0.0, dy: float = 0.0) -> None:
        items: List[INPUT] = []
        self._rem_scroll_y += dy
        iy = int(self._rem_scroll_y)
        if iy != 0:
            self._rem_scroll_y -= iy
            items.append(self._mouse_event(MOUSEEVENTF_WHEEL, mouse_data=iy))

        self._rem_scroll_x += dx
        ix = int(self._rem_scroll_x)
        if ix != 0:
            self._rem_scroll_x -= ix
            items.append(self._mouse_event(MOUSEEVENTF_HWHEEL, mouse_data=ix))

        if items:
            self._send_inputs(items)

    def type_text(self, text: str) -> None:
        # Encode as UTF-16LE so Vietnamese diacritics and emoji surrogate pairs work identically.
        inputs: List[INPUT] = []
        for ch in text:
            if ch == "\r":
                continue
            if ch == "\n":
                inputs.append(self._key_event(VK_MAP["enter"], False))
                inputs.append(self._key_event(VK_MAP["enter"], True))
                continue
            if ch == "\t":
                inputs.append(self._key_event(VK_MAP["tab"], False))
                inputs.append(self._key_event(VK_MAP["tab"], True))
                continue
            raw = ch.encode("utf-16-le")
            for idx in range(0, len(raw), 2):
                code_unit = int.from_bytes(raw[idx : idx + 2], "little")
                inputs.extend(self._unicode_events(code_unit))

            if len(inputs) >= 64:
                self._send_inputs(inputs)
                inputs.clear()

        if inputs:
            self._send_inputs(inputs)

    def key_press(self, key: str, modifiers: Optional[List[str]] = None) -> None:
        mod_vks = [self._resolve_vk(m) for m in (modifiers or [])]
        main_vk = self._resolve_vk(key)
        inputs: List[INPUT] = [self._key_event(vk, False) for vk in mod_vks]
        inputs.append(self._key_event(main_vk, False))
        inputs.append(self._key_event(main_vk, True))
        inputs.extend(self._key_event(vk, True) for vk in reversed(mod_vks))
        self._send_inputs(inputs)

    def key_down(self, key: str) -> None:
        self._send_inputs([self._key_event(self._resolve_vk(key), False)])

    def key_up(self, key: str) -> None:
        self._send_inputs([self._key_event(self._resolve_vk(key), True)])

    def run_action(self, name: str, delay: int = 5, allow_power_actions: bool = True) -> Tuple[bool, str]:
        if name in ("volume_up", "volume_down", "volume_mute", "media_play_pause", "media_next", "media_prev", "media_stop"):
            self.key_press(name)
            return True, f"Executed {name}"

        if name == "task_manager":
            self.key_press("esc", ["ctrl", "shift"])
            return True, "Opened Task Manager"

        if name == "show_desktop":
            self.key_press("d", ["win"])
            return True, "Toggled Desktop"

        if name == "switch_window":
            self.key_press("tab", ["alt"])
            return True, "Switched Window"

        if name == "screenshot":
            self.key_press("s", ["win", "shift"])
            return True, "Opened Snipping Tool"

        if name == "lock":
            ok = bool(_user32.LockWorkStation())
            return (ok, "Workstation locked" if ok else "LockWorkStation failed")

        if name == "screen_off":
            _user32.SendMessageW(HWND_BROADCAST, WM_SYSCOMMAND, SC_MONITORPOWER, 2)
            return True, "Monitor turned off"

        if name == "abort_shutdown":
            res = subprocess.run(["shutdown", "/a"], capture_output=True, text=True, check=False)
            return res.returncode == 0, "Aborted scheduled shutdown" if res.returncode == 0 else "No pending shutdown"

        if not allow_power_actions:
            return False, "Power actions disabled in server config"

        if name == "sleep":
            try:
                # SetSuspendState(bHibernate=False, bForce=False, bWakeupEventsDisabled=False)
                ctypes.windll.powrprof.SetSuspendState(False, False, False)
                return True, "Entering sleep mode"
            except Exception as exc:
                return False, f"Sleep failed: {exc}"

        if name == "restart":
            delay = max(0, min(300, int(delay)))
            subprocess.Popen(["shutdown", "/r", "/t", str(delay)])
            return True, f"Restarting in {delay}s"

        if name == "shutdown":
            delay = max(0, min(300, int(delay)))
            subprocess.Popen(["shutdown", "/s", "/t", str(delay)])
            return True, f"Shutting down in {delay}s"

        return False, f"Unsupported action: {name}"


class NoopInputBackend:
    """Safe mock backend for non-Windows environments and automated tests."""

    def __init__(self) -> None:
        self.events: List[tuple] = []

    def move_mouse_relative(self, dx: float, dy: float) -> None:
        self.events.append(("mouse_move", dx, dy))

    def move_mouse_absolute(self, norm_x: float, norm_y: float, monitor_rect: Optional[Dict[str, int]] = None) -> None:
        self.events.append(("mouse_abs", norm_x, norm_y, monitor_rect))

    def mouse_click(self, button: str = "left", count: int = 1) -> None:
        self.events.append(("mouse_click", button, count))

    def mouse_down(self, button: str = "left") -> None:
        self.events.append(("mouse_down", button))

    def mouse_up(self, button: str = "left") -> None:
        self.events.append(("mouse_up", button))

    def mouse_scroll(self, dx: float = 0.0, dy: float = 0.0) -> None:
        self.events.append(("mouse_scroll", dx, dy))

    def type_text(self, text: str) -> None:
        self.events.append(("key_text", text))

    def key_press(self, key: str, modifiers: Optional[List[str]] = None) -> None:
        self.events.append(("key_press", key, modifiers or []))

    def key_down(self, key: str) -> None:
        self.events.append(("key_down", key))

    def key_up(self, key: str) -> None:
        self.events.append(("key_up", key))

    def run_action(self, name: str, delay: int = 5, allow_power_actions: bool = True) -> Tuple[bool, str]:
        self.events.append(("action", name, delay, allow_power_actions))
        return True, f"Mock action {name}"


def create_input_backend():
    if IS_WINDOWS:
        return WindowsInputBackend()
    return NoopInputBackend()
