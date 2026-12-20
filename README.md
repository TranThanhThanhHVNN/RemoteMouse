# RemoteMouse (iOS + Windows 11)

Trọn bộ điều khiển laptop Windows 11 từ iPhone/iPad:
- **App iOS (SwiftUI, iOS 16+)**:
  - Tự động tìm laptop qua **Wi-Fi mDNS** (`_remotemouse._tcp`).
  - **Fallback tự động sang Tailscale** (IP `100.x.y.z` hoặc MagicDNS `.ts.net`) khi khác Wi-Fi / dùng 4G–5G.
  - **Trackpad đa điểm**: 1 ngón di/chạm/chạm-giữ-kéo, 2 ngón cuộn & chuột phải, 3 ngón chuột giữa, thanh cuộn cạnh phải, nút Trái/Giữ kéo/Phải, rung phản hồi (Haptics).
  - **Xem màn hình laptop trực tiếp**: stream JPEG độ trễ thấp, chạm để click / nhấn giữ chuột phải, chọn màn hình phụ, zoom/pan, chỉnh FPS/chất lượng/tỉ lệ.
  - **Bàn phím**: hỗ trợ gõ tiếng Việt Unicode, chế độ gõ trực tiếp (Live), phím tổ hợp dính (`Ctrl`, `Alt`, `Shift`, `Win`), phím mũi tên, `F1–F12`, shortcut Windows nhanh.
  - **Âm lượng, Media & Hệ thống**: tăng/giảm/tắt tiếng, phát/tạm dừng/bài tiếp/bài trước/dừng, khoá máy, tắt màn hình, ngủ (Sleep), khởi động lại, tắt máy (có hộp thoại xác nhận + nút huỷ).
  - **Bảo mật**: mã Token lưu trong **iOS Keychain**, không lộ Token qua mDNS/HTTP, chống brute-force trên server.
  - **XcodeGen + GitHub Actions**: build file `RemoteMouse-unsigned.ipa` tự động, không cần máy Mac.
- **Server Windows 11 (Python)**:
  - Server HTTP + WebSocket thuần **Python stdlib** (`asyncio`, RFC 6455), không phụ thuộc thư viện WS ngoài.
  - Điều khiển chuột/bàn phím/Unicode tiếng Việt/media/nguồn qua **Win32 `SendInput`** native (chuẩn DPI scaling & đa màn hình).
  - Quảng bá mDNS (`zeroconf`), stream màn hình (`mss` + `Pillow`), biểu tượng System Tray (`pystray`), QR code ghép đôi (`qrcode`).
  - Script cài **tự chạy cùng Windows 11** qua Task Scheduler (chạy nền bằng `pythonw.exe`).

---

## Cấu trúc dự án

```text
RemoteMouse/
├── .github/workflows/build-ipa.yml   # GitHub Actions build unsigned .ipa
├── docs/PROTOCOL.md                  # Đặc tả giao thức HTTP / WS / Binary / mDNS
├── ios/
│   ├── project.yml                   # Cấu hình XcodeGen
│   └── RemoteMouse/                  # Mã nguồn app SwiftUI
└── windows-server/
    ├── server.py                     # File chạy chính
    ├── run_server.bat                # Chạy nhanh có hiện IP, Tailscale, Token, QR
    ├── setup_windows.ps1             # Cài thư viện + tạo Token + mở Firewall + Autostart
    ├── install_autostart.ps1         # Đăng ký Task Scheduler tự chạy cùng Windows
    ├── uninstall_autostart.ps1       # Gỡ Task Scheduler & Firewall rule
    ├── requirements.txt
    └── remotemouse_server/           # Các module backend
```

---

## 1. Cài đặt Server trên Windows 11

Mở **PowerShell (Run as Administrator)** tại thư mục `windows-server` và chạy:

```powershell
cd D:\RemoteMouse\windows-server
Set-ExecutionPolicy -Scope Process Bypass
.\setup_windows.ps1
```

Script sẽ tự động:
1. Cài các thư viện trong `requirements.txt` (`zeroconf`, `mss`, `Pillow`, `qrcode`, `pystray`).
2. Tạo file `config.json` kèm **mã Token bảo mật ngẫu nhiên**.
3. Mở Windows Firewall cho cổng `TCP 8765` (server) và `UDP 5353` (mDNS).
4. Đăng ký Task Scheduler `RemoteMouseServer` để tự chạy ngầm mỗi khi đăng nhập Windows.

### Chạy thủ công / Xem lại Token & link ghép đôi
- Bấm đúp `run_server.bat` để chạy ở chế độ console và xem **Wi-Fi IP**, **Tailscale IP**, **Token**, **link `remotemouse://pair?...`**, và mã QR.
- Xem Token mà không khởi động server mới:
  ```powershell
  python server.py --show-token
  ```
- Đổi Token bảo mật mới:
  ```powershell
  python server.py --regen-token
  ```
- Gỡ tự chạy cùng Windows (tuỳ chọn gỡ Firewall):
  ```powershell
  .\uninstall_autostart.ps1 -RemoveFirewall
  ```

> **Lưu ý Tailscale**: Cài Tailscale trên cả Windows 11 và iPhone, đăng nhập cùng tài khoản. Khi bật Tailscale, server tự phát hiện IP `100.x.y.z` và in sẵn trong link ghép đôi.

---

## 2. Build file `RemoteMouse-unsigned.ipa` bằng GitHub Actions

1. Đẩy toàn bộ dự án này lên một repository GitHub (Public hoặc Private).
2. Vào tab **Actions** → chọn workflow **Build Unsigned iOS IPA** → bấm **Run workflow** (hoặc tự chạy mỗi khi push vào `ios/**`).
   - Bạn có thể đổi `bundle_id` hoặc `version` ngay trong form **Run workflow** nếu cần.
3. Đợi khoảng 2–4 phút, mở lượt chạy xanh lá → mục **Artifacts** → tải **`RemoteMouse-unsigned-ipa`** (bên trong là file `RemoteMouse-unsigned.ipa`).

### Cài `.ipa` lên iPhone
- Dùng **Sideloadly**, **AltStore**, **SideStore**, hoặc **TrollStore** (nếu máy hỗ trợ) để ký và cài `RemoteMouse-unsigned.ipa` vào iPhone.
- Lần đầu mở app trên iOS, hãy bấm **Cho phép (Allow)** khi iOS hỏi quyền **Mạng cục bộ (Local Network)** để app tìm laptop qua Wi-Fi mDNS.

---

## 3. Ghép đôi & Sử dụng nhanh

1. Trên Windows, chạy `run_server.bat` (hoặc chuột phải icon **RemoteMouse** ở khay hệ thống → **Sao chép link ghép đôi iOS**).
2. Gửi link `remotemouse://pair?...` sang iPhone (hoặc dùng Handoff / Telegram / Zalo Saved Messages).
3. Trên iPhone, mở **RemoteMouse** → vào màn hình **Kết nối Laptop** → bấm **Dán Token / Link ghép đôi**.
   - App sẽ tự lưu Tên máy, IP LAN, IP Tailscale và Token (trong Keychain).
   - Nếu đang cùng Wi-Fi, app tự tìm & kết nối qua **mDNS**.
   - Nếu ra ngoài bằng 4G/5G hoặc Wi-Fi khác, app tự fallback sang **Tailscale**.

---

## 4. Chạy kiểm thử server

```powershell
cd D:\RemoteMouse\windows-server
python -m unittest discover -s tests -v
```
