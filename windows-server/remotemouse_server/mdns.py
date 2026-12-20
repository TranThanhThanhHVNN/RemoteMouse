"""mDNS / Bonjour advertiser for automatic Wi-Fi discovery by the iOS app."""

from __future__ import annotations

import logging
import re
import socket
from typing import List, Optional

from . import SERVICE_TYPE, __version__

logger = logging.getLogger("remotemouse.mdns")

try:
    from zeroconf import IPVersion, ServiceInfo, Zeroconf  # type: ignore
except ImportError:
    IPVersion = None
    ServiceInfo = None
    Zeroconf = None


def _sanitize_service_name(name: str) -> str:
    cleaned = re.sub(r"[^A-Za-z0-9\-_ ]+", "", name).strip()
    return cleaned or "RemoteMouse-PC"


class MdnsAdvertiser:
    """Publishes _remotemouse._tcp.local. without exposing the secret token."""

    def __init__(
        self,
        server_name: str,
        port: int,
        lan_ips: List[str],
        tailscale_ip: Optional[str] = None,
    ) -> None:
        self.server_name = _sanitize_service_name(server_name)
        self.port = port
        self.lan_ips = lan_ips
        self.tailscale_ip = tailscale_ip
        self._zeroconf = None
        self._info = None

    @property
    def available(self) -> bool:
        return Zeroconf is not None

    def start(self) -> bool:
        if Zeroconf is None or ServiceInfo is None:
            logger.warning("zeroconf chưa được cài đặt — tắt quảng bá mDNS Wi-Fi.")
            return False

        addresses = []
        for ip in self.lan_ips:
            try:
                addresses.append(socket.inet_aton(ip))
            except OSError:
                continue
        if not addresses:
            logger.warning("Không tìm thấy địa chỉ IP LAN hợp lệ cho mDNS.")
            return False

        hostname_label = re.sub(r"[^A-Za-z0-9\-]+", "-", self.server_name).strip("-").lower() or "remotemouse-pc"
        props = {
            "version": __version__,
            "name": self.server_name,
            "port": str(self.port),
            "os": "windows",
        }
        if self.tailscale_ip:
            props["ts"] = self.tailscale_ip

        try:
            self._zeroconf = Zeroconf(ip_version=IPVersion.V4Only)
            self._info = ServiceInfo(
                type_=SERVICE_TYPE,
                name=f"{self.server_name}.{SERVICE_TYPE}",
                addresses=addresses,
                port=self.port,
                properties=props,
                server=f"{hostname_label}.local.",
            )
            self._zeroconf.register_service(self._info, allow_name_change=True)
            logger.info("Đã quảng bá mDNS %s (%s:%d)", SERVICE_TYPE, self.lan_ips[0], self.port)
            return True
        except Exception as exc:
            logger.warning("Không thể khởi chạy mDNS: %s", exc)
            self.stop()
            return False

    def stop(self) -> None:
        if self._zeroconf is not None:
            try:
                if self._info is not None:
                    self._zeroconf.unregister_service(self._info)
            except Exception:
                pass
            try:
                self._zeroconf.close()
            except Exception:
                pass
        self._info = None
        self._zeroconf = None
