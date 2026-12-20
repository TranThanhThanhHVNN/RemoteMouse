import SwiftUI
import UIKit

struct TrackpadView: View {
    @EnvironmentObject private var connection: ConnectionManager
    @EnvironmentObject private var settings: AppSettings
    @State private var dragLocked: Bool = false
    @State private var lastStripY: CGFloat?

    var body: some View {
        VStack(spacing: 10) {
            // Quick utility row
            HStack(spacing: 8) {
                quickKeyChip("Esc", key: "esc")
                quickKeyChip("Tab", key: "tab")
                quickKeyChip("⌫", key: "backspace")
                quickKeyChip("Space", key: "space")
                quickKeyChip("Enter", key: "enter", tint: .blue)
            }
            .padding(.horizontal, 12)
            .padding(.top, 8)

            // Main touch surface + right-edge scroll bar
            HStack(spacing: 8) {
                ZStack {
                    TrackpadTouchSurface(
                        sensitivity: settings.pointerSensitivity,
                        scrollSpeed: settings.scrollSpeed,
                        naturalScroll: settings.naturalScroll,
                        tapToClick: settings.tapToClick,
                        hapticsEnabled: settings.hapticsEnabled,
                        onMove: { dx, dy in
                            connection.moveMouse(dx: dx, dy: dy)
                        },
                        onScroll: { dx, dy in
                            connection.scroll(dx: dx, dy: dy)
                        },
                        onClick: { button in
                            connection.clickMouse(button: button, count: 1)
                        },
                        onDragBegin: {
                            connection.mouseDown(button: .left)
                        },
                        onDragEnd: {
                            if !dragLocked {
                                connection.mouseUp(button: .left)
                            }
                        }
                    )
                    .background(
                        LinearGradient(
                            colors: [
                                Color(red: 0.11, green: 0.14, blue: 0.21),
                                Color(red: 0.08, green: 0.10, blue: 0.16),
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 20))
                    .overlay(
                        RoundedRectangle(cornerRadius: 20)
                            .stroke(dragLocked ? Color.blue.opacity(0.9) : Color.white.opacity(0.10), lineWidth: dragLocked ? 2 : 1)
                    )

                    VStack(spacing: 6) {
                        Image(systemName: dragLocked ? "hand.draw.fill" : "cursorarrow.motionlines")
                            .font(.title2)
                            .foregroundColor(.white.opacity(0.16))
                        Text(dragLocked ? "Đang giữ chuột trái (Kéo)" : "1 ngón: Di / Chạm\n2 ngón: Cuộn / Chuột phải\n3 ngón: Chuột giữa")
                            .font(.caption2)
                            .multilineTextAlignment(.center)
                            .foregroundColor(.white.opacity(0.28))
                    }
                    .allowsHitTesting(false)
                }

                // Right-edge thumb scroll strip
                VStack(spacing: 6) {
                    Image(systemName: "chevron.up")
                        .font(.caption2)
                        .foregroundColor(.white.opacity(0.35))
                    Spacer()
                    Text("C\nU\nỘ\nN")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(.white.opacity(0.28))
                    Spacer()
                    Image(systemName: "chevron.down")
                        .font(.caption2)
                        .foregroundColor(.white.opacity(0.35))
                }
                .frame(width: 34)
                .padding(.vertical, 10)
                .background(Color.white.opacity(0.05))
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.white.opacity(0.09), lineWidth: 1))
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            if let prevY = lastStripY {
                                let deltaY = Double(value.location.y - prevY)
                                let dir: Double = settings.naturalScroll ? 1.0 : -1.0
                                connection.scroll(dx: 0, dy: deltaY * 6.5 * settings.scrollSpeed * dir)
                            }
                            lastStripY = value.location.y
                        }
                        .onEnded { _ in
                            lastStripY = nil
                        }
                )
            }
            .padding(.horizontal, 12)

            // Physical-style mouse buttons
            HStack(spacing: 8) {
                Button {
                    HapticsManager.click(enabled: settings.hapticsEnabled)
                    connection.clickMouse(button: .left, count: 1)
                } label: {
                    Text("Trái")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .foregroundColor(.white)
                        .background(Color.white.opacity(0.09))
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                }

                Button {
                    dragLocked.toggle()
                    HapticsManager.heavyClick(enabled: settings.hapticsEnabled)
                    if dragLocked {
                        connection.mouseDown(button: .left)
                    } else {
                        connection.mouseUp(button: .left)
                    }
                } label: {
                    VStack(spacing: 2) {
                        Image(systemName: dragLocked ? "lock.fill" : "hand.tap")
                            .font(.caption)
                        Text(dragLocked ? "Thả kéo" : "Giữ kéo")
                            .font(.caption2.weight(.medium))
                    }
                    .frame(width: 82, height: 50)
                    .foregroundColor(dragLocked ? .white : .white.opacity(0.85))
                    .background(dragLocked ? Color.blue : Color.white.opacity(0.07))
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                }

                Button {
                    HapticsManager.click(enabled: settings.hapticsEnabled)
                    connection.clickMouse(button: .right, count: 1)
                } label: {
                    Text("Phải")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .foregroundColor(.white)
                        .background(Color.white.opacity(0.09))
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 10)
        }
    }

    private func quickKeyChip(_ label: String, key: String, tint: Color = Color.white.opacity(0.08)) -> some View {
        Button {
            HapticsManager.tick(enabled: settings.hapticsEnabled)
            connection.pressKey(key)
        } label: {
            Text(label)
                .font(.caption.weight(.semibold))
                .foregroundColor(.white)
                .frame(maxWidth: .infinity, minHeight: 34)
                .background(tint)
                .clipShape(RoundedRectangle(cornerRadius: 10))
        }
    }
}

private struct TrackpadTouchSurface: UIViewRepresentable {
    var sensitivity: Double
    var scrollSpeed: Double
    var naturalScroll: Bool
    var tapToClick: Bool
    var hapticsEnabled: Bool
    var onMove: (Double, Double) -> Void
    var onScroll: (Double, Double) -> Void
    var onClick: (MouseButton) -> Void
    var onDragBegin: () -> Void
    var onDragEnd: () -> Void

    func makeUIView(context: Context) -> TrackpadUIView {
        let view = TrackpadUIView()
        view.isMultipleTouchEnabled = true
        view.backgroundColor = .clear
        applyProps(to: view)
        return view
    }

    func updateUIView(_ uiView: TrackpadUIView, context: Context) {
        applyProps(to: uiView)
    }

    private func applyProps(to view: TrackpadUIView) {
        view.sensitivity = sensitivity
        view.scrollSpeed = scrollSpeed
        view.naturalScroll = naturalScroll
        view.tapToClick = tapToClick
        view.hapticsEnabled = hapticsEnabled
        view.onMove = onMove
        view.onScroll = onScroll
        view.onClick = onClick
        view.onDragBegin = onDragBegin
        view.onDragEnd = onDragEnd
    }
}

private final class TrackpadUIView: UIView {
    var sensitivity: Double = 1.8
    var scrollSpeed: Double = 1.0
    var naturalScroll: Bool = true
    var tapToClick: Bool = true
    var hapticsEnabled: Bool = true
    var onMove: ((Double, Double) -> Void)?
    var onScroll: ((Double, Double) -> Void)?
    var onClick: ((MouseButton) -> Void)?
    var onDragBegin: (() -> Void)?
    var onDragEnd: (() -> Void)?

    private var activeTouches = Set<UITouch>()
    private var maxTouchCount: Int = 0
    private var gestureStartTime: TimeInterval = 0
    private var totalDistance: CGFloat = 0
    private var lastCentroid: CGPoint?
    private var lastTapUpTime: TimeInterval = 0
    private var isTapDragging: Bool = false

    private func centroid(of touches: Set<UITouch>) -> CGPoint {
        guard !touches.isEmpty else { return .zero }
        var sx: CGFloat = 0
        var sy: CGFloat = 0
        for t in touches {
            let p = t.location(in: self)
            sx += p.x
            sy += p.y
        }
        return CGPoint(x: sx / CGFloat(touches.count), y: sy / CGFloat(touches.count))
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        let wasEmpty = activeTouches.isEmpty
        activeTouches.formUnion(touches)
        maxTouchCount = max(maxTouchCount, activeTouches.count)

        if wasEmpty {
            gestureStartTime = CACurrentMediaTime()
            totalDistance = 0
            // Tap-and-hold-drag: second touch shortly after first tap starts dragging.
            if tapToClick && activeTouches.count == 1 && (gestureStartTime - lastTapUpTime) < 0.24 {
                isTapDragging = true
                onDragBegin?()
                HapticsManager.tick(enabled: hapticsEnabled)
            }
        }
        lastCentroid = centroid(of: activeTouches)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let prev = lastCentroid else {
            lastCentroid = centroid(of: activeTouches)
            return
        }
        let curr = centroid(of: activeTouches)
        let dx = curr.x - prev.x
        let dy = curr.y - prev.y
        totalDistance += hypot(dx, dy)
        lastCentroid = curr

        if activeTouches.count == 1 && maxTouchCount == 1 {
            let speed = hypot(Double(dx), Double(dy))
            // Mild acceleration for precise slow moves & fast sweeps across wide monitors.
            let accel = min(2.4, 0.9 + speed * 0.045)
            let outX = Double(dx) * sensitivity * accel
            let outY = Double(dy) * sensitivity * accel
            onMove?(outX, outY)
        } else if activeTouches.count >= 2 {
            let dir: Double = naturalScroll ? 1.0 : -1.0
            let scale = 6.0 * scrollSpeed * dir
            onScroll?(Double(dx) * scale * 0.7, Double(dy) * scale)
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        activeTouches.subtract(touches)
        if activeTouches.isEmpty {
            let duration = CACurrentMediaTime() - gestureStartTime
            if isTapDragging {
                isTapDragging = false
                onDragEnd?()
            } else if tapToClick && duration < 0.26 && totalDistance < 10.0 {
                if maxTouchCount == 1 {
                    HapticsManager.click(enabled: hapticsEnabled)
                    onClick?(.left)
                    lastTapUpTime = CACurrentMediaTime()
                } else if maxTouchCount == 2 {
                    HapticsManager.click(enabled: hapticsEnabled)
                    onClick?(.right)
                } else if maxTouchCount >= 3 {
                    HapticsManager.click(enabled: hapticsEnabled)
                    onClick?(.middle)
                }
            }
            maxTouchCount = 0
            lastCentroid = nil
        } else {
            lastCentroid = centroid(of: activeTouches)
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        activeTouches.subtract(touches)
        if activeTouches.isEmpty {
            if isTapDragging {
                isTapDragging = false
                onDragEnd?()
            }
            maxTouchCount = 0
            lastCentroid = nil
        } else {
            lastCentroid = centroid(of: activeTouches)
        }
    }
}
