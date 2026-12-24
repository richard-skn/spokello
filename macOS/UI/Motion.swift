import SwiftUI

/// Motion belongs to the control that changed. Never animate model writes,
/// focus, delivery, the lock cover, or a second copy of the outgoing page.
enum ControlMotion {
    static let selection = Animation.timingCurve(0.77, 0, 0.175, 1, duration: 0.18)
    static let reveal = Animation.timingCurve(0.23, 1, 0.32, 1, duration: 0.16)
    static let press = Animation.easeOut(duration: 0.08)

    @MainActor static var keyboard: Bool {
        switch NSApp.currentEvent?.type {
        case .keyDown, .keyUp, .flagsChanged: true
        default: false
        }
    }
}

private struct ControlPress: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduced
    let pressed: Bool
    let strength: Double

    func body(content: Content) -> some View {
        let immediate = reduced || ControlMotion.keyboard
        content
            .opacity(pressed ? strength : 1)
            .scaleEffect(pressed && !immediate ? 0.978 : 1)
            .animation(immediate ? nil : pressed ? ControlMotion.press : ControlMotion.reveal, value: pressed)
    }
}

/// A short change of opacity on the incoming view only. The new controls are
/// immediately interactive, even during rapid navigation or a reverse switch.
private struct IncomingContent<Key: Equatable>: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduced
    let key: Key
    func body(content: Content) -> some View {
        let reduced = self.reduced
        return content.keyframeAnimator(initialValue: 1.0, trigger: key) { view, amount in
            view.opacity(reduced ? 1 : amount)
        } keyframes: { _ in
            MoveKeyframe(reduced || ControlMotion.keyboard ? 1.0 : 0.74)
            CubicKeyframe(1.0, duration: 0.14)
        }
    }
}

extension View {
    func controlPress(_ pressed: Bool, opacity: Double) -> some View {
        modifier(ControlPress(pressed: pressed, strength: opacity))
    }

    func incomingContent<Key: Equatable>(_ key: Key) -> some View {
        modifier(IncomingContent(key: key))
    }
}

/// Use the platform switch for pointer dragging, keyboard and VoiceOver.
/// A change confirmed by a sheet follows the same path as a direct click.
struct SpokelloSwitch: ToggleStyle {
    @Environment(\.accessibilityReduceMotion) private var reduced
    func makeBody(configuration: Configuration) -> some View {
        Toggle(configuration)
            .toggleStyle(.switch)
            .animation(reduced || ControlMotion.keyboard ? nil : ControlMotion.reveal, value: configuration.isOn)
            .transaction { transaction in
                if reduced { transaction.disablesAnimations = true }
            }
    }
}
