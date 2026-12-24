import AppKit
import SwiftUI

extension SetupStep {
    // Recognition shares its stored step with language. Its raw value is not its visual order.
    var index: Int { Self.allCases.firstIndex(of: self)! }
}

extension SetupSession {
    var openingOverview: Bool {
        !model.setup && model.prefs.complete && model.selected == .home && !original
    }

    var canTurn: Bool {
        model.setup && !original && !navigationBlocked && !model.metering && model.permissionTask == nil
    }

    private func destination(for translation: CGFloat) -> SetupStep? {
        let index = step.index + (translation < 0 ? 1 : -1)
        guard SetupStep.allCases.indices.contains(index) else { return nil }
        if translation < 0 {
            // A gesture only navigates. Permissions, model transfers and keys require explicit actions.
            if step == .permissions && !model.permissionsReady { return nil }
            if step == .configuration && !speechReady { return nil }
            if step == .practice && missing != nil { return nil }
        }
        return SetupStep.allCases[index]
    }

    func drag(_ distance: CGFloat) {
        guard canTurn else { return }
        let blocked = destination(for: distance) == nil
        pull = blocked ? 12 * tanh(distance / 90) : 108 * tanh(distance / 165)
    }

    func release(_ distance: CGFloat = 0, projected: CGFloat = 0) {
        let flick = abs(distance) >= 32 && abs(projected) >= 125 && projected.sign == distance.sign
        guard canTurn, abs(distance) >= 78 || flick, let next = destination(for: distance) else {
            if pull != 0 { withAnimation(.smooth(duration: 0.22)) { pull = 0 } }
            return
        }
        go(next)
    }
}

/// Keep the first clear axis for the whole gesture, even when the fingers change direction.
struct TrackpadStroke {
    private var travel = CGSize.zero
    private var horizontal: Bool?
    private var active = false

    mutating func scroll(
        dx: CGFloat, dy: CGFloat, phase: NSEvent.Phase, momentum: NSEvent.Phase,
        drag: (CGFloat) -> Void, release: (CGFloat) -> Void
    ) -> Bool {
        guard momentum.isEmpty, !phase.isEmpty else { return false }
        if phase.contains(.began) {
            self = Self()
            active = true
        }
        guard active else { return false }
        travel.width += dx
        travel.height += dy
        if horizontal == nil && max(abs(travel.width), abs(travel.height)) >= 6 {
            horizontal = abs(travel.width) > abs(travel.height) * 1.35
        }
        let captured = horizontal == true
        if !phase.isDisjoint(with: [.cancelled, .ended]) {
            if captured { release(phase.contains(.cancelled) ? 0 : travel.width) }
            self = Self()
        } else if captured {
            drag(travel.width)
        }
        return captured
    }
}

/// Scroll events are local to this onboarding window. No global event tap or input permission.
struct TrackpadNavigation: NSViewRepresentable {
    let session: SetupSession

    func makeNSView(context: Context) -> Listener {
        let view = Listener()
        view.session = session
        return view
    }

    func updateNSView(_ view: Listener, context: Context) {}
    static func dismantleNSView(_ view: Listener, coordinator: ()) { view.detach() }

    final class Listener: NSView {
        weak var session: SetupSession?
        private var monitor: Any?
        private var stroke = TrackpadStroke()
        private var origin: SetupStep?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            detach()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel, .swipe]) { [weak self] event in
                guard let self, let window = self.window, event.window === window, window.isKeyWindow,
                    let session = self.session
                else { return event }
                guard session.canTurn else {
                    self.stroke = TrackpadStroke()
                    if session.pull != 0 { session.release() }
                    return event
                }
                if event.type == .swipe {
                    guard event.deltaX != 0 else { return event }
                    self.stroke = TrackpadStroke()
                    session.release(-event.deltaX * 100)
                    return nil
                }
                // Page through this form locally, independently of the system's browser history gesture.
                guard event.hasPreciseScrollingDeltas else { return event }
                if event.phase.contains(.began) { self.origin = session.step }
                guard session.step == self.origin else { return event }
                let captured = self.stroke.scroll(
                    dx: event.scrollingDeltaX, dy: event.scrollingDeltaY,
                    phase: event.phase, momentum: event.momentumPhase,
                    drag: session.drag, release: { session.release($0) })
                return captured ? nil : event
            }
        }

        func detach() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            origin = nil
            stroke = TrackpadStroke()
        }
    }
}

/// Move the task only. The back button must never slide behind the window controls.
struct SetupExit: Transition {
    let session: SetupSession

    func body(content: Content, phase: TransitionPhase) -> some View {
        let leaving = phase == .didDisappear
        let lift = leaving && session.openingOverview
        return
            content
            .visualEffect { view, frame in
                view.offset(y: lift ? -frame.size.height : 0)
            }
            .opacity(phase.isIdentity ? 1 : 0)
            .allowsHitTesting(!leaving)
            .accessibilityHidden(leaving)
    }
}

/// Fade the old text out before the new text becomes legible. Only the compositor moves the form.
private struct PageOffset: ViewModifier, Animatable {
    var animatableData: CGFloat

    func body(content: Content) -> some View {
        let distance = min(1, abs(animatableData))
        let opacity = max(0, 1 - distance * 1.52)
        return
            content
            .offset(x: animatableData * 96)
            .opacity(opacity * opacity * (3 - 2 * opacity))
    }
}

/// Both directions start at the visible page. The old controls leave the accessibility tree at once.
struct SetupPageTurn: Transition {
    let session: SetupSession
    let page: SetupStep

    func body(content: Content, phase: TransitionPhase) -> some View {
        let entering = phase == .willAppear
        let origin = entering ? session.previousStep : session.step
        let sign: CGFloat = page.index > origin.index ? 1 : -1
        return
            content
            .modifier(PageOffset(animatableData: phase.isIdentity ? 0 : sign * (entering ? 1 : 1.18)))
            .allowsHitTesting(phase != .didDisappear)
            .accessibilityHidden(phase == .didDisappear)
    }
}
