import Foundation

/// The original transcript stays separate. Suggestions only become part of the note on acceptance.
struct MeetingReport: Decodable, Equatable {
    let points: [String]
    let decisions: [String]
    let tasks: [String]
    var isEmpty: Bool { points.isEmpty && decisions.isEmpty && tasks.isEmpty }
    static func bullets(_ items: [String]) -> String { items.map { "• " + $0 }.joined(separator: "\n") }
    var text: String {
        [(tr("Stichpunkte"), points), (tr("Entscheidungen"), decisions), (tr("Aufgaben"), tasks)]
            .compactMap { name, items in items.isEmpty ? nil : name + "\n" + Self.bullets(items) }
            .joined(separator: "\n\n")
    }

    static func local(_ input: String) -> MeetingReport {
        let clean = input.replacingOccurrences(of: #"(?m)^\[\d+:\d+\]\s*"#, with: "", options: .regularExpression)
        let candidates = MeetingHighlight.extract(clean)
        var points: [String] = []
        clean.enumerateSubstrings(in: clean.startIndex..., options: .bySentences) { value, _, _, stop in
            guard let phrase = value?.trimmingCharacters(in: .whitespacesAndNewlines), !phrase.isEmpty,
                !candidates.contains(where: { $0.sentence == phrase }), !points.contains(phrase)
            else { return }
            points.append(phrase.count <= 320 ? phrase : String(phrase.prefix(317)) + "…")
            stop = points.count == 5
        }
        return MeetingReport(
            points: points, decisions: candidates.filter(\.decision).map(\.sentence),
            tasks: candidates.filter { !$0.decision }.map(\.sentence))
    }

    static func decode(_ response: String) throws -> MeetingReport {
        let invalid = AppError(tr("Die Analyse ist unvollständig. Das Transkript bleibt erhalten."))
        let trimmed = response.trimmingCharacters(in: .whitespacesAndNewlines)
        var lines = trimmed.components(separatedBy: .newlines)
        if lines.count >= 3, ["```json", "```"].contains(lines[0]), lines.last == "```" {
            lines.removeFirst()
            lines.removeLast()
        }
        let data = Data(lines.joined(separator: "\n").utf8)
        guard data.count <= 96 * 1024, let reply = try? JSONDecoder().decode(Self.self, from: data),
            !reply.isEmpty
        else { throw invalid }
        for list in [reply.points, reply.decisions, reply.tasks] {
            guard list.count <= 120,
                list.allSatisfy({ item in
                    !item.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && item.count <= 1200
                        && item.rangeOfCharacter(from: .controlCharacters) == nil
                })
            else { throw invalid }
        }
        return reply
    }
}

@MainActor
final class MeetingAnalysis: ObservableObject {
    @Published private(set) var report: MeetingReport?
    @Published private(set) var issue = ""
    @Published private(set) var loading = false
    private var request = UUID()

    func clear() {
        request = UUID()
        report = nil
        issue = ""
        loading = false
    }

    func analyze(_ text: String, using id: String, model: AppModel) {
        guard !loading, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            !model.isLocked, !model.closing, !model.privateMode, !model.busy, !model.keyBusy, !model.transformBusy,
            id == model.prefs.textChoice(for: .meeting)
        else { return }
        issue = ""
        let source = model.meeting.draftID
        let job = UUID()
        request = job
        let transform: @Sendable (String, String) throws -> String
        guard id.isEmpty || !model.isolated else { return }
        transform = { try Self.remote($0, $1) }
        if !id.isEmpty && !model.canUseText(.meeting) {
            issue = tr("Der Schlüssel für die Analyse fehlt. Prüfe den Anbieter unter „Audio & Sprache“.")
            return
        }
        loading = true
        model.transformBusy = true
        DispatchQueue.global(qos: .userInitiated).async { [weak self, weak model] in
            let result = Result {
                if id.isEmpty { return MeetingReport.local(text) }
                return try MeetingReport.decode(transform(text, id))
            }
            DispatchQueue.main.async {
                guard let model else { return }
                model.transformBusy = false
                guard let self, self.request == job else { return }
                self.loading = false
                guard !model.isLocked, !model.closing, !model.privateMode, model.meeting.draftID == source else {
                    return
                }
                switch result {
                case .success(let report): self.report = report
                case .failure(let error): self.issue = model.failureText(error, fallback: "SP-TEXT-01")
                }
            }
        }
    }

    private nonisolated static func remote(_ text: String, _ model: String) throws -> String {
        let fields: Fields = ["text": text, "textModel": model, "action": "meeting"]
        guard let response = try Core.call("transform", fields) as? String else {
            throw AppError(tr("Keine Analyse erhalten."))
        }
        return response
    }
}
