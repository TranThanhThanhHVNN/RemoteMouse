import SwiftUI

struct ScreenView: View {
    let isActiveTab: Bool

    @EnvironmentObject private var connection: ConnectionManager
    @EnvironmentObject private var settings: AppSettings
    @Environment(\.scenePhase) private var scenePhase

    @State private var interactionMode: ScreenInteractionMode = .pointer
    @State private var zoomScale: CGFloat = 1.0
    @State private var lastZoomScale: CGFloat = 1.0
    @State private var panOffset: CGSize = .zero
    @State private var lastPanOffset: CGSize = .zero
    @State private var showStreamSettings: Bool = false

    enum ScreenInteractionMode: String, CaseIterable {
        case pointer = "Chạm chuột"
        case zoom = "Zoom / Kéo"
    }

    var body: some View {
        VStack(spacing: 8) {
            // Controls bar
            HStack(spacing: 8) {
                Picker("Chế độ", selection: $interactionMode) {
                    ForEach(ScreenInteractionMode.allCases, id: \.self) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 190)

                Spacer()

                if connection.monitors.count > 1 {
                    Menu {
                        ForEach(connection.monitors) { mon in
                            Button {
                                connection.selectMonitor(mon.index)
                            } label: {
                                if mon.index == connection.selectedMonitorIndex {
                                    Label(mon.displayName, systemImage: "checkmark")
                                } else {
                                    Text(mon.displayName)
                                }
                            }
                        }
                    } label: {
                        Image(systemName: "display.2")
                            .font(.subheadline)
                            .foregroundColor(.white)
                            .frame(width: 34, height: 34)
                            .background(Color.white.opacity(0.08))
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                }

                Button {
                    showStreamSettings.toggle()
                } label: {
                    Image(systemName: "slider.horizontal.3")
                        .font(.subheadline)
                        .foregroundColor(.white)
                        .frame(width: 34, height: 34)
                        .background(showStreamSettings ? Color.blue : Color.white.opacity(0.08))
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                }

                Button {
                    if connection.isStreaming {
                        connection.stopScreenStream()
                    } else {
                        connection.startScreenStream()
                    }
                } label: {
                    Image(systemName: connection.isStreaming ? "pause.fill" : "play.fill")
                        .font(.subheadline)
                        .foregroundColor(.white)
                        .frame(width: 34, height: 34)
                        .background(connection.isStreaming ? Color.orange : Color.blue)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 8)

            // Expandable stream quality panel
            if showStreamSettings {
                VStack(spacing: 10) {
                    HStack {
                        Text("FPS: \(settings.streamFPS)")
                            .font(.caption)
                            .frame(width: 68, alignment: .leading)
                        Slider(
                            value: Binding(
                                get: { Double(settings.streamFPS) },
                                set: { settings.streamFPS = Int($0.rounded()); connection.updateStreamConfig() }
                            ),
                            in: 4...24,
                            step: 1
                        )
                    }
                    HStack {
                        Text("Chất lượng: \(settings.streamQuality)%")
                            .font(.caption)
                            .frame(width: 100, alignment: .leading)
                        Slider(
                            value: Binding(
                                get: { Double(settings.streamQuality) },
                                set: { settings.streamQuality = Int($0.rounded()); connection.updateStreamConfig() }
                            ),
                            in: 30...85,
                            step: 5
                        )
                    }
                    HStack {
                        Text("Tỉ lệ: \(Int(settings.streamScale * 100))%")
                            .font(.caption)
                            .frame(width: 82, alignment: .leading)
                        Slider(
                            value: Binding(
                                get: { settings.streamScale },
                                set: { settings.streamScale = $0; connection.updateStreamConfig() }
                            ),
                            in: 0.4...1.0,
                            step: 0.05
                        )
                    }
                }
                .padding(12)
                .background(Color.white.opacity(0.06))
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .padding(.horizontal, 12)
            }

            // Live remote screen canvas
            GeometryReader { geo in
                ZStack {
                    RoundedRectangle(cornerRadius: 16)
                        .fill(Color.black)

                    if let image = connection.screenImage {
                        let fitRect = aspectFitRect(imageSize: image.size, containerSize: geo.size)
                        Image(uiImage: image)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .scaleEffect(zoomScale)
                            .offset(panOffset)
                            .frame(width: geo.size.width, height: geo.size.height)
                            .clipped()
                            .contentShape(Rectangle())
                            .gesture(interactionGesture(fitRect: fitRect))
                            .simultaneousGesture(longPressRightClickGesture(fitRect: fitRect))
                    } else {
                        VStack(spacing: 10) {
                            Image(systemName: connection.isConnected ? "display" : "wifi.slash")
                                .font(.largeTitle)
                                .foregroundColor(.white.opacity(0.35))
                            Text(placeholderText)
                                .font(.subheadline)
                                .multilineTextAlignment(.center)
                                .foregroundColor(.white.opacity(0.55))
                                .padding(.horizontal, 28)
                            if connection.isConnected && !connection.isStreaming {
                                Button("Bắt đầu xem màn hình") {
                                    connection.startScreenStream()
                                }
                                .buttonStyle(.borderedProminent)
                            }
                        }
                    }

                    // Overlay live stats badge
                    if connection.isStreaming && connection.screenImage != nil {
                        VStack {
                            HStack {
                                Spacer()
                                Text("\(connection.screenResolutionText) • \(connection.measuredFPS) fps")
                                    .font(.caption2.monospacedDigit().weight(.semibold))
                                    .foregroundColor(.white)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(Color.black.opacity(0.6))
                                    .clipShape(Capsule())
                                    .padding(8)
                            }
                            Spacer()
                        }
                        .allowsHitTesting(false)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 16))
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.white.opacity(0.1), lineWidth: 1))
            }
            .padding(.horizontal, 12)

            // Bottom quick actions under screen
            HStack(spacing: 8) {
                Button {
                    connection.clickMouse(button: .left, count: 1)
                    HapticsManager.click(enabled: settings.hapticsEnabled)
                } label: {
                    Label("Click trái", systemImage: "cursorarrow.click")
                        .font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 38)
                        .foregroundColor(.white)
                        .background(Color.white.opacity(0.08))
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                }

                Button {
                    connection.clickMouse(button: .right, count: 1)
                    HapticsManager.click(enabled: settings.hapticsEnabled)
                } label: {
                    Label("Click phải", systemImage: "cursorarrow.click.2")
                        .font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 38)
                        .foregroundColor(.white)
                        .background(Color.white.opacity(0.08))
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                }

                if zoomScale > 1.05 {
                    Button {
                        withAnimation(.spring()) {
                            zoomScale = 1.0
                            lastZoomScale = 1.0
                            panOffset = .zero
                            lastPanOffset = .zero
                        }
                    } label: {
                        Text("Reset Zoom")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 12)
                            .frame(minHeight: 38)
                            .foregroundColor(.white)
                            .background(Color.blue.opacity(0.35))
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 10)
        }
        .onChange(of: isActiveTab) { active in
            if active && connection.isConnected {
                connection.startScreenStream()
            } else if !active {
                connection.stopScreenStream()
            }
        }
        .onChange(of: connection.isConnected) { connected in
            if connected && isActiveTab {
                connection.startScreenStream()
            }
        }
        .onChange(of: scenePhase) { newPhase in
            if newPhase == .background {
                connection.stopScreenStream()
            } else if newPhase == .active && isActiveTab && connection.isConnected {
                connection.startScreenStream()
            }
        }
    }

    private var placeholderText: String {
        if !connection.isConnected {
            return "Hãy kết nối tới laptop Windows để xem màn hình trực tiếp."
        }
        if !connection.screenAvailable {
            return "Windows server chưa cài gói mss và Pillow.\nChạy setup_windows.ps1 để bật xem màn hình."
        }
        return connection.isStreaming ? "Đang chờ khung hình đầu tiên…" : "Stream màn hình đang tạm dừng."
    }

    private func interactionGesture(fitRect: CGRect) -> some Gesture {
        let tapPointer = DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .onEnded { value in
                guard interactionMode == .pointer else { return }
                let dist = hypot(value.translation.width, value.translation.height)
                let norm = normalizedPoint(from: value.location, fitRect: fitRect)
                connection.moveMouseAbsolute(normX: norm.x, normY: norm.y)
                if dist < 10 {
                    connection.clickMouse(button: .left, count: 1)
                    HapticsManager.click(enabled: settings.hapticsEnabled)
                }
            }

        let panGesture = DragGesture()
            .onChanged { value in
                guard interactionMode == .zoom else { return }
                panOffset = CGSize(
                    width: lastPanOffset.width + value.translation.width,
                    height: lastPanOffset.height + value.translation.height
                )
            }
            .onEnded { _ in
                guard interactionMode == .zoom else { return }
                lastPanOffset = panOffset
            }

        let magGesture = MagnificationGesture()
            .onChanged { value in
                guard interactionMode == .zoom else { return }
                zoomScale = max(1.0, min(4.0, lastZoomScale * value))
            }
            .onEnded { _ in
                guard interactionMode == .zoom else { return }
                lastZoomScale = zoomScale
                if zoomScale <= 1.05 {
                    panOffset = .zero
                    lastPanOffset = .zero
                }
            }

        return interactionMode == .pointer
            ? AnyGesture(tapPointer.map { _ in () })
            : AnyGesture(panGesture.simultaneously(with: magGesture).map { _ in () })
    }

    private func longPressRightClickGesture(fitRect: CGRect) -> some Gesture {
        LongPressGesture(minimumDuration: 0.45)
            .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .local))
            .onEnded { value in
                guard interactionMode == .pointer else { return }
                if case .second(true, let drag?) = value {
                    let norm = normalizedPoint(from: drag.location, fitRect: fitRect)
                    connection.moveMouseAbsolute(normX: norm.x, normY: norm.y)
                    connection.clickMouse(button: .right, count: 1)
                    HapticsManager.heavyClick(enabled: settings.hapticsEnabled)
                }
            }
    }

    private func aspectFitRect(imageSize: CGSize, containerSize: CGSize) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0 else {
            return CGRect(origin: .zero, size: containerSize)
        }
        let imgAspect = imageSize.width / imageSize.height
        let boxAspect = containerSize.width / max(1, containerSize.height)
        if imgAspect > boxAspect {
            let w = containerSize.width
            let h = w / imgAspect
            return CGRect(x: 0, y: (containerSize.height - h) / 2, width: w, height: h)
        } else {
            let h = containerSize.height
            let w = h * imgAspect
            return CGRect(x: (containerSize.width - w) / 2, y: 0, width: w, height: h)
        }
    }

    private func normalizedPoint(from point: CGPoint, fitRect: CGRect) -> CGPoint {
        // Account for current zoom & pan around the container center.
        let cx = fitRect.midX
        let cy = fitRect.midY
        let unpannedX = (point.x - panOffset.width - cx) / zoomScale + cx
        let unpannedY = (point.y - panOffset.height - cy) / zoomScale + cy
        let nx = max(0, min(1, (unpannedX - fitRect.minX) / max(1, fitRect.width)))
        let ny = max(0, min(1, (unpannedY - fitRect.minY) / max(1, fitRect.height)))
        return CGPoint(x: nx, y: ny)
    }
}
