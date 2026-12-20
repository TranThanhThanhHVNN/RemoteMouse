import UIKit

enum HapticsManager {
    private static let light = UIImpactFeedbackGenerator(style: .light)
    private static let medium = UIImpactFeedbackGenerator(style: .medium)
    private static let rigid = UIImpactFeedbackGenerator(style: .rigid)
    private static let notification = UINotificationFeedbackGenerator()

    static func click(enabled: Bool = true) {
        guard enabled else { return }
        light.impactOccurred(intensity: 0.75)
    }

    static func heavyClick(enabled: Bool = true) {
        guard enabled else { return }
        medium.impactOccurred(intensity: 0.85)
    }

    static func tick(enabled: Bool = true) {
        guard enabled else { return }
        rigid.impactOccurred(intensity: 0.5)
    }

    static func success(enabled: Bool = true) {
        guard enabled else { return }
        notification.notificationOccurred(.success)
    }

    static func warning(enabled: Bool = true) {
        guard enabled else { return }
        notification.notificationOccurred(.warning)
    }
}
