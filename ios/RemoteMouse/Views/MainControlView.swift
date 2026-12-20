import SwiftUI

struct MainControlView: View {
    @EnvironmentObject private var connection: ConnectionManager
    @EnvironmentObject private var settings: AppSettings
    @State private var selectedTab: Int = 0
    @State private var showSettings: Bool = false

    var body: some View {
        ZStack(alignment: .top) {
            Color(red: 0.05, green: 0.07, blue: 0.11).ignoresSafeArea()

            VStack(spacing: 0) {
                headerBar

                TabView(selection: $selectedTab) {
                    TrackpadView()
                        .tabItem {
                            Label("Trackpad", systemImage: "rectangle.and.hand.point.up.left.fill")
                        }
                        .tag(0)

                    ScreenView(isActiveTab: selectedTab == 1)
                        .tabItem {
                            Label("Màn hình", systemImage: "display")
                        }
                        .tag(1)

                    KeyboardView()
                        .tabItem {
                            Label("Bàn phím", systemImage: "keyboard")
                        }
                        .tag(2)

                    ControlsView()
                        .tabItem {
                            Label("Điều khiển", systemImage: "slider.horizontal.3")
                        }
                        .tag(3)
                }
                .tint(Color.blue)
            }

            if let banner = connection.statusBanner {
                Text(banner)
                    .font(.footnote.weight(.medium))
                    .foregroundColor(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Color.black.opacity(0.82))
                    .clipShape(Capsule())
                    .overlay(Capsule().stroke(Color.white.opacity(0.18), lineWidth: 1))
                    .padding(.top, 56)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .animation(.easeInOut(duration: 0.2), value: connection.statusBanner)
            }
        }
        .sheet(isPresented: $connection.showConnectionSheet) {
            ConnectionView()
        }
        .sheet(isPresented: $showSettings) {
            SettingsView()
        }
    }

    private var headerBar: some View {
        HStack(spacing: 10) {
            Button {
                connection.showConnectionSheet = true
            } label: {
                HStack(spacing: 8) {
                    Circle()
                        .fill(statusColor)
                        .frame(width: 9, height: 9)

                    VStack(alignment: .leading, spacing: 1) {
                        Text(headerTitle)
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(.white)
                            .lineLimit(1)
                        Text(headerSubtitle)
                            .font(.caption2)
                            .foregroundColor(.white.opacity(0.65))
                            .lineLimit(1)
                    }

                    if connection.isConnected {
                        Text(connection.activeRoute.shortBadge)
                            .font(.caption2.weight(.bold))
                            .foregroundColor(routeTint)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(routeTint.opacity(0.16))
                            .clipShape(Capsule())
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color.white.opacity(0.06))
                .clipShape(RoundedRectangle(cornerRadius: 12))
            }

            Spacer()

            if !connection.isConnected {
                Button {
                    Task { await connection.autoConnect() }
                } label: {
                    Label("Kết nối", systemImage: "bolt.horizontal.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 7)
                        .background(Color.blue)
                        .clipShape(Capsule())
                }
            }

            Button {
                showSettings = true
            } label: {
                Image(systemName: "gearshape.fill")
                    .font(.body)
                    .foregroundColor(.white.opacity(0.85))
                    .frame(width: 34, height: 34)
                    .background(Color.white.opacity(0.07))
                    .clipShape(Circle())
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 6)
        .padding(.bottom, 8)
        .background(Color(red: 0.06, green: 0.09, blue: 0.14))
    }

    private var statusColor: Color {
        switch connection.phase {
        case .connected: return .green
        case .connecting, .authenticating: return .yellow
        case .failed: return .red
        case .disconnected: return .gray
        }
    }

    private var routeTint: Color {
        switch connection.activeRoute {
        case .wifiMDNS, .lanDirect: return .green
        case .tailscale: return .cyan
        case .none: return .gray
        }
    }

    private var headerTitle: String {
        switch connection.phase {
        case .connected:
            return connection.connectedServerName.isEmpty ? settings.serverConfig.name : connection.connectedServerName
        case .connecting:
            return "Đang kết nối…"
        case .authenticating:
            return "Đang xác thực Token…"
        case .failed:
            return "Lỗi kết nối"
        case .disconnected:
            return "Chưa kết nối laptop"
        }
    }

    private var headerSubtitle: String {
        switch connection.phase {
        case .connected:
            let ping = connection.latencyMs.map { "\($0) ms" } ?? "…"
            return "\(connection.activeHostLabel) • \(ping)"
        case .connecting(let label):
            return label
        case .authenticating:
            return connection.activeHostLabel
        case .failed(let message):
            return message
        case .disconnected:
            return "Chạm để tìm Wi-Fi mDNS hoặc Tailscale"
        }
    }
}
