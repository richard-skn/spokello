import AppKit
import ApplicationServices
import Carbon.HIToolbox
import CryptoKit

/// A single-use destination. Direct AX edits never touch the pasteboard.
final class MacTextTarget {
    static var trusted: Bool { AXIsProcessTrusted() }

    // Electron may not publish a focused editor until assistive technology asks for its tree.
    // Only the foreground app selected for this dictation is eligible. This grants no TCC access.
    @MainActor private static var lastRequested: NSRunningApplication?

    @MainActor static func prepareEditor(in app: NSRunningApplication) {
        guard app != lastRequested, !app.isTerminated, app.processIdentifier != getpid(),
            let bundle = app.bundleIdentifier, TargetPolicy.allowedApp(bundle),
            trusted, !IsSecureEventInputEnabled(),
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

    let bundleID: String
    let appName: String
    let context: String
    let windowIdentity: String?
    let requiresConfirmation: Bool
    private let focus: TargetFocus
    private let original: DraftStamp
    private(set) var attempted = false
    private var inserted: String?
    private var observation: Timer?

    // Asked once on multi-display setups. Never used to select or authorise the recipient.
    private(set) lazy var windowBounds: CGRect? = {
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
    }()

    var frontmostApp: NSRunningApplication? {
        guard let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier == focus.pid else {
            return nil
        }
        return app
    }

    var hasSelection: Bool { original.range.length > 0 }

    // During a dictation only check focus and protection on the unchanged editor.
    // A different editor gets its own snapshot, never an excerpt or a project ID.
    static func following(_ previous: MacTextTarget?, expectedPID: pid_t, chatMenuPaste: Bool) -> MacTextTarget? {
        guard !Task.isCancelled, trusted, !IsSecureEventInputEnabled() else { return nil }
        if let previous, previous.focus.pid == expectedPID, previous.frontmostApp != nil,
            previous.focus.sameEditor
        {
            return previous
        }
        return capture(expectedPID: expectedPID, chatMenuPaste: chatMenuPaste)
    }

    func sameField(as other: MacTextTarget) -> Bool {
        focus.pid == other.focus.pid && focus.bundleID == other.focus.bundleID
            && CFEqual(focus.window, other.focus.window) && CFEqual(focus.field, other.focus.field)
    }

    func sameRecipient(as other: MacTextTarget) -> Bool { focus.matches(other.focus) }

    static func capture(
        contextLimit: Int = 0, excludedApps: Set<String> = [],
        expectedPID: pid_t? = nil, emptyOnly: Bool = false, avoidingDuplicate: String? = nil,
        chatMenuPaste: Bool = false
    ) -> MacTextTarget? {
        guard !Task.isCancelled, let focus = TargetFocus.read(expectedPID: expectedPID, chatMenuPaste: chatMenuPaste),
            !Task.isCancelled,
            !emptyOnly || focus.field.attribute(kAXValueAttribute) as? String == "",
            let draft = focus.field.draft(chatComposer: focus.chatComposer),
            !emptyOnly || draft.text.isEmpty,
            avoidingDuplicate.map({ !draft.text.contains($0) }) ?? true,
            focus.menuPaste || draft.replacesAll || focus.field.canWrite(kAXSelectedTextAttribute)
        else { return nil }
        let limit = emptyOnly ? 0 : TargetPolicy.limit(contextLimit, bundle: focus.bundleID, excluded: excludedApps)
        let context = limit > 0 ? focus.context(draft, limit: limit) : ""
        // A single-page editor can navigate while preserving the same focused field.
        guard limit > 0 ? focus.matchesCurrent() : focus.sameEditor else { return nil }
        return MacTextTarget(focus, draft: draft, context: context, useIdentity: limit > 0)
    }

    private init(_ focus: TargetFocus, draft: ActiveDraft, context: String, useIdentity: Bool) {
        self.focus = focus
        self.original = draft.stamp
        self.context = context
        self.windowIdentity = useIdentity ? focus.documentID : nil
        self.bundleID = focus.bundleID
        self.appName = focus.appName
        self.requiresConfirmation = focus.needsConfirmation
    }

    func isCurrent() -> Bool {
        !attempted && focus.matchesCurrent()
            && focus.field.draft(chatComposer: focus.chatComposer)?.stamp == original && focus.sameEditor
    }

    @MainActor func insert(
        _ text: String, confirmed: Bool = false, allowMenuPaste: Bool = false,
        board: NSPasteboard? = nil,
        checkLater: ((@escaping () -> Bool) -> Void)? = nil
    ) throws {
        guard !attempted, !text.isEmpty, !text.utf8.contains(0),
            confirmed || !requiresConfirmation, focus.matchesCurrent()
        else {
            throw InsertionError("Wähle das gewünschte Eingabefeld und bestätige das Einfügen.")
        }
        let field = focus.field
        guard let draft = field.draft(chatComposer: focus.chatComposer), draft.stamp == original else {
            throw InsertionError("Text oder Auswahl haben sich geändert. Bitte prüfe das Ziel.")
        }
        let expected = (draft.text as NSString).replacingCharacters(in: draft.range, with: text)
        var menuFailure: Error?
        if focus.menuPaste && allowMenuPaste {
            do {
                try MacMenuPaste.insert(
                    text, pid: focus.pid, terminal: false, board: board ?? .general,
                    stillCurrent: { self.isCurrent() }, willWrite: { self.attempted = true })
            } catch {
                // AXPress was never reached. A changed focus, even during
                // pasteboard preparation, cannot authorise a direct write.
                guard !attempted, isCurrent() else { throw error }
                menuFailure = error
            }
        }
        var wholeValue = false
        if !attempted {
            guard
                let attribute = draft.writeAttribute(
                    canWriteSelection: field.canWrite(kAXSelectedTextAttribute),
                    canWriteValue: field.canWrite(kAXValueAttribute), chatComposer: focus.chatComposer)
            else {
                throw menuFailure
                    ?? InsertionError("Hier ist kein sicheres Einfügen möglich. Bitte kopiere den Text.")
            }
            wholeValue = attribute == kAXValueAttribute
            guard !wholeValue || (field.attribute(kAXValueAttribute) as? String) == draft.text,
                field.selection(chatComposer: focus.chatComposer) == original.range, focus.sameEditor
            else { throw InsertionError("Die aktive Eingabe hat sich geändert.") }
            attempted = true
            let status = AXUIElementSetAttributeValue(field, attribute as CFString, text as CFString)
            guard status == .success else {
                throw InsertionError("Einfügen nicht bestätigt. Sieh kurz im Textfeld nach oder kopiere den Text.")
            }
        }
        let verify = { [self] in
            guard focus.stillFocused else { return false }
            // The accessibility tree can still expose an old character count. A matching
            // prefix is not evidence that a whole-value replacement succeeded.
            let actual =
                wholeValue
                ? field.attribute(kAXValueAttribute) as? String
                : field.editorText(limit: expected.utf16.count)
            guard actual == expected else { return false }
            if draft.replacesAll, text.utf16.count <= 2_048 { inserted = text }
            return true
        }
        // Chromium may acknowledge the request before updating its accessibility tree.
        // Only the read is deferred. A second write could duplicate the dictation.
        if focus.chatComposer, let checkLater {
            checkLater(verify)
        } else if !verify() {
            throw InsertionError("Einfügen nicht bestätigt. Prüfe vor einem weiteren Versuch das Textfeld.")
        }
    }

    /// One delayed comparison, only for an insertion that occupied the entire field.
    func observeCorrection(for seconds: TimeInterval = 5, _ receive: @escaping (String, String) -> Void) {
        guard let before = inserted, seconds.isFinite, seconds > 0 else { return }
        inserted = nil
        let timer = Timer(timeInterval: min(seconds, 8), repeats: false) { [weak self] _ in
            guard let self, self.focus.matchesCurrent(),
                let edit = self.focus.field.draft(limit: before.utf16.count + 48),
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

struct ActiveDraft {
    let text: String
    let range: NSRange
    var stamp: DraftStamp { DraftStamp(range: range, digest: fingerprint(text)) }
    var replacesAll: Bool { range.location == 0 && range.length == text.utf16.count }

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

    func writeAttribute(canWriteSelection: Bool, canWriteValue: Bool, chatComposer: Bool = false) -> String? {
        // Some Chromium editors report a writable selection but ignore its replacement.
        if chatComposer, text.isEmpty, canWriteValue { return kAXValueAttribute }
        if canWriteSelection { return kAXSelectedTextAttribute }
        // A whole-value replacement would destroy formatting outside a partial selection.
        return replacesAll && canWriteValue ? kAXValueAttribute : nil
    }

    func nearby(limit: Int) -> String {
        guard limit > 0, let selection = Range(range, in: text) else { return "" }
        let trailing = min(text[selection.lowerBound...].count, limit / 3)
        let prefix = text[..<selection.lowerBound].suffix(limit - trailing)
        let suffix = text[selection.lowerBound...].prefix(limit - prefix.count)
        return String(prefix) + String(suffix)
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
private struct FrontFocus {
    let app: NSRunningApplication
    let bundle: String
    let window: AXUIElement
    let field: AXUIElement?

    static func read(expectedPID: pid_t?) -> FrontFocus? {
        guard AXIsProcessTrusted(), !IsSecureEventInputEnabled(),
            let app = NSWorkspace.shared.frontmostApplication,
            app.processIdentifier != getpid(), expectedPID == nil || expectedPID == app.processIdentifier,
            let bundle = app.bundleIdentifier, TargetPolicy.allowedApp(bundle)
        else { return nil }
        let application = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(application, 0.15)
        guard let window = application.element(kAXFocusedWindowAttribute),
            window.belongs(to: app.processIdentifier)
        else { return nil }
        AXUIElementSetMessagingTimeout(window, 0.15)
        var raw: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(application, kAXFocusedUIElementAttribute as CFString, &raw)
        let field: AXUIElement
        if status == .noValue && raw == nil {
            // Only accept an explicit focus link from this window. Never search
            // a conversation for the first text area or change its focus.
            guard TargetPolicy.chatApp(bundle), let nested = window.element(kAXFocusedUIElementAttribute) else {
                return FrontFocus(app: app, bundle: bundle, window: window, field: nil)
            }
            guard nested.belongs(to: app.processIdentifier),
                nested.attribute(kAXRoleAttribute) as? String == kAXTextAreaRole,
                nested.attribute(kAXFocusedAttribute) as? Bool == true
            else { return nil }
            field = nested
        } else {
            guard status == .success, let raw, CFGetTypeID(raw) == AXUIElementGetTypeID() else { return nil }
            let reported = raw as! AXUIElement
            guard reported.belongs(to: app.processIdentifier) else { return nil }
            AXUIElementSetMessagingTimeout(reported, 0.15)
            if TargetPolicy.chatApp(bundle), let role = reported.attribute(kAXRoleAttribute) as? String,
                [kAXGroupRole, kAXScrollAreaRole, kAXStaticTextRole, "AXWebArea"].contains(role)
            {
                guard let owner = reported.element(kAXWindowAttribute), CFEqual(owner, window),
                    (try? reported.unprotectedContainer()) == true,
                    let nested = reported.element(
                        role == kAXStaticTextRole ? kAXParentAttribute : kAXFocusedUIElementAttribute),
                    nested.belongs(to: app.processIdentifier),
                    nested.attribute(kAXRoleAttribute) as? String == kAXTextAreaRole,
                    nested.attribute(kAXFocusedAttribute) as? Bool == true
                else { return nil }
                field = nested
            } else {
                field = reported
            }
        }
        AXUIElementSetMessagingTimeout(field, 0.15)
        guard field.belongs(to: app.processIdentifier),
            let owningWindow = field.element(kAXWindowAttribute), CFEqual(window, owningWindow)
        else { return nil }
        return FrontFocus(app: app, bundle: bundle, window: window, field: field)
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

private struct TargetFocus {
    let pid: pid_t
    let bundleID: String
    let appName: String
    let window: AXUIElement
    let field: AXUIElement
    let webArea: AXUIElement?
    let stamp: SHA256.Digest
    let editor: SHA256.Digest
    let chatComposer: Bool
    let menuPaste: Bool
    let documentID: String?
    let needsConfirmation: Bool

    static func read(expectedPID: pid_t? = nil, chatMenuPaste: Bool = false) -> TargetFocus? {
        guard let focus = FrontFocus.read(expectedPID: expectedPID), let field = focus.field else { return nil }
        let (window, app, bundle) = (focus.window, focus.app, focus.bundle)
        guard let role = field.attribute(kAXRoleAttribute) as? String,
            let editor = try? field.editorStamp(role: role)
        else { return nil }
        let chatComposer = TargetPolicy.chatComposer(bundle: bundle, role: role)
        // A menu action targets the app's first responder, not an AX object.
        // Require the editor to confirm its own focus, even when AX is writable.
        let menuPaste = chatComposer && chatMenuPaste && field.attribute(kAXFocusedAttribute) as? Bool == true
        guard
            field.canWrite(kAXSelectedTextAttribute) || field.canWrite(kAXValueAttribute)
                || (menuPaste && field.attribute(kAXIsEditableAttribute) as? Bool == true
                    && field.attribute(kAXEnabledAttribute) as? Bool == true)
        else { return nil }
        var ancestor = field
        var web: AXUIElement?
        for _ in 0..<24 {
            guard let parent = ancestor.element(kAXParentAttribute), !CFEqual(window, parent) else { break }
            if parent.attribute(kAXRoleAttribute) as? String == "AXWebArea" {
                web = parent
                break
            }
            ancestor = parent
        }
        let page = Self.page(window, web)
        let identifier = TargetPolicy.documentID(bundle: bundle, document: page.address, web: web != nil)
        let name = app.localizedName ?? bundle
        let multi = web != nil || TargetPolicy.multiConversation(bundle)
        let generic = TargetPolicy.genericTitle(page.title, app: name)
        return TargetFocus(
            pid: app.processIdentifier, bundleID: bundle, appName: name, window: window,
            field: field, webArea: web, stamp: page.stamp, editor: editor,
            chatComposer: chatComposer, menuPaste: menuPaste, documentID: identifier,
            needsConfirmation: multi && identifier == nil && generic && !chatComposer)
    }

    private static func page(_ window: AXUIElement, _ web: AXUIElement?)
        -> (title: String, address: String, stamp: SHA256.Digest)
    {
        let title = window.attribute(kAXTitleAttribute) as? String ?? ""
        let url = web?.attribute(kAXURLAttribute)
        let address =
            (url as? URL)?.absoluteString ?? (url as? String)
            ?? (window.attribute(kAXDocumentAttribute) as? String) ?? ""
        return (title, address, fingerprint(title + "\u{0}" + address))
    }

    var stillFocused: Bool {
        guard let current = FrontFocus.read(expectedPID: pid), let currentField = current.field
        else { return false }
        return CFEqual(current.window, window) && CFEqual(currentField, field)
            && Self.page(window, webArea).stamp == stamp
    }

    // A chat can reuse its editor for a different recipient. A successful write, in
    // contrast, may hide the placeholder, so the post-write check uses stillFocused.
    var sameEditor: Bool { (try? field.editorStamp()) == editor && stillFocused }

    func matchesCurrent() -> Bool {
        guard let current = Self.read(expectedPID: pid, chatMenuPaste: menuPaste) else { return false }
        return (!menuPaste || current.menuPaste) && matches(current)
    }

    func matches(_ current: Self) -> Bool {
        guard current.pid == pid, current.bundleID == bundleID,
            CFEqual(window, current.window), CFEqual(field, current.field), current.stamp == stamp,
            current.editor == editor
        else { return false }
        if let webArea, let other = current.webArea { return CFEqual(webArea, other) }
        return webArea == nil && current.webArea == nil
    }

    func context(_ draft: ActiveDraft, limit: Int) -> String {
        let near = draft.nearby(limit: limit)
        guard near.count < limit, documentID != nil, let webArea,
            TargetPolicy.conversationURL(webArea.attribute(kAXURLAttribute))
        else { return near }
        // Only inspect explicitly identified visible conversation lists beside the active editor.
        var cursor = field
        for _ in 0..<8 {
            guard let parent = cursor.element(kAXParentAttribute) else { break }
            if let log = parent.visibleTail(5).first(where: { element in
                let identifier =
                    (element.attribute("AXDOMIdentifier") as? String)
                    ?? (element.attribute(kAXIdentifierAttribute) as? String) ?? ""
                return ["conversation-turns", "chat-messages", "conversation-messages"].contains(identifier)
            }) {
                let messages = log.visibleTail(3).compactMap { item -> String? in
                    guard item.attribute(kAXRoleAttribute) as? String == kAXStaticTextRole,
                        item.attribute("AXProtectedContent") as? Bool != true,
                        let value = item.attribute(kAXValueAttribute) as? String
                    else { return nil }
                    return String(value.suffix(limit))
                }
                return String((messages + [near]).joined(separator: "\n").suffix(limit))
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
        return ![
            "terminal", "iterm", "ghostty", "warp-terminal", "alacritty", "kitty", "wezterm",
            "1password", "bitwarden", "keychainaccess", "loginwindow", "passwords",
        ]
        .contains(where: lower.contains)
    }

    static func multiConversation(_ bundle: String) -> Bool {
        let lower = bundle.lowercased()
        return [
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

    static func allowedField(role: String, subrole: String?, hints: @autoclosure () -> [String]) -> Bool {
        guard [kAXTextFieldRole, kAXTextAreaRole, kAXComboBoxRole].contains(role),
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

    static func safeLabels(_ parts: [String]) -> Bool {
        let labels = parts.joined(separator: " ").lowercased()
        return ![
            "password", "passwort", "kennwort", "securetext", "one-time-code", "einmalcode",
            "api key", "api-key", "apikey", "secret", "credit card", "kreditkarte", "terminal", "xterm",
        ]
        .contains(where: labels.contains)
    }

    static func conversationURL(_ value: CFTypeRef?) -> Bool {
        guard let address = (value as? URL)?.absoluteString ?? (value as? String),
            let url = URL(string: address), url.scheme == "https", url.user == nil, url.password == nil,
            url.port == nil || url.port == 443, let host = url.host?.lowercased()
        else { return false }
        let parts = url.path.split(separator: "/")
        guard parts.count == 2, parts[1] != "new",
            parts[1].allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") })
        else { return false }
        return (["chatgpt.com", "chat.openai.com"].contains(host) && parts[0] == "c")
            || (host == "claude.ai" && parts[0] == "chat")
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
    func optionalMarker<T>(_ key: String, textAreaLabel: Bool = false) throws -> T? {
        var value: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(self, key as CFString, &value)
        return try marker(key, status, value, textAreaLabel)
    }

    private func marker<T>(
        _ key: String, _ status: AXError, _ value: CFTypeRef?, _ textAreaLabel: Bool
    ) throws -> T? {
        if status == .attributeUnsupported || status == .noValue { return nil }
        // AppKit advertises both of these optional labels on NSTextView even when
        // unset, then reports kAXErrorFailure. Never relax protection or range checks.
        if textAreaLabel, status == .failure, value == nil,
            key == kAXIdentifierAttribute || key == kAXDescriptionAttribute
        {
            return nil
        }
        guard status == .success, let marker = value as? T else { throw UnreadableAttribute() }
        return marker
    }

    // Group independent reads within a single check. Never reuse an answer across
    // focus changes, and don't interpret an unreadable protection flag as false.
    private func markers<T>(_ keys: [String], textAreaLabel: Bool = false) throws -> [T?] {
        var raw: CFArray?
        let status = AXUIElementCopyMultipleAttributeValues(self, keys as CFArray, [], &raw)
        if status == .notImplemented {
            return try keys.map { try optionalMarker($0, textAreaLabel: textAreaLabel) }
        }
        guard status == .success, let values = raw as? [AnyObject], values.count == keys.count else {
            throw UnreadableAttribute()
        }
        return try zip(keys, values).map { key, value in
            // A CFNull has no detailed error. Ask for this attribute individually.
            if value is NSNull { return try optionalMarker(key, textAreaLabel: textAreaLabel) }
            if CFGetTypeID(value) == AXValueGetTypeID() {
                var error = AXError.success
                guard AXValueGetValue(value as! AXValue, .axError, &error) else { throw UnreadableAttribute() }
                return try marker(key, error, nil, textAreaLabel)
            }
            return try marker(key, .success, value, textAreaLabel)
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

    fileprivate func unprotectedContainer() throws -> Bool {
        let protected: Bool? = try optionalMarker("AXProtectedContent")
        let subrole: String? = try optionalMarker(kAXSubroleAttribute)
        return protected != true && subrole != kAXSecureTextFieldSubrole
    }

    fileprivate func editorStamp(role supplied: String? = nil) throws -> SHA256.Digest? {
        let flags: [Bool?] = try markers([
            kAXEnabledAttribute, kAXIsEditableAttribute, "AXProtectedContent", kAXFocusedAttribute,
        ])
        guard flags[0] != false, flags[1] != false, flags[2] != true, flags[3] != false,
            let role = supplied ?? attribute(kAXRoleAttribute) as? String
        else { return nil }
        let subrole: String? = try optionalMarker(kAXSubroleAttribute)
        guard subrole != kAXSecureTextFieldSubrole else { return nil }
        let keys = [
            kAXRoleDescriptionAttribute, kAXIdentifierAttribute, "AXDOMIdentifier",
            kAXPlaceholderValueAttribute, kAXDescriptionAttribute, kAXTitleAttribute,
        ]
        let hints: [String?] = try markers(keys, textAreaLabel: role == kAXTextAreaRole)
        return TargetPolicy.editorStamp(role: role, subrole: subrole, hints: hints.map { $0 ?? "" })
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

    func element(_ name: String) -> AXUIElement? {
        guard let raw = attribute(name), CFGetTypeID(raw) == AXUIElementGetTypeID() else { return nil }
        return (raw as! AXUIElement)
    }

    fileprivate func canWrite(_ name: String) -> Bool {
        var writable = DarwinBoolean(false)
        return AXUIElementIsAttributeSettable(self, name as CFString, &writable) == .success && writable.boolValue
    }

    fileprivate func selection(chatComposer: Bool) -> NSRange? {
        do {
            let primary: CFTypeRef? = try optionalMarker(kAXSelectedTextRangeAttribute)
            let ranges: [AnyObject]? = try optionalMarker(kAXSelectedTextRangesAttribute)
            if chatComposer, primary == nil,
                attribute(kAXFocusedAttribute) as? Bool == true,
                attribute(kAXNumberOfCharactersAttribute) as? Int == 0,
                attribute(kAXValueAttribute) as? String == ""
            {
                let start = NSRange(location: 0, length: 0)
                if let ranges, TargetPolicy.selection(ranges.first, ranges: ranges) != start { return nil }
                return start
            }
            return TargetPolicy.selection(primary, ranges: ranges)
        } catch { return nil }
    }

    fileprivate func editorText(limit: Int) -> String? {
        let count = attribute(kAXNumberOfCharactersAttribute) as? Int
        if let count, !(0...limit).contains(count) { return nil }
        // A stale count can turn a range read into a matching prefix.
        let full = attribute(kAXValueAttribute) as? String
        if let full {
            let length = full.utf16.count
            guard length <= limit, count == nil || count == length else { return nil }
        }
        // A reported zero on its own is not evidence of an empty field. For
        // non-empty drafts a same-length edit can leave only AXValue stale.
        guard let length = count ?? full?.utf16.count, length > 0 else { return full }
        var position = CFRange(location: 0, length: length)
        var result: CFTypeRef?
        guard let param = AXValueCreate(.cfRange, &position) else { return nil }
        let status = AXUIElementCopyParameterizedAttributeValue(
            self, kAXStringForRangeParameterizedAttribute as CFString, param, &result)
        if result == nil, [.attributeUnsupported, .noValue, .notImplemented, .failure].contains(status) {
            return full
        }
        guard status == .success, let text = result as? String, text.utf16.count == length else { return nil }
        if let full, !text.utf8.elementsEqual(full.utf8) { return nil }
        return text
    }

    fileprivate func draft(limit: Int = 32_768, chatComposer: Bool = false) -> ActiveDraft? {
        guard let selection = selection(chatComposer: chatComposer), let text = editorText(limit: limit) else {
            return nil
        }
        return ActiveDraft(text, range: selection)
    }

    fileprivate func visibleTail(_ limit: Int) -> [AXUIElement] {
        let key = kAXVisibleChildrenAttribute as CFString
        var count = 0
        var children: CFArray?
        guard AXUIElementGetAttributeValueCount(self, key, &count) == .success, count > 0,
            AXUIElementCopyAttributeValues(
                self, key, max(count - limit, 0), min(limit, count),
                &children) == .success
        else { return [] }
        return children as? [AXUIElement] ?? []
    }
}
