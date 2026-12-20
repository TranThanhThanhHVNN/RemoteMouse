import Combine
import Foundation

final class AppSettings: ObservableObject {
    private let defaults = UserDefaults.standard

    private enum Keys {
        static let serverConfig = "rm.serverConfig"
        static let pointerSensitivity = "rm.pointerSensitivity"
        static let scrollSpeed = "rm.scrollSpeed"
        static let naturalScroll = "rm.naturalScroll"
        static let tapToClick = "rm.tapToClick"
        static let hapticsEnabled = "rm.hapticsEnabled"
        static let autoConnect = "rm.autoConnect"
        static let streamFPS = "rm.streamFPS"
        static let streamQuality = "rm.streamQuality"
        static let streamScale = "rm.streamScale"
    }

    @Published var serverConfig: ServerConfig {
        didSet { saveServerConfig() }
    }

    @Published var pointerSensitivity: Double {
        didSet { defaults.set(pointerSensitivity, forKey: Keys.pointerSensitivity) }
    }

    @Published var scrollSpeed: Double {
        didSet { defaults.set(scrollSpeed, forKey: Keys.scrollSpeed) }
    }

    @Published var naturalScroll: Bool {
        didSet { defaults.set(naturalScroll, forKey: Keys.naturalScroll) }
    }

    @Published var tapToClick: Bool {
        didSet { defaults.set(tapToClick, forKey: Keys.tapToClick) }
    }

    @Published var hapticsEnabled: Bool {
        didSet { defaults.set(hapticsEnabled, forKey: Keys.hapticsEnabled) }
    }

    @Published var autoConnect: Bool {
        didSet { defaults.set(autoConnect, forKey: Keys.autoConnect) }
    }

    @Published var streamFPS: Int {
        didSet { defaults.set(streamFPS, forKey: Keys.streamFPS) }
    }

    @Published var streamQuality: Int {
        didSet { defaults.set(streamQuality, forKey: Keys.streamQuality) }
    }

    @Published var streamScale: Double {
        didSet { defaults.set(streamScale, forKey: Keys.streamScale) }
    }

    init() {
        if let data = defaults.data(forKey: Keys.serverConfig),
           let decoded = try? JSONDecoder().decode(ServerConfig.self, from: data) {
            self.serverConfig = decoded
        } else {
            self.serverConfig = ServerConfig()
        }

        let sens = defaults.object(forKey: Keys.pointerSensitivity) as? Double ?? 1.8
        let scroll = defaults.object(forKey: Keys.scrollSpeed) as? Double ?? 1.0
        self.pointerSensitivity = max(0.5, min(4.0, sens))
        self.scrollSpeed = max(0.3, min(3.0, scroll))
        self.naturalScroll = defaults.object(forKey: Keys.naturalScroll) as? Bool ?? true
        self.tapToClick = defaults.object(forKey: Keys.tapToClick) as? Bool ?? true
        self.hapticsEnabled = defaults.object(forKey: Keys.hapticsEnabled) as? Bool ?? true
        self.autoConnect = defaults.object(forKey: Keys.autoConnect) as? Bool ?? true

        let fps = defaults.object(forKey: Keys.streamFPS) as? Int ?? 12
        let qual = defaults.object(forKey: Keys.streamQuality) as? Int ?? 60
        let scale = defaults.object(forKey: Keys.streamScale) as? Double ?? 0.75
        self.streamFPS = max(4, min(30, fps))
        self.streamQuality = max(25, min(90, qual))
        self.streamScale = max(0.4, min(1.0, scale))
    }

    private func saveServerConfig() {
        if let data = try? JSONEncoder().encode(serverConfig) {
            defaults.set(data, forKey: Keys.serverConfig)
        }
    }

    func saveToken(_ token: String) {
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            KeychainHelper.delete(account: "default_token")
        } else {
            KeychainHelper.save(trimmed, account: "default_token")
        }
    }

    func loadToken() -> String {
        KeychainHelper.read(account: "default_token") ?? ""
    }
}
