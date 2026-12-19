import SwiftUI

// Legacy data operations are kept so older libraries can be checked without changing their contents.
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

    init(existing: LocalItem? = nil, scope: String = "", suggestion: String = "") {
        self.existing = existing
        term = existing?.value.string("term") ?? suggestion
        alias = existing?.manualAlias ?? ""
        detail = existing?.value.string("detail") ?? ""
        project = existing?.projectID ?? (scope == "*" ? "" : scope)
    }

    var problem: String? {
        if existing?.value.flag("blocked") == true { return "Gib den Begriff zuerst frei." }
        if term.utf8.count > 192 { return "Bitte kürze die Schreibweise." }
        if alias.utf8.count > 192 { return "Bitte kürze die zu ersetzende Wortfolge." }
        let phrase = alias.trimmingCharacters(in: .whitespacesAndNewlines)
        if !phrase.isEmpty {
            if phrase.filter({ $0.isLetter || $0.isNumber }).count < 2 {
                return "Die Wortfolge braucht mindestens zwei Buchstaben oder Ziffern."
            }
            if phrase == term.trimmingCharacters(in: .whitespacesAndNewlines) {
                return "Die erkannte und die gewünschte Schreibweise sind gleich."
            }
        }
        if detail.utf8.count > 1024 { return "Bitte kürze die Erklärung." }
        return nil
    }

    func save() throws {
        if let problem { throw AppError(problem) }
        var fields: Fields = [
            "term": term, "alias": alias.trimmingCharacters(in: .whitespacesAndNewlines),
            "detail": detail, "projectId": project.isEmpty ? NSNull() as Any : project,
        ]
        if let existing { fields["id"] = existing.id } else { fields["createOnly"] = true }
        try Core.call("saveKnowledge", fields)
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
            "„\(item.value.string("term"))“ \(item.value.flag("blocked") ? "freigeben" : "sperren")?"
        case .remove(let item): "„\(item.value.string("term"))“ löschen?"
        case .reject(let term): "„\(term)“ global sperren?"
        case .clear(let project): "Wissen für „\(project.name)“ löschen?"
        case .link(_, let app, let project):
            project == nil ? "Zuordnung in \(app) lösen?" : "Fenster in \(app) zuordnen?"
        case .unlinkAll: "Alle Fensterzuordnungen lösen?"
        }
    }

    var button: String {
        switch self {
        case .toggle(let item): item.value.flag("blocked") ? "Freigeben" : "Sperren"
        case .reject: "Sperren"
        case .clear, .remove: "Löschen"
        case .link(_, _, let project): project == nil ? "Zuordnung lösen" : "Zuordnen"
        case .unlinkAll: "Alle lösen"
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
            item.projectID == nil ? "in allen Projekten" : "im Projekt „\(model.project(item.projectID))“"
        }
        switch self {
        case .toggle(let item):
            if item.value.flag("blocked") {
                return
                    "Die Schreibweise gilt \(area(item)) wieder als manueller Eintrag. Frühere Ersetzungen und Erklärungen bleiben gelöscht."
            }
            return
                "Die Schreibweise bleibt \(area(item)) als Sperre gespeichert. Ersetzung, Erklärung, letzte Verwendung und Lernbelege werden gelöscht."
        case .remove(let item):
            let target = item.projectID == nil ? "Der globale Eintrag" : "Der Eintrag \(area(item))"
            return
                "\(target) wird samt Lernbelegen und möglicher Sperre entfernt. Whisperless kann den Begriff später erneut lernen oder vorschlagen."
        case .reject:
            return
                "Nur die Schreibweise wird als Sperre übernommen. Whisperless lernt oder verwendet sie in keinem Projekt."
        case .clear:
            return
                "Alle Begriffe, Ersetzungen, Erklärungen, Lernbelege und Sperren dieses Projekts werden entfernt, auch außerhalb der Suche. Notizen und Verlauf bleiben erhalten."
        case .link(_, _, let project):
            guard let project else { return "Das zuletzt verwendete Fenster erhält kein Projekt mehr automatisch." }
            return
                "Das zuletzt verwendete Fenster erhält bei weiteren Diktaten das Projekt „\(project.name)“. Die Verknüpfung gilt längstens bis zum Sperren des Mac oder Beenden der App."
        case .unlinkAll:
            return
                "Alle Fenster verlieren ihre automatische Projektzuordnung. Das gespeicherte Wissen bleibt erhalten."
        }
    }

    @MainActor
    func apply(to model: AppModel) throws {
        guard !model.busy, !model.isLocked, !model.closing else { throw AppError("Bitte versuche es später erneut.") }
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
                throw AppError("Dieses Projekt ist nicht mehr vorhanden.")
            }
            model.observing?.stopObserving()
            model.observing = nil
            try Core.call("clearKnowledge", ["projectId": project.id])
        case .link(let identity, _, let project):
            guard !model.privateMode, model.prefs.useContext, !identity.isEmpty,
                model.lastContext?.identity == identity,
                project == nil || model.projects.contains(where: { $0.id == project?.id })
            else {
                throw AppError("Das Fenster oder Projekt hat sich geändert. Prüfe die Zuordnung erneut.")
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
