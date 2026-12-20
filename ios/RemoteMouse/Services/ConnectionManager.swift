import Combine
import Foundation
import UIKit

@MainActor
final class ConnectionManager: ObservableObject {
    @Published private(set) var phase: ConnectionPhase = .disconnected
    @Published private(set) var activeRoute: ConnectionRoute = .none
    @Published private(set) var activeHostLabel: String = ""
    @Published private(set) var connectedServerName: String = ""
    @Published private(set) var latencyMs: Int?
    @Published private(set) var monitors: [MonitorInfo] = []
    @Published private(set) var selectedMonitorIndex: Int = 0
    @Published private(set) var screenAvailable: Bool = false
    @Published private(set) var isStreaming: Bool = false
    @Published private(set) var screenImage: UIImage?
    @Published private(set) var screenResolutionText: String = ""
    @Published private(set) var measuredFPS: Int = 0
    @Published var statusBanner: String?
    @Published var showConnectionSheet: Bool = false

    private weak var settings: AppSettings?
    private weak var discovery: DiscoveryService?

    private var urlSession: URLSession?
    private var webSocketTask: URLSessionWebSocketTask?
    private var pingTimer: Timer?
    private var frameCountWindow: Int = 0
    private var fpsWindowStart: Date = Date()
    private var isDecodingFrame: Bool = false
    private var manuallyDisconnected: Bool = false
    private var statusClearTask: Task<Void, Never>?

    func attach(settings: AppSettings, discovery: DiscoveryService) {
        self.settings = settings
        self.discovery = discovery
    }

    var isConnected: Bool {
        phase.isConnected
    }

    func handlePairingURL(_ url: URL) {
        guard let parsed = ServerConfig.parsePairingString(url.absoluteString) else {
            showBanner("Link ghép đôi không hợp lệ")
            return
        }
        applyPairing(config: parsed.config, token: parsed.token)
    }

    func applyPairing(config: ServerConfig, token: String?) {
        guard let settings else { return }
        settings.serverConfig = config
        if let token, !token.isEmpty {
            settings.saveToken(token)
        }
        HapticsManager.success(enabled: settings.hapticsEnabled)
        showBanner("Đã nhập cấu hình \(config.name)")
        Task {
            await autoConnect()
        }
    }

    func connectToDiscovered(_ host: DiscoveredHost) {
        guard let settings else { return }
        var cfg = settings.serverConfig
        cfg.name = host.displayName
        cfg.lanHost = host.host
        cfg.port = host.port
        if let ts = host.tailscaleIP, !ts.isEmpty {
            cfg.tailscaleHost = ts
        }
        settings.serverConfig = cfg

        let token = settings.loadToken()
        guard !token.isEmpty else {
            showConnectionSheet = true
            showBanner("Vui lòng nhập mã Token từ Windows Server")
            return
        }
        connect(host: host.host, port: host.port, route: .wifiMDNS, token: token)
    }

    /// Tries Wi-Fi mDNS first, then saved LAN IP, and automatically falls back to Tailscale.
    func autoConnect() async {
        guard let settings else { return }
        let token = settings.loadToken()
        guard !token.isEmpty else {
            phase = .disconnected
            showConnectionSheet = true
            return
        }

        manuallyDisconnected = false
        let cfg = settings.serverConfig

        var candidates: [(host: String, port: Int, route: ConnectionRoute, timeout: TimeInterval)] = []

        // 1. Discovered mDNS hosts on current Wi-Fi
        if let discovered = discovery?.hosts, !discovered.isEmpty {
            let sorted = discovered.sorted { lhs, rhs in
                let lMatch = lhs.displayName.lowercased() == cfg.name.lowercased()
                let rMatch = rhs.displayName.lowercased() == cfg.name.lowercased()
                return lMatch && !rMatch
            }
            for item in sorted {
                candidates.append((item.host, item.port, .wifiMDNS, 2.0))
                if cfg.tailscaleHost.isEmpty, let ts = item.tailscaleIP, !ts.isEmpty {
                    candidates.append((ts, item.port, .tailscale, 3.5))
                }
            }
        }

        // 2. Saved LAN IP
        let cleanLAN = cfg.lanHost.trimmingCharacters(in: .whitespaces)
        if !cleanLAN.isEmpty, !candidates.contains(where: { $0.host == cleanLAN && $0.port == cfg.port }) {
            candidates.append((cleanLAN, cfg.port, .lanDirect, 2.2))
        }

        // 3. Tailscale IP / MagicDNS fallback
        let cleanTS = cfg.tailscaleHost.trimmingCharacters(in: .whitespaces)
        if !cleanTS.isEmpty, !candidates.contains(where: { $0.host == cleanTS && $0.port == cfg.port }) {
            candidates.append((cleanTS, cfg.port, .tailscale, 4.0))
        }

        guard !candidates.isEmpty else {
            phase = .failed(message: "Chưa tìm thấy laptop qua Wi-Fi và chưa đặt địa chỉ Tailscale.")
            showConnectionSheet = true
            return
        }

        for candidate in candidates {
            phase = .connecting(label: "Đang thử \(candidate.route.shortBadge) (\(candidate.host))…")
            if await probeHealth(host: candidate.host, port: candidate.port, timeout: candidate.timeout) {
                connect(host: candidate.host, port: candidate.port, route: candidate.route, token: token)
                return
            }
        }

        phase = .failed(message: "Không thể kết nối qua Wi-Fi lẫn Tailscale. Hãy kiểm tra server Windows.")
    }

    func connectManual(host: String, port: Int, route: ConnectionRoute) {
        guard let settings else { return }
        let token = settings.loadToken()
        guard !token.isEmpty else {
            showBanner("Vui lòng nhập mã Token trước khi kết nối")
            return
        }
        manuallyDisconnected = false
        connect(host: host.trimmingCharacters(in: .whitespaces), port: port, route: route, token: token)
    }

    func disconnect(manual: Bool = true) {
        manuallyDisconnected = manual
        stopPingTimer()
        isStreaming = false
        webSocketTask?.cancel(with: .goingAway, reason: nil)
        webSocketTask = nil
        urlSession?.invalidateAndCancel()
        urlSession = nil
        phase = .disconnected
        activeRoute = .none
        activeHostLabel = ""
        latencyMs = nil
    }

    private func probeHealth(host: String, port: Int, timeout: TimeInterval) async -> Bool {
        let formattedHost = host.contains(":") && !host.hasPrefix("[") ? "[\(host)]" : host
        guard let url = URL(string: "http://\(formattedHost):\(port)/api/health") else { return false }
        var req = URLRequest(url: url)
        req.timeoutInterval = timeout
        req.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData

        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else { return false }
            if let decoded = try? JSONDecoder().decode(ServerHealthResponse.self, from: data) {
                return decoded.status == "ok"
            }
            return true
        } catch {
            return false
        }
    }

    private func connect(host: String, port: Int, route: ConnectionRoute, token: String) {
        disconnect(manual: false)

        let formattedHost = host.contains(":") && !host.hasPrefix("[") ? "[\(host)]" : host
        guard let url = URL(string: "ws://\(formattedHost):\(port)/ws") else {
            phase = .failed(message: "Địa chỉ không hợp lệ: \(host):\(port)")
            return
        }

        phase = .connecting(label: "\(route.shortBadge) • \(host):\(port)")
        activeRoute = route
        activeHostLabel = "\(host):\(port)"

        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 8
        config.waitsForConnectivity = false
        let session = URLSession(configuration: config)
        urlSession = session

        let task = session.webSocketTask(with: url)
        webSocketTask = task
        task.resume()

        phase = .authenticating
        sendRawJSON(["type": "auth", "token": token])
        receiveLoop(for: task)
    }

    private func receiveLoop(for task: URLSessionWebSocketTask) {
        task.receive { [weak self] result in
            Task { @MainActor [weak self] in
                guard let self, self.webSocketTask === task else { return }
                switch result {
                case .success(let message):
                    switch message {
                    case .string(let text):
                        self.handleIncomingText(text)
                    case .data(let data):
                        self.handleIncomingBinary(data)
                    @unknown default:
                        break
                    }
                    self.receiveLoop(for: task)
                case .failure(let error):
                    let wasConnected = self.isConnected
                    self.stopPingTimer()
                    self.isStreaming = false
                    self.webSocketTask = nil
                    self.activeRoute = .none
                    self.latencyMs = nil
                    if !self.manuallyDisconnected {
                        self.phase = .failed(message: wasConnected ? "Mất kết nối tới laptop." : "Kết nối thất bại: \(error.localizedDescription)")
                    } else {
                        self.phase = .disconnected
                    }
                }
            }
        }
    }

    private func handleIncomingText(_ text: String) {
        guard let data = text.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = json["type"] as? String else {
            return
        }

        switch type {
        case "auth_ok":
            phase = .connected
            connectedServerName = (json["server_name"] as? String) ?? settings?.serverConfig.name ?? "Windows PC"
            screenAvailable = (json["screen_available"] as? Bool) ?? false
            if let rawMonitors = json["monitors"],
               let monData = try? JSONSerialization.data(withJSONObject: rawMonitors),
               let parsed = try? JSONDecoder().decode([MonitorInfo].self, from: monData) {
                monitors = parsed
                if let primary = parsed.first(where: { $0.primary == 1 }) {
                    selectedMonitorIndex = primary.index
                } else {
                    selectedMonitorIndex = parsed.first?.index ?? 0
                }
            }
            if let settings, !activeHostLabel.isEmpty, activeRoute == .wifiMDNS {
                var cfg = settings.serverConfig
                cfg.name = connectedServerName
                if let hostOnly = activeHostLabel.components(separatedBy: ":").first {
                    cfg.lanHost = hostOnly
                }
                settings.serverConfig = cfg
            }
            showConnectionSheet = false
            HapticsManager.success(enabled: settings?.hapticsEnabled ?? true)
            startPingTimer()
            sendPing()

        case "auth_error":
            let msg = (json["message"] as? String) ?? "Mã Token không hợp lệ"
            disconnect(manual: true)
            phase = .failed(message: msg)
            showConnectionSheet = true
            HapticsManager.warning(enabled: settings?.hapticsEnabled ?? true)

        case "pong":
            if let sent = json["t"] as? Double {
                let rtt = (Date().timeIntervalSince1970 - sent) * 1000.0
                latencyMs = max(1, Int(rtt.rounded()))
            }

        case "monitors":
            if let rawMonitors = json["monitors"],
               let monData = try? JSONSerialization.data(withJSONObject: rawMonitors),
               let parsed = try? JSONDecoder().decode([MonitorInfo].self, from: monData) {
                monitors = parsed
            }

        case "status":
            if let msg = json["message"] as? String, !msg.isEmpty {
                showBanner(msg)
            }

        case "error":
            if let msg = json["message"] as? String, !msg.isEmpty {
                showBanner(msg)
            }

        default:
            break
        }
    }

    private func handleIncomingBinary(_ data: Data) {
        guard !isDecodingFrame, let packet = ScreenFramePacket.parse(from: data) else { return }
        isDecodingFrame = true

        DispatchQueue.global(qos: .userInteractive).async { [weak self] in
            let image = UIImage(data: packet.jpegData)
            DispatchQueue.main.async {
                guard let self else { return }
                self.isDecodingFrame = false
                if let image {
                    self.screenImage = image
                    self.screenResolutionText = "\(packet.width)×\(packet.height)"
                    self.frameCountWindow += 1
                    let now = Date()
                    let elapsed = now.timeIntervalSince(self.fpsWindowStart)
                    if elapsed >= 1.0 {
                        self.measuredFPS = Int((Double(self.frameCountWindow) / elapsed).rounded())
                        self.frameCountWindow = 0
                        self.fpsWindowStart = now
                    }
                }
            }
        }
    }

    private func startPingTimer() {
        stopPingTimer()
        pingTimer = Timer.scheduledTimer(withTimeInterval: 3.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.sendPing()
            }
        }
    }

    private func stopPingTimer() {
        pingTimer?.invalidate()
        pingTimer = nil
    }

    private func showBanner(_ message: String) {
        statusBanner = message
        statusClearTask?.cancel()
        statusClearTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_800_000_000)
            guard !Task.isCancelled else { return }
            self?.statusBanner = nil
        }
    }

    // MARK: - Outgoing commands

    private func sendRawJSON(_ dict: [String: Any]) {
        guard let task = webSocketTask,
              let data = try? JSONSerialization.data(withJSONObject: dict),
              let text = String(data: data, encoding: .utf8) else {
            return
        }
        task.send(.string(text)) { _ in }
    }

    func sendPing() {
        guard isConnected else { return }
        sendRawJSON(["type": "ping", "t": Date().timeIntervalSince1970])
    }

    func moveMouse(dx: Double, dy: Double) {
        guard isConnected else { return }
        sendRawJSON(["type": "mouse_move", "dx": dx, "dy": dy])
    }

    func moveMouseAbsolute(normX: Double, normY: Double) {
        guard isConnected else { return }
        sendRawJSON([
            "type": "mouse_abs",
            "x": max(0, min(1, normX)),
            "y": max(0, min(1, normY)),
            "monitor": selectedMonitorIndex,
        ])
    }

    func clickMouse(button: MouseButton = .left, count: Int = 1) {
        guard isConnected else { return }
        sendRawJSON(["type": "mouse_click", "button": button.rawValue, "count": count])
    }

    func mouseDown(button: MouseButton = .left) {
        guard isConnected else { return }
        sendRawJSON(["type": "mouse_down", "button": button.rawValue])
    }

    func mouseUp(button: MouseButton = .left) {
        guard isConnected else { return }
        sendRawJSON(["type": "mouse_up", "button": button.rawValue])
    }

    func scroll(dx: Double = 0, dy: Double = 0) {
        guard isConnected else { return }
        sendRawJSON(["type": "mouse_scroll", "dx": dx, "dy": dy])
    }

    func typeText(_ text: String) {
        guard isConnected, !text.isEmpty else { return }
        sendRawJSON(["type": "key_text", "text": text])
    }

    func pressKey(_ key: String, modifiers: [KeyModifier] = []) {
        guard isConnected else { return }
        sendRawJSON([
            "type": "key_press",
            "key": key,
            "modifiers": modifiers.map(\.rawValue),
        ])
    }

    func performAction(_ action: SystemAction, delay: Int = 5) {
        guard isConnected else { return }
        HapticsManager.click(enabled: settings?.hapticsEnabled ?? true)
        sendRawJSON([
            "type": "action",
            "name": action.rawValue,
            "delay": delay,
        ])
    }

    func startScreenStream() {
        guard isConnected, let settings else { return }
        isStreaming = true
        frameCountWindow = 0
        fpsWindowStart = Date()
        sendRawJSON([
            "type": "stream_start",
            "monitor": selectedMonitorIndex,
            "fps": settings.streamFPS,
            "quality": settings.streamQuality,
            "scale": settings.streamScale,
        ])
    }

    func updateStreamConfig() {
        guard isConnected, isStreaming, let settings else { return }
        sendRawJSON([
            "type": "stream_config",
            "monitor": selectedMonitorIndex,
            "fps": settings.streamFPS,
            "quality": settings.streamQuality,
            "scale": settings.streamScale,
        ])
    }

    func stopScreenStream() {
        guard isStreaming else { return }
        isStreaming = false
        sendRawJSON(["type": "stream_stop"])
    }

    func selectMonitor(_ index: Int) {
        selectedMonitorIndex = index
        if isStreaming {
            updateStreamConfig()
        }
    }
}
