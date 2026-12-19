import SwiftUI

struct NotesView: View {
    @EnvironmentObject private var model: AppModel
    var body: some View { NoteBrowser(session: model.noteSession) }
}

private struct NoteBrowser: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var session: NoteSession
    @UIState private var query = ""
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
        VStack(alignment: .leading, spacing: 22) {
            HStack(spacing: 12) {
                PageTitle("Notizen")
                Button(action: newNote) {
                    Label("Neue Notiz", systemImage: "square.and.pencil")
                }
                .buttonStyle(PrimaryButton())
                .keyboardShortcut("n")
                .fixedSize()
            }
            GeometryReader { size in
                HStack(spacing: 0) {
                    sidebar.frame(width: min(275, max(198, size.size.width * 0.31)))
                    Divider()
                    editor.frame(maxWidth: .infinity)
                }
                .background(Color.surface)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.edge))
            }
        }
        .padding(.horizontal, 28).padding(.top, 7).padding(.bottom, 28)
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
        .onChange(of: scope) { _, next in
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
        if !extend, query.isEmpty, scope == nil, model.noteFilter.isEmpty {
            items = rows ?? model.notes
            more = model.notesHaveMore
            listError = nil
            return
        }
        let offset = extend ? items.count : 0
        var fields: Fields = ["query": query, "limit": 81, "offset": offset]
        if let scope { fields["projectId"] = scope.isEmpty ? NSNull() as Any : scope }
        do {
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
            SearchBox(hint: "Notizen suchen", text: $query)
                .padding(.horizontal, 12).padding(.top, 14).padding(.bottom, 9)
            HStack(spacing: 9) {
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
                }
                .labelsHidden().pickerStyle(.menu).lineLimit(1).frame(maxWidth: .infinity)
                Button {
                    if session.flush() { manageProjects = true }
                } label: {
                    Image(systemName: "folder.badge.gearshape")
                }
                .buttonStyle(.borderless).accessibilityLabel("Projekte verwalten")
                .help("Projekte verwalten")
            }
            .padding(.horizontal, 13).padding(.bottom, 12)
            Divider()
            if let listError {
                Text(listError).font(.callout).foregroundStyle(.secondary).padding()
                Button("Erneut versuchen") { refresh() }.padding(.horizontal)
                Spacer()
            } else if items.isEmpty {
                VStack(spacing: 9) {
                    Image(systemName: query.isEmpty ? "tray" : "magnifyingglass").font(.title2)
                    Text(query.isEmpty ? "Keine Notizen" : "Keine Treffer").font(.headline)
                    if !query.isEmpty || scope != nil {
                        Button("Alle anzeigen") {
                            query = ""
                            scope = nil
                        }.buttonStyle(.link)
                    } else {
                        Text("Deine erste Notiz erscheint hier, sobald du schreibst.")
                            .font(.callout).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .foregroundStyle(.secondary).multilineTextAlignment(.center)
                .padding(16).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                noteList
            }
        }
        .frame(maxHeight: .infinity)
        .background(Color.primary.opacity(0.017))
    }

    private var noteList: some View {
        let selection = Binding<String?>(
            get: { session.note?.id },
            set: { id in
                if let id, id != session.note?.id { session.open(id) }
            })
        return List(selection: selection) {
            ForEach(items) { item in
                VStack(alignment: .leading, spacing: 5) {
                    Text(item.title).font(.system(size: 13.5, weight: .semibold))
                    HStack(spacing: 5) {
                        Text(whenText(item.time))
                        if let id = item.projectID, scope == nil {
                            Text("·")
                            Text(model.project(id))
                        }
                    }.font(.system(size: 11.5)).foregroundStyle(.secondary)
                    if !item.text.isEmpty && item.text != item.title {
                        Text(item.text.prefix(180)).font(.callout).foregroundStyle(.secondary)
                    }
                }
                .lineLimit(1).padding(.vertical, 6).frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle()).tag(item.id)
            }
            if more {
                Button("Weitere laden") { refresh(extend: true) }.buttonStyle(.link)
            }
        }
        .listStyle(.inset).scrollContentBackground(.hidden)
        .accessibilityLabel("Notizen")
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 14) {
            tools
            VStack(alignment: .leading, spacing: 8) {
                TextField("Titel", text: Binding(get: { session.title }, set: session.setTitle))
                    .textFieldStyle(.plain).font(.system(size: 22, weight: .semibold))
                    .accessibilityLabel("Titel der Notiz")
                    .focused($titleFocused)
                    .onSubmit { session.focusText() }
                ZStack(alignment: .topLeading) {
                    if session.text.isEmpty {
                        Text("Schreibe oder diktiere deine Notiz …")
                            .foregroundStyle(.tertiary).font(.system(size: 15))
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
            .font(.system(size: 11.5)).foregroundStyle(.secondary).lineLimit(1)
            Divider()
            HStack(spacing: 9) {
                ForEach([NoteAction.summary, .prompt], id: \.rawValue) { action in
                    Button {
                        request = session.prepare(action)
                    } label: {
                        Label(action.label + " …", systemImage: action.symbol)
                    }
                }
            }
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
        HStack(spacing: 16) {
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
                    Image(systemName: "chevron.down").font(.system(size: 9, weight: .medium))
                }
                .font(.system(size: 13, weight: .medium))
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden)
            .frame(maxWidth: 190, alignment: .leading).help("Projekt der Notiz auswählen")
            Spacer(minLength: 0)
            Button {
                if let text = session.passage { model.copy(text) }
            } label: {
                Image(systemName: "doc.on.doc")
            }
            .accessibilityLabel("Text kopieren").help("Text oder Auswahl kopieren")
            .disabled(!hasPassage)
            Button {
                if let text = session.passage {
                    model.queueDraft(text, allowsNote: false, project: session.projectID)
                }
            } label: {
                Image(systemName: "text.cursor")
            }
            .accessibilityLabel("Zielfeld auswählen").help("Text oder Auswahl in ein Feld einfügen")
            .disabled(!hasPassage || model.busy)
            Button {
                confirmDelete = true
            } label: {
                Image(systemName: "trash")
            }
            .accessibilityLabel("Notiz löschen").help("Notiz löschen")
            .disabled(session.note == nil && !session.dirty)
        }
        .buttonStyle(.borderless).font(.system(size: 14))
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
            Text("Projekte").font(.title2.bold())
            HStack {
                TextField(editing == nil ? "Neues Projekt" : "Projektname", text: $name)
                    .textFieldStyle(.roundedBorder).focused($focused).onSubmit(save)
                if editing != nil { Button("Abbrechen") { edit(nil) } }
                Button(editing == nil ? "Anlegen" : "Umbenennen", action: save)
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
            .overlay {
                if model.projects.isEmpty {
                    Text("Projekte ordnen Notizen und Wörterbuchbegriffe.")
                        .foregroundStyle(.secondary).padding().multilineTextAlignment(.center)
                }
            }
            .frame(height: 208).cornerRadius(8)
            HStack {
                Spacer()
                Button("Fertig") { if !model.isLocked { dismiss() } }.keyboardShortcut(.cancelAction)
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
                "„\(project.name)“ und das zugehörige Wissen samt Sperren werden gelöscht. Notizen und Verlauf bleiben ohne Projekt erhalten."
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
    @UIState private var preview = false
    @UIState private var issue: String?
    @UIState private var pending = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(preview ? "Entwurf bearbeiten" : request.action.label, systemImage: request.action.symbol)
                .font(.title2.bold())
            if preview {
                Text("Prüfe das Ergebnis. Deine ursprüngliche Notiz ist unverändert.")
                    .foregroundStyle(.secondary)
                TextEditor(text: $result)
                    .font(.system(size: 14))
                    .accessibilityLabel("Bearbeitbarer Entwurf")
                    .padding(9).frame(height: 232)
                    .background(Color.surface, in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.edge))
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
                .background(Color.surface, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.edge))
                if model.keyPresent && !model.isolated {
                    HelpLine(
                        "Nur der angezeigte Text geht an OpenAI (\(model.prefs.textModel)). Dafür können API-Kosten entstehen."
                    )
                } else {
                    HelpLine(
                        "Für die Textbearbeitung brauchst du einen OpenAI-Schlüssel. Du kannst ihn unter „OpenAI“ hinterlegen."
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
                        Button("Als neue Notiz") { accept(append: false) }.buttonStyle(.borderedProminent)
                    }.disabled(result.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                } else if pending {
                    ProgressView().controlSize(.small)
                    Text("OpenAI verarbeitet den Text …").foregroundStyle(.secondary)
                } else {
                    Button("An OpenAI senden", action: submit)
                        .buttonStyle(.borderedProminent).disabled(!canSubmit)
                }
            }
        }
        .padding(24).frame(width: 530)
        .protectedWhileLocked(model.isLocked)
        .interactiveDismissDisabled(pending || model.isLocked)
    }

    private var canSubmit: Bool {
        model.keyPresent && !model.isolated && !model.keyBusy && !model.transformBusy && !model.isLocked
            && !model.closing && !model.busy
    }

    private func submit() {
        guard canSubmit, !preview, !pending else { return }
        let fields = request.payload(model: model.prefs.textModel)
        issue = nil
        model.transformBusy = true
        pending = true
        DispatchQueue.global(qos: .userInitiated).async {
            let response = Result {
                guard let value = try Core.call("transform", fields) as? String,
                    !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                else {
                    throw AppError("OpenAI hat keinen Text zurückgegeben.")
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
