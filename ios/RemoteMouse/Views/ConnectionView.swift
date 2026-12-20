import SwiftUI
import UIKit

struct ConnectionView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var discovery: DiscoveryService
    @EnvironmentObject private var connection: ConnectionManager

    @State private var nameInput: String = ""
    @State private var lanHostInput: String = ""
    @State private var tailscaleHostInput: String = ""
    @State private var portInput: String = "8765"
    @State private var tokenInput: String = ""
    @State private var showToken: Bool = false
    @State private var feedbackMessage: String?

    var body: some View {
        NavigationStack {
            List {
                // Status section
                Section("Trạng thái hiện tại") {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(connection.isConnected ? "Đã kết nối: \(connection.connectedServerName)" : statusTitle)
                                .font(.headline)
                            Text(statusDetail)
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        Spacer()
                        if connection.isConnected {
                            Button("Ngắt") {
                                connection.disconnect(manual: true)
                            }
                            .buttonStyle(.bordered)
                            .tint(.red)
                        } else {
                            Button("Tự kết nối") {
                                saveFields()
                                Task { await connection.autoConnect() }
                            }
                            .buttonStyle(.borderedProminent)
                        }
                    }

                    if let feedbackMessage {
                        Text(feedbackMessage)
                            .font(.caption)
                            .foregroundColor(.orange)
                    }
                }

                // Wi-Fi mDNS discovery section
                Section {
                    if discovery.hosts.isEmpty {
                        HStack(spacing: 10) {
                            if discovery.isScanning {
                                ProgressView()
                            } else {
                                Image(systemName: "wifi.exclamationmark")
                                    .foregroundColor(.secondary)
                            }
                            Text(discovery.isScanning
                                 ? "Đang tìm laptop qua Wi-Fi mDNS (_remotemouse._tcp)…"
                                 : "Chưa thấy laptop trên Wi-Fi hiện tại.")
                                .font(.subheadline)
                                .foregroundColor(.secondary)
                        }
                        .padding(.vertical, 4)
                    } else {
                        ForEach(discovery.hosts) { host in
                            Button {
                                saveFields()
                                connection.connectToDiscovered(host)
                            } label: {
                                HStack {
                                    Image(systemName: "laptopcomputer")
                                        .font(.title3)
                                        .foregroundColor(.blue)
                                        .frame(width: 30)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(host.displayName)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundColor(.primary)
                                        Text(host.addressLabel + (host.tailscaleIP.map { " • TS: \($0)" } ?? ""))
                                            .font(.caption)
                                            .foregroundColor(.secondary)
                                    }
                                    Spacer()
                                    Text("mDNS")
                                        .font(.caption2.weight(.bold))
                                        .foregroundColor(.green)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 3)
                                        .background(Color.green.opacity(0.15))
                                        .clipShape(Capsule())
                                }
                            }
                        }
                    }

                    if let err = discovery.errorMessage {
                        Text(err)
                            .font(.caption)
                            .foregroundColor(.red)
                    }
                } header: {
                    HStack {
                        Text("Tìm tự động qua Wi-Fi (mDNS)")
                        Spacer()
                        Button {
                            discovery.refresh()
                        } label: {
                            Label("Quét lại", systemImage: "arrow.clockwise")
                                .font(.caption)
                        }
                    }
                }

                // Manual + Tailscale fallback configuration
                Section("Cấu hình Laptop & Fallback Tailscale") {
                    TextField("Tên laptop", text: $nameInput)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                    TextField("IP Wi-Fi / LAN (ví dụ 192.168.1.10)", text: $lanHostInput)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                    TextField("Tailscale IP / MagicDNS (100.x.y.z hoặc .ts.net)", text: $tailscaleHostInput)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                    HStack {
                        Text("Cổng TCP")
                        Spacer()
                        TextField("8765", text: $portInput)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 90)
                    }

                    HStack {
                        if showToken {
                            TextField("Mã Token bảo mật", text: $tokenInput)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                        } else {
                            SecureField("Mã Token bảo mật", text: $tokenInput)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                        }
                        Button {
                            showToken.toggle()
                        } label: {
                            Image(systemName: showToken ? "eye.slash" : "eye")
                                .foregroundColor(.secondary)
                        }
                    }

                    HStack {
                        Button {
                            pasteFromClipboard()
                        } label: {
                            Label("Dán Token / Link ghép đôi", systemImage: "doc.on.clipboard")
                        }
                        Spacer()
                        Button("Lưu") {
                            saveFields()
                            feedbackMessage = "Đã lưu cấu hình vào máy (Token lưu an toàn trong Keychain)."
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }

                // Quick direct connection buttons
                Section("Kết nối thủ công") {
                    Button {
                        saveFields()
                        connection.connectManual(
                            host: settings.serverConfig.lanHost,
                            port: settings.serverConfig.port,
                            route: .lanDirect
                        )
                    } label: {
                        Label("Kết nối qua LAN (\(lanHostInput.isEmpty ? "chưa nhập" : lanHostInput))", systemImage: "wifi")
                    }
                    .disabled(lanHostInput.trimmingCharacters(in: .whitespaces).isEmpty)

                    Button {
                        saveFields()
                        connection.connectManual(
                            host: settings.serverConfig.tailscaleHost,
                            port: settings.serverConfig.port,
                            route: .tailscale
                        )
                    } label: {
                        Label("Kết nối qua Tailscale (\(tailscaleHostInput.isEmpty ? "chưa nhập" : tailscaleHostInput))", systemImage: "network")
                    }
                    .disabled(tailscaleHostInput.trimmingCharacters(in: .whitespaces).isEmpty)
                }

                Section {
                    Text("Mẹo: Khi chạy server trên Windows 11, sao chép dòng link `remotemouse://pair?...` rồi bấm \"Dán Token / Link ghép đôi\" để tự động điền cả IP LAN, Tailscale IP và Token.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            .navigationTitle("Kết nối Laptop")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Xong") { dismiss() }
                }
            }
            .onAppear {
                loadFields()
                if !discovery.isScanning {
                    discovery.start()
                }
            }
        }
    }

    private var statusTitle: String {
        switch connection.phase {
        case .connected: return "Đã kết nối"
        case .connecting: return "Đang kết nối…"
        case .authenticating: return "Đang xác thực…"
        case .failed: return "Kết nối thất bại"
        case .disconnected: return "Chưa kết nối"
        }
    }

    private var statusDetail: String {
        switch connection.phase {
        case .connected:
            let ping = connection.latencyMs.map { "\($0) ms" } ?? "…"
            return "\(connection.activeRoute.rawValue) • \(connection.activeHostLabel) • \(ping)"
        case .connecting(let label):
            return label
        case .authenticating:
            return "Đang kiểm tra mã Token với Windows Server"
        case .failed(let msg):
            return msg
        case .disconnected:
            return "Tự ưu tiên Wi-Fi mDNS, mất LAN sẽ tự fallback Tailscale."
        }
    }

    private func loadFields() {
        let cfg = settings.serverConfig
        nameInput = cfg.name
        lanHostInput = cfg.lanHost
        tailscaleHostInput = cfg.tailscaleHost
        portInput = String(cfg.port)
        tokenInput = settings.loadToken()
    }

    private func saveFields() {
        let parsedPort = max(1, min(65535, Int(portInput.trimmingCharacters(in: .whitespaces)) ?? 8765))
        var cfg = settings.serverConfig
        cfg.name = nameInput.trimmingCharacters(in: .whitespaces).isEmpty ? "Laptop Windows" : nameInput.trimmingCharacters(in: .whitespaces)
        cfg.lanHost = lanHostInput.trimmingCharacters(in: .whitespaces)
        cfg.tailscaleHost = tailscaleHostInput.trimmingCharacters(in: .whitespaces)
        cfg.port = parsedPort
        settings.serverConfig = cfg
        settings.saveToken(tokenInput)
        portInput = String(parsedPort)
    }

    private func pasteFromClipboard() {
        guard let raw = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else {
            feedbackMessage = "Clipboard đang trống."
            return
        }
        if let parsed = ServerConfig.parsePairingString(raw) {
            nameInput = parsed.config.name
            lanHostInput = parsed.config.lanHost
            tailscaleHostInput = parsed.config.tailscaleHost
            portInput = String(parsed.config.port)
            if let token = parsed.token {
                tokenInput = token
            }
            saveFields()
            feedbackMessage = "Đã nhập link ghép đôi cho \(parsed.config.name)."
            HapticsManager.success(enabled: settings.hapticsEnabled)
        } else {
            tokenInput = raw
            settings.saveToken(raw)
            feedbackMessage = "Đã dán mã Token từ clipboard."
            HapticsManager.click(enabled: settings.hapticsEnabled)
        }
    }
}
