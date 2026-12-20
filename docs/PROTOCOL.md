# Đặc tả giao thức RemoteMouse (v1.0.0)

## 1. Khám phá mạng (Discovery)
- **Wi-Fi / LAN mDNS**: `_remotemouse._tcp.local.` (mặc định cổng `8765`)
  - TXT records (không chứa mã Token bảo mật):
    - `version`: `1.0.0`
    - `name`: tên máy Windows
    - `port`: cổng TCP (ví dụ `8765`)
    - `os`: `windows`
    - `ts`: địa chỉ IPv4 Tailscale nếu máy đang bật Tailscale (`100.64.0.0/10`)
- **Fallback Tailscale**: App iOS thử kết nối mDNS trước, sau đó thử IP LAN đã lưu, cuối cùng tự fallback sang Tailscale IP / MagicDNS (`100.x.y.z` hoặc `<host>.tailnet.ts.net`).

## 2. HTTP Endpoints (không cần Token, không lộ Token)
- `GET /api/health` → `{"status":"ok","name":"MY-PC","version":"1.0.0"}`
- `GET /api/info` → trả về `name`, `hostname`, `version`, `port`, `os`, `lan_ips`, `tailscale_ip`, `auth_required`, `screen_available`, `jpeg_encoder`, `power_actions_enabled`.

## 3. WebSocket (`ws://<host>:<port>/ws`)

### Xác thực bảo mật (Token)
Server hỗ trợ 3 cách gửi Token (ưu tiên so sánh hằng thời gian `hmac.compare_digest` + khoá IP tạm thời sau 5 lần sai trong 60s):
1. Query string: `ws://<host>:8765/ws?token=<TOKEN>`
2. Header HTTP: `Authorization: Bearer <TOKEN>`
3. Frame JSON đầu tiên (mặc định trên app iOS để không lộ Token trong URL):
   ```json
   {"type": "auth", "token": "<TOKEN>"}
   ```
- Thành công: server trả `{"type":"auth_ok","server_name":"...","version":"1.0.0","monitors":[...],"screen_available":true}`
- Thất bại: server trả `{"type":"auth_error","message":"..."}` và đóng kết nối (`4001` hoặc `4003`).

### Lệnh JSON (Client → Server)
| `type` | Tham số | Mô tả |
| --- | --- | --- |
| `ping` | `t` | Đo độ trễ RTT (`pong` trả lại đúng `t`) |
| `mouse_move` | `dx`, `dy` | Di chuyển chuột tương đối (hỗ trợ số thực tích luỹ) |
| `mouse_abs` | `x`, `y` (`0..1`), `monitor` | Đặt con trỏ tuyệt đối theo màn hình đang chọn |
| `mouse_click` | `button` (`left`/`right`/`middle`), `count` (`1..3`) | Click chuột |
| `mouse_down` / `mouse_up` | `button` | Nhấn giữ / thả nút chuột (drag & drop) |
| `mouse_scroll` | `dx`, `dy` | Cuộn dọc/ngang (đơn vị wheel delta) |
| `key_text` | `text` | Gõ chuỗi Unicode (hỗ trợ đầy đủ tiếng Việt qua `KEYEVENTF_UNICODE`) |
| `key_press` | `key`, `modifiers` (`["ctrl","alt","shift","win"]`) | Nhấn tổ hợp phím |
| `key_down` / `key_up` | `key` | Nhấn giữ / thả phím |
| `action` | `name`, `delay` (tuỳ chọn cho shutdown/restart) | `volume_up`, `volume_down`, `volume_mute`, `media_play_pause`, `media_next`, `media_prev`, `media_stop`, `lock`, `sleep`, `screen_off`, `restart`, `shutdown`, `abort_shutdown`, `task_manager`, `show_desktop`, `switch_window`, `screenshot` |
| `list_monitors` | — | Trả danh sách màn hình `{ "type": "monitors", "monitors": [...] }` |
| `stream_start` | `monitor`, `fps`, `quality`, `scale` | Bắt đầu truyền màn hình JPEG |
| `stream_config` | `monitor`, `fps`, `quality`, `scale` | Cập nhật thông số stream đang chạy |
| `stream_stop` | — | Dừng stream màn hình |

### Binary Screen Frame (Server → Client)
Header 9 byte Big-Endian + dữ liệu JPEG thô:
- Byte `0`: `0x01` (loại frame: JPEG)
- Byte `1..2`: `uint16` width
- Byte `3..4`: `uint16` height
- Byte `5..8`: `uint32` sequence number
- Byte `9..`: bytes ảnh JPEG

## 4. Deep Link ghép đôi iOS
```
remotemouse://pair?name=MY-PC&lan=192.168.1.10&ts=100.64.0.5&port=8765&token=<TOKEN>
```
