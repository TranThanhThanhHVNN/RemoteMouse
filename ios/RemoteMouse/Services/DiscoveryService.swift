import Combine
import Foundation
import Network

@MainActor
final class DiscoveryService: ObservableObject {
    @Published private(set) var hosts: [DiscoveredHost] = []
    @Published private(set) var isScanning: Bool = false
    @Published private(set) var errorMessage: String?

    private var browser: NWBrowser?
    private var resolvers: [String: NWConnection] = [:]
    private let queue = DispatchQueue(label: "com.remotemouse.discovery")

    func start() {
        stop()
        errorMessage = nil
        let params = NWParameters.tcp
        params.includePeerToPeer = true
        let descriptor = NWBrowser.Descriptor.bonjourWithTXTRecord(type: "_remotemouse._tcp", domain: nil)
        let newBrowser = NWBrowser(for: descriptor, using: params)

        newBrowser.stateUpdateHandler = { [weak self] state in
            Task { @MainActor [weak self] in
                guard let self else { return }
                switch state {
                case .ready:
                    self.isScanning = true
                    self.errorMessage = nil
                case .failed(let err):
                    self.isScanning = false
                    self.errorMessage = "Không thể quét mDNS: \(err.localizedDescription)"
                case .cancelled:
                    self.isScanning = false
                default:
                    break
                }
            }
        }

        newBrowser.browseResultsChangedHandler = { [weak self] results, _ in
            Task { @MainActor [weak self] in
                self?.processResults(results)
            }
        }

        browser = newBrowser
        isScanning = true
        newBrowser.start(queue: queue)
    }

    func stop() {
        browser?.cancel()
        browser = nil
        for conn in resolvers.values {
            conn.cancel()
        }
        resolvers.removeAll()
        isScanning = false
    }

    func refresh() {
        hosts.removeAll()
        start()
    }

    private func processResults(_ results: Set<NWBrowser.Result>) {
        var activeIDs = Set<String>()

        for result in results {
            guard case let .service(name, type, domain, _) = result.endpoint else { continue }
            let id = "\(name).\(type).\(domain)"
            activeIDs.insert(id)

            var displayName = name
            var port = 8765
            var tsIP: String?
            var version: String?

            if case let .bonjour(txt) = result.metadata {
                if let entry = txt.getEntry(for: "name"), case let .string(v) = entry, !v.isEmpty {
                    displayName = v
                }
                if let entry = txt.getEntry(for: "port"), case let .string(v) = entry, let p = Int(v) {
                    port = p
                }
                if let entry = txt.getEntry(for: "ts"), case let .string(v) = entry, !v.isEmpty {
                    tsIP = v
                }
                if let entry = txt.getEntry(for: "version"), case let .string(v) = entry, !v.isEmpty {
                    version = v
                }
            }

            // Skip re-resolving if already resolved with the same id.
            if hosts.contains(where: { $0.id == id }) || resolvers[id] != nil {
                continue
            }

            resolveEndpoint(
                id: id,
                serviceName: name,
                displayName: displayName,
                fallbackPort: port,
                tailscaleIP: tsIP,
                version: version,
                endpoint: result.endpoint
            )
        }

        // Remove stale entries no longer advertised.
        hosts.removeAll { !activeIDs.contains($0.id) }
        for (id, conn) in resolvers where !activeIDs.contains(id) {
            conn.cancel()
            resolvers.removeValue(forKey: id)
        }
    }

    private func resolveEndpoint(
        id: String,
        serviceName: String,
        displayName: String,
        fallbackPort: Int,
        tailscaleIP: String?,
        version: String?,
        endpoint: NWEndpoint
    ) {
        let params = NWParameters.tcp
        params.requiredInterfaceType = .wifi
        let conn = NWConnection(to: endpoint, using: params)
        resolvers[id] = conn

        conn.stateUpdateHandler = { [weak self, weak conn] state in
            guard let conn else { return }
            switch state {
            case .ready:
                let remote = conn.currentPath?.remoteEndpoint
                var resolvedHost: String?
                var resolvedPort = fallbackPort

                if case let .hostPort(host, port)? = remote {
                    resolvedPort = Int(port.rawValue)
                    switch host {
                    case .ipv4(let ipv4):
                        resolvedHost = ipv4.debugDescription.components(separatedBy: "%").first
                    case .ipv6(let ipv6):
                        resolvedHost = ipv6.debugDescription.components(separatedBy: "%").first
                    case .name(let hostname, _):
                        resolvedHost = hostname
                    @unknown default:
                        break
                    }
                }
                conn.cancel()

                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.resolvers.removeValue(forKey: id)
                    guard let hostIP = resolvedHost, !hostIP.isEmpty else { return }
                    let discovered = DiscoveredHost(
                        id: id,
                        serviceName: serviceName,
                        displayName: displayName,
                        host: hostIP,
                        port: resolvedPort,
                        tailscaleIP: tailscaleIP,
                        version: version
                    )
                    if let idx = self.hosts.firstIndex(where: { $0.id == id }) {
                        self.hosts[idx] = discovered
                    } else {
                        self.hosts.append(discovered)
                    }
                }
            case .failed, .cancelled:
                Task { @MainActor [weak self] in
                    self?.resolvers.removeValue(forKey: id)
                }
            default:
                break
            }
        }

        conn.start(queue: queue)
    }
}
