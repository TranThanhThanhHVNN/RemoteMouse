"""Configuration management and network interface discovery."""

from __future__ import annotations

import ipaddress
import json
import os
import secrets
import socket
import urllib.parse
from dataclasses import asdict, dataclass
from pathlib import Path
from typing import List, Optional

TAILSCALE_CGNAT = ipaddress.ip_network("100.64.0.0/10")
DEFAULT_CONFIG_PATH = Path(__file__).resolve().parent.parent / "config.json"


@dataclass
class ServerConfig:
    server_name: str = ""
    host: str = "0.0.0.0"
    port: int = 8765
    token: str = ""
    mdns_enabled: bool = True
    screen_stream_enabled: bool = True
    default_fps: int = 12
    default_quality: int = 60
    default_scale: float = 0.75
    max_fps: int = 30
    auth_max_attempts: int = 5
    auth_window_seconds: int = 60
    auth_block_seconds: int = 120
    allow_power_actions: bool = True

    def normalized(self) -> "ServerConfig":
        if not self.server_name.strip():
            self.server_name = socket.gethostname() or "Windows-PC"
        self.port = max(0, min(65535, int(self.port)))
        self.default_fps = max(1, min(30, int(self.default_fps)))
        self.max_fps = max(1, min(60, int(self.max_fps)))
        self.default_quality = max(20, min(95, int(self.default_quality)))
        self.default_scale = max(0.25, min(1.0, float(self.default_scale)))
        self.auth_max_attempts = max(1, int(self.auth_max_attempts))
        self.auth_window_seconds = max(5, int(self.auth_window_seconds))
        self.auth_block_seconds = max(10, int(self.auth_block_seconds))
        return self


def generate_token(length_bytes: int = 18) -> str:
    """Generate a URL-safe cryptographic pairing token (~24 chars)."""
    return secrets.token_urlsafe(length_bytes)


def load_or_create_config(path: Optional[Path] = None, force_new_token: bool = False) -> ServerConfig:
    config_path = Path(path) if path else DEFAULT_CONFIG_PATH
    data = {}
    dirty = False

    if config_path.exists():
        try:
            raw = json.loads(config_path.read_text(encoding="utf-8"))
            if isinstance(raw, dict):
                data = raw
        except (OSError, json.JSONDecodeError):
            # Preserve corrupt file as backup and regenerate safely.
            backup = config_path.with_suffix(".json.bak")
            try:
                config_path.replace(backup)
            except OSError:
                pass
            dirty = True
    else:
        dirty = True

    known_fields = set(ServerConfig.__dataclass_fields__.keys())
    filtered = {k: v for k, v in data.items() if k in known_fields}
    cfg = ServerConfig(**filtered).normalized()

    if force_new_token or not cfg.token.strip():
        cfg.token = generate_token()
        dirty = True

    # Allow environment variable overrides without mutating saved token unless forced.
    env_port = os.environ.get("REMOTEMOUSE_PORT")
    if env_port:
        cfg.port = max(1, min(65535, int(env_port)))
    env_token = os.environ.get("REMOTEMOUSE_TOKEN")
    if env_token:
        cfg.token = env_token.strip()

    if dirty:
        save_config(cfg, config_path)

    return cfg


def save_config(cfg: ServerConfig, path: Optional[Path] = None) -> Path:
    config_path = Path(path) if path else DEFAULT_CONFIG_PATH
    config_path.parent.mkdir(parents=True, exist_ok=True)
    tmp_path = config_path.with_suffix(".json.tmp")
    tmp_path.write_text(json.dumps(asdict(cfg.normalized()), indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    tmp_path.replace(config_path)
    return config_path


def is_tailscale_ip(ip_str: str) -> bool:
    try:
        ip = ipaddress.ip_address(ip_str)
        return ip.version == 4 and ip in TAILSCALE_CGNAT
    except ValueError:
        return False


def is_private_lan_ip(ip_str: str) -> bool:
    try:
        ip = ipaddress.ip_address(ip_str)
        return ip.version == 4 and ip.is_private and not ip.is_loopback and not ip.is_link_local and ip not in TAILSCALE_CGNAT
    except ValueError:
        return False


def get_local_ipv4_addresses() -> List[str]:
    """Return deduplicated non-loopback IPv4 addresses bound to this machine."""
    found: List[str] = []

    def _add(addr: str) -> None:
        if not addr or addr in found:
            return
        try:
            ip = ipaddress.ip_address(addr)
        except ValueError:
            return
        if ip.version == 4 and not ip.is_loopback and not ip.is_link_local:
            found.append(addr)

    # Primary outbound interface IP
    try:
        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as s:
            s.settimeout(0.2)
            s.connect(("8.8.8.8", 80))
            _add(s.getsockname()[0])
    except OSError:
        pass

    # All addresses returned by hostname lookup
    try:
        hostname = socket.gethostname()
        for info in socket.getaddrinfo(hostname, None, family=socket.AF_INET):
            _add(info[4][0])
    except OSError:
        pass

    return found


def detect_network_info(extra_ips: Optional[List[str]] = None) -> dict:
    """Split local IPv4 addresses into LAN (Wi-Fi/Ethernet) and Tailscale."""
    ips = list(extra_ips) if extra_ips is not None else get_local_ipv4_addresses()
    tailscale_ips = [ip for ip in ips if is_tailscale_ip(ip)]
    lan_ips = [ip for ip in ips if is_private_lan_ip(ip)]
    other_ips = [ip for ip in ips if ip not in tailscale_ips and ip not in lan_ips]
    return {
        "lan_ips": lan_ips + other_ips,
        "tailscale_ip": tailscale_ips[0] if tailscale_ips else None,
        "tailscale_ips": tailscale_ips,
        "all_ips": ips,
    }


def build_pairing_uri(
    cfg: ServerConfig,
    lan_ip: Optional[str] = None,
    tailscale_ip: Optional[str] = None,
) -> str:
    """Build a remotemouse://pair deep link for one-tap pairing on iOS."""
    params = {
        "name": cfg.server_name,
        "port": str(cfg.port),
        "token": cfg.token,
    }
    if lan_ip:
        params["lan"] = lan_ip
    if tailscale_ip:
        params["ts"] = tailscale_ip
    return "remotemouse://pair?" + urllib.parse.urlencode(params)
