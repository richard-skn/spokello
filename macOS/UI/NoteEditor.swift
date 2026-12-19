import AppKit
import SwiftUI

/// A cursor snapshot contains no copy of the note or previously dictated text.
struct NoteCaret: Equatable {
    let editorID: UUID
    let viewID: UUID
    let project: String?
    let stamp: DraftStamp
}

/// App-owned so a failed save survives navigation, even if SwiftUI replaces the editor.
@MainActor
final class NoteSession: ObservableObject {
    @Published private(set) var note: LocalItem?
    @Published private(set) var title = ""
    @Published private(set) var text = ""
    @Published private(set) var projectID: String?
    @Published private(set) var dirty = false
    @Published private(set) var issue: String?
    @Published private(set) var editorID = UUID()
    @Published var selection = NSRange(location: 0, length: 0)
    var didSave: (() -> Void)?
    private var pending: DispatchWorkItem?
    // Rebuilding this window can show the same note with exactly the same selection.
    // Never treat the replacement field as a pending dictation's original destination.
    private var viewID = UUID()
    fileprivate weak var editor: NSTextView? {
        didSet { viewID = UUID() }
    }

    func focusText() {
        guard let editor else { return }
        editor.window?.makeFirstResponder(editor)
    }

    var caret: NoteCaret? {
        guard let editor, editor.window?.firstResponder === editor, editor.isEditable,
            !editor.hasMarkedText(), editor.selectedRanges.count == 1, editor.string == text,
            let draft = ActiveDraft(editor.string, range: editor.selectedRange())
        else { return nil }
        return NoteCaret(editorID: editorID, viewID: viewID, project: projectID, stamp: draft.stamp)
    }

    func insert(_ value: String, at captured: NoteCaret) -> Bool {
        guard !value.isEmpty, !value.utf8.contains(0), let editor, caret == captured else { return false }
        let range = captured.stamp.range
        let expected = (editor.string as NSString).replacingCharacters(in: range, with: value)
        // Preserve undo, selection notifications and the usual autosave path.
        editor.insertText(value, replacementRange: range)
        return editor.string == expected && text == expected
    }

    // An invalid or stale selection must never silently expand the scope of an API request.
    var passage: String? {
        guard selection.location != NSNotFound, selection.location >= 0, selection.length >= 0,
            selection.location <= text.utf16.count - selection.length
        else { return nil }
        if selection.length == 0 { return text }
        guard let range = Range(selection, in: text) else { return nil }
        return String(text[range])
    }

    func setTitle(_ value: String) {
        title = value
        edited()
    }
    func setText(_ value: String) {
        text = value
        edited()
    }
    func setProject(_ id: String?) {
        projectID = id
        edited()
    }

    private func edited() {
        pending?.cancel()
        issue = nil
        dirty = true
        let work = DispatchWorkItem { [weak self] in _ = self?.flush() }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: work)
    }

    @discardableResult
    func flush() -> Bool {
        pending?.cancel()
        pending = nil
        guard dirty else { return true }
        if title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        {
            if note != nil {
                issue = "Gib einen Titel oder Text ein. Zum Löschen nutze den Papierkorb."
                return false
            }
            dirty = false
            return true
        }
        var fields: Fields = ["title": title, "text": text, "projectId": projectID as Any? ?? NSNull()]
        if let id = note?.id { fields["id"] = id }
        do {
            note = LocalItem(try Core.object("saveNote", fields))
            dirty = false
            issue = nil
            didSave?()
            return true
        } catch {
            issue = error.localizedDescription
            return false
        }
    }

    @discardableResult
    func open(_ id: String?, project: String? = nil) -> Bool {
        guard flush() else { return false }
        do {
            let item = try id.map { LocalItem(try Core.object("note", ["id": $0])) }
            load(item, project: project)
            return true
        } catch {
            issue = error.localizedDescription
            return false
        }
    }

    private func load(_ item: LocalItem?, project: String? = nil) {
        pending?.cancel()
        pending = nil
        note = item
        title = item?.title ?? ""
        text = item?.text ?? ""
        projectID = item?.projectID ?? project
        selection = NSRange(location: 0, length: 0)
        editorID = UUID()
        dirty = false
        issue = nil
    }

    func revert() { load(note) }

    func remove() throws {
        if let id = note?.id { try Core.call("deleteNote", ["id": id]) }
        load(nil)
        didSave?()
    }

    func detach(_ deletedProject: String) {
        guard projectID == deletedProject else { return }
        if let id = note?.id { open(id) } else { projectID = nil }
    }

    func prepare(_ action: NoteAction) -> NoteRequest? {
        guard let source = passage, !source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            flush(), let note
        else { return nil }
        return NoteRequest(action: action, note: note, input: source, selected: selection.length > 0)
    }

    /// Persist only after explicit acceptance. A stale result must not replace later edits.
    func accept(_ proposal: String, for request: NoteRequest, append: Bool) throws {
        guard !proposal.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            !dirty, note?.id == request.note.id
        else {
            throw AppError("Die Notiz hat sich verändert. Bitte prüfe den Entwurf.")
        }
        let source = LocalItem(try Core.object("note", ["id": request.note.id]))
        guard source.text == request.note.text, source.projectID == request.note.projectID else {
            throw AppError("Die ursprüngliche Notiz wurde geändert. Bitte kopiere den Entwurf.")
        }
        var fields: Fields
        if append {
            fields = ["id": source.id, "text": source.text + "\n\n" + proposal]
        } else {
            fields = ["origin": request.action.rawValue, "sourceId": source.id, "text": proposal]
            if let project = source.projectID { fields["projectId"] = project }
        }
        let saved = LocalItem(try Core.object("saveNote", fields))
        load(saved)
        didSave?()
    }
}

enum NoteAction: String {
    case summary, prompt
    var label: String { self == .summary ? "Zusammenfassen" : "KI-Prompt" }
    var symbol: String { self == .summary ? "text.alignleft" : "text.bubble" }
}

struct NoteRequest: Identifiable {
    let id = UUID()
    let action: NoteAction
    let note: LocalItem
    let input: String
    let selected: Bool

    func payload(model: String) -> Fields {
        ["action": action.rawValue, "textModel": model, "text": input]
    }
}

/// macOS 14's SwiftUI TextEditor does not expose the selection.
struct NoteBodyEditor: NSViewRepresentable {
    @ObservedObject var session: NoteSession

    @MainActor
    final class Delegate: NSObject, NSTextViewDelegate {
        let session: NoteSession
        var updating = false
        init(_ session: NoteSession) { self.session = session }

        func textDidChange(_ notification: Notification) {
            guard !updating, let view = notification.object as? NSTextView, session.editor === view else { return }
            session.setText(view.string)
            session.selection = view.selectedRange()
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            guard !updating, let view = notification.object as? NSTextView, session.editor === view else { return }
            let range = view.selectedRange()
            if range != session.selection { session.selection = range }
        }
    }

    func makeCoordinator() -> Delegate { Delegate(session) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        scroll.drawsBackground = false
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder
        guard let view = scroll.documentView as? NSTextView else { return scroll }
        view.isRichText = false
        view.importsGraphics = false
        view.allowsUndo = true
        view.isAutomaticTextReplacementEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticSpellingCorrectionEnabled = false
        view.drawsBackground = false
        view.textColor = .labelColor
        view.font = .systemFont(ofSize: 15)
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 3
        view.defaultParagraphStyle = paragraph
        view.textContainerInset = NSSize(width: 2, height: 6)
        view.textContainer?.lineFragmentPadding = 0
        view.setAccessibilityLabel("Notiztext")
        view.string = session.text
        if session.passage != nil {
            view.setSelectedRange(session.selection)
            view.scrollRangeToVisible(session.selection)
        }
        view.delegate = context.coordinator
        session.editor = view
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let view = scroll.documentView as? NSTextView, view.string != session.text,
            !view.hasMarkedText()
        else { return }
        context.coordinator.updating = true
        view.string = session.text
        context.coordinator.updating = false
    }

    static func dismantleNSView(_ scroll: NSScrollView, coordinator: Delegate) {
        guard let view = scroll.documentView as? NSTextView else { return }
        view.delegate = nil
        if coordinator.session.editor === view { coordinator.session.editor = nil }
    }
}
