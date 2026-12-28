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

    func preferredDisplay(in screens: [CGRect]) -> Int? {
        guard case .application(_, _, let window?) = self else { return nil }
        return Self.preferredDisplay(for: window, in: screens)
    }

    // AX measures down from the top of the primary screen, AppKit up from its bottom.
    static func preferredDisplay(for window: CGRect, in screens: [CGRect]) -> Int? {
        guard let primary = screens.first else { return nil }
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
        case .application(let icon, let name, _): return (icon, tr("Ziel {0}", name))
        case .frontmost(let icon, let name): return (icon, tr("{0}, Zielfeld offen", name))
        case .note: return (symbol("note.text"), tr("Ziel Notiz"))
        case .undetermined: return (symbol("questionmark.circle.fill"), tr("Ziel offen"))
        case .probe: return (NSApp.applicationIconImage, tr("Probediktat in Spokello"))
        }
    }
}

final class VoiceBars: NSView {
    static let size = NSSize(width: 164, height: 58)
    private var meter: CGFloat = 0
    private var phase: CGFloat = 0
    private var processingTime: TimeInterval = 0
    private var working = false
    private var icon: NSImage?
    private var pulse: Timer?
    override var isOpaque: Bool { false }

    private func begin(_ destination: OverlayDestination, working: Bool, preview: Bool) {
        let continueFromVoice = working && !self.working && icon != nil
        stop()
        self.working = working
        processingTime = continueFromVoice ? 0 : 0.16
        if !continueFromVoice {
            phase = 0
            meter = 0
        }
        retarget(destination, preview: preview)
    }

    func retarget(_ destination: OverlayDestination, preview: Bool = false) {
        let target = destination.display
        icon = target.icon
        let state = working ? tr("Verarbeitung") : tr("Aufnahme")
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel((preview ? tr("Vorschau, ") : "") + "\(state), \(target.label)")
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
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        let start = ProcessInfo.processInfo.systemUptime - processingTime
        let timer = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] timer in
            guard let self, self.pulse === timer else {
                timer.invalidate()
                return
            }
            if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                timer.invalidate()
                self.pulse = nil
            }
            // Drive the crest by elapsed time so a busy frame never queues extra work.
            self.processingTime = ProcessInfo.processInfo.systemUptime - start
            self.needsDisplay = true
        }
        pulse = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    func stop() {
        pulse?.invalidate()
        pulse = nil
        icon = nil
        setAccessibilityValue(nil)
        setAccessibilityLabel(nil)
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
        // Contract the final microphone frame into the moving dots. This
        // transition never delays delivery, even for an immediate response.
        let t: CGFloat = !working ? 0 : reduced ? 1 : min(1, processingTime / 0.16)
        let mix = t * t * (3 - 2 * t)
        let position = (processingTime / 1.3).truncatingRemainder(dividingBy: 1)
        let silhouette = NSBezierPath()
        for i in 0..<13 {
            let offset = CGFloat(i - 6)
            let x = offset / 6
            let arch = pow(max(0, 1 - x * x * 0.93), 0.8)
            let motion =
                reduced || mix == 1
                ? 0.87 : 0.86 + 0.10 * sin(phase - offset * 0.75) + 0.08 * sin(phase * 1.5 + offset * 1.4)
            let voice = reduced ? 0.42 : meter
            let peak = working && !reduced ? pow(0.5 + 0.5 * cos(.pi * (x - position * 2)), 5) : 0
            let h = (1 - mix) * (3.4 + 2.2 * arch + 36 * voice * motion * arch) + mix * (3.8 + 8.5 * peak)
            let w = min(h, (1 - mix) * (3.2 + arch * 0.85 + voice * 1.25) + mix * (3.1 + 0.8 * peak))
            let rect = NSRect(x: bounds.midX - 21 + 7.2 * offset - w / 2, y: bounds.midY - h / 2, width: w, height: h)
            silhouette.appendRoundedRect(rect, xRadius: w / 2, yRadius: w / 2)
        }
        silhouette.lineWidth = strong ? 2.2 : 1.4
        rim.setStroke()
        silhouette.stroke()
        ink.setFill()
        silhouette.fill()
        icon?.draw(in: NSRect(x: bounds.midX + 35, y: bounds.midY - 16, width: 32, height: 32))
        NSGraphicsContext.restoreGraphicsState()
    }
}

@MainActor
final class OverlayController {
    var enabled = true
    private let panel = makePanel()
    private var speechPanel: NSPanel?
    private let bars = VoiceBars(frame: NSRect(origin: .zero, size: VoiceBars.size))
    private var dismissal: DispatchWorkItem?
    private var demo: Task<Void, Never>?
    private var windowTask: Task<Void, Never>?
    private weak var followedWindow: MacTextTarget?
    private var targetScreenFrame: CGRect?
    private var screenObserver: NSObjectProtocol?
    private var promptID: UUID?
    private var meetingID: UUID?
    var onAction: (UUID, DraftAction) -> Void = { _, _ in }

    private static func makePanel() -> NSPanel {
        let panel = InactivePanel(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hidesOnDeactivate = false
        panel.isRestorable = false
        panel.isReleasedWhenClosed = false
        panel.isExcludedFromWindowsMenu = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.animationBehavior = .none
        return panel
    }

    deinit {
        windowTask?.cancel()
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
    }

    private func observeScreens() {
        guard screenObserver == nil else { return }
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.screensChanged() }
        }
    }

    private func screensChanged() {
        guard enabled, screenObserver != nil else { return }
        // Screen objects and the usable area can change even when the display count stays the same.
        let screens = NSScreen.screens
        let previous = targetScreenFrame ?? panel.screen?.frame
        let screen =
            screens.first { $0.frame == previous } ?? screens.first { $0.frame.contains(NSEvent.mouseLocation) }
            ?? screens.first
        targetScreenFrame = followedWindow == nil ? nil : screen?.frame
        restartWindowTask()
        if panel.contentView === bars, let screen { position(VoiceBars.size, on: screen) }
    }

    private func stopFollowing() {
        followWindow(nil)
        if let screenObserver {
            NotificationCenter.default.removeObserver(screenObserver)
            self.screenObserver = nil
        }
    }

    // Keep following the same window during processing, without reopening focus or reading its text.
    func followWindow(_ target: MacTextTarget?) {
        targetScreenFrame = nil
        followedWindow = enabled ? target : nil
        if followedWindow != nil { observeScreens() }
        restartWindowTask()
    }

    private func restartWindowTask() {
        windowTask?.cancel()
        windowTask = nil
        guard let target = followedWindow, NSScreen.screens.count > 1 else { return }
        windowTask = Task.detached(priority: .utility) { [weak self, weak target] in
            while !Task.isCancelled, target != nil {
                let bounds = target?.windowBounds
                guard await self?.positionBars(for: bounds) == true else { return }
                try? await Task.sleep(for: .milliseconds(330))
            }
        }
    }

    private func positionBars(for bounds: CGRect?) -> Bool {
        guard !Task.isCancelled, enabled else { return false }
        let screens = NSScreen.screens
        if screens.count < 2 {
            targetScreenFrame = screens.first?.frame
        } else if let bounds, let index = OverlayDestination.preferredDisplay(for: bounds, in: screens.map(\.frame)) {
            targetScreenFrame = screens[index].frame
        }
        if panel.contentView === bars, let targetScreen = screens.first(where: { $0.frame == targetScreenFrame }) {
            position(VoiceBars.size, on: targetScreen)
        }
        return screens.count > 1
    }

    private func position(_ size: NSSize, on screen: NSScreen, y: CGFloat = 24) {
        let visible = screen.visibleFrame
        let frame = NSRect(
            x: round(visible.midX - size.width / 2), y: visible.minY + y, width: size.width, height: size.height)
        if panel.frame != frame { panel.setFrame(frame, display: true) }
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
        if view === bars {
            observeScreens()
        } else {
            stopFollowing()
            bars.stop()
        }
        if panel.contentView !== view { panel.contentView = view }
        panel.hasShadow = interactive
        panel.ignoresMouseEvents = !interactive
        let screens = NSScreen.screens
        let preferred = destination.preferredDisplay(in: screens.map(\.frame))
        let local: NSScreen?
        switch destination {
        case .note, .probe: local = NSApp.keyWindow?.screen ?? NSApp.mainWindow?.screen
        default: local = nil
        }
        let screen =
            screens.first { $0.frame == targetScreenFrame } ?? local ?? preferred.map { screens[$0] }
            ?? screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        guard let screen else { return }
        position(size, on: screen, y: y)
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
        if panel.contentView !== bars || !panel.isVisible {
            show(bars, size: VoiceBars.size, interactive: false, destination: destination)
        }
    }
    func finishProcessing() {
        // Delivery may already have presented a draft or an error in this panel.
        if panel.contentView === bars && demo == nil { hide() }
    }
    func hide() {
        endSpeechAlert()
        stopFollowing()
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
        let target = OverlayDestination.application(icon: NSApp.applicationIconImage, name: "Spokello")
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

    func dismissDraftPrompt() {
        // Expiry also invalidates a manual prompt during its read-back.
        // An older draft must never hide another dictation's progress.
        if promptID != nil { hide() }
    }

    func dismissMeetingHint() {
        if meetingID != nil { hide() }
    }

    @discardableResult
    func suggestMeeting(_ hint: MeetingHint, prepare: @escaping () -> Void) -> Bool {
        guard enabled, !panel.isVisible else { return false }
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
        return panel.isVisible
    }

    // Keep the meter visible and following its target during this one-off warning.
    func speechAlert(_ text: String) {
        guard enabled, speechPanel == nil else { return }
        let item = FirstClick(rootView: ToastView(text: text, error: true))
        item.wantsLayer = true
        let size = item.fittingSize
        let alert = Self.makePanel()
        alert.ignoresMouseEvents = true
        alert.hasShadow = false
        alert.contentView = item
        let anchor: NSRect
        if panel.isVisible, panel.contentView === bars {
            anchor = panel.frame
            panel.addChildWindow(alert, ordered: .above)
        } else {
            let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
            guard let visible = screen?.visibleFrame else { return }
            anchor = NSRect(x: visible.midX, y: visible.minY + 16, width: 0, height: 0)
        }
        let origin = NSPoint(x: round(anchor.midX - size.width / 2), y: anchor.maxY + 8)
        alert.setFrame(NSRect(origin: origin, size: size), display: true)
        speechPanel = alert
        alert.orderFrontRegardless()
        announce(text, in: alert, item: item, error: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self, weak alert] in
            guard let self, let alert, self.speechPanel === alert else { return }
            self.endSpeechAlert()
        }
    }

    func endSpeechAlert() {
        guard let alert = speechPanel else { return }
        alert.parent?.removeChildWindow(alert)
        alert.close()
        speechPanel = nil
    }

    private func announce(_ text: String, in window: NSWindow, item: NSView, error: Bool) {
        if error && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            let shake = CAKeyframeAnimation(keyPath: "transform.translation.x")
            shake.values = [0, -4, 4, -2, 2, 0]
            shake.duration = 0.26
            item.layer?.add(shake, forKey: "error")
        }
        NSAccessibility.post(
            element: window, notification: .announcementRequested,
            userInfo: [
                .announcement: text, .priority: (error ? NSAccessibilityPriorityLevel.high : .medium).rawValue,
            ])
    }

    func toast(_ text: String, error: Bool, copied: Bool = false) {
        guard enabled else { return }
        let screen = panel.contentView === bars ? panel.screen : nil
        let item = FirstClick(rootView: ToastView(text: text, error: error, copied: copied))
        item.wantsLayer = true
        let size = item.fittingSize
        show(item, size: size, interactive: false)
        if let screen { position(size, on: screen) }
        if error || copied { announce(text, in: panel, item: item, error: error) }
        let hideLater = DispatchWorkItem { [weak self] in self?.hide() }
        dismissal = hideLater
        DispatchQueue.main.asyncAfter(deadline: .now() + (error || copied ? 4.5 : 2.2), execute: hideLater)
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
            SpokelloMark(size: 36, animated: false)
            VStack(alignment: .leading, spacing: 8) {
                Text(tr("Meeting vorbereiten?")).font(.system(size: 16, weight: .semibold))
                Text(
                    hint.isBrowser
                        ? tr("{0} verwendet das Mikrofon. Das könnte ein Anruf sein.", hint.app)
                        : tr("{0} verwendet gerade das Mikrofon.", hint.app)
                )
                .fixedSize(horizontal: false, vertical: true)
                Text(tr("Spokello nimmt noch nichts auf.")).font(.callout).foregroundStyle(Color.supportingText)
                HStack {
                    Button(tr("Jetzt nicht")) { action(false) }.buttonStyle(SecondaryButton())
                    Spacer()
                    Button(tr("Meeting öffnen")) { action(true) }.buttonStyle(PrimaryButton())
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
    var copied = false
    var body: some View {
        HStack(spacing: 10) {
            Image(
                systemName: copied
                    ? "doc.on.clipboard.fill" : error ? "exclamationmark.circle.fill" : "checkmark.circle.fill"
            )
            .font(.system(size: 17)).foregroundStyle(error ? Color.red : Color.primary)
            Text(verbatim: text).font(.system(size: 13, weight: .medium))
                .fixedSize(horizontal: false, vertical: true).frame(width: 246, alignment: .leading)
        }
        .padding(.horizontal, 15).padding(.vertical, 11)
        .background(.thickMaterial, in: RoundedRectangle(cornerRadius: 17, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 17).stroke(error && !copied ? Color.red.opacity(0.6) : .clear))
        .padding(.horizontal, 6).padding(.vertical, 1)
        .accessibilityElement(children: .combine)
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
                Text("Spokello").font(.system(size: 12, weight: .semibold))
                Spacer()
                HStack(spacing: 4) {
                    Text(tr("In der Menüleiste noch"))
                    Text(expires, style: .timer).monospacedDigit()
                }
                .font(.caption).foregroundStyle(Color.supportingText)
                .accessibilityElement(children: .combine)
                Button {
                    action(.collapse)
                } label: {
                    Image(systemName: "minus").frame(width: 22, height: 20).contentShape(Rectangle())
                }
                .buttonStyle(.plain).help(tr("In die Menüleiste legen")).accessibilityLabel(
                    tr("In die Menüleiste legen"))
            }
            Text(title).font(.system(size: 17, weight: .semibold))
                .lineLimit(2).truncationMode(.middle)
            Text(instructions)
                .foregroundStyle(Color.supportingText).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 9) {
                Button(tr("Verwerfen")) { action(.discard) }.buttonStyle(.plain).foregroundStyle(Color.supportingText)
                Spacer(minLength: 0)
                if sample {
                    Button(tr("Testtext einfügen")) { action(.insert) }.buttonStyle(PrimaryButton()).disabled(
                        app == nil)
                } else if needsReview {
                    Button(tr("Text prüfen")) { action(.review) }.buttonStyle(PrimaryButton())
                } else {
                    Button(tr("Kopieren")) { action(.copy) }
                    if allowsNote { Button(tr("Als Notiz")) { action(.saveNote) } }
                    Button(tr("Hier einfügen")) { action(.insert) }.buttonStyle(PrimaryButton()).disabled(app == nil)
                }
            }.controlSize(.regular).padding(.top, 3)
        }
        .padding(18).frame(width: 470).fixedSize(horizontal: false, vertical: true)
        .background(.thickMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(.primary.opacity(0.08)))
    }

    private var title: String {
        if sample { return tr("Einfügen testen") }
        if needsReview { return tr("Prüfe dein Diktat") }
        if let app { return tr("In {0} einfügen?", app) }
        return tr("Wo möchtest du das Diktat einfügen?")
    }

    private var instructions: String {
        if !hint.isEmpty { return hint }
        if sample {
            return app.map {
                tr("„Spokello-Test“ in das leere Feld in {0} einfügen? Die Nachricht bleibt ungesendet.", $0)
            }
                ?? tr("Klicke in ein leeres Textfeld, zum Beispiel in ChatGPT. Bestätige den Test anschließend hier.")
        }
        return app == nil
            ? tr("Klicke in das gewünschte Textfeld und bestätige hier.")
            : tr("Der Text wird an der ausgewählten Stelle eingefügt und bleibt als Entwurf stehen.")
    }
}
