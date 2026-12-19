import SwiftUI

struct KnowledgeView: View {
    @EnvironmentObject private var model: AppModel
    @UIState private var editor: KnowledgeDraft?
    @UIState private var confirmation: KnowledgeAction?
    @UIState private var issue: String?
    @UIState private var showAll = false

    private var project: LocalItem? { model.projects.first { $0.id == model.knowledgeScope } }
    private var suggestions: [LocalItem] {
        guard !model.privateMode, model.settings.flag("learning"), model.settings.int("historyDays") != 0,
            project == nil
        else { return [] }
        let filter = model.knowledgeFilter.trimmingCharacters(in: .whitespacesAndNewlines)
        return model.suggestions.filter { item in
            (!item.value.flag("correction") || model.prefs.learnPersonalCorrections)
                && (filter.isEmpty || item.value.string("term").localizedCaseInsensitiveContains(filter))
        }
    }

    var body: some View {
        PageColumn {
            HStack(spacing: 12) {
                PageTitle("Wörterbuch", "Lege Schreibweisen und feste Ersetzungen fest.")
                Button {
                    editor = KnowledgeDraft(scope: model.knowledgeScope)
                } label: {
                    Label("Neuer Begriff", systemImage: "plus")
                }.buttonStyle(PrimaryButton()).fixedSize()
            }
            if model.privateMode {
                disabledNotice(
                    "Privatmodus aktiv", "Whisperless lernt nicht und verwendet beim Diktieren keine Einträge.")
            } else if !model.prefs.useDictionary {
                disabledNotice(
                    "Wörterbuch pausiert", "Gespeicherte Schreibweisen und Ersetzungen bleiben beim Diktat aus.")
            } else if !model.settings.flag("learning") {
                disabledNotice("Lernen pausiert", "Gespeicherte Begriffe können weiterhin beim Diktieren helfen.")
            }
            VStack(alignment: .leading, spacing: 12) {
                DisclosureGroup("Wie lernt Whisperless?") {
                    VStack(alignment: .leading, spacing: 9) {
                        HelpLine(
                            "Ohne Projekt schlägt Whisperless markante Begriffe aus mindestens zwei gespeicherten Diktaten vor. Erst wenn du sie sicherst, gehören sie zum Wörterbuch.",
                            icon: "text.badge.plus")
                        HelpLine(
                            "Unter „Datenschutz“ kannst du auch einzelne Korrekturen ohne Projekt vorschlagen lassen. Prüfe die Schreibweise vor dem Sichern. Auch die Autokorrektur kann sie geändert haben.",
                            icon: "pencil")
                        HelpLine(
                            "Im Projekt kann Whisperless einen Begriff nach zwei Diktaten lernen. Fünf Sekunden nach dem Einfügen kann es auch eine einzelne Wortkorrektur im selben Feld übernehmen.",
                            icon: "folder")
                        HelpLine(
                            "Feste Ersetzungen legst nur du fest. Aus „Klang Raum“ wird auf deinem Mac „Klangraum“, bevor das Textmodell den Text bearbeitet.",
                            icon: "arrow.right")
                        Button("Lernen und Datenschutz") { model.navigate(.privacy) }.buttonStyle(TextAction())
                    }.padding(.top, 7)
                }
                DisclosureGroup {
                    projectUse.padding(.top, 7)
                } label: {
                    Text("Projekt beim Diktieren")
                    if !model.privateMode, let next = model.nextProject {
                        Text("· \(model.project(next))").foregroundStyle(Color.supportingText).lineLimit(1)
                    }
                }
            }
            filters
            if !suggestions.isEmpty { suggested }
            VStack(alignment: .leading, spacing: 12) {
                entries
                if let project {
                    Button("Projektwissen löschen …", role: .destructive) { confirmation = .clear(project) }
                        .disabled(model.busy)
                }
            }
        }
        .task(id: model.knowledgeFilter) {
            if !model.knowledgeFilter.isEmpty { try? await Task.sleep(for: .milliseconds(150)) }
            if !Task.isCancelled { reload() }
        }
        .onChange(of: model.knowledgeScope) { _, _ in reload() }
        .sheet(item: $editor) { KnowledgeEditor(draft: $0) }
        .onChange(of: model.isLocked) { _, locked in
            if locked { confirmation = nil }
        }
        .alert(
            confirmation?.title ?? "",
            isPresented: Binding(get: { confirmation != nil }, set: { if !$0 { confirmation = nil } }),
            presenting: confirmation
        ) { action in
            Button("Abbrechen", role: .cancel) {}
            Button(action.button, role: action.destructive ? .destructive : nil) {
                do { try action.apply(to: model) } catch { model.showError(error) }
            }.disabled(model.isLocked)
        } message: { action in
            Text(action.message(for: model))
        }
    }

    private func reload(more: Bool = false) {
        model.knowledgeLimit = more ? model.knowledgeLimit + 100 : 100
        do {
            try model.reloadKnowledge()
            issue = nil
        } catch { issue = error.localizedDescription }
    }

    private func disabledNotice(_ title: String, _ message: String) -> some View {
        PanelGroup {
            PreferenceRow(title, message, icon: "hand.raised") {
                Button("Datenschutz") { model.navigate(.privacy) }
            }
        }
    }

    private var projectUse: some View {
        VStack(alignment: .leading, spacing: 9) {
            if model.projects.isEmpty {
                HelpLine(
                    "In den Notizen kannst du ein Projekt anlegen und ihm eigene Begriffe zuordnen.", icon: "folder")
            } else if !model.privateMode {
                PanelGroup {
                    PreferenceRow(
                        "Nächstes Diktat", "Die Auswahl gilt einmal und hat Vorrang vor dem Fenster.",
                        icon: "waveform"
                    ) {
                        Picker("Projekt für das nächste Diktat", selection: $model.nextProject) {
                            Text("Automatisch").tag(String?.none)
                            ForEach(model.projects) { Text($0.name).tag(Optional($0.id)) }
                        }.labelsHidden().frame(width: 167)
                    }
                    if model.prefs.useContext, let context = model.lastContext {
                        FineLine()
                        PreferenceRow(
                            "Letztes Fenster in \(context.app)",
                            "Die Zuordnung endet beim Sperren des Mac oder beim Beenden.", icon: "macwindow"
                        ) {
                            Picker(
                                "Projekt für dieses Fenster",
                                selection: Binding(
                                    get: { model.projectLinks[context.identity] },
                                    set: { id in
                                        let project = model.projects.first { $0.id == id }
                                        if id == nil || project != nil {
                                            confirmation = .link(
                                                identity: context.identity, app: context.app, project: project)
                                        }
                                    })
                            ) {
                                Text("Keine Zuordnung").tag(String?.none)
                                ForEach(model.projects) { Text($0.name).tag(Optional($0.id)) }
                            }.labelsHidden().frame(width: 167)
                        }
                    }
                    if !model.projectLinks.isEmpty {
                        FineLine()
                        PreferenceRow("Verknüpfte Fenster", icon: "link") {
                            Button("Alle Zuordnungen lösen …") { confirmation = .unlinkAll }
                        }
                    }
                }.disabled(model.busy || model.isLocked)
            }
            Button("Projekte verwalten") {
                model.projectsRequested = true
                model.navigate(.notes)
            }.buttonStyle(TextAction())
        }
    }

    private var suggested: some View {
        let choices = suggestions
        return PanelGroup("Vorschläge · noch nicht im Wörterbuch") {
            ForEach(choices.prefix(showAll ? choices.count : 3)) { item in
                if item.id != choices.first?.id { FineLine() }
                let term = item.value.string("term")
                HStack(spacing: 12) {
                    MiniIcon(name: "text.badge.plus")
                    VStack(alignment: .leading, spacing: 3) {
                        Text(term).font(.system(size: 14, weight: .medium)).lineLimit(1)
                        Text(
                            item.value.flag("correction")
                                ? "Aus einer Korrektur · bis zum Beenden"
                                : "In \(item.value.int("hits")) Diktaten ohne Projekt"
                        )
                        .font(.callout).foregroundStyle(Color.supportingText)
                    }
                    Spacer()
                    Button("Sperren …") { confirmation = .reject(term) }
                        .buttonStyle(.borderless).accessibilityLabel("Vorschlag \(term) sperren")
                    Button("Übernehmen …") { editor = KnowledgeDraft(suggestion: term) }
                        .accessibilityLabel("Vorschlag \(term) übernehmen")
                }.padding(.horizontal, 16).padding(.vertical, 11)
            }
            if choices.count > 3 {
                FineLine()
                Button(showAll ? "Weniger anzeigen" : "\(choices.count - 3) weitere Vorschläge") {
                    showAll.toggle()
                }.buttonStyle(TextAction()).padding(.vertical, 10)
            }
        }
    }

    private var filters: some View {
        HStack(spacing: 12) {
            SearchBox(hint: "Wörterbuch durchsuchen", text: $model.knowledgeFilter)
            Picker("Bereich", selection: $model.knowledgeScope) {
                Text("Alle Bereiche").tag("*")
                Text("Nur global").tag("")
                if !model.projects.isEmpty { Divider() }
                ForEach(model.projects) { Text($0.name).tag($0.id) }
            }.labelsHidden().frame(width: 167)
        }
    }

    private var entries: some View {
        PanelGroup("Gespeicherte Begriffe") {
            if let issue {
                PreferenceRow("Abruf fehlgeschlagen", issue, icon: "exclamationmark.triangle") {
                    Button("Erneut versuchen") { reload() }
                }
            } else if model.knowledge.isEmpty {
                if model.knowledgeFilter.isEmpty {
                    EmptyMessage(
                        icon: "book.closed", title: "Noch keine Begriffe",
                        hint:
                            "Mit „Neuer Begriff“ kannst du zum Beispiel festlegen, dass „Klang Raum“ als „Klangraum“ geschrieben wird."
                    )
                } else {
                    EmptyMessage(
                        icon: "magnifyingglass", title: "Keine Treffer",
                        hint: "Prüfe den Suchbegriff oder wähle einen anderen Bereich.")
                }
            } else {
                LazyVStack(spacing: 0) {
                    ForEach(model.knowledge) { item in
                        if item.id != model.knowledge.first?.id { FineLine() }
                        row(item)
                    }
                }
                if model.knowledgeHasMore {
                    FineLine()
                    Button("Weitere Begriffe laden") { reload(more: true) }.buttonStyle(TextAction()).padding(
                        .vertical, 12)
                }
            }
        }
    }

    private func row(_ item: LocalItem) -> some View {
        let entry = item.value
        let term = entry.string("term")
        let blocked = entry.flag("blocked")
        let alias = item.manualAlias
        let area = item.projectID == nil ? "Global" : model.project(item.projectID)
        let origin: String
        switch entry.string("origin") {
        case "correction": origin = "Aus einer Korrektur gelernt"
        case "history": origin = "Aus \(entry.int("uses")) Diktaten gelernt"
        default: origin = alias.isEmpty ? "Manuell" : "Eigene Ersetzung"
        }
        let used = entry.int("lastUsedAt")
        let last = used == 0 ? "" : " · Zuletzt " + whenText(Date(timeIntervalSince1970: Double(used)))
        return HStack(spacing: 13) {
            MiniIcon(
                name: blocked ? "lock" : (item.projectID == nil ? "textformat" : "folder"),
                color: blocked ? .secondary : .whisper)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(alias.isEmpty ? term : "\(alias) → \(term)")
                        .font(.system(size: 14, weight: .semibold)).lineLimit(2)
                        .help(alias.isEmpty ? term : "\(alias) → \(term)")
                        .accessibilityLabel(alias.isEmpty ? term : "Ersetze \(alias) durch \(term)")
                    if blocked { Text("Gesperrt").font(.callout).foregroundStyle(.secondary) }
                }
                if !entry.string("detail").isEmpty {
                    Text(entry.string("detail")).lineLimit(2).help(entry.string("detail"))
                }
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(area).lineLimit(1).help(area)
                    Text(blocked ? "· Vom Lernen ausgeschlossen" : "· \(origin)\(last)")
                        .lineLimit(2).layoutPriority(1)
                }
                .font(.system(size: 12)).foregroundStyle(Color.supportingText)
                .accessibilityElement(children: .combine)
            }.frame(maxWidth: .infinity, alignment: .leading)
            if !blocked {
                Button {
                    editor = KnowledgeDraft(existing: item)
                } label: {
                    Image(systemName: "pencil")
                }
                .buttonStyle(.borderless).accessibilityLabel("\(term) bearbeiten").help("Begriff bearbeiten")
            }
            Menu {
                Button(blocked ? "Freigeben …" : "Sperren …") { confirmation = .toggle(item) }
                Divider()
                Button("Löschen …", role: .destructive) { confirmation = .remove(item) }
            } label: {
                Image(systemName: "ellipsis.circle").font(.system(size: 15))
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).frame(width: 24)
            .accessibilityLabel("Aktionen für \(term)").help("Weitere Aktionen").disabled(model.busy)
        }.padding(.horizontal, 16).padding(.vertical, 13)
    }
}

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

private struct KnowledgeEditor: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @UIState var draft: KnowledgeDraft
    @UIState private var issue: String?
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(draft.existing == nil ? "Neuer Begriff" : "Begriff bearbeiten").font(.title2.bold())
            VStack(alignment: .leading, spacing: 6) {
                Text("Gewünschte Schreibweise").font(.headline)
                TextField("z. B. Klangraum", text: $draft.term)
                    .accessibilityLabel("Gewünschte Schreibweise")
                    .autocorrectionDisabled().textFieldStyle(.roundedBorder).focused($focused)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("Diese Wortfolge ersetzen").font(.headline)
                TextField("Optional, z. B. Klang Raum", text: $draft.alias)
                    .accessibilityLabel("Erkannte Wortfolge, optional")
                    .autocorrectionDisabled().textFieldStyle(.roundedBorder)
                Text("Whisperless ersetzt nur ganze Wörter auf deinem Mac, vor der Textbearbeitung.")
                    .font(.system(size: 12)).foregroundStyle(Color.supportingText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("Erklärung").font(.headline)
                TextField("Optional, z. B. wofür die Abkürzung steht", text: $draft.detail, axis: .vertical)
                    .lineLimit(2...3).textFieldStyle(.roundedBorder)
                    .accessibilityLabel("Erklärung des Begriffs")
            }
            Picker("Gültig für", selection: $draft.project) {
                Text("Global").tag("")
                if !model.projects.isEmpty { Divider() }
                ForEach(model.projects) { Text($0.name).tag($0.id) }
            }.lineLimit(1)
            HelpLine(
                draft.project.isEmpty
                    ? "Bei aktiver OpenAI-Verarbeitung können diese Schreibweise und Erklärung in allen Projekten an OpenAI gehen."
                    : "Bei aktiver OpenAI-Verarbeitung können diese Schreibweise und Erklärung in diesem Projekt an OpenAI gehen."
            )
            if let existing = draft.existing, existing.value.string("origin") != "manual" {
                HelpLine(
                    "Beim Sichern bestätigst du diesen Begriff als eigenen Eintrag. Die Lernbelege werden entfernt.")
            }
            if let message = draft.problem ?? issue {
                Text(message).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Spacer()
                Button("Abbrechen") { if !model.isLocked { dismiss() } }.keyboardShortcut(.cancelAction)
                Button("Sichern") {
                    guard !model.isLocked, !model.closing, !model.busy else { return }
                    do {
                        try draft.save()
                        if model.knowledgeScope != "*" { model.knowledgeScope = draft.project }
                        model.knowledgeFilter = ""
                        model.refreshAfterWrite(model.reloadKnowledge)
                        dismiss()
                    } catch { issue = error.localizedDescription }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(
                    draft.term.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || draft.problem != nil
                        || model.busy)
            }
        }
        .padding(22).frame(width: 490)
        .protectedWhileLocked(model.isLocked)
        .interactiveDismissDisabled(model.isLocked)
        .onAppear { focused = !model.isLocked }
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
