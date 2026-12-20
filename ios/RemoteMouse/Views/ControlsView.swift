import SwiftUI

struct ControlsView: View {
    @EnvironmentObject private var connection: ConnectionManager
    @EnvironmentObject private var settings: AppSettings

    @State private var confirmAction: PowerConfirm?

    private struct PowerConfirm: Identifiable {
        let id = UUID()
        let title: String
        let message: String
        let action: SystemAction
        let delay: Int
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                // Volume controls
                controlCard(title: "Âm lượng", systemImage: "speaker.wave.3.fill") {
                    HStack(spacing: 10) {
                        actionButton(label: "Giảm", icon: "speaker.minus.fill", color: .indigo) {
                            connection.performAction(.volumeDown)
                        }
                        actionButton(label: "Tắt tiếng", icon: "speaker.slash.fill", color: .orange) {
                            connection.performAction(.volumeMute)
                        }
                        actionButton(label: "Tăng", icon: "speaker.plus.fill", color: .blue) {
                            connection.performAction(.volumeUp)
                        }
                    }
                }

                // Media playback controls
                controlCard(title: "Media (YouTube / Spotify / VLC)", systemImage: "play.circle.fill") {
                    VStack(spacing: 10) {
                        HStack(spacing: 10) {
                            actionButton(label: "Trước", icon: "backward.fill", color: .teal) {
                                connection.performAction(.mediaPrev)
                            }
                            actionButton(label: "Phát / Dừng", icon: "playpause.fill", color: .green) {
                                connection.performAction(.mediaPlayPause)
                            }
                            actionButton(label: "Tiếp", icon: "forward.fill", color: .teal) {
                                connection.performAction(.mediaNext)
                            }
                        }
                        actionButton(label: "Dừng hẳn (Stop)", icon: "stop.fill", color: .gray, height: 42) {
                            connection.performAction(.mediaStop)
                        }
                    }
                }

                // Quick Windows utilities
                controlCard(title: "Tiện ích nhanh", systemImage: "sparkles") {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                        actionButton(label: "Thu nhỏ (Win+D)", icon: "menubar.dock.rectangle", color: .blue, height: 52) {
                            connection.performAction(.showDesktop)
                        }
                        actionButton(label: "Đổi cửa sổ", icon: "square.on.square", color: .cyan, height: 52) {
                            connection.performAction(.switchWindow)
                        }
                        actionButton(label: "Task Manager", icon: "gauge.with.dots.needle.67percent", color: .purple, height: 52) {
                            connection.performAction(.taskManager)
                        }
                        actionButton(label: "Chụp màn hình", icon: "camera.viewfinder", color: .mint, height: 52) {
                            connection.performAction(.screenshot)
                        }
                    }
                }

                // Lock / Power controls
                controlCard(title: "Khoá & Nguồn máy", systemImage: "power") {
                    VStack(spacing: 10) {
                        HStack(spacing: 10) {
                            actionButton(label: "Khoá máy", icon: "lock.fill", color: .yellow, height: 58) {
                                connection.performAction(.lock)
                            }
                            actionButton(label: "Tắt màn hình", icon: "moon.zzz.fill", color: .indigo, height: 58) {
                                connection.performAction(.screenOff)
                            }
                        }

                        HStack(spacing: 10) {
                            actionButton(label: "Ngủ (Sleep)", icon: "bed.double.fill", color: .orange, height: 58) {
                                confirmAction = PowerConfirm(
                                    title: "Đưa laptop vào chế độ Ngủ?",
                                    message: "Laptop Windows sẽ tạm nghỉ và có thể ngắt kết nối RemoteMouse.",
                                    action: .sleep,
                                    delay: 0
                                )
                            }
                            actionButton(label: "Khởi động lại", icon: "arrow.clockwise.circle.fill", color: .orange, height: 58) {
                                confirmAction = PowerConfirm(
                                    title: "Khởi động lại Windows?",
                                    message: "Laptop sẽ khởi động lại sau 5 giây. Bạn có thể bấm Huỷ ngay nếu đổi ý.",
                                    action: .restart,
                                    delay: 5
                                )
                            }
                        }

                        HStack(spacing: 10) {
                            actionButton(label: "Tắt máy (Shutdown)", icon: "power.circle.fill", color: .red, height: 54) {
                                confirmAction = PowerConfirm(
                                    title: "Tắt laptop Windows?",
                                    message: "Laptop sẽ tắt hoàn toàn sau 5 giây.",
                                    action: .shutdown,
                                    delay: 5
                                )
                            }
                            actionButton(label: "Huỷ tắt / restart", icon: "xmark.circle.fill", color: .gray, height: 54) {
                                connection.performAction(.abortShutdown)
                            }
                        }
                    }
                }
            }
            .padding(14)
        }
        .alert(item: $confirmAction) { confirm in
            Alert(
                title: Text(confirm.title),
                message: Text(confirm.message),
                primaryButton: .destructive(Text("Xác nhận")) {
                    HapticsManager.warning(enabled: settings.hapticsEnabled)
                    connection.performAction(confirm.action, delay: confirm.delay)
                },
                secondaryButton: .cancel(Text("Huỷ"))
            )
        }
    }

    private func controlCard<Content: View>(title: String, systemImage: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(title, systemImage: systemImage)
                .font(.subheadline.weight(.semibold))
                .foregroundColor(.white.opacity(0.9))
            content()
        }
        .padding(14)
        .background(Color.white.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(Color.white.opacity(0.08), lineWidth: 1))
    }

    private func actionButton(
        label: String,
        icon: String,
        color: Color,
        height: CGFloat = 64,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.title3)
                Text(label)
                    .font(.caption.weight(.semibold))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
            }
            .frame(maxWidth: .infinity, minHeight: height)
            .foregroundColor(.white)
            .background(color.opacity(0.24))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(color.opacity(0.45), lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: 14))
        }
        .disabled(!connection.isConnected)
        .opacity(connection.isConnected ? 1.0 : 0.45)
    }
}
