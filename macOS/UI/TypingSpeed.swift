import SwiftUI

// The input itself lives only in the test field. The library counts the
// words of the fixed sample, using the same rules as for a dictation.
struct TypingAttempt {
    private var start: TimeInterval?
    private(set) var count = 0
    private(set) var mismatch: Int?
    private(set) var speed: Int?
    private(set) var invalid = false
    var done: Bool { invalid || speed != nil }

    mutating func change(
        _ text: String, sample: String, at now: TimeInterval, rate: (String, Int) -> Int?
    ) {
        guard !done, !text.isEmpty || start != nil else { return }
        // Allow composed input from an IME but reject whole-sentence insertions.
        guard text.utf8.count <= 1024, text.count <= count + 12 else {
            invalid = true
            return
        }
        if start == nil { start = now }
        count = text.count
        mismatch = sample.hasPrefix(text) ? nil : sample.commonPrefix(with: text).count + 1
        guard text == sample, let start else { return }
        let elapsed = now - start
        if (2...86400).contains(elapsed),
            let result = rate(sample, Int(elapsed * 1000)), (1...500).contains(result)
        {
            speed = result
        } else {
            invalid = true
        }
    }

    mutating func interrupt() {
        if start != nil, !done { invalid = true }
    }
}

extension AppModel {
    fileprivate var typingTestBlocked: Bool { isLocked || privateMode || closing || busy }

    fileprivate func applyTypingSpeed(_ attempt: TypingAttempt) -> Bool {
        guard !typingTestBlocked, let speed = attempt.speed else { return false }
        if settings.int("typingWpm") != speed { storage("typingWpm", speed) }
        return settings.int("typingWpm") == speed
    }
}

struct TypingTestButton: View {
    @EnvironmentObject private var model: AppModel
    @UIState private var presented = false

    var body: some View {
        Button(tr("Tipptest …")) { presented = true }
            .buttonStyle(SecondaryButton())
            .disabled(model.typingTestBlocked)
            .sheet(isPresented: $presented) { TypingTest() }
    }
}

private struct TypingTest: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @UIState private var run = TypingAttempt()
    @UIState private var generation = 0
    private let sample = tr(
        "Nach der Besprechung schicke ich dir die Notizen und trage unseren nächsten Termin in den Kalender ein.")
    private var blocked: Bool { model.typingTestBlocked }

    private var feedback: String {
        if let speed = run.speed { return tr("Dein Tempo · {0} Wörter/Min.", speed) }
        if run.invalid { return tr("Bitte starte neu und tippe den Satz ohne Einfügen ab.") }
        if let mismatch = run.mismatch { return tr("Prüfe Zeichen {0}.", mismatch) }
        return tr("{0} von {1} Zeichen", run.count, sample.count)
    }

    private var prompt: AttributedString {
        var text = AttributedString(sample)
        if !run.done, let n = run.mismatch, n <= sample.count {
            let first = text.characters.index(text.startIndex, offsetBy: n - 1)
            let range = first..<text.characters.index(after: first)
            text[range].underlineStyle = .single
            text[range].foregroundColor = .whisper
        }
        return text
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            Label(tr("Tipptest"), systemImage: "keyboard").font(.title2.bold())
            HelpLine(
                tr(
                    "Tippe den Satz ab. Die Zeit läuft ab dem ersten Zeichen. Nur dein bestätigtes Tempo wird gespeichert."
                ))
            Text(prompt).font(.system(size: 16, weight: .medium))
                .fixedSize(horizontal: false, vertical: true).lineSpacing(3)
                .padding(.horizontal, 15)
            TypingInput(enabled: !run.done && !blocked) { [token = generation] text in
                guard !blocked, token == generation else { return }
                run.change(text, sample: sample, at: ProcessInfo.processInfo.systemUptime) { sample, ms in
                    try? Core.call("typingRate", ["sample": sample, "elapsedMs": ms]) as? Int
                }
            }.id(generation).padding(10).panelSurface().frame(height: 99)
            Text(feedback).monospacedDigit().fontWeight(.medium)
                .foregroundStyle(run.speed != nil ? Color.whisper : .primary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Button(tr("Neu starten")) {
                    run = TypingAttempt()
                    generation += 1
                }
                .buttonStyle(TextAction())
                Spacer()
                Button(tr("Abbrechen")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(tr("Übernehmen")) {
                    if model.applyTypingSpeed(run) { dismiss() }
                }.buttonStyle(PrimaryButton()).disabled(run.speed == nil || blocked)
            }
        }.padding(22).frame(width: 505)
            .protectedWhileLocked(blocked)
            .onChange(of: blocked, initial: true) { _, stop in
                if stop {
                    run = TypingAttempt()
                    generation += 1
                    dismiss()
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
                run.interrupt()
            }
    }
}

private struct TypingInput: NSViewRepresentable {
    let enabled: Bool
    let change: (String) -> Void

    final class Input: NSTextView {
        var change: ((String) -> Void)?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window else { return }
            DispatchQueue.main.async { [weak self, weak window] in
                guard let self, let window, self.window === window, isEditable else { return }
                window.makeFirstResponder(self)
            }
        }

        override func didChangeText() {
            super.didChangeText()
            if !hasMarkedText(), isEditable { change?(string) }
        }
        override var acceptableDragTypes: [NSPasteboard.PasteboardType] { [] }
        override var readablePasteboardTypes: [NSPasteboard.PasteboardType] { [] }
        override func paste(_ sender: Any?) {}
        override func pasteAsPlainText(_ sender: Any?) {}
        override func pasteAsRichText(_ sender: Any?) {}
        override func insertTab(_ sender: Any?) { window?.selectNextKeyView(self) }
        override func insertBacktab(_ sender: Any?) { window?.selectPreviousKeyView(self) }
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 420, height: 79))
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        let input = Input(frame: scroll.contentView.bounds)
        input.isHorizontallyResizable = false
        input.isVerticallyResizable = true
        input.autoresizingMask = [.width]
        input.textContainer?.widthTracksTextView = true
        input.isRichText = false
        input.allowsUndo = false
        input.isAutomaticTextReplacementEnabled = false
        input.isAutomaticSpellingCorrectionEnabled = false
        input.isContinuousSpellCheckingEnabled = false
        input.isAutomaticTextCompletionEnabled = false
        input.inlinePredictionType = .no
        input.drawsBackground = false
        input.textColor = .labelColor
        input.font = .systemFont(ofSize: 16, weight: .medium)
        input.setAccessibilityLabel(tr("Deine Eingabe"))
        scroll.documentView = input
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let input = scroll.documentView as? Input else { return }
        input.change = change
        if input.isEditable != enabled { input.isEditable = enabled }
    }

    static func dismantleNSView(_ scroll: NSScrollView, coordinator: ()) {
        guard let input = scroll.documentView as? Input else { return }
        input.change = nil
        input.isEditable = false
        input.string = ""
    }
}
