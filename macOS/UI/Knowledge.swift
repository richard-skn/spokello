import SwiftUI

// Only explicitly selected manual words may participate in a dictation.
extension LocalItem {
    fileprivate var manualAlias: String {
        value.string("origin") == "manual" && !value.flag("blocked") ? value.string("alias") : ""
    }
}

struct KnowledgeDraft: Identifiable {
    let id = UUID()
    let existing: LocalItem?
    var term: String
    var alias: String
    var detail: String
    var project: String
    var reference = ""
    var enabled: Bool

    init(existing: LocalItem? = nil, scope: String = "", suggestion: String = "") {
        self.existing = existing
        enabled = existing?.value.flag("enabled") ?? true
        term = existing?.value.string("term") ?? suggestion
        alias = existing?.manualAlias ?? ""
        detail = existing?.value.string("detail") ?? ""
        project = existing?.projectID ?? (scope == "*" ? "" : scope)
    }

    var problem: String? {
        if existing?.value.flag("blocked") == true { return tr("Gib den Begriff zuerst frei.") }
        if term.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return tr("Gib die gewünschte Schreibweise ein.") }
        if term.utf8.count > 192 { return tr("Bitte kürze die Schreibweise.") }
        if alias.utf8.count > 192 { return tr("Bitte kürze die zu ersetzende Wortfolge.") }
        let forms = alias.trimmingCharacters(in: .whitespacesAndNewlines)
        var seen = Set<String>()
        for raw in forms.split(separator: ",", omittingEmptySubsequences: false) where !forms.isEmpty {
            let phrase = raw.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            guard !phrase.isEmpty, seen.count < 8, seen.insert(phrase.lowercased()).inserted else {
                return tr("Prüfe die erkannten Formen. Trenne bis zu acht verschiedene Varianten mit Kommas.")
            }
            if phrase.filter({ $0.isLetter || $0.isNumber }).count < 2 {
                return tr("Die Wortfolge braucht mindestens zwei Buchstaben oder Ziffern.")
            }
            if phrase == term.trimmingCharacters(in: .whitespacesAndNewlines) {
                return tr("Die erkannte und die gewünschte Schreibweise sind gleich.")
            }
        }
        if detail.utf8.count > 1024 { return tr("Bitte kürze die Erklärung.") }
        return nil
    }

    func save() throws {
        if let problem { throw AppError(problem) }
        var fields: Fields = [
            "term": term, "alias": alias.trimmingCharacters(in: .whitespacesAndNewlines),
            "detail": detail, "enabled": enabled, "projectId": project.isEmpty ? NSNull() as Any : project,
        ]
        if let existing { fields["id"] = existing.id } else { fields["createOnly"] = true }
        try Core.call("saveDictionaryWord", fields)
    }
}

/// A confirmation only lives while the sheet is open. Never persist the window identifier.
enum KnowledgeAction {
    case toggle(LocalItem)
    case remove(LocalItem)
    case reject(String)
    case clear(LocalItem)
    case link(identity: String, app: String, project: LocalItem?)
    case unlinkAll

    var title: String {
        switch self {
        case .toggle(let item):
            item.value.flag("blocked")
                ? tr("„{0}“ freigeben?", item.value.string("term")) : tr("„{0}“ sperren?", item.value.string("term"))
        case .remove(let item): tr("„{0}“ löschen?", item.value.string("term"))
        case .reject(let term): tr("„{0}“ global sperren?", term)
        case .clear(let project): tr("Wissen für „{0}“ löschen?", project.name)
        case .link(_, let app, let project):
            project == nil ? tr("Zuordnung in {0} lösen?", app) : tr("Fenster in {0} zuordnen?", app)
        case .unlinkAll: tr("Alle Fensterzuordnungen lösen?")
        }
    }

    var button: String {
        switch self {
        case .toggle(let item): item.value.flag("blocked") ? tr("Freigeben") : tr("Sperren")
        case .reject: tr("Sperren")
        case .clear, .remove: tr("Löschen")
        case .link(_, _, let project): project == nil ? tr("Zuordnung lösen") : tr("Zuordnen")
        case .unlinkAll: tr("Alle lösen")
        }
    }

    var destructive: Bool {
        switch self {
        case .toggle(let item): !item.value.flag("blocked")
        case .clear, .remove: true
        default: false
        }
    }

    @MainActor
    func message(for model: AppModel) -> String {
        func area(_ item: LocalItem) -> String {
            item.projectID == nil ? tr("in allen Projekten") : tr("im Projekt „{0}“", model.project(item.projectID))
        }
        switch self {
        case .toggle(let item):
            if item.value.flag("blocked") {
                return
                    tr(
                        "Die Schreibweise bleibt {0} ausgeschaltet, bis du sie aktivierst. Frühere Ersetzungen und Erklärungen bleiben gelöscht.",
                        area(item))
            }
            return
                tr(
                    "Die Schreibweise bleibt {0} als Sperre gespeichert. Ersetzung, Erklärung, letzte Verwendung und Lernbelege werden gelöscht.",
                    area(item))
        case .remove(let item):
            let target = item.projectID == nil ? tr("Der globale Eintrag") : tr("Der Eintrag {0}", area(item))
            return
                tr(
                    "{0} wird mit der Ersetzung, der Erklärung und einer möglichen Sperre gelöscht. Gespeicherte Texte bleiben unverändert.",
                    target)
        case .reject:
            return
                tr(
                    "Nur die Schreibweise wird als Sperre übernommen. Spokello lernt oder verwendet sie in keinem Projekt."
                )
        case .clear:
            return
                tr(
                    "Alle Begriffe, Ersetzungen, Erklärungen, Lernbelege und Sperren dieses Projekts werden entfernt, auch außerhalb der Suche. Notizen und Verlauf bleiben erhalten."
                )
        case .link(_, _, let project):
            guard let project else {
                return tr("Das zuletzt verwendete Fenster erhält kein Projekt mehr automatisch.")
            }
            return
                tr(
                    "Das zuletzt verwendete Fenster erhält bei weiteren Diktaten das Projekt „{0}“. Die Verknüpfung gilt längstens bis zum Sperren des Mac oder Beenden der App.",
                    project.name)
        case .unlinkAll:
            return
                tr(
                    "Alle Fenster verlieren ihre automatische Projektzuordnung. Das gespeicherte Wissen bleibt erhalten."
                )
        }
    }

    @MainActor
    func apply(to model: AppModel) throws {
        guard !model.busy, !model.isLocked, !model.closing, !model.privateMode else {
            throw AppError(tr("Bitte versuche es später erneut."))
        }
        switch self {
        case .toggle(let item):
            try Core.call("blockKnowledge", ["id": item.id, "blocked": !item.value.flag("blocked")])
        case .remove(let item):
            model.observing?.stopObserving()
            model.observing = nil
            try Core.call("deleteKnowledge", ["id": item.id])
        case .reject(let term):
            try Core.call("blockKnowledge", ["term": term, "blocked": true])
        case .clear(let project):
            guard model.projects.contains(where: { $0.id == project.id }) else {
                throw AppError(tr("Dieses Projekt ist nicht mehr vorhanden."))
            }
            model.observing?.stopObserving()
            model.observing = nil
            try Core.call("clearKnowledge", ["projectId": project.id])
        case .link(let identity, _, let project):
            guard !model.privateMode, model.prefs.useContext, !identity.isEmpty,
                model.lastContext?.identity == identity,
                project == nil || model.projects.contains(where: { $0.id == project?.id })
            else {
                throw AppError(tr("Das Fenster oder Projekt hat sich geändert. Prüfe die Zuordnung erneut."))
            }
            model.objectWillChange.send()
            model.projectLinks[identity] = project?.id
            return
        case .unlinkAll:
            model.objectWillChange.send()
            model.projectLinks.removeAll()
            return
        }
        model.refreshAfterWrite(model.reloadKnowledge)
    }
}
