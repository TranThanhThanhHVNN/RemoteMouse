import Foundation

struct ServerConfig: Codable, Equatable, Identifiable {
    var id: String
    var name: String
    var lanHost: String
    var tailscaleHost: String
    var port: Int

    init(
        id: String = UUID().uuidString,
        name: String = "Laptop Windows",
        lanHost: String = "",
        tailscaleHost: String = "",
        port: Int = 8765
    ) {
        self.id = id
        self.name = name
        self.lanHost = lanHost
        self.tailscaleHost = tailscaleHost
        self.port = port
    }

    var isConfigured: Bool {
        !lanHost.trimmingCharacters(in: .whitespaces).isEmpty ||
        !tailscaleHost.trimmingCharacters(in: .whitespaces).isEmpty
    }

    /// Parses a pairing URI: remotemouse://pair?name=PC&lan=192.168.1.5&ts=100.x.y.z&port=8765&token=XXX
    static func parsePairingString(_ raw: String) -> (config: ServerConfig, token: String?)? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed),
              url.scheme?.lowercased() == "remotemouse",
              let comps = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return nil
        }

        let items = comps.queryItems ?? []
        func val(_ key: String) -> String {
            items.first(where: { $0.name.lowercased() == key })?.value?.trimmingCharacters(in: .whitespaces) ?? ""
        }

        let name = val("name").isEmpty ? "Laptop Windows" : val("name")
        let lan = val("lan")
        let ts = val("ts")
        let port = Int(val("port")) ?? 8765
        let token = val("token")

        guard !lan.isEmpty || !ts.isEmpty || !token.isEmpty else {
            return nil
        }

        let cfg = ServerConfig(
            id: name.lowercased().replacingOccurrences(of: " ", with: "-"),
            name: name,
            lanHost: lan,
            tailscaleHost: ts,
            port: max(1, min(65535, port))
        )
        return (cfg, token.isEmpty ? nil : token)
    }
}

struct DiscoveredHost: Identifiable, Equatable, Hashable {
    let id: String
    let serviceName: String
    let displayName: String
    let host: String
    let port: Int
    let tailscaleIP: String?
    let version: String?

    var addressLabel: String {
        "\(host):\(port)"
    }
}
