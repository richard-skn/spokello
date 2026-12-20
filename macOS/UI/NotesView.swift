import SwiftUI

struct NotesView: View {
    @EnvironmentObject private var model: AppModel
    var body: some View { NoteBrowser(session: model.noteSession) }
}

private struct NoteBrowser: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var session: NoteSession
    @UIState private var query = ""
    @UIState private var oldest = false
    @UIState private var month: String?
    @UIState private var months: [LocalItem] = []
    @UIState private var scope: String?  // nil = all, empty = inbox
    @UIState private var items: [LocalItem] = []
    @UIState private var more = false
    @UIState private var listError: String?
    @UIState private var started = false
    @UIState private var manageProjects = false
    @UIState private var confirmDelete = false
    @UIState private var deleteTarget: NoteSession.Deletion?
    @UIState private var confirmRevert = false
    @UIState private var request: NoteRequest?
    @FocusState private var titleFocused: Bool

    var body: some View {
        GeometryReader { size in
            HStack(spacing: 0) {
                sidebar
                    .frame(width: min(313, max(218, size.size.width * 0.34)))
                Divider()
                editor(titleLines: max(3, Int(size.size.height / 118)))
                    .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.surface)
            }
        }
        .padding(.top, 7)
        .onAppear {
            session.didSave = { [weak model = model] in
                guard let model else { return }
                model.refreshAfterWrite(model.reloadNotes)
            }
            refresh()
            started = true
            if !handleRequest(), session.note == nil, !session.dirty, let first = items.first {
                session.open(first.id)
            }
        }
        .onDisappear {
            started = false
            if !session.flush() { model.report(tr("Änderungen in Notizen sind noch nicht gesichert."), error: true) }
        }
        .onChange(of: model.noteRequested) { _, _ in handleRequest() }
        .onChange(of: model.noteToOpen) { _, _ in handleRequest() }
        .onChange(of: model.projectsRequested) { _, _ in handleRequest() }
        .onChange(of: confirmDelete || confirmRevert) { _, showing in
            if !showing {
                deleteTarget = nil
                handleRequest()
            }
        }
        .onReceive(model.$notes) { rows in if started { refresh(rows: rows) } }
        .onChange(of: oldest) { _, _ in refresh() }
        .onChange(of: month) { _, next in
            refresh()
            if next != nil, !items.contains(where: { $0.id == session.note?.id }) {
                session.open(items.first?.id)
            }
        }
        .onChange(of: scope) { _, next in
            month = nil
            refresh()
            if let next, next != (session.projectID ?? "") {
                session.open(items.first?.id, project: next.isEmpty ? nil : next)
            }
        }
        .task(id: query) {
            if !query.isEmpty { try? await Task.sleep(for: .milliseconds(150)) }
            if !Task.isCancelled && started { refresh() }
        }
        .sheet(isPresented: $manageProjects, onDismiss: { handleRequest() }) { NoteProjects(scope: $scope) }
        .sheet(item: $request, onDismiss: { handleRequest() }) { NoteProposal(request: $0) }
        .onChange(of: model.isLocked) { _, locked in
            if locked {
                confirmDelete = false
                deleteTarget = nil
                confirmRevert = false
            }
        }
        .alert(tr("Notiz löschen?"), isPresented: $confirmDelete, presenting: deleteTarget) { target in
            Button(tr("Abbrechen"), role: .cancel) {}
            Button(tr("Löschen"), role: .destructive) {
                guard !model.isLocked, !model.closing else { return }
                do {
                    let next = items.first { $0.id != session.note?.id }
                    if try session.remove(target), let next { session.open(next.id) }
                } catch { model.showError(error) }
            }
        } message: { target in
            if target.title.isEmpty {
                Text(tr("Diese Notiz wird dauerhaft entfernt."))
            } else {
                Text(tr("„{0}“ wird dauerhaft entfernt.", target.title))
            }
        }
        .alert(tr("Änderungen verwerfen?"), isPresented: $confirmRevert) {
            Button(tr("Abbrechen"), role: .cancel) {}
            Button(tr("Verwerfen"), role: .destructive) {
                guard !model.isLocked, !model.closing else { return }
                session.revert()
            }
        } message: {
            Text(tr("Alle ungesicherten Änderungen an dieser Notiz gehen verloren."))
        }
    }

    private func newNote() {
        let project = scope.flatMap { $0.isEmpty ? nil : $0 }
        guard session.open(nil, project: project) else { return }
        query = ""
        month = nil
        titleFocused = true
    }

    @discardableResult
    private func handleRequest() -> Bool {
        guard started, !model.isLocked, !model.closing, request == nil, !manageProjects, !confirmDelete,
            !confirmRevert
        else { return false }
        if model.projectsRequested {
            model.projectsRequested = false
            if session.flush() { manageProjects = true }
            return true
        }
        if let id = model.noteToOpen {
            model.noteToOpen = nil
            if session.open(id) {
                query = ""
                month = nil
                scope = nil
            }
            return true
        }
        if model.noteRequested {
            model.noteRequested = false
            newNote()
            return true
        }
        return false
    }

    private func refresh(extend: Bool = false, rows: [LocalItem]? = nil) {
        let offset = extend ? items.count : 0
        var fields: Fields = [
            "query": query, "oldest": oldest, "favoritesFirst": true, "brief": true, "limit": 81, "offset": offset,
        ]
        if let scope { fields["projectId"] = scope.isEmpty ? NSNull() as Any : scope }
        do {
            if !extend {
                months = try Core.list("noteMonths", fields)
                if query.isEmpty, scope == nil, month == nil, !oldest, model.noteFilter.isEmpty {
                    items = rows ?? model.notes
                    more = model.notesHaveMore
                    listError = nil
                    return
                }
            }
            if let month { fields["month"] = month }
            let results = try Core.list("notes", fields)
            more = results.count > 80
            items = (extend ? items : []) + results.prefix(80)
            listError = nil
        } catch {
            listError = error.localizedDescription
            items = []
            more = false
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 7) {
                SearchBox(hint: tr("Notizen suchen"), text: $query)
                Button(action: newNote) {
                    Image(systemName: "square.and.pencil").font(.system(size: 16))
                        .frame(width: 32, height: 33).contentShape(Rectangle())
                }.buttonStyle(.plain).foregroundStyle(Color.whisper).keyboardShortcut("n")
                    .accessibilityLabel(tr("Neue Notiz")).help(tr("Neue Notiz · ⌘N"))
            }.padding(.horizontal, 12).padding(.bottom, 8)
            HStack(spacing: 7) {
                Menu {
                    Picker(
                        tr("Projektfilter"),
                        selection: Binding(
                            get: { scope },
                            set: { next in
                                if session.flush() { scope = next }
                            })
                    ) {
                        Text(tr("Alle Notizen")).tag(String?.none)
                        Label(tr("Eingang"), systemImage: "tray").tag(Optional(""))
                        if !model.projects.isEmpty { Divider() }
                        ForEach(model.projects) { project in Text(project.name).tag(Optional(project.id)) }
                    }.pickerStyle(.inline)
                } label: {
                    HStack(spacing: 4) {
                        Text(verbatim: filterName).lineLimit(1).truncationMode(.tail)
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold))
                            .accessibilityHidden(true)
                    }
                    .padding(.horizontal, 9).frame(maxWidth: .infinity, minHeight: 30)
                    .background(Color.quiet, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .contentShape(Rectangle())
                }
                .accessibilityLabel(tr("Projektfilter")).accessibilityValue(filterName)
                .help(filterName)
                Menu {
                    Picker(
                        tr("Monat"),
                        selection: Binding(get: { month }, set: { next in if session.flush() { month = next } })
                    ) {
                        Text(tr("Alle Monate")).tag(String?.none)
                        ForEach(months) { item in Text(item.monthLabel).tag(Optional(item.id)) }
                    }.pickerStyle(.inline)
                } label: {
                    filterIcon("calendar", active: month != nil)
                }
                .accessibilityLabel(tr("Monat wählen")).help(tr("Nach Monat filtern"))
                .disabled(months.isEmpty && month == nil)
                Menu {
                    SortChoices(oldest: $oldest)
                } label: {
                    filterIcon("arrow.up.arrow.down", active: oldest)
                }
                .accessibilityLabel(tr("Notizen sortieren"))
                .accessibilityValue(oldest ? tr("Älteste zuerst") : tr("Neueste zuerst"))
                .help(oldest ? tr("Älteste zuerst") : tr("Neueste zuerst"))
            }
            .menuStyle(.button).menuIndicator(.hidden).buttonStyle(.plain)
            .font(.system(size: 13, weight: .medium)).foregroundStyle(Color.supportingText)
            .padding(.horizontal, 12).padding(.bottom, 10)
            if let month {
                HStack {
                    Text(months.first(where: { $0.id == month })?.monthLabel ?? month)
                    Spacer()
                    Button {
                        self.month = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                    }
                    .buttonStyle(.plain).accessibilityLabel(tr("Monatsfilter entfernen"))
                }.font(.callout).padding(.horizontal, 14).padding(.bottom, 7)
            }
            Divider()
            if let listError {
                Text(listError).font(.callout).foregroundStyle(.secondary).padding()
                Button(tr("Erneut versuchen")) { refresh() }.padding(.horizontal)
                Spacer()
            } else if items.isEmpty {
                VStack(spacing: 9) {
                    Image(systemName: query.isEmpty ? "tray" : "magnifyingglass").font(.title2)
                    Text(query.isEmpty ? tr("Keine Notizen") : tr("Keine Treffer")).font(.headline)
                    if !query.isEmpty || scope != nil || month != nil {
                        Button(tr("Alle anzeigen")) {
                            query = ""
                            scope = nil
                            month = nil
                        }.buttonStyle(TextAction())
                    }
                }
                .foregroundStyle(Color.supportingText).multilineTextAlignment(.center)
                .padding(16).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                noteList
            }
        }
        .frame(maxHeight: .infinity)
    }

    private func filterIcon(_ symbol: String, active: Bool) -> some View {
        Image(systemName: symbol)
            .foregroundStyle(active ? Color.whisper : Color.supportingText)
            .frame(width: 32, height: 30)
            .background(
                active ? Color.selectedRow : Color.quiet, in: RoundedRectangle(cornerRadius: 8, style: .continuous)
            )
            .contentShape(Rectangle())
    }

    private var filterName: String {
        guard let scope else { return tr("Alle Notizen") }
        return scope.isEmpty ? tr("Eingang") : model.project(scope)
    }

    private var noteList: some View {
        let selection = Binding<String?>(
            get: { session.note?.id },
            set: { id in
                if let id, id != session.note?.id { session.open(id) }
            })
        return List(selection: selection) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                let favorite = item.value.flag("favorite")
                let previous = index == 0 ? nil : items[index - 1]
                if (favorite && previous == nil)
                    || (!favorite
                        && (previous?.value.flag("favorite") == true
                            || (month == nil && previous?.monthKey != item.monthKey)))
                {
                    Text(favorite ? tr("Favoriten") : item.monthLabel).font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.supportingText).padding(.top, 9)
                        .accessibilityAddTraits(.isHeader).selectionDisabled().listRowSeparator(.hidden)
                }
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        if favorite {
                            Image(systemName: "star.fill").font(.caption)
                                .accessibilityLabel(tr("Favorit"))
                        }
                        Text(item.title).font(.system(size: 13.5, weight: .semibold))
                    }
                    HStack(spacing: 5) {
                        Text(whenText(item.time))
                        if let id = item.projectID, scope == nil {
                            Text("·")
                            Text(model.project(id))
                        }
                    }.font(.system(size: 11.5)).foregroundStyle(.secondary)
                    if let preview = item.text.prefix(180).split(whereSeparator: \.isNewline).first,
                        preview != item.title
                    {
                        Text(preview).font(.callout).foregroundStyle(.secondary)
                    }
                }
                .lineLimit(1).padding(.vertical, 8).frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle()).tag(item.id)
                .contextMenu {
                    Button(tr("Kopieren"), systemImage: "doc.on.doc") {
                        guard !model.isLocked, !model.closing else { return }
                        do { model.copy(try session.textToCopy(item)) } catch { model.showError(error) }
                    }
                    Button(
                        favorite ? tr("Aus Favoriten entfernen") : tr("Favorisieren"),
                        systemImage: favorite ? "star.slash" : "star"
                    ) {
                        toggleFavorite(item)
                    }
                    Divider()
                    Button(tr("Notiz löschen …"), systemImage: "trash", role: .destructive) {
                        guard !model.isLocked, !model.closing else { return }
                        deleteTarget = session.deletion(of: item)
                        confirmDelete = true
                    }
                }
                .listRowSeparator(.hidden)
            }
            if more {
                Button(tr("Weitere laden")) { refresh(extend: true) }.buttonStyle(TextAction())
            }
        }
        .listStyle(.inset).scrollContentBackground(.hidden).tint(Color.whisper)
        .accessibilityLabel(tr("Notizen"))
    }

    private func toggleFavorite(_ item: LocalItem) {
        guard !model.isLocked, !model.closing else { return }
        do { try session.toggleFavorite(item) } catch { model.showError(error) }
    }

    private func editor(titleLines: Int) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            tools
            VStack(alignment: .leading, spacing: 8) {
                TextField(tr("Titel"), text: Binding(get: { session.title }, set: session.setTitle), axis: .vertical)
                    .textFieldStyle(.plain).font(NoteStyle.title)
                    .lineLimit(1...titleLines)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel(tr("Titel der Notiz"))
                    .focused($titleFocused)
                    .onSubmit { session.focusText() }
                ZStack(alignment: .topLeading) {
                    if session.text.isEmpty {
                        Text(tr("Schreibe oder diktiere deine Notiz …"))
                            .foregroundStyle(Color.supportingText).font(NoteStyle.body)
                            .padding(.top, 6).padding(.leading, 2)
                            .allowsHitTesting(false).accessibilityHidden(true)
                    }
                    NoteBodyEditor(session: session).id(session.editorID)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            if let issue = session.issue {
                VStack(alignment: .leading, spacing: 6) {
                    Text(issue).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
                    if session.dirty {
                        HStack {
                            Button(tr("Erneut sichern")) { session.flush() }
                            Button(tr("Verwerfen …")) { confirmRevert = true }
                        }
                    } else {
                        Button(tr("Schließen")) { session.revert() }
                    }
                }.font(.callout)
            }
            HStack(spacing: 8) {
                Button(action: { session.flush() }) {
                    Label(status, systemImage: session.dirty ? "square.and.arrow.down" : "checkmark.circle")
                }
                .buttonStyle(.plain).keyboardShortcut("s")
                .accessibilityLabel(session.dirty ? tr("Notiz sichern") : status)
                .help(session.dirty ? tr("Jetzt sichern") : status)
                Spacer(minLength: 3)
                if session.selection.length > 0 {
                    Text(tr("Auswahl · {0} Zeichen", countText(session.passage?.count ?? 0)))
                } else {
                    Text(tr("{0} Zeichen", countText(session.text.count)))
                }
            }
            .font(.system(size: 12)).foregroundStyle(Color.supportingText).lineLimit(1)
            Divider()
            HStack(spacing: 10) {
                ForEach(
                    model.prefs.textChoice(for: .note).isEmpty ? [NoteAction.summary] : [.summary, .prompt],
                    id: \.rawValue
                ) { action in
                    Button {
                        request = session.prepare(action)
                    } label: {
                        Label(action.label, systemImage: action.symbol)
                            .lineLimit(1).frame(maxWidth: .infinity)
                    }
                    .accessibilityHint(tr("Zeigt den ausgewählten Text oder die ganze Notiz zur Prüfung."))
                }
            }
            .buttonStyle(SecondaryButton())
            .frame(maxWidth: 420).frame(maxWidth: .infinity)
            .disabled(!hasPassage || model.transformBusy)
        }.padding(18)
    }

    private var status: String {
        if session.dirty { return tr("Ungesichert") }
        guard let note = session.note else { return tr("Autosichern aktiv") }
        return tr("Gesichert · ") + whenText(note.time)
    }

    private var hasPassage: Bool {
        guard let text = session.passage else { return false }
        return !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var tools: some View {
        HStack(spacing: 6) {
            Menu {
                Picker(tr("Projekt"), selection: Binding(get: { session.projectID }, set: session.setProject)) {
                    Text(tr("Eingang")).tag(String?.none)
                    ForEach(model.projects) { project in Text(project.name).tag(Optional(project.id)) }
                }.pickerStyle(.inline)
                Divider()
                Button(tr("Projekte verwalten …")) { if session.flush() { manageProjects = true } }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: session.projectID == nil ? "tray" : "folder")
                    Text(session.projectID == nil ? tr("Eingang") : model.project(session.projectID)).lineLimit(1)
                }
                .font(.system(size: 13, weight: .medium))
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden)
            .frame(maxWidth: 190, alignment: .leading).help(tr("Projekt der Notiz auswählen"))
            Spacer(minLength: 0)
            if let item = session.note {
                let favorite = item.value.flag("favorite")
                Button {
                    toggleFavorite(item)
                } label: {
                    Image(systemName: favorite ? "star.fill" : "star").frame(width: 28, height: 28)
                        .foregroundStyle(favorite ? Color.whisper : Color.supportingText)
                }
                .accessibilityLabel(favorite ? tr("Aus Favoriten entfernen") : tr("Favorisieren"))
                .help(favorite ? tr("Aus Favoriten entfernen") : tr("Favorisieren"))
            }
            Button {
                if let text = session.passage { model.copy(text) }
            } label: {
                Image(systemName: "doc.on.doc").frame(width: 28, height: 28)
            }
            .accessibilityLabel(tr("Text kopieren")).help(tr("Text oder Auswahl kopieren"))
            .disabled(!hasPassage)
            Button {
                deleteTarget = session.deletion()
                confirmDelete = true
            } label: {
                Image(systemName: "trash").frame(width: 28, height: 28)
            }
            .accessibilityLabel(tr("Notiz löschen")).help(tr("Notiz löschen"))
            .disabled(session.note == nil && !session.dirty)
        }
        .buttonStyle(.borderless).font(.system(size: 14)).tint(Color.supportingText)
    }
}

struct NoteProjects: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @Binding var scope: String?
    var onCreate: ((String) -> Void)?
    @UIState private var name = ""
    @UIState private var editing: String?
    @UIState private var deleting: LocalItem?
    @UIState private var issue: String?
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            Text(tr("Projekte")).font(NoteStyle.title).accessibilityAddTraits(.isHeader)
            HStack {
                TextField(editing == nil ? tr("Neues Projekt") : tr("Projektname"), text: $name)
                    .textFieldStyle(.roundedBorder).focused($focused).onSubmit(save)
                if editing != nil { Button(tr("Abbrechen")) { edit(nil) }.buttonStyle(TextAction()) }
                Button(editing == nil ? tr("Anlegen") : tr("Umbenennen"), action: save)
                    .buttonStyle(PrimaryButton())
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            if let issue { Text(issue).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
            List(model.projects) { project in
                HStack(spacing: 13) {
                    Label(project.name, systemImage: "folder").lineLimit(1)
                    Spacer()
                    Button {
                        edit(project)
                    } label: {
                        Image(systemName: "pencil")
                    }
                    .help(tr("Umbenennen")).accessibilityLabel(tr("{0} umbenennen", project.name))
                    Button {
                        guard !model.isLocked else { return }
                        deleting = project
                    } label: {
                        Image(systemName: "trash")
                    }
                    .help(tr("Löschen")).accessibilityLabel(tr("{0} löschen", project.name)).disabled(model.busy)
                }.buttonStyle(.borderless).padding(.vertical, 6)
            }
            .scrollContentBackground(.hidden)
            .overlay {
                if model.projects.isEmpty {
                    Text(tr("Projekte ordnen deine Notizen und Schreibweisen."))
                        .foregroundStyle(Color.supportingText).padding().multilineTextAlignment(.center)
                }
            }
            .frame(height: 208)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous)).panelSurface(radius: 12)
            HStack {
                Spacer()
                Button(tr("Fertig")) { if !model.isLocked { dismiss() } }
                    .buttonStyle(SecondaryButton()).keyboardShortcut(.cancelAction)
            }
        }
        .padding(22).frame(width: 460)
        .protectedWhileLocked(model.isLocked)
        .interactiveDismissDisabled(model.isLocked)
        .onAppear { focused = !model.isLocked }
        .onChange(of: model.isLocked) { _, locked in
            if locked { deleting = nil }
        }
        .alert(
            tr("Projekt löschen?"),
            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            presenting: deleting
        ) { project in
            Button(tr("Abbrechen"), role: .cancel) {}
            Button(tr("Löschen"), role: .destructive) {
                guard !model.isLocked, !model.closing else { return }
                guard !model.busy else {
                    issue = tr("Beende zuerst dein Diktat.")
                    return
                }
                do {
                    try Core.call("deleteProject", ["id": project.id])
                    model.noteSession.detach(project.id)
                    if scope == project.id { scope = "" }
                    if editing == project.id { edit(nil) }
                    model.refreshAfterWrite(model.reload)
                } catch { issue = error.localizedDescription }
            }.disabled(model.busy || model.isLocked)
        } message: { project in
            Text(
                tr(
                    "„{0}“ und alle zugehörigen Projektdaten werden gelöscht. Deine Notizen bleiben im Eingang und deine Diktate im Verlauf.",
                    project.name)
            )
        }
    }

    private func edit(_ project: LocalItem?) {
        guard !model.isLocked, !model.closing else { return }
        editing = project?.id
        name = project?.name ?? ""
        issue = nil
        focused = true
    }

    private func save() {
        guard !model.isLocked, !model.closing, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return
        }
        do {
            var fields: Fields = ["name": name]
            if let editing { fields["id"] = editing }
            let saved = try Core.object("saveProject", fields)
            let created = editing == nil
            edit(nil)
            model.refreshAfterWrite(model.reload)
            if created { onCreate?(saved.string("id")) }
        } catch { issue = error.localizedDescription }
    }
}

private struct NoteProposal: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let request: NoteRequest
    @UIState private var result = ""
    private var textID: String { model.prefs.textChoice(for: .note) }
    private var local: Bool { textID.isEmpty && request.action == .summary }
    private var service: String { SpeechCatalog.name(SpeechCatalog.provider(textID)) }
    @UIState private var preview = false
    @UIState private var issue: String?
    @UIState private var pending = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(preview ? tr("Entwurf bearbeiten") : request.action.label, systemImage: request.action.symbol)
                .font(NoteStyle.title).accessibilityAddTraits(.isHeader)
            if preview {
                Text(tr("Prüfe das Ergebnis. Deine ursprüngliche Notiz ist unverändert."))
                    .foregroundStyle(Color.supportingText)
                TextEditor(text: $result)
                    .font(NoteStyle.body).scrollContentBackground(.hidden)
                    .accessibilityLabel(tr("Bearbeitbarer Entwurf"))
                    .padding(9).frame(height: 232)
                    .panelSurface(radius: 12)
            } else {
                Text(
                    tr(
                        "{0} · {1} Zeichen", request.selected ? tr("Nur deine Auswahl") : tr("Ganzer Notiztext"),
                        countText(request.input.count))
                )
                .font(.headline)
                ScrollView {
                    Text(verbatim: request.input)
                        .font(.system(size: 14)).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                }
                .frame(height: 200)
                .panelSurface(radius: 12)
                if local {
                    HelpLine(tr("Auf diesem Mac werden Sätze und mögliche Aufgaben aus dem Text ausgewählt."))
                } else if model.privateMode {
                    HelpLine(tr("Im Privatmodus bleibt die Notiz auf diesem Mac."))
                } else if model.canEditText && !model.isolated {
                    HelpLine(
                        tr(
                            "Nur der angezeigte Text geht an {0} ({1}). Dafür können API-Kosten entstehen.", service,
                            SpeechCatalog.title(textID))
                    )
                } else {
                    HelpLine(
                        tr("Wähle unter „Audio & Sprache“ für Notizen ein Textmodell mit verbundenem Anbieter.")
                    )
                }
            }
            if let issue { Text(issue).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
            HStack(spacing: 10) {
                Button(preview ? tr("Schließen") : tr("Abbrechen")) { if !model.isLocked && !pending { dismiss() } }
                    .keyboardShortcut(.cancelAction).disabled(pending)
                Spacer(minLength: 3)
                if preview {
                    Group {
                        Button(tr("Kopieren")) {
                            guard !model.isLocked, !model.closing else { return }
                            model.copy(result)
                        }
                        Button(tr("Anhängen")) { accept(append: true) }
                        Button(tr("Als neue Notiz")) { accept(append: false) }.buttonStyle(PrimaryButton())
                    }.disabled(result.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                } else if pending {
                    ProgressView().controlSize(.small)
                    Text(local ? tr("Stichpunkte werden erstellt …") : tr("{0} verarbeitet den Text …", service))
                        .foregroundStyle(.secondary)
                } else {
                    Button(local ? tr("Stichpunkte erstellen") : tr("An {0} senden", service), action: submit)
                        .buttonStyle(PrimaryButton()).disabled(!canSubmit)
                }
            }
            .buttonStyle(SecondaryButton())
        }
        .padding(24).frame(width: 530)
        .protectedWhileLocked(model.isLocked)
        .interactiveDismissDisabled(pending || model.isLocked)
    }

    private var canSubmit: Bool {
        (local || (model.canEditText && !model.isolated && !model.privateMode)) && !model.keyBusy
            && !model.transformBusy && !model.isLocked
            && !model.closing && !model.busy
    }

    private func submit() {
        guard canSubmit, !preview, !pending else { return }
        let input = local ? request.input : nil
        let fields = request.payload(model: textID)
        issue = nil
        model.transformBusy = true
        pending = true
        DispatchQueue.global(qos: .userInitiated).async {
            let response = Result {
                if let input {
                    let result = MeetingReport.local(input)
                    guard !result.isEmpty else { throw AppError(tr("Keine Stichpunkte gefunden.")) }
                    return result.text
                }
                guard let value = try Core.call("transform", fields) as? String,
                    !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                else {
                    throw AppError(tr("Der Anbieter hat keinen Text zurückgegeben."))
                }
                return value
            }
            DispatchQueue.main.async {
                model.transformBusy = false
                pending = false
                // A reply arriving during lock stays in the covered sheet until the session resumes.
                guard !model.closing else { return }
                switch response {
                case .success(let text):
                    result = text
                    preview = true
                case .failure(let error):
                    issue =
                        input == nil ? model.failureText(error, fallback: "WL-TEXT-01") : error.localizedDescription
                }
            }
        }
    }

    private func accept(append: Bool) {
        guard !model.isLocked, !model.closing else { return }
        do {
            try model.noteSession.accept(result, for: request, append: append)
            dismiss()
        } catch { issue = error.localizedDescription }
    }
}
