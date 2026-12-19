import AppKit
import SwiftUI

private final class InactivePanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private final class FirstClick<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

enum OverlayDestination {
    case application(icon: NSImage, name: String, window: CGRect? = nil)
    case frontmost(icon: NSImage, name: String)
    case note, undetermined, probe

    // AX measures down from the top of the primary screen, AppKit up from its bottom.
    func preferredDisplay(in screens: [CGRect]) -> Int? {
        guard case .application(_, _, let window?) = self, let primary = screens.first else { return nil }
        var frame = window
        frame.origin.y = primary.maxY - window.maxY
        var largest: CGFloat = 0
        var selected: Int?
        for (index, screen) in screens.enumerated() {
            let overlap = screen.intersection(frame)
            let area = overlap.width * overlap.height
            if area > largest {
                largest = area
                selected = index
            }
        }
        return selected
    }

    @MainActor fileprivate var display: (icon: NSImage?, label: String) {
        func symbol(_ name: String) -> NSImage {
            let glyph = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(paletteColors: [.labelColor]))
            return NSImage(size: NSSize(width: 32, height: 32), flipped: false) { rect in
                let tile = rect.insetBy(dx: 4, dy: 4)
                NSColor.windowBackgroundColor.setFill()
                NSBezierPath(roundedRect: tile, xRadius: 7, yRadius: 7).fill()
                glyph?.draw(in: tile.insetBy(dx: 2, dy: 2))
                return true
            }
        }
        switch self {
        case .application(let icon, let name, _): return (icon, "Ziel \(name)")
        case .frontmost(let icon, let name): return (icon, "\(name), Zielfeld offen")
        case .note: return (symbol("note.text"), "Ziel Notiz")
        case .undetermined: return (symbol("questionmark.circle.fill"), "Ziel offen")
        case .probe: return (NSApp.applicationIconImage, "Probediktat in Whisperless")
        }
    }
}

final class VoiceBars: NSView {
    static let size = NSSize(width: 164, height: 58)
    private var meter: CGFloat = 0
    private var phase: CGFloat = 0
    private var working = false
    private var icon: NSImage?
    private var pulse: Timer?
    override var isOpaque: Bool { false }

    private func begin(_ destination: OverlayDestination, working: Bool, preview: Bool) {
        stop()
        self.working = working
        phase = 0
        meter = 0
        retarget(destination, preview: preview)
    }

    func retarget(_ destination: OverlayDestination, preview: Bool = false) {
        let target = destination.display
        icon = target.icon
        let state = working ? "Verarbeitung" : "Aufnahme"
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel((preview ? "Vorschau, " : "") + "\(state), \(target.label)")
        needsDisplay = true
    }

    func listen(destination: OverlayDestination = .undetermined, preview: Bool = false) {
        begin(destination, working: false, preview: preview)
    }

    func amplitude(_ input: Float) {
        guard !working, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        let amount = min(1, max(0, CGFloat(input)))
        meter = amount > meter ? meter * 0.32 + amount * 0.68 : meter * 0.8 + amount * 0.2
        phase += 0.24
        needsDisplay = true
    }

    func process(destination: OverlayDestination = .undetermined, preview: Bool = false) {
        begin(destination, working: true, preview: preview)
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            phase = 1
            return
        }
        let start = ProcessInfo.processInfo.systemUptime
        let timer = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] timer in
            guard let self else {
                timer.invalidate()
                return
            }
            self.phase = min(1, (ProcessInfo.processInfo.systemUptime - start) / 0.8)
            self.needsDisplay = true
            if self.phase == 1 || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                self.phase = 1
                timer.invalidate()
                self.pulse = nil
            }
        }
        pulse = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    func stop() {
        pulse?.invalidate()
        pulse = nil
        icon = nil
        setAccessibilityLabel(nil)
    }
    deinit { pulse?.invalidate() }

    override func draw(_ dirtyRect: NSRect) {
        let reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let strong = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
        let progress = working && !reduced ? phase : 1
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
            let peak = progress < 1 ? exp(-pow((x - (progress * 2.9 - 1.24)) / 0.31, 2)) : 0
            let h = working ? 3.8 + 8.5 * peak : 3.4 + 2.2 * arch + 36 * voice * motion * arch
            let w = min(h, working ? 3.1 + 0.8 * peak : 3.2 + arch * 0.85 + voice * 1.25)
            let rect = NSRect(x: bounds.midX - 21 + 7.2 * offset - w / 2, y: bounds.midY - h / 2, width: w, height: h)
            let bar = NSBezierPath(roundedRect: rect, xRadius: w / 2, yRadius: w / 2)
            bar.lineWidth = strong ? 2.2 : 1.4
            rim.setStroke()
            bar.stroke()
            ink.setFill()
            bar.fill()
        }
        icon?.draw(in: NSRect(x: bounds.midX + 35, y: bounds.midY - 16, width: 32, height: 32))
        NSGraphicsContext.restoreGraphicsState()
    }
}

@MainActor
final class OverlayController {
    var enabled = true
    private let panel = InactivePanel(
        contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    private let bars = VoiceBars(frame: NSRect(origin: .zero, size: VoiceBars.size))
    private var dismissal: DispatchWorkItem?
    private var demo: Task<Void, Never>?
    private var promptID: UUID?
    private var meetingID: UUID?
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

    private func show(
        _ view: NSView, size: NSSize, interactive: Bool, y: CGFloat = 24,
        destination: OverlayDestination = .undetermined
    ) {
        if !interactive { promptID = nil }
        meetingID = nil
        dismissal?.cancel()
        demo?.cancel()
        demo = nil
        if panel.contentView !== view { panel.contentView = view }
        panel.hasShadow = interactive
        panel.ignoresMouseEvents = !interactive
        let screens = NSScreen.screens
        let preferred = destination.preferredDisplay(in: screens.map(\.frame))
        let screen =
            preferred.map { screens[$0] } ?? screens.first { $0.frame.contains(NSEvent.mouseLocation) }
            ?? NSScreen.main
        guard let visible = screen?.visibleFrame else { return }
        let frame = NSRect(
            x: round(visible.midX - size.width / 2), y: visible.minY + y, width: size.width, height: size.height)
        panel.setFrame(frame, display: true)
        panel.orderFrontRegardless()
    }

    func listen(destination: OverlayDestination = .undetermined) {
        guard enabled else { return }
        bars.listen(destination: destination)
        show(bars, size: VoiceBars.size, interactive: false, destination: destination)
    }
    func level(_ value: Float) { bars.amplitude(value) }
    func retarget(_ destination: OverlayDestination) {
        guard enabled, panel.contentView === bars else { return }
        bars.retarget(destination)
        show(bars, size: VoiceBars.size, interactive: false, destination: destination)
    }
    func process(destination: OverlayDestination = .undetermined) {
        guard enabled else { return }
        bars.process(destination: destination)
        show(bars, size: VoiceBars.size, interactive: false, destination: destination)
    }
    func hide() {
        meetingID = nil
        promptID = nil
        dismissal?.cancel()
        demo?.cancel()
        demo = nil
        bars.stop()
        panel.orderOut(nil)
        panel.contentView = nil
    }

    /// A short local demonstration. It does not instantiate a microphone or read input levels.
    func preview() {
        guard enabled else { return }
        let target = OverlayDestination.application(icon: NSApp.applicationIconImage, name: "Whisperless")
        bars.listen(destination: target, preview: true)
        show(bars, size: VoiceBars.size, interactive: false)
        demo = Task { [weak self] in
            let start = ProcessInfo.processInfo.systemUptime
            while !Task.isCancelled {
                let t = ProcessInfo.processInfo.systemUptime - start
                if t >= 2 { break }
                let beat = abs(sin(t * 5.7)) * (0.6 + 0.4 * abs(sin(t * 13)))
                let fade = min(1, t * 3, (2 - t) * 3)
                self?.level(Float(beat * fade))
                let delay = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 2 - t : 1.0 / 30
                try? await Task.sleep(for: .seconds(delay))
            }
            guard !Task.isCancelled else { return }
            self?.bars.process(destination: target, preview: true)
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled { self?.hide() }
        }
    }

    func endPreview() { if demo != nil { hide() } }

    func dismissMeetingHint() {
        if meetingID != nil { hide() }
    }

    func suggestMeeting(_ hint: MeetingHint, prepare: @escaping () -> Void) {
        guard enabled, !panel.isVisible else { return }
        let id = UUID()
        let view = MeetingHintPanel(hint: hint) { [weak self] open in
            guard let self, self.meetingID == id else { return }
            self.hide()
            if open { prepare() }
        }
        let item = FirstClick(rootView: view)
        show(item, size: item.fittingSize, interactive: true)
        meetingID = id
        panel.invalidateShadow()
        let hideLater = DispatchWorkItem { [weak self] in
            guard self?.meetingID == id else { return }
            self?.hide()
        }
        dismissal = hideLater
        DispatchQueue.main.asyncAfter(deadline: .now() + 22, execute: hideLater)
    }

    func toast(_ text: String, error: Bool) {
        guard enabled else { return }
        hide()
        let item = FirstClick(rootView: ToastView(text: text, error: error))
        show(item, size: item.fittingSize, interactive: false)
        let hideLater = DispatchWorkItem { [weak self] in self?.hide() }
        dismissal = hideLater
        DispatchQueue.main.asyncAfter(deadline: .now() + (error ? 6 : 2.2), execute: hideLater)
    }

    // Replacing the panel for the same draft must invalidate the previous
    // button, even if its click was already queued by the event loop.
    func promptAction(for draft: UUID) -> (DraftAction) -> Void {
        let id = UUID()
        promptID = id
        return { [weak self] action in
            guard let self, self.promptID == id else { return }
            self.onAction(draft, action)
        }
    }

    func prompt(_ draft: Draft, app: String?, hint: String? = nil) {
        guard enabled else { return }
        bars.stop()
        let item = FirstClick(
            rootView: PromptPanel(
                expires: draft.expires, allowsNote: draft.allowsNote,
                needsReview: !draft.message.isEmpty, app: app, hint: hint ?? draft.retryHint ?? draft.message,
                sample: draft.sample,
                action: promptAction(for: draft.id)))
        show(item, size: item.fittingSize, interactive: true)
        panel.invalidateShadow()
    }
}

struct MeetingHintPanel: View {
    let hint: MeetingHint
    let action: (Bool) -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            WhisperMark(size: 36, animated: false)
            VStack(alignment: .leading, spacing: 8) {
                Text("Meeting vorbereiten?").font(.system(size: 16, weight: .semibold))
                Text(
                    hint.isBrowser
                        ? "\(hint.app) verwendet das Mikrofon. Das könnte ein Anruf sein."
                        : "\(hint.app) verwendet gerade das Mikrofon."
                )
                .fixedSize(horizontal: false, vertical: true)
                Text("Whisperless nimmt noch nichts auf.").font(.callout).foregroundStyle(Color.supportingText)
                HStack {
                    Button("Jetzt nicht") { action(false) }.buttonStyle(SecondaryButton())
                    Spacer()
                    Button("Meeting öffnen") { action(true) }.buttonStyle(PrimaryButton())
                }.padding(.top, 7)
            }
        }
        .padding(18).frame(width: 408, alignment: .leading)
        .panelSurface(radius: 18)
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
    var sample = false
    let action: (DraftAction) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                Image(systemName: "waveform").foregroundStyle(Color.whisper)
                Text("Whisperless").font(.system(size: 12, weight: .semibold))
                Spacer()
                HStack(spacing: 4) {
                    Text("In der Menüleiste noch")
                    Text(expires, style: .timer).monospacedDigit()
                }
                .font(.caption).foregroundStyle(Color.supportingText)
                .accessibilityElement(children: .combine)
                Button {
                    action(.collapse)
                } label: {
                    Image(systemName: "minus").frame(width: 22, height: 20).contentShape(Rectangle())
                }
                .buttonStyle(.plain).help("In die Menüleiste legen").accessibilityLabel("In die Menüleiste legen")
            }
            Text(title).font(.system(size: 17, weight: .semibold))
                .lineLimit(2).truncationMode(.middle)
            Text(instructions)
                .foregroundStyle(Color.supportingText).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 9) {
                Button("Verwerfen") { action(.discard) }.buttonStyle(.plain).foregroundStyle(Color.supportingText)
                Spacer(minLength: 0)
                if sample {
                    Button("Testtext einfügen") { action(.insert) }.buttonStyle(PrimaryButton()).disabled(
                        app == nil)
                } else if needsReview {
                    Button("Text prüfen") { action(.review) }.buttonStyle(PrimaryButton())
                } else {
                    Button("Kopieren") { action(.copy) }
                    if allowsNote { Button("Als Notiz") { action(.saveNote) } }
                    Button("Hier einfügen") { action(.insert) }.buttonStyle(PrimaryButton()).disabled(app == nil)
                }
            }.controlSize(.regular).padding(.top, 3)
        }
        .padding(18).frame(width: 470).fixedSize(horizontal: false, vertical: true)
        .background(.thickMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(.primary.opacity(0.08)))
    }

    private var title: String {
        if sample { return "Einfügen testen" }
        if needsReview { return "Prüfe dein Diktat" }
        if let app { return "In \(app) einfügen?" }
        return "Wo möchtest du das Diktat einfügen?"
    }

    private var instructions: String {
        if !hint.isEmpty { return hint }
        if sample {
            return app.map {
                "„Whisperless-Test“ in das leere Feld in \($0) einfügen? Die Nachricht bleibt ungesendet."
            }
                ?? "Klicke in ein leeres Textfeld, zum Beispiel in ChatGPT. Bestätige den Test anschließend hier."
        }
        return app == nil
            ? "Klicke in das gewünschte Textfeld und bestätige hier."
            : "Der Text wird an der ausgewählten Stelle eingefügt und bleibt als Entwurf stehen."
    }
}
