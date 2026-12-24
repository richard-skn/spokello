import AppKit
import SwiftUI

/// A snapshot of the reviewed source. A generated summary is a separate,
/// optional starting point for a manual draft, never the evidence.
struct MeetingSource: Identifiable {
    let id = UUID()
    let title: String
    let summary: String
    let transcript: String
}

struct MeetingEvidence: Identifiable {
    let id: Int
    let quote: String
    let range: NSRange
    let owner: String
    let stamp: String
    let task: Bool
    let state: String
    var available: Bool { state == "possible" || state == "review" }

    init?(_ row: Fields, in text: String) {
        let offset = row.int("start", -1)
        let quote = row.string("text")
        // A repeated sentence must take the reader to the right occurrence.
        let bytes = text.utf8
        guard offset >= 0, !quote.isEmpty,
            let first = bytes.index(bytes.startIndex, offsetBy: offset, limitedBy: bytes.endIndex),
            let last = bytes.index(first, offsetBy: quote.utf8.count, limitedBy: bytes.endIndex),
            bytes[first..<last].elementsEqual(quote.utf8),
            let start = String.Index(first, within: text), let end = String.Index(last, within: text)
        else { return nil }
        id = offset
        range = NSRange(start..<end, in: text)
        self.quote = quote
        owner = row.string("owner")
        stamp = row.string("stamp")
        task = row.string("kind") == "task"
        state = row.string("state")
    }

    var caption: String {
        var parts = [task ? tr("Aufgabe") : tr("Termin")]
        switch state {
        case "possible": break
        case "cancelled": parts.append(tr("Absage"))
        case "withdrawn": parts.append(tr("Später zurückgenommen"))
        default: parts.append(tr("Bitte prüfen"))
        }
        if !stamp.isEmpty { parts.append(tr("Abschnitt ab {0}", stamp)) }
        return parts.joined(separator: " · ")
    }
}

private struct TranscriptExcerpt: NSViewRepresentable {
    let source: String
    let range: NSRange

    func makeNSView(context: Context) -> NSScrollView {
        let view = NSTextView.scrollableTextView()
        guard let text = view.documentView as? NSTextView else { return view }
        text.isEditable = false
        text.isRichText = false
        text.isSelectable = true
        text.textContainerInset = NSSize(width: 10, height: 10)
        text.string = source
        text.font = .systemFont(ofSize: 14)
        text.textStorage?.addAttribute(.backgroundColor, value: NSColor(Color.selectedRow), range: range)
        text.setAccessibilityLabel(tr("Transkript"))
        text.setSelectedRange(range)
        DispatchQueue.main.async { [weak text] in text?.scrollRangeToVisible(range) }
        return view
    }

    func updateNSView(_ view: NSScrollView, context: Context) {}
}

struct AgreementReview: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let source: MeetingSource
    @UIState private var items: [MeetingEvidence]?
    @UIState private var truncated = false
    @UIState private var issue = ""
    @UIState private var proof: MeetingEvidence?
    @UIState private var draft: MeetingAppointment?
    private var blocked: Bool { model.isLocked || model.privateMode || model.closing }

    var body: some View {
        Group {
            if let draft {
                AppointmentEditor(draft: draft)
            } else {
                VStack(alignment: .leading, spacing: 13) {
                    if let proof {
                        Text(proof.caption).font(.headline).accessibilityAddTraits(.isHeader)
                        TranscriptExcerpt(source: source.transcript, range: proof.range)
                            .frame(height: 310).clipShape(RoundedRectangle(cornerRadius: 10))
                        HStack {
                            Button(tr("Zurück")) { self.proof = nil }.keyboardShortcut(.cancelAction)
                            Spacer()
                            if proof.available { choose(proof) }
                        }
                    } else {
                        choices
                    }
                }.padding(22).frame(width: 540)
            }
        }
        .protectedWhileLocked(blocked)
        .onChange(of: blocked) { _, stop in if stop { dismiss() } }
        .task { await read() }
    }

    @ViewBuilder private var choices: some View {
        Label(tr("Vereinbarungen"), systemImage: "text.badge.checkmark")
            .font(NoteStyle.title).accessibilityAddTraits(.isHeader)
        if !issue.isEmpty {
            Text(issue).foregroundStyle(.red)
        } else if let items {
            if truncated {
                HelpLine(
                    tr("Nicht alle Stellen wurden geprüft. Lies das Transkript vor dem Export."),
                    icon: "exclamationmark.triangle")
            } else {
                HelpLine(tr("Wähle eine Aussage aus. Prüfe im Transkript, ob sie noch gilt."))
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    ForEach(items) { item in
                        VStack(alignment: .leading, spacing: 7) {
                            Text(item.caption).font(.headline)
                                .foregroundStyle(item.available ? Color.whisper : Color.supportingText)
                            Text(verbatim: item.quote).lineSpacing(2).lineLimit(4)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            HStack {
                                Button(tr("Im Transkript zeigen")) { proof = item }
                                    .buttonStyle(TextAction()).accessibilityHint(item.caption)
                                Spacer()
                                if item.available { choose(item) }
                            }
                        }.padding(13).panelSurface(radius: 12)
                    }
                }.padding(.trailing, 4).padding(.vertical, 4)
            }.frame(minHeight: 118, idealHeight: 328, maxHeight: 328)
        } else {
            ProgressView().controlSize(.small).accessibilityLabel(tr("Vereinbarungen"))
        }
        HStack {
            Button(tr("Abbrechen")) { dismiss() }.keyboardShortcut(.cancelAction)
            Spacer()
            if items != nil && !source.summary.isEmpty {
                Button(tr("Mit Zusammenfassung …")) { manual(source.summary) }
            }
            Button(tr("Manuell eintragen …")) { manual("") }
        }
    }

    private func choose(_ item: MeetingEvidence) -> some View {
        Button(tr("Auswählen")) {
            guard !blocked, item.available else { return }
            draft = MeetingAppointment(
                title: source.title, summary: item.quote, owner: item.owner, detectTime: item.state == "possible")
        }.buttonStyle(TextAction()).accessibilityHint(item.caption)
    }

    private func manual(_ summary: String) {
        guard !blocked else { return }
        draft = MeetingAppointment(title: source.title, summary: summary, detectTime: false)
    }

    private func read() async {
        guard !blocked, draft == nil, items == nil else { return }
        let text = source.transcript
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            manual(source.summary)
            return
        }
        do {
            let result = try await Task.detached(priority: .userInitiated) {
                let data = try Core.object("meetingAgreements", ["text": text])
                let rows = data.rows("items")
                let findings = rows.compactMap { MeetingEvidence($0, in: text) }
                return (findings, data.flag("truncated") || findings.count != rows.count)
            }.value
            guard !Task.isCancelled, !blocked, draft == nil else { return }
            items = result.0
            truncated = result.1
            if result.0.isEmpty && !truncated { manual(source.summary) }
        } catch {
            guard !Task.isCancelled, !blocked, draft == nil else { return }
            issue = model.failureText(error, fallback: "SP-CAL-01")
        }
    }
}
