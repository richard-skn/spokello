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
    @UIState private var confirmRevert = false
    @UIState private var request: NoteRequest?
    @FocusState private var titleFocused: Bool

    var body: some View {
        GeometryReader { size in
            HStack(spacing: 0) {
                sidebar
                    .frame(width: min(313, max(218, size.size.width * 0.34)))
                Divider()
                editor.frame(maxWidth: .infinity).background(Color.surface)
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
            if !session.flush() { model.report("Änderungen in Notizen sind noch nicht gesichert.", error: true) }
        }
        .onChange(of: model.noteRequested) { _, _ in handleRequest() }
        .onChange(of: model.noteToOpen) { _, _ in handleRequest() }
        .onChange(of: model.projectsRequested) { _, _ in handleRequest() }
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
                confirmRevert = false
            }
        }
        .alert("Notiz löschen?", isPresented: $confirmDelete) {
            Button("Abbrechen", role: .cancel) {}
            Button("Löschen", role: .destructive) {
                guard !model.isLocked, !model.closing else { return }
                do {
                    let next = items.first { $0.id != session.note?.id }
                    try session.remove()
                    if let next { session.open(next.id) }
                } catch { model.showError(error) }
            }
        } message: {
            Text("Diese Notiz wird dauerhaft entfernt. Andere Notizen bleiben erhalten.")
        }
        .alert("Änderungen verwerfen?", isPresented: $confirmRevert) {
            Button("Abbrechen", role: .cancel) {}
            Button("Verwerfen", role: .destructive) {
                guard !model.isLocked, !model.closing else { return }
                session.revert()
            }
        } message: {
            Text("Alle ungesicherten Änderungen an dieser Notiz gehen verloren.")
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
        guard started, request == nil, !manageProjects else { return false }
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
        var fields: Fields = ["query": query, "oldest": oldest, "limit": 81, "offset": offset]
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
            HStack(spacing: 9) {
                SearchBox(hint: "Notizen suchen", text: $query)
                Button(action: newNote) {
                    Image(systemName: "square.and.pencil").font(.system(size: 16))
                        .frame(width: 26, height: 30)
                }.buttonStyle(.borderless).keyboardShortcut("n")
                    .accessibilityLabel("Neue Notiz").help("Neue Notiz · ⌘N")
            }.padding(.horizontal, 14).padding(.bottom, 9)
            HStack(spacing: 6) {
                Menu {
                    Picker(
                        "Projektfilter",
                        selection: Binding(
                            get: { scope },
                            set: { next in
                                if session.flush() { scope = next }
                            })
                    ) {
                        Text("Alle Notizen").tag(String?.none)
                        Label("Eingang", systemImage: "tray").tag(Optional(""))
                        if !model.projects.isEmpty { Divider() }
                        ForEach(model.projects) { project in Text(project.name).tag(Optional(project.id)) }
                    }.pickerStyle(.inline)
                } label: {
                    Label(filterName, systemImage: "line.3.horizontal.decrease.circle")
                        .font(.system(size: 13, weight: .medium)).lineLimit(1)
                        .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden)
                .accessibilityLabel("Projektfilter").accessibilityValue(filterName)
                .help("Notizen nach Projekt filtern")
                Menu {
                    SortChoices(oldest: $oldest)
                    Divider()
                    Button("Alle Monate") { month = nil }
                    ForEach(months) { item in
                        Button(item.monthLabel) { if session.flush() { month = item.id } }
                    }
                } label: {
                    Image(systemName: "arrow.up.arrow.down").frame(width: 26, height: 28)
                }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                    .accessibilityLabel("Notizen sortieren und Monat wählen").help("Sortierung und Monat")
            }
            .tint(Color.supportingText).padding(.horizontal, 12).padding(.bottom, 9)
            if let month {
                HStack {
                    Text(months.first(where: { $0.id == month })?.monthLabel ?? month)
                    Spacer()
                    Button {
                        self.month = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                    }
                    .buttonStyle(.plain).accessibilityLabel("Monatsfilter entfernen")
                }.font(.callout).padding(.horizontal, 14).padding(.bottom, 7)
            }
            Divider()
            if let listError {
                Text(listError).font(.callout).foregroundStyle(.secondary).padding()
                Button("Erneut versuchen") { refresh() }.padding(.horizontal)
                Spacer()
            } else if items.isEmpty {
                VStack(spacing: 9) {
                    Image(systemName: query.isEmpty ? "tray" : "magnifyingglass").font(.title2)
                    Text(query.isEmpty ? "Keine Notizen" : "Keine Treffer").font(.headline)
                    if !query.isEmpty || scope != nil || month != nil {
                        Button("Alle anzeigen") {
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

    private var filterName: String {
        guard let scope else { return "Alle Notizen" }
        return scope.isEmpty ? "Eingang" : model.project(scope)
    }

    private var noteList: some View {
        let selection = Binding<String?>(
            get: { session.note?.id },
            set: { id in
                if let id, id != session.note?.id { session.open(id) }
            })
        return List(selection: selection) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                if month == nil && (index == 0 || item.monthKey != items[index - 1].monthKey) {
                    Text(item.monthLabel).font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.supportingText).padding(.top, 9)
                        .accessibilityAddTraits(.isHeader).selectionDisabled().listRowSeparator(.hidden)
                }
                VStack(alignment: .leading, spacing: 5) {
                    Text(item.title).font(.system(size: 13.5, weight: .semibold))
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
                .listRowSeparator(.hidden)
            }
            if more {
                Button("Weitere laden") { refresh(extend: true) }.buttonStyle(TextAction())
            }
        }
        .listStyle(.inset).scrollContentBackground(.hidden).tint(Color.whisper)
        .accessibilityLabel("Notizen")
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 14) {
            tools
            VStack(alignment: .leading, spacing: 8) {
                TextField("Titel", text: Binding(get: { session.title }, set: session.setTitle))
                    .textFieldStyle(.plain).font(NoteStyle.title)
                    .accessibilityLabel("Titel der Notiz")
                    .focused($titleFocused)
                    .onSubmit { session.focusText() }
                ZStack(alignment: .topLeading) {
                    if session.text.isEmpty {
                        Text("Schreibe oder diktiere deine Notiz …")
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
                            Button("Erneut sichern") { session.flush() }
                            Button("Verwerfen …") { confirmRevert = true }
                        }
                    } else {
                        Button("Schließen") { session.revert() }
                    }
                }.font(.callout)
            }
            HStack(spacing: 8) {
                Button(action: { session.flush() }) {
                    Label(status, systemImage: session.dirty ? "square.and.arrow.down" : "checkmark.circle")
                }
                .buttonStyle(.plain).keyboardShortcut("s")
                .accessibilityLabel(session.dirty ? "Notiz sichern" : status)
                .help(session.dirty ? "Jetzt sichern" : status)
                Spacer(minLength: 3)
                if session.selection.length > 0 {
                    Text("Auswahl · \(countText(session.passage?.count ?? 0)) Zeichen")
                } else {
                    Text(countText(session.text.count) + " Zeichen")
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
                    .accessibilityHint("Zeigt den ausgewählten Text oder die ganze Notiz zur Prüfung.")
                }
            }
            .buttonStyle(SecondaryButton())
            .frame(maxWidth: 420).frame(maxWidth: .infinity)
            .disabled(!hasPassage || model.transformBusy)
        }.padding(18)
    }

    private var status: String {
        if session.dirty { return "Ungesichert" }
        guard let note = session.note else { return "Autosichern aktiv" }
        return "Gesichert · " + whenText(note.time)
    }

    private var hasPassage: Bool {
        guard let text = session.passage else { return false }
        return !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var tools: some View {
        HStack(spacing: 6) {
            Menu {
                Picker("Projekt", selection: Binding(get: { session.projectID }, set: session.setProject)) {
                    Text("Eingang").tag(String?.none)
                    ForEach(model.projects) { project in Text(project.name).tag(Optional(project.id)) }
                }.pickerStyle(.inline)
                Divider()
                Button("Projekte verwalten …") { if session.flush() { manageProjects = true } }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: session.projectID == nil ? "tray" : "folder")
                    Text(session.projectID == nil ? "Eingang" : model.project(session.projectID)).lineLimit(1)
                }
                .font(.system(size: 13, weight: .medium))
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden)
            .frame(maxWidth: 190, alignment: .leading).help("Projekt der Notiz auswählen")
            Spacer(minLength: 0)
            Button {
                if let text = session.passage { model.copy(text) }
            } label: {
                Image(systemName: "doc.on.doc").frame(width: 28, height: 28)
            }
            .accessibilityLabel("Text kopieren").help("Text oder Auswahl kopieren")
            .disabled(!hasPassage)
            Button {
                confirmDelete = true
            } label: {
                Image(systemName: "trash").frame(width: 28, height: 28)
            }
            .accessibilityLabel("Notiz löschen").help("Notiz löschen")
            .disabled(session.note == nil && !session.dirty)
        }
        .buttonStyle(.borderless).font(.system(size: 14)).tint(Color.supportingText)
    }
}

private struct NoteProjects: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @Binding var scope: String?
    @UIState private var name = ""
    @UIState private var editing: String?
    @UIState private var deleting: LocalItem?
    @UIState private var issue: String?
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            Text("Projekte").font(NoteStyle.title).accessibilityAddTraits(.isHeader)
            HStack {
                TextField(editing == nil ? "Neues Projekt" : "Projektname", text: $name)
                    .textFieldStyle(.roundedBorder).focused($focused).onSubmit(save)
                if editing != nil { Button("Abbrechen") { edit(nil) }.buttonStyle(TextAction()) }
                Button(editing == nil ? "Anlegen" : "Umbenennen", action: save)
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
                    .help("Umbenennen").accessibilityLabel("\(project.name) umbenennen")
                    Button {
                        guard !model.isLocked else { return }
                        deleting = project
                    } label: {
                        Image(systemName: "trash")
                    }
                    .help("Löschen").accessibilityLabel("\(project.name) löschen").disabled(model.busy)
                }.buttonStyle(.borderless).padding(.vertical, 6)
            }
            .scrollContentBackground(.hidden)
            .overlay {
                if model.projects.isEmpty {
                    Text("Mit Projekten kannst du zusammengehörige Notizen gruppieren.")
                        .foregroundStyle(Color.supportingText).padding().multilineTextAlignment(.center)
                }
            }
            .frame(height: 208)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous)).panelSurface(radius: 12)
            HStack {
                Spacer()
                Button("Fertig") { if !model.isLocked { dismiss() } }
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
            "Projekt löschen?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            presenting: deleting
        ) { project in
            Button("Abbrechen", role: .cancel) {}
            Button("Löschen", role: .destructive) {
                guard !model.isLocked, !model.closing else { return }
                guard !model.busy else {
                    issue = "Beende zuerst dein Diktat."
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
                "„\(project.name)“ und alle zugehörigen Projektdaten werden gelöscht. Deine Notizen bleiben im Eingang und deine Diktate im Verlauf."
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
            try Core.call("saveProject", fields)
            edit(nil)
            model.refreshAfterWrite(model.reload)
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
            Label(preview ? "Entwurf bearbeiten" : request.action.label, systemImage: request.action.symbol)
                .font(NoteStyle.title).accessibilityAddTraits(.isHeader)
            if preview {
                Text("Prüfe das Ergebnis. Deine ursprüngliche Notiz ist unverändert.")
                    .foregroundStyle(Color.supportingText)
                TextEditor(text: $result)
                    .font(NoteStyle.body).scrollContentBackground(.hidden)
                    .accessibilityLabel("Bearbeitbarer Entwurf")
                    .padding(9).frame(height: 232)
                    .panelSurface(radius: 12)
            } else {
                Text(
                    "\(request.selected ? "Nur deine Auswahl" : "Ganzer Notiztext") · \(countText(request.input.count)) Zeichen"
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
                    HelpLine("Auf diesem Mac werden Sätze und mögliche Aufgaben aus dem Text ausgewählt.")
                } else if model.privateMode {
                    HelpLine("Im Privatmodus bleibt die Notiz auf diesem Mac.")
                } else if model.canEditText && !model.isolated {
                    HelpLine(
                        "Nur der angezeigte Text geht an \(service) (\(SpeechCatalog.title(textID))). Dafür können API-Kosten entstehen."
                    )
                } else {
                    HelpLine(
                        "Wähle unter „Audio & Sprache“ für Notizen ein Textmodell mit verbundenem Anbieter."
                    )
                }
            }
            if let issue { Text(issue).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
            HStack(spacing: 10) {
                Button(preview ? "Schließen" : "Abbrechen") { if !model.isLocked && !pending { dismiss() } }
                    .keyboardShortcut(.cancelAction).disabled(pending)
                Spacer(minLength: 3)
                if preview {
                    Group {
                        Button("Kopieren") {
                            guard !model.isLocked, !model.closing else { return }
                            model.copy(result)
                        }
                        Button("Anhängen") { accept(append: true) }
                        Button("Als neue Notiz") { accept(append: false) }.buttonStyle(PrimaryButton())
                    }.disabled(result.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                } else if pending {
                    ProgressView().controlSize(.small)
                    Text(local ? "Stichpunkte werden erstellt …" : "\(service) verarbeitet den Text …")
                        .foregroundStyle(.secondary)
                } else {
                    Button(local ? "Stichpunkte erstellen" : "An \(service) senden", action: submit)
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
                    guard !result.isEmpty else { throw AppError("Keine Stichpunkte gefunden.") }
                    return result.text
                }
                guard let value = try Core.call("transform", fields) as? String,
                    !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                else {
                    throw AppError("Der Anbieter hat keinen Text zurückgegeben.")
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
                case .failure(let error): issue = error.localizedDescription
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
