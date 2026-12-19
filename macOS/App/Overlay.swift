import AppKit
import SwiftUI

private final class InactivePanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private final class FirstClick<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class VoiceBars: NSView {
    private var meter: CGFloat = 0
    private var phase: CGFloat = 0
    private var working = false
    private var pulse: Timer?
    override var isOpaque: Bool { false }

    func listen() {
        stop()
        working = false
        meter = 0
        needsDisplay = true
    }

    func amplitude(_ input: Float) {
        let amount = min(1, max(0, CGFloat(input)))
        meter = amount > meter ? meter * 0.32 + amount * 0.68 : meter * 0.8 + amount * 0.2
        phase += 0.24
        needsDisplay = true
    }

    func process() {
        stop()
        working = true
        phase = 0
        needsDisplay = true
        if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            let timer = Timer(timeInterval: 1.0 / 24, repeats: true) { [weak self] _ in
                guard let self else { return }
                self.phase += 0.155
                self.needsDisplay = true
            }
            pulse = timer
            RunLoop.main.add(timer, forMode: .common)
        }
    }

    func stop() {
        pulse?.invalidate()
        pulse = nil
    }
    deinit { pulse?.invalidate() }

    override func draw(_ dirtyRect: NSRect) {
        let reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let strong = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
        let ink = NSColor.labelColor
        let rim = NSColor.windowBackgroundColor.withAlphaComponent(strong ? 1 : 0.90)
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.24)
        shadow.shadowBlurRadius = 2.5
        shadow.shadowOffset = .init(width: 0, height: -1)
        NSGraphicsContext.saveGraphicsState()
        shadow.set()
        for i in 0..<13 {
            let offset = CGFloat(i - 6)
            let x = offset / 6
            let arch = pow(max(0, 1 - x * x * 0.93), 0.8)
            let motion =
                reduced ? 0.87 : 0.86 + 0.10 * sin(phase - offset * 0.75) + 0.08 * sin(phase * 1.5 + offset * 1.4)
            let voice = reduced ? 0.42 : meter
            let peak =
                reduced ? 0.0 : exp(-pow((x - (phase.truncatingRemainder(dividingBy: 5.7) * 0.54 - 1.5)) / 0.31, 2))
            let h = working ? 3.8 + 8.5 * peak : 3.4 + 2.2 * arch + 36 * voice * motion * arch
            let w = min(h, working ? 3.1 + 0.8 * peak : 3.2 + arch * 0.85 + voice * 1.25)
            let rect = NSRect(x: bounds.midX + 7.2 * offset - w / 2, y: bounds.midY - h / 2, width: w, height: h)
            let bar = NSBezierPath(roundedRect: rect, xRadius: w / 2, yRadius: w / 2)
            bar.lineWidth = strong ? 2.2 : 1.4
            rim.setStroke()
            bar.stroke()
            ink.setFill()
            bar.fill()
        }
        NSGraphicsContext.restoreGraphicsState()
    }
}

@MainActor
final class OverlayController {
    var enabled = true
    private let panel = InactivePanel(
        contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    private let bars = VoiceBars(frame: NSRect(x: 0, y: 0, width: 130, height: 58))
    private var dismissal: DispatchWorkItem?
    private var demo: Timer?
    var onAction: (UUID, DraftAction) -> Void = { _, _ in }

    init() {
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hidesOnDeactivate = false
        panel.isRestorable = false
        panel.isReleasedWhenClosed = false
        panel.isExcludedFromWindowsMenu = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.animationBehavior = .none
    }

    private func show(_ view: NSView, size: NSSize, interactive: Bool, y: CGFloat = 24) {
        dismissal?.cancel()
        demo?.invalidate()
        demo = nil
        if panel.contentView !== view { panel.contentView = view }
        panel.hasShadow = interactive
        panel.ignoresMouseEvents = !interactive
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        guard let visible = screen?.visibleFrame else { return }
        let frame = NSRect(
            x: round(visible.midX - size.width / 2), y: visible.minY + y, width: size.width, height: size.height)
        panel.setFrame(frame, display: true)
        panel.orderFrontRegardless()
    }

    func listen() {
        guard enabled else { return }
        bars.listen()
        show(bars, size: NSSize(width: 130, height: 58), interactive: false)
    }
    func level(_ value: Float) { bars.amplitude(value) }
    func process() {
        guard enabled else { return }
        bars.process()
        show(bars, size: NSSize(width: 130, height: 58), interactive: false)
    }
    func hide() {
        dismissal?.cancel()
        demo?.invalidate()
        demo = nil
        bars.stop()
        panel.orderOut(nil)
        panel.contentView = nil
    }

    /// A short local demonstration. It does not instantiate a microphone or read input levels.
    func preview() {
        guard enabled else { return }
        listen()
        let start = ProcessInfo.processInfo.systemUptime
        let timer = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] timer in
            Task { @MainActor in
                guard let self, self.demo === timer else { return }
                let t = ProcessInfo.processInfo.systemUptime - start
                if t >= 3.2 {
                    self.hide()
                    return
                }
                let beat = abs(sin(t * 5.7)) * (0.6 + 0.4 * abs(sin(t * 13)))
                let fade = min(1, t * 3, (3.2 - t) * 3)
                self.level(Float(beat * fade))
            }
        }
        demo = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    func endPreview() { if demo != nil { hide() } }

    func toast(_ text: String, error: Bool) {
        guard enabled else { return }
        hide()
        let item = FirstClick(rootView: ToastView(text: text, error: error))
        show(item, size: item.fittingSize, interactive: false)
        let hideLater = DispatchWorkItem { [weak self] in self?.hide() }
        dismissal = hideLater
        DispatchQueue.main.asyncAfter(deadline: .now() + (error ? 6 : 2.2), execute: hideLater)
    }

    func prompt(_ draft: Draft, app: String?, hint: String? = nil) {
        guard enabled else { return }
        bars.stop()
        let item = FirstClick(
            rootView: PromptPanel(
                expires: draft.expires, allowsNote: draft.allowsNote,
                needsReview: !draft.message.isEmpty, app: app, hint: hint ?? draft.message,
                action: { [weak self, id = draft.id] in self?.onAction(id, $0) }))
        show(item, size: item.fittingSize, interactive: true)
        panel.invalidateShadow()
    }
}

private struct ToastView: View {
    let text: String
    let error: Bool
    var body: some View {
        Label(text, systemImage: error ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
            .font(.system(size: 13, weight: .medium))
            .padding(.horizontal, 18).padding(.vertical, 13)
            .frame(maxWidth: 370)
            .fixedSize(horizontal: false, vertical: true)
            .background(.thickMaterial, in: RoundedRectangle(cornerRadius: 17, style: .continuous))
    }
}

struct PromptPanel: View {
    let expires: Date
    let allowsNote: Bool
    let needsReview: Bool
    let app: String?
    let hint: String
    let action: (DraftAction) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                Image(systemName: "waveform").foregroundStyle(Color.accentColor)
                Text("Whisperless").font(.system(size: 12, weight: .semibold))
                Spacer()
                Text(expires, style: .timer).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                Button {
                    action(.collapse)
                } label: {
                    Image(systemName: "chevron.down")
                }
                .buttonStyle(.plain).help("In die Menüleiste legen").accessibilityLabel("In die Menüleiste legen")
            }
            Text(needsReview ? "Prüfe dein Diktat" : "Wo möchtest du das Diktat einfügen?")
                .font(.system(size: 17, weight: .semibold))
            Text(
                !hint.isEmpty
                    ? hint
                    : (app.map { "Ausgewähltes Feld in \($0)" }
                        ?? "Klicke in das gewünschte Textfeld und bestätige hier.")
            )
            .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 9) {
                Button("Verwerfen") { action(.discard) }.buttonStyle(.plain).foregroundStyle(.secondary)
                Spacer(minLength: 0)
                if needsReview {
                    Button("Text prüfen") { action(.review) }.buttonStyle(.borderedProminent)
                } else {
                    Button("Kopieren") { action(.copy) }
                    if allowsNote { Button("Als Notiz") { action(.saveNote) } }
                    Button("Hier einfügen") { action(.insert) }.buttonStyle(.borderedProminent).disabled(app == nil)
                }
            }.controlSize(.regular).padding(.top, 3)
        }
        .padding(18).frame(width: 470).fixedSize(horizontal: false, vertical: true)
        .background(.thickMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(.primary.opacity(0.08)))
    }
}
