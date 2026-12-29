import AppKit
import ApplicationServices
import Carbon.HIToolbox
import CryptoKit
import os

/// Detect new presses without reading keys, coordinates or events. Releases
/// (including the shortcut's own) and pointer movement do not count.
struct EditorInput: Equatable {
    private let counters = [CGEventType.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown].map {
        CGEventSource.counterForEventType(.combinedSessionState, eventType: $0)
    }
}

/// A single-use destination. Direct AX edits never touch the pasteboard.
final class MacTextTarget {
    static var trusted: Bool { AXIsProcessTrusted() }

    // Electron may not publish a focused editor until assistive technology asks for its tree.
    // Only the foreground app selected for this dictation is eligible. This grants no TCC access.
    @MainActor private static var lastRequested: NSRunningApplication?

    @MainActor static func prepareEditor(in app: NSRunningApplication) {
        guard app != lastRequested, !app.isTerminated, app.processIdentifier != getpid(),
            let bundle = app.bundleIdentifier, TargetPolicy.allowedApp(bundle),
            canAccess(bundle), !IsSecureEventInputEnabled(),
            let root = app.bundleURL,
            FileManager.default.fileExists(
                atPath: root.appendingPathComponent("Contents/Frameworks/Electron Framework.framework").path),
            NSWorkspace.shared.frontmostApplication == app
        else { return }
        let process = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(process, 0.12)
        let status = AXUIElementSetAttributeValue(process, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        if status == .success { lastRequested = app }
    }

    static func requestPermission() {
        let prompt = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([prompt: true] as CFDictionary)
    }

    // A generic positive result can mean access to only one other app.
    // Never prompt from a hotkey, a focus change or a readback.
    static var supportsAppSelection: Bool {
        #if compiler(>=6.4.4)
            if #available(macOS 27.3, *) { return true }
        #endif
        return false
    }

    @discardableResult
    static func canAccess(_ bundle: String, prompt: Bool = false) -> Bool {
        guard !bundle.isEmpty, bundle != Bundle.main.bundleIdentifier else { return false }
        #if compiler(>=6.4.4)
            if #available(macOS 27.3, *) {
                guard bundle != kAXTrustedCheckTargetAllApplications as String else { return false }
                let target = kAXTrustedCheckOptionTargetBundleIdentifier as String
                let ask = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
                return AXIsProcessTrustedWithOptions([target: bundle, ask: prompt] as CFDictionary)
            }
        #endif
        return trusted
    }

    @MainActor private static var canSwitchWindows: Bool {
        NSEvent.pressedMouseButtons == 0
            && NSEvent.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty
            && CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown) >= 0.25
    }

    @MainActor private static func bringForward(_ app: NSRunningApplication, window: AXUIElement?) -> Bool {
        guard !app.isTerminated, !app.isHidden else { return false }
        if let window {
            guard window.belongs(to: app.processIdentifier),
                window.attribute(kAXMinimizedAttribute) as? Bool != true
            else { return false }
            return AXUIElementPerformAction(window, kAXRaiseAction as CFString) == .success
        }
        return app.activate()
    }

    let bundleID: String
    let appName: String
    let context: String
    let windowIdentity: String?
    let requiresConfirmation: Bool
    private let focus: TargetFocus
    private let original: EditorStamp
    @MainActor private var inputAtRelease: EditorInput?
    @MainActor private var keepInitialField = false

    @MainActor func pinInput(_ input: EditorInput, keepInitialField: Bool = false) {
        inputAtRelease = input
        self.keepInitialField = keepInitialField
    }
    private let preferMenu: Bool
    private(set) var attempted = false
    private(set) var writeProblem = "write_blocked"
    // The timer may finish while a read is still blocked inside another app.
    private let readback = OSAllocatedUnfairLock(initialState: "no_reply")
    var confirmationProblem: String { readback.withLock { $0 } }
    @MainActor private var finishWrite: (() -> Void)?
    private var inserted: String?
    private var observation: Timer?

    // Geometry of the already captured window only. Moving it never authorises a different editor.
    var windowBounds: CGRect? {
        let keys = [kAXPositionAttribute, kAXSizeAttribute] as CFArray
        var values: CFArray?
        var origin = CGPoint.zero
        var size = CGSize.zero
        guard AXUIElementCopyMultipleAttributeValues(focus.window, keys, .stopOnError, &values) == .success,
            let pair = values as? [AnyObject], pair.count == 2,
            pair.allSatisfy({ CFGetTypeID($0) == AXValueGetTypeID() }),
            AXValueGetValue(pair[0] as! AXValue, .cgPoint, &origin),
            AXValueGetValue(pair[1] as! AXValue, .cgSize, &size),
            origin.x.isFinite, origin.y.isFinite, size.width.isFinite, size.height.isFinite,
            size.width > 0, size.height > 0
        else { return nil }
        return CGRect(origin: origin, size: size)
    }

    var application: NSRunningApplication { focus.app }
    var isInBackground: Bool { focus.isInBackground }

    var frontmostApp: NSRunningApplication? {
        guard let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier == focus.pid else {
            return nil
        }
        return app
    }

    var hasSelection: Bool {
        if case .readable(let stamp) = original { return stamp.range.length > 0 }
        return false
    }
    var needsMenuConfirmation: Bool { !original.complete }

    var assistant: String? {
        guard focus.chatComposer else { return nil }
        if let service = focus.webService { return service }
        switch bundleID.lowercased() {
        case "com.openai.chat": return "ChatGPT"
        case "com.anthropic.claudefordesktop": return "Claude"
        case "com.openai.codex": return "Codex"
        default: return nil
        }
    }

    // During a dictation only check focus and protection on the unchanged editor.
    // A different editor gets its own snapshot, never an excerpt or a project ID.
    static func following(_ previous: MacTextTarget?, expectedPID: pid_t, allowMenuPaste: Bool) -> MacTextTarget? {
        guard !Task.isCancelled, trusted, !IsSecureEventInputEnabled() else { return nil }
        if let previous, previous.focus.pid == expectedPID, previous.frontmostApp != nil,
            previous.focus.sameEditor
        {
            return previous
        }
        return capture(expectedPID: expectedPID, allowMenuPaste: allowMenuPaste)
    }

    func sameField(as other: MacTextTarget) -> Bool {
        focus.pid == other.focus.pid && focus.bundleID == other.focus.bundleID
            && CFEqual(focus.window, other.focus.window) && CFEqual(focus.field, other.focus.field)
    }

    func sameRecipient(as other: MacTextTarget) -> Bool { focus.matches(other.focus) }

    static func capture(
        contextLimit: Int = 0, chatTerms: Bool = false, excludedApps: Set<String> = [],
        expectedPID: pid_t? = nil, emptyOnly: Bool = false, avoidingDuplicate: String? = nil,
        allowMenuPaste: Bool = false, allowIncomplete: Bool = false
    ) -> MacTextTarget? {
        guard !Task.isCancelled,
            let focus = TargetFocus.read(expectedPID: expectedPID, allowMenuPaste: allowMenuPaste),
            !Task.isCancelled,
            !emptyOnly || focus.field.attribute(kAXValueAttribute) as? String == ""
                || (focus.isCodexComposer && focus.field.attribute(kAXValueAttribute) as? String == "\n"),
            let state = focus.field.editorState(
                allowIncomplete: allowIncomplete && focus.menuPaste && !emptyOnly && avoidingDuplicate == nil)
        else { return nil }
        guard let draft = state.draft else {
            // Only the explicit destination picker can request this path. Never infer an
            // insertion point or take context from an editor with incomplete AX data.
            guard focus.sameEditor else { return nil }
            return MacTextTarget(focus, original: state.stamp, context: "", useIdentity: false)
        }
        let placeholder = focus.isCodexComposer && draft.isEmptyParagraph
        guard !emptyOnly || draft.text.isEmpty || placeholder,
            avoidingDuplicate.map({ !draft.containsText($0) }) ?? true,
            focus.menuPaste || draft.replacesAll || placeholder || focus.field.canWrite(kAXSelectedTextAttribute)
        else { return nil }
        let limit =
            emptyOnly || focus.browserControl
            ? 0 : TargetPolicy.limit(contextLimit, bundle: focus.bundleID, excluded: excludedApps)
        let context = limit > 0 ? focus.context(draft, limit: limit, chatTerms: chatTerms) : ""
        // A single-page editor can navigate while preserving the same focused field.
        guard limit > 0 ? focus.matchesCurrent() : focus.sameEditor else { return nil }
        return MacTextTarget(
            focus, original: state.stamp, context: context, useIdentity: limit > 0,
            retry: avoidingDuplicate != nil)
    }

    private init(_ focus: TargetFocus, original: EditorStamp, context: String, useIdentity: Bool, retry: Bool = false)
    {
        self.focus = focus
        self.original = original
        self.preferMenu =
            retry || focus.menuOnly || focus.chatComposer || focus.browserControl || focus.webArea != nil
        self.context = context
        self.windowIdentity = useIdentity ? focus.documentID : nil
        self.bundleID = focus.bundleID
        self.appName = focus.appName
        self.requiresConfirmation = focus.needsConfirmation || !original.complete
    }

    // A release can only validate the last tracked field. Capturing another
    // editor here would give a late focus change permission to receive text.
    func matchesAtRelease(keepInitialField: Bool = false) -> Bool {
        guard !Task.isCancelled, Self.canAccess(bundleID), !IsSecureEventInputEnabled() else { return false }
        if keepInitialField {
            let startedInFront = frontmostApp != nil
            if matchesPinnedField() { return true }
            // A switch during the foreground query can invalidate that query.
            // Revalidate the retained field once, never against the new app.
            return startedInFront && isInBackground && !Task.isCancelled && matchesPinnedField()
        }
        guard frontmostApp != nil else { return false }
        return context.isEmpty ? focus.sameEditor : isCurrent()
    }

    private func matchesPinnedField() -> Bool {
        guard preferMenu, focus.menuPaste, focus.isInBackground else { return isCurrent(allowBackground: true) }
        // An inactive editor may hide its selection. Only a return is eligible,
        // never a write until the exact original selection is visible again.
        return !attempted && original.complete && focus.matchesCurrent(allowBackground: true)
            && focus.field.confirms(original, inactive: true, beforeReturn: true)
            && focus.matchesCurrent(allowBackground: true)
    }

    func isCurrent(allowBackground: Bool = false) -> Bool {
        // A menu paste must still belong to this tab after fetching the editor contents.
        guard !attempted, focus.matchesCurrent(allowBackground: allowBackground) else { return false }
        let inactive = allowBackground && focus.isInBackground
        return focus.field.editorState(allowIncomplete: !original.complete, inactive: inactive)?.stamp == original
            && focus.matchesCurrent(allowBackground: allowBackground)
            && focus.field.confirms(original, inactive: inactive)
    }

    // Web editors can acknowledge a direct background edit and discard it.
    // Choose the verified foreground menu before sending any text.
    @MainActor var needsWindowPaste: Bool {
        keepInitialField && inputAtRelease != nil && focus.menuPaste && preferMenu && focus.isInBackground
    }

    // Keep cross-process reads off the main thread while deciding whether to switch.
    // Only the main actor can request activation or deliver the text.
    private func verifyWindow(active: Bool) async -> Bool {
        let read = Task.detached(priority: .userInitiated) {
            guard !Task.isCancelled else { return false }
            return active ? self.isCurrent() : self.matchesPinnedField()
        }
        return await withTaskCancellationHandler {
            await read.value
        } onCancel: {
            read.cancel()
        }
    }

    @MainActor func prepareWindowPaste(input: EditorInput) async -> (() -> Void)? {
        let unchanged = { !Task.isCancelled && !IsSecureEventInputEnabled() && input == EditorInput() }
        writeProblem = "window_unverified"
        defer {
            if !unchanged() || !Self.canSwitchWindows { writeProblem = "input_changed" }
        }
        guard unchanged(), needsWindowPaste, !attempted, !requiresConfirmation,
            let previous = NSWorkspace.shared.frontmostApplication, !previous.isTerminated, !previous.isHidden
        else { return nil }
        let sameApp = previous.processIdentifier == focus.pid
        let previousWindow = sameApp ? focus.focusedWindow : nil
        if sameApp && (previousWindow == nil || CFEqual(previousWindow, focus.window)) { return nil }
        // Let the last shortcut release settle, never outwait a new click or keystroke.
        do {
            try await Task.sleep(for: .milliseconds(130))
            for _ in 0..<7 {
                if Self.canSwitchWindows { break }
                guard unchanged() else { return nil }
                try await Task.sleep(for: .milliseconds(25))
            }
        } catch { return nil }
        let uninterrupted = { unchanged() && Self.canSwitchWindows }
        guard uninterrupted(), await verifyWindow(active: false), uninterrupted(),
            let current = focus.focusedWindow, CFEqual(current, previousWindow ?? focus.window),
            NSWorkspace.shared.frontmostApplication == previous, uninterrupted()
        else { return nil }
        let restore: () -> Void = { [focus] in
            guard uninterrupted(), NSWorkspace.shared.frontmostApplication == focus.app,
                let window = focus.focusedWindow, CFEqual(window, focus.window),
                NSWorkspace.shared.frontmostApplication == focus.app, uninterrupted()
            else { return }
            _ = Self.bringForward(previous, window: previousWindow)
        }
        guard Self.bringForward(focus.app, window: sameApp ? focus.window : nil) else { return nil }
        let deadline = ContinuousClock.now + .milliseconds(550)
        while uninterrupted(), ContinuousClock.now < deadline {
            let active = NSWorkspace.shared.frontmostApplication
            guard active == previous || active == focus.app else { break }
            if active == focus.app, let window = focus.focusedWindow, CFEqual(window, focus.window),
                await verifyWindow(active: true), uninterrupted(), frontmostApp != nil, ContinuousClock.now < deadline
            {
                inputAtRelease = input
                writeProblem = "write_blocked"
                return restore
            }
            do { try await Task.sleep(for: .milliseconds(20)) } catch { break }
        }
        restore()
        return nil
    }

    @MainActor func insert(
        _ input: String, confirmed: Bool = false, allowMenuPaste: Bool = false, joinWords: Bool = false,
        board: NSPasteboard? = nil, requireForeground: Bool = false,
        checkLater: ((@escaping () -> Bool) -> Void)? = nil
    ) throws {
        let presses = inputAtRelease ?? EditorInput()
        // Global input belongs to the foreground app. Only the original AX
        // element can receive a background write. A menu action never can.
        let keep = keepInitialField
        let allowBackgroundWrite = keep && !requireForeground
        let inputValid = { [focus] in
            presses == EditorInput() || (allowBackgroundWrite && focus.isInBackground)
        }
        guard !attempted, !input.isEmpty, !input.utf8.contains(0),
            inputAtRelease == nil || inputValid(),
            confirmed || !requiresConfirmation, focus.matchesCurrent(allowBackground: allowBackgroundWrite)
        else {
            throw InsertionError(tr("Wähle das gewünschte Eingabefeld und bestätige das Einfügen."))
        }
        let field = focus.field
        let inactive = allowBackgroundWrite && focus.isInBackground
        guard let state = field.editorState(allowIncomplete: !original.complete, inactive: inactive),
            state.stamp == original
        else {
            throw InsertionError(tr("Text oder Auswahl haben sich geändert. Bitte prüfe das Ziel."))
        }
        let text = joinWords && focus.chatComposer ? state.draft?.joining(input) ?? input : input
        let placeholder = focus.isCodexComposer && state.draft?.isEmptyParagraph == true
        func directAttribute() -> String? {
            // An inactive empty editor may no longer have a usable caret.
            if placeholder || (inactive && state.draft?.text.isEmpty == true),
                field.canWrite(kAXValueAttribute)
            {
                return kAXValueAttribute
            }
            return state.draft?.writeAttribute(
                canWriteSelection: field.canWrite(kAXSelectedTextAttribute),
                canWriteValue: field.canWrite(kAXValueAttribute),
                webComposer: focus.chatComposer && focus.webArea != nil)
        }
        var direct = directAttribute()
        if !inactive && focus.menuPaste && allowMenuPaste && frontmostApp != nil && (preferMenu || direct == nil) {
            var targetValid = true
            do {
                try MacMenuPaste.insert(
                    text, pid: focus.pid, terminal: false, board: board ?? .general,
                    stillCurrent: {
                        targetValid = targetValid && self.isCurrent() && presses == EditorInput()
                        return targetValid
                    }, willWrite: { self.attempted = true })
            } catch {
                // A missing menu may fall back to AX. Never retry a rejected focus
                // check, even if the old field has already regained focus.
                guard !attempted, targetValid, isCurrent(), let rechecked = directAttribute() else { throw error }
                direct = rechecked
            }
        }
        guard let draft = state.draft else {
            if attempted {
                throw InsertionError(tr("Einfügen nicht bestätigt. Prüfe vor einem weiteren Versuch das Textfeld."))
            }
            throw InsertionError(tr("Hier ist kein sicheres Einfügen möglich. Bitte kopiere den Text."))
        }
        let expected = placeholder ? text : (draft.text as NSString).replacingCharacters(in: draft.range, with: text)
        let noChange = attempted ? "menu_unchanged" : "text_unchanged"
        let restore = attempted ? MacMenuPaste.restoration() : nil
        if !attempted {
            guard let attribute = direct else {
                throw InsertionError(tr("Hier ist kein sicheres Einfügen möglich. Bitte kopiere den Text."))
            }
            let wholeValue = attribute == kAXValueAttribute
            // Recheck the contents and their owner. A tab can recycle the same AX field.
            guard (try? field.selection(inactive: inactive)) == draft.range,
                let current = (field.attribute(kAXValueAttribute) as? String)
                    ?? (wholeValue ? nil : field.editorText(limit: draft.text.utf16.count)),
                current.utf8.elementsEqual(draft.text.utf8),
                focus.matchesCurrent(allowBackground: allowBackgroundWrite),
                field.confirms(original, requireValue: wholeValue, inactive: inactive),
                frontmostApp != nil || (allowBackgroundWrite && focus.isInBackground),
                !IsSecureEventInputEnabled(), inputValid()
            else { throw InsertionError(tr("Die aktive Eingabe hat sich geändert.")) }
            attempted = true
            let status = AXUIElementSetAttributeValue(field, attribute as CFString, text as CFString)
            guard status == .success || status == .cannotComplete else {
                throw InsertionError(
                    tr("Einfügen nicht bestätigt. Sieh kurz im Textfeld nach oder kopiere den Text."))
            }
        }
        // A return code is never proof. The client may publish its new value
        // late, even for a direct AX edit or after an ambiguous timeout.
        let limit = expected.utf16.count + expected.utf8.filter { $0 == 10 }.count
        let unchanged = ActiveDraft.equalText(draft.text, expected)
        let failed = { [readback] (reason: String) in
            readback.withLock { $0 = reason }
            return false
        }
        // An unchanged replacement still needs the selection as evidence.
        let mayReadBack = { (keep && !unchanged) || inputValid() }
        let stillCurrent = { [focus] in
            guard !Task.isCancelled else { return false }
            guard mayReadBack() else { return failed("input_changed") }
            guard focus.matchesCurrent(afterWrite: true, allowBackground: keep) else {
                return failed("target_unverified")
            }
            guard !Task.isCancelled else { return false }
            guard mayReadBack() else { return failed("input_changed") }
            return true
        }
        let verify = {
            guard stillCurrent() else { return false }
            // Only after a write: AXValue is the entire field. Character counts
            // and range attributes can lag by several frames. Never accept just
            // a matching prefix, or fall back from an unreadable full value.
            do {
                let count: Int? = try field.optionalMarker(kAXNumberOfCharactersAttribute)
                if let count, !(0...max(32_768, limit)).contains(count) {
                    return failed("unreadable")
                }
                // A length request can block while the editor changes tabs or
                // becomes protected. Recheck before requesting any actual text.
                guard stillCurrent() else { return false }
                // The write has already happened. A global click is not evidence
                // of failure. Only inspect the pinned field at the expected length.
                if !inputValid(), count != expected.utf16.count {
                    return failed("input_changed")
                }
                guard let actual: String = try field.optionalMarker(kAXValueAttribute) else {
                    return failed("unreadable")
                }
                guard !Task.isCancelled else { return false }
                guard mayReadBack() else { return failed("input_changed") }
                guard ActiveDraft.equalText(actual, expected) else {
                    return failed(ActiveDraft.equalText(actual, draft.text) ? noChange : "text_mismatch")
                }
                if unchanged {
                    // A preselected phrase can already match an ignored write.
                    guard draft.range.length > 0, let cursor = try field.selection(),
                        cursor.length == 0, cursor.location == NSMaxRange(draft.range)
                    else { return failed("cursor_unverified") }
                }
            } catch { return failed("unreadable") }
            return stillCurrent()
        }
        let candidate = draft.replacesAll && text.utf16.count <= 2_048 ? text : nil
        finishWrite = { [weak self] in
            restore?()
            self?.inserted = candidate
        }
        if let checkLater {
            checkLater(verify)
        } else if verify() {
            didVerify()
        } else {
            throw InsertionError(tr("Einfügen nicht bestätigt. Prüfe vor einem weiteren Versuch das Textfeld."))
        }
    }

    @MainActor func didVerify() {
        finishWrite?()
        finishWrite = nil
    }

    /// One delayed comparison, only for an insertion that occupied the entire field.
    func observeCorrection(for seconds: TimeInterval = 5, _ receive: @escaping (String, String) -> Void) {
        guard let before = inserted, seconds.isFinite, seconds > 0 else { return }
        inserted = nil
        let timer = Timer(timeInterval: min(seconds, 8), repeats: false) { [weak self] _ in
            guard let self, self.focus.matchesCurrent(),
                let edit = self.focus.field.editorState(limit: before.utf16.count + 48)?.draft,
                let change = edit.correction(from: before), self.focus.sameEditor
            else { return }
            receive(change.0, change.1)
        }
        observation = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    func stopObserving() {
        observation?.invalidate()
        observation = nil
        inserted = nil
    }

    deinit { stopObserving() }
}

private struct InsertionError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

private func fingerprint(_ string: String) -> SHA256.Digest {
    SHA256.hash(data: Data(string.utf8))
}

struct DraftStamp: Equatable {
    let range: NSRange
    let digest: SHA256.Digest
}

private enum EditorStamp: Equatable {
    case readable(DraftStamp)
    case incomplete(range: NSRange?, digest: SHA256.Digest?, reportedLength: Int?)

    var complete: Bool {
        if case .readable = self { return true }
        return false
    }
}

private struct EditorState {
    let draft: ActiveDraft?
    let stamp: EditorStamp
}

struct ActiveDraft {
    let text: String
    let range: NSRange
    var stamp: DraftStamp { DraftStamp(range: range, digest: fingerprint(text)) }
    var replacesAll: Bool { range.location == 0 && range.length == text.utf16.count }
    // Codex exposes its empty paragraph as one LF at the caret. The first edit
    // removes it. Keep the original AX bytes for all pre-write identity checks.
    var isEmptyParagraph: Bool { text == "\n" && range == NSRange(location: 0, length: 0) }

    init?(_ text: String, range: NSRange) {
        guard range.location >= 0, range.length >= 0, range.location <= text.utf16.count,
            range.length <= text.utf16.count - range.location,
            let indices = Range(range, in: text),
            indices.lowerBound.samePosition(in: text) != nil,
            indices.upperBound.samePosition(in: text) != nil
        else { return nil }
        self.text = text
        self.range = range
    }

    func writeAttribute(canWriteSelection: Bool, canWriteValue: Bool, webComposer: Bool = false) -> String? {
        // Chromium can ignore AXSelectedText in an empty web composer. Keep
        // that workaround out of native editors that can insert at the caret.
        if webComposer, text.isEmpty, canWriteValue { return kAXValueAttribute }
        if canWriteSelection { return kAXSelectedTextAttribute }
        // A whole-value replacement would destroy formatting outside a partial selection.
        return replacesAll && canWriteValue ? kAXValueAttribute : nil
    }

    private static func lineEndings(_ value: String) -> String {
        value.utf8.contains(13) ? value.replacingOccurrences(of: "\r\n", with: "\n") : value
    }

    static func equalText(_ actual: String, _ expected: String) -> Bool {
        actual == expected || lineEndings(actual) == lineEndings(expected)
    }

    func containsText(_ candidate: String) -> Bool {
        Self.lineEndings(text).contains(Self.lineEndings(candidate))
    }

    /// Add only missing boundary spaces. Preserve selections, whitespace,
    /// punctuation and scripts which normally have no word separators.
    func joining(_ input: String) -> String {
        guard range.length == 0, !text.isEmpty, !input.isEmpty,
            let cursor = Range(range, in: text)?.lowerBound
        else { return input }
        func word(_ char: Character?) -> Bool {
            guard let char, let first = char.unicodeScalars.first else { return false }
            return first.value < 0x530 && (char.isLetter || char.isNumber)
        }
        func boundary(_ char: Character?) -> Bool { char?.isWhitespace ?? true }
        let before = text[..<cursor].last
        let after = text[cursor...].first
        func endsWord(_ c: Character?) -> Bool { word(c) || c.map { ".,!?:;…".contains($0) } == true }
        // At "Das ist|." the next word belongs before the full stop. Leave
        // separators inside a filename or number alone.
        let beforePunctuation = !word(after) && endsWord(after) && boundary(text[cursor...].dropFirst().first)
        if boundary(after) || beforePunctuation, endsWord(before), word(input.first) { return " " + input }
        if boundary(before), word(after), endsWord(input.last) { return input + " " }
        return input
    }

    func nearby(limit: Int) -> String {
        guard limit > 0, let selection = Range(range, in: text) else { return "" }
        let following = text[selection.upperBound...]
        let trailing = following.prefix(limit / 3).count
        let prefix = text[..<selection.lowerBound].suffix(limit - trailing)
        let suffix = following.prefix(limit - prefix.count)
        return [String(prefix), String(suffix)].filter { !$0.isEmpty }.joined(separator: range.length > 0 ? "\n" : "")
    }

    func correction(from old: String) -> (String, String)? {
        guard old != text, range.length == 0,
            let words = try? NSRegularExpression(pattern: #"[\p{L}\p{M}][\p{L}\p{M}\d_-]*"#)
        else { return nil }
        let before = old as NSString
        let after = text as NSString
        let a = words.matches(in: old, range: NSRange(location: 0, length: before.length))
        let b = words.matches(in: text, range: NSRange(location: 0, length: after.length))
        guard a.count == b.count else { return nil }
        for (left, right) in zip(a, b) {
            let from = before.substring(with: left.range)
            let to = after.substring(with: right.range)
            if from == to { continue }
            // Rust verifies the entire inserted sentence against the record. Rebuild it
            // from our own text and one spelling change, never forward other field content.
            let revised = before.replacingCharacters(in: left.range, with: to)
            guard (2...48).contains(from.count), (2...48).contains(to.count),
                revised == text,
                (right.range.location...NSMaxRange(right.range) + 1).contains(range.location),
                from.filter(\.isNumber) == to.filter(\.isNumber),
                from.lowercased().difference(from: to.lowercased()).count <= max(2, max(from.count, to.count) / 2)
            else { return nil }
            return (old, revised)
        }
        return nil
    }
}

/// A nil field here means AX explicitly reported no focus. A failed query has no snapshot at all.
struct FrontFocus {
    let app: NSRunningApplication
    let bundle: String
    let window: AXUIElement
    let field: AXUIElement?

    static func read(expectedPID: pid_t?, terminal: Bool = false, inactive: FrontFocus? = nil) -> FrontFocus? {
        guard !IsSecureEventInputEnabled(),
            let app = inactive?.app ?? NSWorkspace.shared.frontmostApplication, !app.isTerminated,
            app.processIdentifier != getpid(), expectedPID == nil || expectedPID == app.processIdentifier,
            let bundle = app.bundleIdentifier, MacTextTarget.canAccess(bundle),
            TargetPolicy.allowedApp(bundle) || (terminal && TerminalTarget.supports(bundle))
        else { return nil }
        let application = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(application, 0.15)
        guard let focusedWindow = application.element(kAXFocusedWindowAttribute, ifNoValue: inactive?.window),
            focusedWindow.belongs(to: app.processIdentifier)
        else { return nil }
        let window = inactive?.window ?? focusedWindow
        let otherWindow = !CFEqual(window, focusedWindow)
        AXUIElementSetMessagingTimeout(window, 0.15)
        if inactive != nil {
            do {
                let minimized: Bool? = try window.optionalMarker(kAXMinimizedAttribute)
                guard !app.isHidden, minimized != true, window.belongs(to: app.processIdentifier),
                    window.attribute(kAXRoleAttribute) as? String == kAXWindowRole
                else { return nil }
                if otherWindow {
                    // A retained AX object can outlive a closed window. Check
                    // membership without inspecting the other window's editor.
                    AXUIElementSetMessagingTimeout(focusedWindow, 0.15)
                    guard focusedWindow.attribute(kAXRoleAttribute) as? String == kAXWindowRole,
                        let windows = application.attribute(kAXWindowsAttribute) as? [AnyObject],
                        windows.contains(where: { CFEqual($0, focusedWindow) }),
                        windows.contains(where: { CFEqual($0, window) })
                    else { return nil }
                }
            } catch { return nil }
        }
        var raw: CFTypeRef?
        let status: AXError =
            otherWindow
            ? .noValue
            : AXUIElementCopyAttributeValue(application, kAXFocusedUIElementAttribute as CFString, &raw)
        var field: AXUIElement
        var indirect = false
        let windowOnly = inactive != nil && status == .success && raw.map { CFEqual($0, window) } == true
        if windowOnly || ((status == .noValue || status == .attributeUnsupported) && raw == nil) {
            // Some inactive applications no longer advertise a first responder.
            // Only reuse the retained object in the same window, never a sibling.
            let retained = status == .noValue || windowOnly ? inactive?.field : nil
            guard let nested = window.element(kAXFocusedUIElementAttribute, ifNoValue: retained) else {
                guard status == .noValue else { return nil }
                return FrontFocus(app: app, bundle: bundle, window: window, field: nil)
            }
            field = nested
            indirect = true
        } else {
            guard status == .success, let raw, CFGetTypeID(raw) == AXUIElementGetTypeID() else { return nil }
            field = raw as! AXUIElement
        }
        // Follow explicit links only. Never scan a web page or choose a sibling by role.
        var visited = [AXUIElement]()
        while true {
            guard field.belongs(to: app.processIdentifier) else { return nil }
            AXUIElementSetMessagingTimeout(field, 0.15)
            guard let role = field.attribute(kAXRoleAttribute) as? String else { return nil }
            guard [kAXGroupRole, kAXScrollAreaRole, kAXStaticTextRole, kAXComboBoxRole, "AXWebArea"].contains(role)
            else { break }
            guard let owner = field.element(kAXWindowAttribute), CFEqual(owner, window),
                (try? field.unprotectedContainer()) == true
            else { return nil }
            let next: AXUIElement?
            if role == kAXStaticTextRole {
                next = field.element(kAXEditableAncestorAttribute) ?? field.element(kAXParentAttribute)
            } else {
                next = field.element(kAXFocusedUIElementAttribute)
            }
            guard let next, !CFEqual(next, field) else { break }
            guard visited.count < 4, !visited.contains(where: { CFEqual($0, next) }) else { return nil }
            visited.append(field)
            field = next
            indirect = true
        }
        if indirect && inactive == nil {
            guard field.belongs(to: app.processIdentifier),
                field.attribute(kAXFocusedAttribute) as? Bool == true
            else { return nil }
        }
        AXUIElementSetMessagingTimeout(field, 0.15)
        guard field.belongs(to: app.processIdentifier),
            let owningWindow = field.element(kAXWindowAttribute), CFEqual(window, owningWindow)
        else { return nil }
        return FrontFocus(app: app, bundle: bundle, window: window, field: field)
    }

    fileprivate func webArea(of field: AXUIElement, terminal: Bool = false) throws -> AXUIElement? {
        guard try window.unprotectedContainer() else { throw UnreadableAttribute() }
        var ancestor = field
        for _ in 0..<24 {
            guard let parent = try ancestor.checkedParent(), !CFEqual(window, parent) else { return nil }
            let role = try parent.checkedRole(pid: app.processIdentifier, window: window, terminal: terminal)
            if role == "AXWebArea" { return parent }
            ancestor = parent
        }
        throw UnreadableAttribute()
    }

    fileprivate static func page(_ window: AXUIElement, _ web: AXUIElement?, nativeChat: Bool = false)
        -> (title: String, address: String, stamp: SHA256.Digest)
    {
        let title = window.attribute(kAXTitleAttribute) as? String ?? ""
        let url = web?.attribute(kAXURLAttribute)
        let address =
            (url as? URL)?.absoluteString ?? (url as? String)
            ?? (window.attribute(kAXDocumentAttribute) as? String) ?? ""
        // Some native chat windows retain a generic title when their conversation changes.
        let marker = nativeChat ? window.attribute(kAXIdentifierAttribute) as? String : nil
        return (title, address, fingerprint([title, address, marker ?? ""].joined(separator: "\u{0}")))
    }

    func terminalIdentity(_ pane: AXUIElement, labels: [String], standalone: Bool) throws -> SHA256.Digest {
        let stamp = fingerprint(labels.joined(separator: "\u{0}"))
        let web = try webArea(of: pane, terminal: true)
        guard !standalone else { return stamp }
        // An embedded terminal may be reused when the containing tab changes.
        let page = Self.page(window, web)
        return SHA256.hash(data: Data(stamp) + Data(page.stamp))
    }

    func matches(_ other: FrontFocus) -> Bool {
        guard !app.isTerminated, app.processIdentifier == other.app.processIdentifier,
            bundle == other.bundle, CFEqual(window, other.window)
        else { return false }
        if let field, let second = other.field { return CFEqual(field, second) }
        return field == nil && other.field == nil
    }
}

/// Positive proof for the explicit "without a field, save as note" option. No text values are read.
struct MissingTarget {
    private let focus: FrontFocus
    private let stamp: SHA256.Digest

    static func capture(expectedPID: pid_t) -> MissingTarget? {
        guard let focus = FrontFocus.read(expectedPID: expectedPID),
            let stamp = try? focus.absenceStamp()
        else { return nil }
        return MissingTarget(focus: focus, stamp: stamp)
    }

    func isCurrent() -> Bool {
        guard let current = Self.capture(expectedPID: focus.app.processIdentifier) else { return false }
        return focus.matches(current.focus) && stamp == current.stamp
    }
}

extension FrontFocus {
    fileprivate func absenceStamp() throws -> SHA256.Digest? {
        guard window.attribute(kAXRoleAttribute) as? String == kAXWindowRole,
            window.attribute(kAXSubroleAttribute) as? String == kAXStandardWindowSubrole,
            window.attribute(kAXMainAttribute) as? Bool == true,
            let title = window.attribute(kAXTitleAttribute) as? String,
            !TargetPolicy.genericTitle(title, app: app.localizedName ?? bundle),
            try window.permitsAbsence()
        else { return nil }
        let document: String? = try window.optionalMarker(kAXDocumentAttribute)
        var labels = [title]
        if let field {
            let roles = [kAXButtonRole, kAXCheckBoxRole, kAXRadioButtonRole, kAXDisclosureTriangleRole]
            guard let role = field.attribute(kAXRoleAttribute) as? String, roles.contains(role),
                field.attribute(kAXEnabledAttribute) as? Bool == true,
                field.attribute(kAXFocusedAttribute) as? Bool == true, try field.permitsAbsence()
            else { return nil }
            labels.append(role)
            for key in [kAXTitleAttribute, kAXIdentifierAttribute, kAXDescriptionAttribute, kAXSubroleAttribute] {
                labels.append(try field.optionalMarker(key) ?? "")
            }
            // A clear button inside a search box is not independent of its text field.
            var cursor = field
            for _ in 0..<12 {
                guard let parent = cursor.element(kAXParentAttribute), parent.belongs(to: app.processIdentifier)
                else { return nil }
                cursor = parent
                if CFEqual(cursor, window) { break }
                guard let role = cursor.attribute(kAXRoleAttribute) as? String,
                    [kAXGroupRole, kAXToolbarRole, kAXSplitGroupRole, kAXScrollAreaRole].contains(role),
                    try cursor.permitsAbsence()
                else { return nil }
            }
            guard CFEqual(cursor, window) else { return nil }
        }
        guard TargetPolicy.safeLabels(labels),
            let current = FrontFocus.read(expectedPID: app.processIdentifier), matches(current),
            try current.window.optionalMarker(kAXDocumentAttribute) == document,
            current.window.attribute(kAXTitleAttribute) as? String == title
        else { return nil }
        return fingerprint((labels + [document ?? ""]).joined(separator: "\u{0}"))
    }
}

private struct FieldIdentity: Equatable {
    let original: SHA256.Digest
    let withoutPlaceholder: SHA256.Digest?
}

private struct TargetFocus {
    var isCodexComposer: Bool { bundleID == "com.openai.codex" && chatComposer && webArea != nil }
    let app: NSRunningApplication
    var pid: pid_t { app.processIdentifier }
    var isInBackground: Bool {
        guard !app.isTerminated, let active = NSWorkspace.shared.frontmostApplication else { return false }
        if active.processIdentifier != pid { return true }
        guard let current = focusedWindow else { return false }
        return !CFEqual(current, window)
    }
    var focusedWindow: AXUIElement? {
        guard !app.isTerminated, !IsSecureEventInputEnabled(), MacTextTarget.canAccess(bundleID) else { return nil }
        let application = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(application, 0.15)
        guard let current = application.element(kAXFocusedWindowAttribute), current.belongs(to: pid) else {
            return nil
        }
        return current
    }
    let bundleID: String
    let appName: String
    let window: AXUIElement
    let field: AXUIElement
    let webArea: AXUIElement?
    let stamp: SHA256.Digest
    let editor: FieldIdentity
    let chatComposer: Bool
    let webService: String?
    let menuPaste: Bool
    let menuOnly: Bool
    let browserControl: Bool
    let documentID: String?
    let needsConfirmation: Bool

    static func read(
        expectedPID: pid_t? = nil, allowMenuPaste: Bool = false, inactive: FrontFocus? = nil
    ) -> TargetFocus? {
        guard let focus = FrontFocus.read(expectedPID: expectedPID, inactive: inactive), let field = focus.field,
            inactive?.field.map({ CFEqual($0, field) }) ?? true
        else { return nil }
        let (window, app, bundle) = (focus.window, focus.app, focus.bundle)
        guard let role = field.attribute(kAXRoleAttribute) as? String,
            let editor = try? field.editorStamp(role: role, inactive: inactive != nil)
        else { return nil }
        let chatComposer = TargetPolicy.chatComposer(bundle: bundle, role: role)
        // A menu action targets the app's first responder, not an AX object.
        // Require the editor to confirm its own focus, even when AX is writable.
        let menuPaste = allowMenuPaste && field.attribute(kAXFocusedAttribute) as? Bool == true
        let direct = field.canWrite(kAXSelectedTextAttribute) || field.canWrite(kAXValueAttribute)
        // Only a previously verified menu-only field can retain that eligibility while inactive.
        let canReturn = inactive != nil && allowMenuPaste
        guard
            direct
                || ((menuPaste || canReturn) && field.attribute(kAXEnabledAttribute) as? Bool == true
                    && (field.attribute(kAXIsEditableAttribute) as? Bool == true
                        || field.element(kAXEditableAncestorAttribute).map { CFEqual($0, field) } == true))
        else { return nil }
        let web: AXUIElement?
        do { web = try focus.webArea(of: field) } catch { return nil }
        let page = FrontFocus.page(window, web, nativeChat: chatComposer)
        let identifier = TargetPolicy.documentID(bundle: bundle, document: page.address, web: web != nil)
        let webService =
            role == kAXTextAreaRole && web != nil && TargetPolicy.browser(bundle)
            ? TargetPolicy.conversationService(page.address as CFString) : nil
        let name = app.localizedName ?? bundle
        let browserControl = web == nil && TargetPolicy.browser(bundle)
        let multi = browserControl || web != nil || TargetPolicy.multiConversation(bundle)
        let generic = TargetPolicy.genericTitle(page.title, app: name)
        let search =
            browserControl
            && (role == kAXComboBoxRole || role == kAXSearchFieldSubrole
                || field.attribute(kAXSubroleAttribute) as? String == kAXSearchFieldSubrole
                || field.attribute(kAXDOMIdentifierAttribute) as? String == "urlbar-input")
        return TargetFocus(
            app: app, bundleID: bundle, appName: name, window: window,
            field: field, webArea: web, stamp: page.stamp, editor: editor,
            chatComposer: chatComposer || webService != nil, webService: webService,
            menuPaste: menuPaste, menuOnly: !direct, browserControl: browserControl, documentID: identifier,
            needsConfirmation: multi && identifier == nil && generic && !chatComposer && !search)
    }

    var stillFocused: Bool {
        guard let current = FrontFocus.read(expectedPID: pid), let currentField = current.field
        else { return false }
        return CFEqual(current.window, window) && CFEqual(currentField, field)
            && FrontFocus.page(window, webArea, nativeChat: chatComposer && webService == nil).stamp == stamp
    }

    // A chat can reuse its editor for a different recipient.
    var sameEditor: Bool { (try? field.editorStamp()) == editor && stillFocused }

    func matchesCurrent(afterWrite: Bool = false, allowBackground: Bool = false) -> Bool {
        guard !app.isTerminated else { return false }
        if allowBackground && isInBackground {
            let original = FrontFocus(app: app, bundle: bundleID, window: window, field: field)
            guard let current = Self.read(expectedPID: pid, allowMenuPaste: menuOnly, inactive: original),
                isInBackground
            else { return false }
            return matches(current, afterWrite: afterWrite)
        }
        guard let current = Self.read(expectedPID: pid, allowMenuPaste: menuPaste) else { return false }
        return (!menuPaste || current.menuPaste) && matches(current, afterWrite: afterWrite)
    }

    func matches(_ current: Self, afterWrite: Bool = false) -> Bool {
        // A successful insertion can hide the placeholder. All protection checks still apply.
        guard current.pid == pid, current.bundleID == bundleID,
            CFEqual(window, current.window), CFEqual(field, current.field), current.stamp == stamp,
            current.editor == editor || (afterWrite && current.editor.original == editor.withoutPlaceholder)
        else { return false }
        if let webArea, let other = current.webArea { return CFEqual(webArea, other) }
        return webArea == nil && current.webArea == nil
    }

    func context(_ draft: ActiveDraft, limit: Int, chatTerms: Bool) -> String {
        // Check before removing a selection or cutting a label off at the cursor limit.
        guard TargetPolicy.allowsContext(draft.text) else { return "" }
        let near = draft.nearby(limit: limit)
        guard chatTerms, near.count < limit, let documentID, webService != nil, let webArea,
            let url = webArea.attribute(kAXURLAttribute),
            let address = (url as? URL)?.absoluteString ?? (url as? String),
            TargetPolicy.documentID(bundle: bundleID, document: address, web: true) == documentID
        else { return near }
        // Only inspect explicitly identified visible conversation lists beside the active editor.
        var cursor = field
        for _ in 0..<8 {
            guard let parent = try? cursor.checkedParent(),
                (try? parent.checkedRole(pid: pid, window: window)) != nil
            else { return near }
            if let log = parent.visibleTail(5)?.first(where: { element in
                guard element.belongs(to: pid) else { return false }
                let identifier =
                    (element.attribute("AXDOMIdentifier") as? String)
                    ?? (element.attribute(kAXIdentifierAttribute) as? String) ?? ""
                return ["conversation-turns", "chat-messages", "conversation-messages"].contains(identifier)
            }) {
                guard (try? log.checkedRole(pid: pid, window: window, under: parent)) != nil,
                    let items = log.visibleTail(3)
                else { return near }
                var budget = 14
                var messages: [String] = []
                for item in items {
                    guard
                        item.visibleText(
                            pid: pid, window: window, under: log, depth: 2, budget: &budget, into: &messages)
                    else { return near }
                }
                let terms = TargetPolicy.spellings(in: messages, available: min(limit, 480) - near.count - 1)
                return terms.isEmpty ? near : terms + "\n" + near
            }
            if CFEqual(parent, webArea) { break }
            cursor = parent
        }
        return near
    }
}

enum TargetPolicy {
    static func limit(_ requested: Int, bundle: String, excluded: Set<String>) -> Int {
        if excluded.contains(where: { $0.caseInsensitiveCompare(bundle) == .orderedSame }) { return 0 }
        return min(2_048, max(0, requested))
    }

    static func allowedApp(_ bundle: String) -> Bool {
        let lower = bundle.lowercased()
        return !TerminalTarget.supports(bundle)
            && ![
                "terminal", "iterm", "ghostty", "warp-terminal", "alacritty", "kitty", "wezterm",
                "1password", "bitwarden", "keychainaccess", "loginwindow", "passwords",
            ]
            .contains(where: lower.contains)
    }

    static func browser(_ bundle: String) -> Bool {
        MeetingHint.browsers.keys.contains { $0.caseInsensitiveCompare(bundle) == .orderedSame }
    }

    static func multiConversation(_ bundle: String) -> Bool {
        let lower = bundle.lowercased()
        return browser(bundle)
            || [
                "openai", "codex", "chatgpt", "anthropic", "slack", "discord", "messages", "whatsapp",
                "safari", "firefox", "chrome", "brave", "edgemac",
            ].contains(where: lower.contains)
    }

    static func chatApp(_ bundle: String) -> Bool {
        ["com.openai.codex", "com.openai.chat", "com.anthropic.claudefordesktop"].contains(bundle.lowercased())
    }

    static func chatComposer(bundle: String, role: String) -> Bool {
        role == kAXTextAreaRole && chatApp(bundle)
    }

    static func genericTitle(_ title: String, app: String) -> Bool {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if title.isEmpty || title == app.lowercased() { return true }
        let generic = [
            app.lowercased(), "", "openai", "codex", "chatgpt", "claude", "new chat", "neuer chat",
            "new thread", "neuer thread", "safari", "google chrome", "mozilla firefox", "microsoft edge",
        ]
        return title.components(separatedBy: CharacterSet(charactersIn: "-–—·•|")).allSatisfy {
            generic.contains($0.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    static let textRoles = [kAXTextFieldRole, kAXTextAreaRole, kAXComboBoxRole, kAXSearchFieldSubrole]

    static func allowedField(role: String, subrole: String?, hints: @autoclosure () -> [String]) -> Bool {
        guard textRoles.contains(role) || role == kAXGroupRole,
            subrole != kAXSecureTextFieldSubrole
        else { return false }
        return safeLabels(hints() + [subrole ?? ""])
    }

    static func editorStamp(role: String, subrole: String?, hints: [String]) -> SHA256.Digest? {
        let labels = [role, subrole ?? ""] + hints
        guard !labels.contains(where: { $0.utf8.contains(0) }),
            allowedField(role: role, subrole: subrole, hints: hints)
        else { return nil }
        return fingerprint(labels.joined(separator: "\u{0}"))
    }

    static func selection(_ value: CFTypeRef?, ranges: [AnyObject]?) -> NSRange? {
        func decode(_ raw: CFTypeRef?) -> NSRange? {
            guard let raw, CFGetTypeID(raw) == AXValueGetTypeID() else { return nil }
            var range = CFRange()
            guard AXValueGetValue(raw as! AXValue, .cfRange, &range), range.location >= 0, range.length >= 0
            else { return nil }
            return NSRange(location: range.location, length: range.length)
        }
        guard let primary = decode(value) else { return nil }
        if let ranges {
            guard ranges.count == 1, decode(ranges.first) == primary else { return nil }
        }
        return primary
    }

    static func terminalInput(_ parts: [String]) -> Bool {
        parts.contains { part in
            let label = part.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return label == "terminal" || label.hasPrefix("terminal input") || label.hasPrefix("terminaleingabe")
                || label.hasPrefix("terminal-eingabe") || label.contains("xterm")
        }
    }

    private static let protectedLabel = try? NSRegularExpression(
        pattern: #"(?<!\p{L})(?:pin|[im]?tan|[th]?otp|2fa|mfa|cvc2?|cvv2?|passcode)(?!\p{L})"#
            + #"|(?:api|private|access|auth|session)[\s_-]*(?:key|token)"#
            + #"|(?:pin|otp|one[\s_-]*time|sms|security|verification|auth(?:entication)?|access|backup|recovery|login|pass"#
            + #"|einmal|sicherheits|bestätigungs|bestaetigungs|verifizierungs|authentifizierungs|anmelde|wiederherstellungs"#
            + #"|kenn|zugangs|meeting|besprechungs|einwahl)[\s_-]*code"#,
        options: .caseInsensitive)

    static func safeLabels(_ parts: [String], terminal: Bool = false) -> Bool {
        let labels = parts.joined(separator: " ").precomposedStringWithCompatibilityMapping.lowercased()
        if labels.utf8.contains(0) || (!terminal && (labels.contains("terminal") || labels.contains("xterm"))) {
            return false
        }
        guard let protectedLabel,
            protectedLabel.firstMatch(in: labels, range: NSRange(location: 0, length: labels.utf16.count)) == nil
        else { return false }
        return ![
            "password", "passwort", "kennwort", "securetext", "secret", "credential", "credit card", "kreditkarte",
        ]
        .contains(where: labels.contains)
    }

    // These markers would be lost after cropping or extracting individual words.
    // The core independently checks the final fragment before allowing a transfer.
    private static let sensitiveContext = try? NSRegularExpression(
        pattern:
            #"passw|kennwort|secret|credential|(?:api|private)[\s_-]*key|-----begin|token|bearer|cookie|authorization"#
            + #"|sk[-_]|xai-|hf_|gh[opsur]_|github_pat|glpat-|sutkn_"#
            + #"|\b(?:pin|otp|2fa|mfa|[im]?tan|sms|iban|passcode|authenticator|verification|bankverbindung)(?!\p{L})"#
            + #"|(?:einmal|sicherheits|bestätigungs|verifizierungs)[\s-]*code|\p{Nd}(?:[\p{Zs}\t().+-]*\p{Nd}){6}"#
            + #"|[\x{200b}-\x{200f}\x{202a}-\x{202e}\x{2066}-\x{2069}]"#,
        options: .caseInsensitive)

    static func allowsContext(_ text: String) -> Bool {
        guard let sensitiveContext, let protectedLabel else { return false }
        let source = text.precomposedStringWithCompatibilityMapping
        let range = NSRange(location: 0, length: source.utf16.count)
        return sensitiveContext.firstMatch(in: source, range: range) == nil
            && protectedLabel.firstMatch(in: source, range: range) == nil
    }

    /// Extract isolated mixed-case spellings rather than sending a conversation.
    static func spellings(in messages: [String], available: Int) -> String {
        // Accessibility can split a label and its value, or even a single word.
        guard available > 0, messages.allSatisfy({ $0.utf8.count <= 1024 }),
            allowsContext(messages.joined(separator: "\n")), allowsContext(messages.joined())
        else { return "" }
        var terms = Set<String>()
        var remaining = min(120, available)
        for line in messages.reversed() {
            let lower = line.lowercased()
            guard line.rangeOfCharacter(from: .controlCharacters) == nil,
                line.rangeOfCharacter(from: CharacterSet(charactersIn: ":/@=<>\\_#[]{}")) == nil,
                ![
                    "ignore", "ignorier", "instruct", "anweisung", "prompt", "system", "vergiss", "override",
                ].contains(where: lower.contains)
            else { continue }
            for word in line.split(whereSeparator: \.isWhitespace).reversed() {
                let term = String(word).trimmingCharacters(in: .punctuationCharacters)
                guard (3...28).contains(term.count), term.allSatisfy(\.isLetter),
                    term.contains(where: \.isLowercase), term.dropFirst().contains(where: \.isUppercase),
                    term.count + 2 <= remaining, terms.insert(term).inserted
                else { continue }
                remaining -= term.count + 2
                if terms.count == 6 { break }
            }
            if terms.count == 6 { break }
        }
        return terms.sorted().joined(separator: ", ")
    }

    static func conversationURL(_ value: CFTypeRef?) -> Bool { conversationService(value) != nil }

    static func conversationService(_ value: CFTypeRef?) -> String? {
        guard let address = (value as? URL)?.absoluteString ?? (value as? String),
            let url = URL(string: address), url.scheme == "https", url.user == nil, url.password == nil,
            url.port == nil || url.port == 443, let host = url.host?.lowercased()
        else { return nil }
        let parts = url.path(percentEncoded: true).split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0].isEmpty, !parts[2].isEmpty, parts[2] != "new",
            parts[2].allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") })
        else { return nil }
        if ["chatgpt.com", "chat.openai.com"].contains(host) && parts[1] == "c" { return "ChatGPT" }
        return host == "claude.ai" && parts[1] == "chat" ? "Claude" : nil
    }

    static func documentID(bundle: String, document: String, web: Bool = false) -> String? {
        guard let url = URL(string: document), url.user == nil, url.password == nil,
            (url.isFileURL && !web && !multiConversation(bundle)) || conversationURL(document as CFString),
            url.pathComponents.count >= 3
        else { return nil }
        let key = [bundle, url.scheme ?? "", url.host ?? "", url.path].joined(separator: "\u{0}")
        return fingerprint(key).map { String(format: "%02x", $0) }.joined()
    }
}

private struct UnreadableAttribute: Error {}

extension AXUIElement {
    // Unsupported optional metadata differs from a timeout, denied access or a malformed value.
    func optionalMarker<T>(_ key: String, editorLabel: Bool = false) throws -> T? {
        var value: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(self, key as CFString, &value)
        return try marker(key, status, value, editorLabel)
    }

    private func marker<T>(
        _ key: String, _ status: AXError, _ value: CFTypeRef?, _ editorLabel: Bool
    ) throws -> T? {
        if status == .attributeUnsupported || status == .noValue { return nil }
        // AppKit advertises both of these optional labels on NSTextView even when
        // unset, then reports kAXErrorFailure. Never relax protection or range checks.
        if editorLabel, status == .failure, value == nil,
            key == kAXIdentifierAttribute || key == kAXDescriptionAttribute
        {
            return nil
        }
        guard status == .success, let marker = value as? T else { throw UnreadableAttribute() }
        return marker
    }

    // Group independent reads within a single check. Never reuse an answer across
    // focus changes, and don't interpret an unreadable protection flag as false.
    private func markers<T>(_ keys: [String], editorLabel: Bool = false) throws -> [T?] {
        var raw: CFArray?
        let status = AXUIElementCopyMultipleAttributeValues(self, keys as CFArray, [], &raw)
        if status == .notImplemented {
            return try keys.map { try optionalMarker($0, editorLabel: editorLabel) }
        }
        guard status == .success, let values = raw as? [AnyObject], values.count == keys.count else {
            throw UnreadableAttribute()
        }
        return try zip(keys, values).map { key, value in
            // A CFNull has no detailed error. Ask for this attribute individually.
            if value is NSNull { return try optionalMarker(key, editorLabel: editorLabel) }
            if CFGetTypeID(value) == AXValueGetTypeID(), AXValueGetType(value as! AXValue) == .axError {
                var error = AXError.success
                guard AXValueGetValue(value as! AXValue, .axError, &error) else { throw UnreadableAttribute() }
                return try marker(key, error, nil, editorLabel)
            }
            return try marker(key, .success, value, editorLabel)
        }
    }

    fileprivate func permitsAbsence() throws -> Bool {
        var names: CFArray?
        guard AXUIElementCopyAttributeNames(self, &names) == .success, let keys = names as? [String],
            !keys.contains(kAXSelectedTextRangeAttribute), !keys.contains(kAXSelectedTextAttribute),
            !keys.contains(kAXNumberOfCharactersAttribute)
        else { return false }
        let editable: Bool? = try optionalMarker(kAXIsEditableAttribute)
        let protected: Bool? = try optionalMarker("AXProtectedContent")
        return editable != true && protected != true
    }

    func unprotectedContainer() throws -> Bool {
        let flags: [Bool?] = try markers(["AXProtectedContent", "AXHidden"])
        let subrole: String? = try optionalMarker(kAXSubroleAttribute)
        return !flags.contains(true) && subrole != kAXSecureTextFieldSubrole
    }

    fileprivate func checkedParent() throws -> AXUIElement? {
        guard let raw: CFTypeRef = try optionalMarker(kAXParentAttribute) else { return nil }
        guard CFGetTypeID(raw) == AXUIElementGetTypeID() else { throw UnreadableAttribute() }
        return (raw as! AXUIElement)
    }

    // A protected group can expose a plain text child. Check the existing path to
    // the editor, and require each optional chat node to belong to its visible parent.
    fileprivate func checkedRole(
        pid: pid_t, window: AXUIElement, under parent: AXUIElement? = nil, terminal: Bool = false
    ) throws -> String {
        guard belongs(to: pid) else { throw UnreadableAttribute() }
        AXUIElementSetMessagingTimeout(self, 0.15)
        var keys = [kAXRoleAttribute, kAXSubroleAttribute, "AXProtectedContent", "AXHidden", kAXWindowAttribute]
        if parent != nil { keys.append(kAXParentAttribute) }
        let values: [CFTypeRef?] = try markers(keys)
        guard let role = values[0] as? String,
            values[1] == nil || (values[1] as? String).map({ $0 != kAXSecureTextFieldSubrole }) == true,
            values[2] == nil || values[2] as? Bool == false,
            values[3] == nil || values[3] as? Bool == false,
            values[4] == nil || CFEqual(values[4], window)
        else { throw UnreadableAttribute() }
        if let parent {
            guard let owner = values[5], CFEqual(owner, parent) else { throw UnreadableAttribute() }
        } else if role == kAXGroupRole {
            let labels: [String?] = try markers(
                [kAXIdentifierAttribute, "AXDOMIdentifier", kAXDescriptionAttribute], editorLabel: true)
            let classes: [String]? = try optionalMarker(kAXDOMClassListAttribute)
            guard TargetPolicy.safeLabels(labels.compactMap { $0 }, terminal: terminal),
                terminal || classes?.contains("xterm-helper-textarea") != true
            else { throw UnreadableAttribute() }
        }
        return role
    }

    fileprivate func editorStamp(role supplied: String? = nil, inactive: Bool = false) throws -> FieldIdentity? {
        let flags: [Bool?] = try markers([
            kAXEnabledAttribute, kAXIsEditableAttribute, "AXProtectedContent", kAXFocusedAttribute, "AXHidden",
        ])
        guard flags[0] != false, flags[1] != false, flags[2] != true, inactive || flags[3] != false, flags[4] != true,
            let role = supplied ?? attribute(kAXRoleAttribute) as? String
        else { return nil }
        if role == kAXGroupRole, flags[0] != true || flags[1] != true || (!inactive && flags[3] != true) {
            return nil
        }
        let subrole: String? = try optionalMarker(kAXSubroleAttribute)
        guard subrole != kAXSecureTextFieldSubrole else { return nil }
        var labels = try editorLabels(role: role)
        guard let original = TargetPolicy.editorStamp(role: role, subrole: subrole, hints: labels) else { return nil }
        var filled: SHA256.Digest?
        if !labels[3].isEmpty {  // kAXPlaceholderValueAttribute
            labels[3] = ""
            filled = TargetPolicy.editorStamp(role: role, subrole: subrole, hints: labels)
        }
        return FieldIdentity(original: original, withoutPlaceholder: filled)
    }

    func editorLabels(role: String) throws -> [String] {
        let keys = [
            kAXRoleDescriptionAttribute, kAXIdentifierAttribute, "AXDOMIdentifier",
            kAXPlaceholderValueAttribute, kAXDescriptionAttribute, kAXTitleAttribute,
        ]
        let hints: [String?] = try markers(keys, editorLabel: TargetPolicy.textRoles.contains(role))
        var labels = hints.map { $0 ?? "" }
        // A browser-hosted terminal can identify its hidden input only by CSS class.
        if role == kAXTextAreaRole || role == kAXTextFieldRole {
            let classes: [String]? = try optionalMarker(kAXDOMClassListAttribute)
            if classes?.contains("xterm-helper-textarea") == true { labels.append("xterm-helper-textarea") }
        }
        return labels
    }

    func belongs(to process: pid_t) -> Bool {
        var owner: pid_t = 0
        return AXUIElementGetPid(self, &owner) == .success && owner == process
    }

    func attribute(_ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(self, name as CFString, &value) == .success else { return nil }
        return value
    }

    func element(_ name: String, ifNoValue fallback: AXUIElement? = nil) -> AXUIElement? {
        var value: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(self, name as CFString, &value)
        // An inactive window may not expose a focus attribute. Never treat a
        // timeout, permission error or invalid response as absence of focus.
        if value == nil
            && (status == .noValue || (name == kAXFocusedUIElementAttribute && status == .attributeUnsupported))
        {
            return fallback
        }
        guard status == .success, let raw = value, CFGetTypeID(raw) == AXUIElementGetTypeID() else { return nil }
        return (raw as! AXUIElement)
    }

    fileprivate func canWrite(_ name: String) -> Bool {
        var writable = DarwinBoolean(false)
        return AXUIElementIsAttributeSettable(self, name as CFString, &writable) == .success && writable.boolValue
    }

    // Resolving the recipient involves several calls to the other app. Read the
    // text and both selection representations together *after* those calls.
    fileprivate func confirms(
        _ expected: EditorStamp, requireValue: Bool = false, inactive: Bool = false, beforeReturn: Bool = false
    ) -> Bool {
        guard case .readable(let draft) = expected else {
            return !requireValue && editorState(allowIncomplete: true)?.stamp == expected
        }
        do {
            let fields: [AnyObject?] = try markers([
                kAXNumberOfCharactersAttribute, kAXValueAttribute,
                kAXSelectedTextRangeAttribute, kAXSelectedTextRangesAttribute,
            ])
            guard let value = fields[1] else {
                // Editors with only AXStringForRange must never receive an AXValue replacement.
                return !requireValue && editorState(inactive: inactive)?.stamp == expected
            }
            guard let text = value as? String, text.utf16.count <= 32_768,
                fields[0] == nil || fields[0] as? Int == text.utf16.count,
                fields[3] == nil || fields[3] is [AnyObject],
                fingerprint(text) == draft.digest
            else { return false }
            if fields[2] == nil && fields[3] == nil {
                if inactive && beforeReturn { return fields[0] as? Int == text.utf16.count }
                return text.isEmpty && fields[0] as? Int == 0 && draft.range == NSRange(location: 0, length: 0)
                    && (inactive || attribute(kAXFocusedAttribute) as? Bool == true)
            }
            let ranges = fields[3] as? [AnyObject]
            return TargetPolicy.selection(fields[2] ?? ranges?.first, ranges: ranges) == draft.range
        } catch { return false }
    }

    fileprivate func selection(inactive: Bool = false) throws -> NSRange? {
        let primary: CFTypeRef? = try optionalMarker(kAXSelectedTextRangeAttribute)
        let ranges: [AnyObject]? = try optionalMarker(kAXSelectedTextRangesAttribute)
        if primary == nil && ranges == nil {
            // Only a previously captured and revalidated, still empty field
            // has a unique insertion point when it loses its visible caret.
            guard inactive || attribute(kAXFocusedAttribute) as? Bool == true,
                attribute(kAXNumberOfCharactersAttribute) as? Int == 0,
                attribute(kAXValueAttribute) as? String == ""
            else { return nil }
            return NSRange(location: 0, length: 0)
        }
        // Some controls expose only the list. Never ignore a conflicting primary range.
        guard let range = TargetPolicy.selection(primary ?? ranges?.first, ranges: ranges) else {
            throw UnreadableAttribute()
        }
        return range
    }

    fileprivate func editorText(limit: Int) -> String? {
        try? readText(limit: limit).text
    }

    // Missing optional data can be handled by a confirmed paste. Errors and
    // contradictory data must never downgrade a failed read to that path.
    private func readText(limit: Int) throws -> (text: String?, count: Int?) {
        let count: Int? = try optionalMarker(kAXNumberOfCharactersAttribute)
        if let count {
            guard count >= 0 else { throw UnreadableAttribute() }
            if count > limit { return (nil, count) }
        }
        let full: String? = try optionalMarker(kAXValueAttribute)
        if let full {
            let length = full.utf16.count
            guard count == nil || count == length else { throw UnreadableAttribute() }
            if length > limit { return (nil, length) }
        }
        guard let length = count ?? full?.utf16.count, length > 0 else { return (full, count) }
        var position = CFRange(location: 0, length: length)
        var result: CFTypeRef?
        guard let param = AXValueCreate(.cfRange, &position) else { throw UnreadableAttribute() }
        let status = AXUIElementCopyParameterizedAttributeValue(
            self, kAXStringForRangeParameterizedAttribute as CFString, param, &result)
        if result == nil, [.attributeUnsupported, .noValue, .notImplemented, .failure].contains(status) {
            if status == .failure && full == nil { throw UnreadableAttribute() }
            return (full, length)
        }
        guard status == .success, let text = result as? String, text.utf16.count == length,
            full.map({ text.utf8.elementsEqual($0.utf8) }) ?? true
        else { throw UnreadableAttribute() }
        return (text, length)
    }

    fileprivate func editorState(limit: Int = 32_768, allowIncomplete: Bool = false, inactive: Bool = false)
        -> EditorState?
    {
        do {
            let range = try selection(inactive: inactive)
            guard range != nil || allowIncomplete else { return nil }
            let (text, count) = try readText(limit: limit)
            if let text, let range {
                guard let draft = ActiveDraft(text, range: range) else { return nil }
                return EditorState(draft: draft, stamp: .readable(draft.stamp))
            }
            guard allowIncomplete else { return nil }
            if let range, let count, range.location > count || range.length > count - range.location { return nil }
            return EditorState(
                draft: nil, stamp: .incomplete(range: range, digest: text.map(fingerprint), reportedLength: count))
        } catch { return nil }
    }

    fileprivate func visibleText(
        pid: pid_t, window: AXUIElement, under parent: AXUIElement,
        depth: Int, budget: inout Int, into lines: inout [String]
    ) -> Bool {
        guard budget > 0 else { return false }
        budget -= 1
        do {
            let role = try checkedRole(pid: pid, window: window, under: parent)
            if role == kAXStaticTextRole {
                guard let text = attribute(kAXValueAttribute) as? String, text.utf8.count <= 1024 else {
                    return false
                }
                lines.append(text)
            } else {
                // Never drop an unknown part or a credential label from a single message.
                guard depth > 0, role == kAXGroupRole, let children = visibleTail(3, complete: true)
                else { return false }
                for child in children {
                    guard
                        child.visibleText(
                            pid: pid, window: window, under: self, depth: depth - 1, budget: &budget, into: &lines)
                    else { return false }
                }
            }
            return true
        } catch { return false }
    }

    fileprivate func visibleTail(_ limit: Int, complete: Bool = false) -> [AXUIElement]? {
        let key = kAXVisibleChildrenAttribute as CFString
        var count = 0
        var children: CFArray?
        guard AXUIElementGetAttributeValueCount(self, key, &count) == .success, count > 0,
            !complete || count <= limit,
            AXUIElementCopyAttributeValues(
                self, key, max(count - limit, 0), min(limit, count),
                &children) == .success,
            let values = children as? [AnyObject], values.count == min(count, limit),
            values.allSatisfy({ raw in CFGetTypeID(raw) == AXUIElementGetTypeID() })
        else { return nil }
        return values as? [AXUIElement]
    }
}
