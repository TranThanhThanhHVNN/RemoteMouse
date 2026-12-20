import Foundation

enum MouseButton: String, Codable, CaseIterable {
    case left
    case right
    case middle
}

enum ConnectionRoute: String {
    case none = "Chưa kết nối"
    case wifiMDNS = "Wi-Fi (mDNS)"
    case lanDirect = "Wi-Fi / LAN"
    case tailscale = "Tailscale"

    var shortBadge: String {
        switch self {
        case .none: return "Offline"
        case .wifiMDNS: return "mDNS"
        case .lanDirect: return "LAN"
        case .tailscale: return "Tailscale"
        }
    }
}

enum ConnectionPhase: Equatable {
    case disconnected
    case connecting(label: String)
    case authenticating
    case connected
    case failed(message: String)

    var isConnected: Bool {
        if case .connected = self { return true }
        return false
    }
}

enum KeyModifier: String, CaseIterable, Identifiable {
    case ctrl
    case alt
    case shift
    case win

    var id: String { rawValue }

    var label: String {
        switch self {
        case .ctrl: return "Ctrl"
        case .alt: return "Alt"
        case .shift: return "Shift"
        case .win: return "Win"
        }
    }
}

enum SystemAction: String, CaseIterable {
    case volumeUp = "volume_up"
    case volumeDown = "volume_down"
    case volumeMute = "volume_mute"
    case mediaPlayPause = "media_play_pause"
    case mediaNext = "media_next"
    case mediaPrev = "media_prev"
    case mediaStop = "media_stop"
    case lock = "lock"
    case sleep = "sleep"
    case screenOff = "screen_off"
    case restart = "restart"
    case shutdown = "shutdown"
    case abortShutdown = "abort_shutdown"
    case taskManager = "task_manager"
    case showDesktop = "show_desktop"
    case switchWindow = "switch_window"
    case screenshot = "screenshot"
}

struct MonitorInfo: Codable, Identifiable, Equatable {
    let index: Int
    let left: Int
    let top: Int
    let width: Int
    let height: Int
    let primary: Int?

    var id: Int { index }

    var displayName: String {
        let base = "Màn \(index + 1) (\(width)×\(height))"
        return (primary == 1) ? "\(base) ★" : base
    }
}

struct ServerHealthResponse: Codable {
    let status: String
    let name: String?
    let version: String?
}

struct ScreenFramePacket {
    let width: Int
    let height: Int
    let sequence: UInt32
    let jpegData: Data

    /// Parse binary frame: [type:1 (0x01)][width:2 BE][height:2 BE][seq:4 BE][jpeg...]
    static func parse(from data: Data) -> ScreenFramePacket? {
        guard data.count > 9 else { return nil }
        let start = data.startIndex
        guard data[start] == 0x01 else { return nil }

        let w = (Int(data[start + 1]) << 8) | Int(data[start + 2])
        let h = (Int(data[start + 3]) << 8) | Int(data[start + 4])
        let seq = (UInt32(data[start + 5]) << 24)
            | (UInt32(data[start + 6]) << 16)
            | (UInt32(data[start + 7]) << 8)
            | UInt32(data[start + 8])
        let jpeg = data.subdata(in: (start + 9)..<data.endIndex)
        return ScreenFramePacket(width: w, height: h, sequence: seq, jpegData: jpeg)
    }
}
