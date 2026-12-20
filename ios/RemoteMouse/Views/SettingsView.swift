import SwiftUI

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var connection: ConnectionManager

    var body: some View {
        NavigationStack {
            Form {
                Section("Trackpad") {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Độ nhạy con trỏ")
                            Spacer()
                            Text(String(format: "%.1fx", settings.pointerSensitivity))
                                .foregroundColor(.secondary)
                        }
                        Slider(value: $settings.pointerSensitivity, in: 0.6...3.5, step: 0.1)
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Tốc độ cuộn")
                            Spacer()
                            Text(String(format: "%.1fx", settings.scrollSpeed))
                                .foregroundColor(.secondary)
                        }
                        Slider(value: $settings.scrollSpeed, in: 0.4...2.5, step: 0.1)
                    }

                    Toggle("Cuộn tự nhiên (Natural Scroll)", isOn: $settings.naturalScroll)
                    Toggle("Chạm để click (Tap to Click)", isOn: $settings.tapToClick)
                    Toggle("Rung phản hồi (Haptics)", isOn: $settings.hapticsEnabled)
                }

                Section("Xem màn hình mặc định") {
                    Stepper("Tốc độ khung hình: \(settings.streamFPS) fps", value: $settings.streamFPS, in: 4...24, step: 2)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Chất lượng JPEG")
                            Spacer()
                            Text("\(settings.streamQuality)%")
                                .foregroundColor(.secondary)
                        }
                        Slider(
                            value: Binding(
                                get: { Double(settings.streamQuality) },
                                set: { settings.streamQuality = Int($0.rounded()) }
                            ),
                            in: 30...85,
                            step: 5
                        )
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Tỉ lệ thu nhỏ")
                            Spacer()
                            Text("\(Int(settings.streamScale * 100))%")
                                .foregroundColor(.secondary)
                        }
                        Slider(value: $settings.streamScale, in: 0.4...1.0, step: 0.05)
                    }
                }

                Section("Kết nối & Bảo mật") {
                    Toggle("Tự động kết nối khi mở app", isOn: $settings.autoConnect)

                    Button("Quản lý Laptop / mDNS / Tailscale / Token") {
                        dismiss()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                            connection.showConnectionSheet = true
                        }
                    }

                    Button("Xoá mã Token đã lưu", role: .destructive) {
                        settings.saveToken("")
                        connection.disconnect(manual: true)
                    }
                }

                Section("Thông tin") {
                    HStack {
                        Text("Phiên bản")
                        Spacer()
                        Text("1.0.0")
                            .foregroundColor(.secondary)
                    }
                    HStack {
                        Text("Giao thức")
                        Spacer()
                        Text("WebSocket + mDNS + Tailscale")
                            .foregroundColor(.secondary)
                    }
                }
            }
            .navigationTitle("Cài đặt")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Xong") { dismiss() }
                }
            }
        }
    }
}
