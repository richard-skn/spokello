import SwiftUI

/// Compare only on demand. Neither the snippets nor edits in progress are stored.
struct WordingChanges: View {
    struct Change: Sendable {
        let lead: String
        let from: String
        let to: String
        let tail: String
    }

    private struct Comparison: Sendable {
        let changes: [Change]
        let more: Bool

        init?(_ original: String, _ text: String) {
            guard let result = try? Core.object("correctionChanges", ["original": original, "text": text]) else {
                return nil
            }
            changes = result.rows("changes").map {
                Change(lead: $0.string("lead"), from: $0.string("from"), to: $0.string("to"), tail: $0.string("tail"))
            }
            more = result.flag("more")
        }
    }

    let original: String
    let text: String
    var editing = false
    @UIState private var comparison: Comparison?

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            if let comparison {
                if comparison.changes.isEmpty {
                    Text(tr("Nur Abstände oder Umbrüche geändert.")).foregroundStyle(Color.supportingText)
                } else {
                    HStack(spacing: 12) {
                        Text(tr("Original")).frame(maxWidth: .infinity, alignment: .leading)
                        Text(tr("Geändert")).frame(maxWidth: .infinity, alignment: .leading)
                    }.font(.caption.weight(.semibold)).foregroundStyle(Color.supportingText)
                    ForEach(comparison.changes.indices, id: \.self) { index in
                        let item = comparison.changes[index]
                        if index > 0 { Divider() }
                        HStack(alignment: .top, spacing: 12) {
                            excerpt(item, original: true)
                            excerpt(item, original: false)
                        }.accessibilityElement(children: .contain)
                    }
                    if comparison.more { HelpLine(tr("Auszug · Vergleiche auch das vollständige Original.")) }
                }
            }
        }
        .font(.system(size: 13)).textSelection(.enabled)
        .task(id: [original, text]) {
            comparison = nil
            guard !original.isEmpty, !text.isEmpty, original != text else { return }
            if editing { try? await Task.sleep(for: .milliseconds(120)) }
            guard !Task.isCancelled else { return }
            let result = await Task.detached(priority: .userInitiated) { [original, text] in
                Comparison(original, text)
            }.value
            if !Task.isCancelled { comparison = result }
        }
    }

    private func excerpt(_ item: Change, original: Bool) -> some View {
        let word = original ? item.from : item.to
        let annotated = Text(verbatim: word.isEmpty ? "—" : word)
            .bold().foregroundStyle(original ? Color.primary : Color.whisper)
        let lead = Text(verbatim: item.lead.isEmpty ? "" : item.lead + " ").foregroundStyle(Color.supportingText)
        let tail = Text(verbatim: item.tail.isEmpty ? "" : " " + item.tail).foregroundStyle(Color.supportingText)
        let title = original ? tr("Original") : tr("Geändert")
        let spoken = word.isEmpty ? tr("Keine Wörter") : word
        return Text("\(lead)\(annotated)\(tail)")
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityLabel(Text(verbatim: [title, item.lead, spoken, item.tail].joined(separator: " ")))
    }
}
