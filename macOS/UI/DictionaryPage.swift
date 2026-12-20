import SwiftUI

struct DictionaryPage: View {
    @EnvironmentObject private var model: AppModel
    @UIState private var editor: KnowledgeDraft?
    @UIState private var managing = false
    @UIState private var transfer: DictionaryTransfer?
    @UIState private var confirmation: KnowledgeAction?
    @UIState private var example = ""
    @UIState private var result: String?
    @UIState private var query = ""

    private var scope: String { model.knowledgeScope }
    private var title: String { scope.isEmpty ? tr("Allgemein") : model.project(scope) }
    private var session: String { model.dictionaryProject ?? "" }
    private var disabled: Bool { model.busy || model.closing || model.isLocked || model.privateMode }

    var body: some View {
        Group {
            if model.privateMode || model.isLocked {
                EmptyMessage(
                    icon: "lock", title: tr("Wörterbuch pausiert"),
                    hint: tr("Im Privatmodus bleiben deine Schreibweisen verborgen."))
            } else {
                VStack(alignment: .leading, spacing: 16) {
                    toolbar
                    scopeBar
                    entries
                    testBox
                }
                .frame(maxWidth: 990)
                .padding(.horizontal, 30).padding(.top, 7).padding(.bottom, 22)
                .frame(maxWidth: .infinity)
            }
        }
        .task(id: query) {
            if !query.isEmpty { try? await Task.sleep(for: .milliseconds(120)) }
            guard !Task.isCancelled, !model.isLocked, !model.privateMode else { return }
            model.knowledgeFilter = query
            model.knowledgeLimit = 100
            reload()
        }
        .onChange(of: scope) { _, _ in
            query = ""
            example = ""
            model.knowledgeFilter = ""
            model.knowledgeLimit = 100
            reload()
        }
        .onChange(of: model.privateMode || model.isLocked) { _, protected in
            if protected {
                editor = nil
                transfer = nil
                confirmation = nil
                managing = false
                example = ""
                result = nil
                query = ""
            } else {
                reload()
            }
        }
        .onDisappear { model.knowledgeFilter = "" }
        .sheet(item: $editor) { draft in
            WordEditor(draft: draft) { project in
                model.knowledgeScope = project
                query = ""
                model.knowledgeFilter = ""
                reload()
            }
        }
        .sheet(isPresented: $managing) {
            NoteProjects(scope: .constant(nil)) { project in
                model.knowledgeScope = project
            }
        }
        .sheet(item: $transfer) { action in
            WordTransfer(action: action, project: scope, name: title) {
                query = ""
                model.knowledgeFilter = ""
                reload()
            }
        }
        .alert(
            confirmation?.title ?? "",
            isPresented: Binding(
                get: { confirmation != nil }, set: { if !$0 { confirmation = nil } }),
            presenting: confirmation
        ) { action in
            Button(tr("Abbrechen"), role: .cancel) {}
            Button(action.button, role: action.destructive ? .destructive : nil) {
                guard !disabled else { return }
                do {
                    try action.apply(to: model)
                    result = nil
                } catch { model.showError(error) }
            }
        } message: { action in
            Text(action.message(for: model))
        }
    }

    private var toolbar: some View {
        HStack(spacing: 10) {
            SearchBox(hint: tr("Begriff oder Ersetzung suchen"), text: $query)
            Button {
                editor = KnowledgeDraft(scope: scope)
            } label: {
                Label(tr("Neuer Begriff"), systemImage: "plus")
            }.buttonStyle(PrimaryButton()).fixedSize().disabled(disabled)
            Menu {
                Button(tr("Wortliste importieren …")) { transfer = .load }
                Button(tr("Für MCP exportieren …")) { transfer = .share }
                Button(tr("MCP einrichten …")) { transfer = .setup }
                Divider()
                Button(tr("Projekte verwalten …")) { managing = true }
            } label: {
                Image(systemName: "ellipsis.circle").font(.system(size: 18)).frame(width: 32, height: 32)
            }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
                .accessibilityLabel(tr("Wortlisten und Projekte")).help(tr("Wortlisten und Projekte"))
                .disabled(disabled)
        }
    }

    private var scopeBar: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                SettingMenu(tr("Wortliste"), title, width: 198) {
                    Picker(tr("Wortliste"), selection: $model.knowledgeScope) {
                        Text(tr("Allgemein")).tag("")
                        ForEach(model.projects) { p in Text(verbatim: p.name).tag(p.id) }
                    }.pickerStyle(.inline).labelsHidden()
                    Divider()
                    Button(tr("Projekte verwalten …")) { managing = true }
                }
                .disabled(disabled)
                Spacer(minLength: 4)
                Text(tr("Wörterbuch anwenden")).font(.system(size: 12.5, weight: .medium))
                    .accessibilityHidden(true)
                Toggle(
                    tr("Wörterbuch anwenden"),
                    isOn: Binding(
                        get: { model.dictionaryEnabled },
                        set: { value in
                            write("setDictionaryEnabled", ["enabled": value])
                            if !model.dictionaryEnabled {
                                model.dictionaryProject = nil
                                model.refreshMenu()
                            }
                        })
                )
                .toggleStyle(WhisperSwitch()).controlSize(.small).labelsHidden().disabled(disabled)
            }
            HStack(spacing: 8) {
                Image(systemName: model.dictionaryEnabled ? "waveform" : "pause.circle").accessibilityHidden(true)
                Text(status).lineLimit(1).truncationMode(.middle).help(status)
                Spacer()
                if session != scope {
                    Button(tr("Für Diktate wählen")) {
                        model.dictionaryProject = scope.isEmpty ? nil : scope
                        model.nextProject = nil
                        model.refreshMenu()
                    }
                    .buttonStyle(TextAction()).fixedSize().disabled(disabled || !model.dictionaryEnabled)
                    .help(tr("Gilt in allen Apps bis zur Sperre oder bis du das Projekt wechselst."))
                }
                Button(tr("Importieren …")) { transfer = .load }.buttonStyle(.link).disabled(disabled)
            }.foregroundStyle(Color.supportingText).font(.system(size: 12))
        }
    }

    private var status: String {
        if !model.dictionaryEnabled { return tr("Wörterbuch pausiert") }
        if let next = model.nextProject { return tr("Nächstes Diktat · {0}", model.project(next)) }
        return session.isEmpty
            ? tr("Beim Diktieren · Allgemein")
            : tr("Bis zur Sperre · Allgemein und {0}", model.project(session))
    }

    @ViewBuilder private var entries: some View {
        if query != model.knowledgeFilter {
            ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if model.knowledge.isEmpty {
            VStack(spacing: 13) {
                EmptyMessage(
                    icon: "character.book.closed",
                    title: query.isEmpty ? tr("Noch keine eigenen Schreibweisen") : tr("Keine Treffer"),
                    hint: query.isEmpty
                        ? tr(
                            "Hinterlege zum Beispiel „Spokelo“ als erkannte Form und „Spokello“ als Schreibweise."
                        )
                        : tr("Versuche eine andere Schreibweise."))
                if query.isEmpty {
                    Button(tr("Beispiel bearbeiten")) {
                        var draft = KnowledgeDraft(scope: scope, suggestion: "Spokello")
                        draft.alias = "Spokelo, Spo kello"
                        editor = draft
                    }.buttonStyle(SecondaryButton()).disabled(disabled)
                }
            }
            .padding(20).frame(maxWidth: .infinity, maxHeight: .infinity).panelSurface()
        } else {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 12) {
                    Text(tr("Erkannte Formen")).frame(maxWidth: .infinity, alignment: .leading)
                    Spacer().frame(width: 17)
                    Text(tr("Schreibweise")).frame(maxWidth: .infinity, alignment: .leading)
                    Spacer().frame(width: 78)
                }.font(.system(size: 12, weight: .medium)).foregroundStyle(Color.supportingText)
                    .padding(.horizontal, 16).padding(.vertical, 11)
                Divider()
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(model.knowledge) { item in
                            wordRow(item)
                            if model.knowledge.last?.id != item.id { FineLine() }
                        }
                        if model.knowledgeHasMore {
                            Button(tr("Mehr laden")) {
                                model.knowledgeLimit += 100
                                reload()
                            }.buttonStyle(TextAction()).padding()
                        }
                    }
                }.id(scope + ":" + model.knowledgeFilter)
            }.panelSurface()
        }
    }

    private func wordRow(_ item: LocalItem) -> some View {
        let term = item.value.string("term")
        let alias = item.value.string("alias")
        let blocked = item.value.flag("blocked")
        let manual = item.value.string("origin") == "manual"
        return HStack(spacing: 12) {
            Button {
                editor = KnowledgeDraft(existing: item)
            } label: {
                HStack(spacing: 12) {
                    Text(verbatim: blocked ? tr("Gesperrt") : alias.isEmpty ? tr("Groß- und Kleinschreibung") : alias)
                        .foregroundStyle(Color.supportingText)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "arrow.right").font(.system(size: 11)).frame(width: 17)
                        .foregroundStyle(.secondary).accessibilityHidden(true)
                    Text(verbatim: term).fontWeight(.semibold)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
                .multilineTextAlignment(.leading).contentShape(Rectangle())
            }.buttonStyle(.plain).disabled(disabled || blocked)
                .accessibilityHint(tr("Begriff bearbeiten"))
            HStack(spacing: 8) {
                if manual && !blocked {
                    Toggle(
                        tr("„{0}“ anwenden", term),
                        isOn: Binding(
                            get: { item.value.flag("enabled") },
                            set: { write("setDictionaryWord", ["id": item.id, "enabled": $0]) })
                    )
                    .toggleStyle(WhisperSwitch()).controlSize(.small).labelsHidden()
                    .disabled(disabled)
                }
                Menu {
                    if !blocked {
                        Button(tr("Bearbeiten …")) { editor = KnowledgeDraft(existing: item) }
                    } else {
                        Button(tr("Freigeben")) { confirmation = .toggle(item) }
                    }
                    Button(tr("Löschen"), role: .destructive) { confirmation = .remove(item) }
                } label: {
                    Image(systemName: "ellipsis").frame(width: 24, height: 24)
                }.menuStyle(.button).menuIndicator(.hidden).buttonStyle(.plain).disabled(disabled)
                    .accessibilityLabel(tr("Aktionen für {0}", term))
            }.frame(width: 78, alignment: .trailing)
        }.padding(.horizontal, 16).padding(.vertical, 12)
    }

    private var testBox: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                TextField(tr("Probesatz ohne Mikrofon"), text: $example)
                    .textFieldStyle(.plain).onSubmit(test)
                    .onChange(of: example) { _, _ in result = nil }
                Button(tr("Testen"), action: test).buttonStyle(TextAction())
                    .disabled(
                        example.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !model.dictionaryEnabled)
            }
            if let result {
                Divider()
                Text(verbatim: result == example ? tr("Keine Änderung") : result).textSelection(.enabled)
                    .font(.system(size: 13, weight: .medium)).lineLimit(4)
                    .foregroundStyle(Color.whisper).help(result)
            }
        }.padding(.horizontal, 14).padding(.vertical, 11).panelSurface()
            .help(tr("Testet die angezeigte Wortliste zusammen mit den allgemeinen Begriffen. Nur auf diesem Gerät."))
    }

    private func test() {
        guard !disabled, model.dictionaryEnabled, !example.isEmpty else { return }
        do {
            result = try Core.object(
                "dictionaryTest",
                ["projectId": scope.isEmpty ? NSNull() as Any : scope, "text": example]
            ).string("text")
        } catch {
            result = nil
            model.showError(error)
        }
    }

    private func write(_ op: String, _ data: Fields) {
        guard !disabled else { return }
        do {
            try Core.call(op, data)
            reload()
        } catch { model.showError(error) }
    }

    private func reload() {
        result = nil
        do { try model.reloadKnowledge() } catch { model.showError(error) }
    }
}

struct WordEditor: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @UIState var draft: KnowledgeDraft
    var saved: (String) -> Void = { _ in }
    @UIState private var error: String?
    @FocusState private var focus: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(draft.existing == nil ? tr("Neuer Begriff") : tr("Begriff bearbeiten"))
                .font(NoteStyle.title).accessibilityAddTraits(.isHeader)
            if !draft.reference.isEmpty {
                ScrollView {
                    Text(verbatim: draft.reference).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }.frame(height: 68)
                    .padding(10).background(Color.quiet, in: RoundedRectangle(cornerRadius: 8))
            }
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 12) {
                GridRow {
                    Text(tr("Schreibweise"))
                    TextField(tr("Zum Beispiel Spokello"), text: $draft.term)
                        .focused($focus).accessibilityLabel(tr("Schreibweise"))
                }
                GridRow {
                    Text(tr("Erkannte Formen"))
                    TextField(tr("Optional, etwa Spokelo, Spo kello"), text: $draft.alias, axis: .vertical)
                        .lineLimit(1...3).accessibilityLabel(tr("Erkannte Formen"))
                }
                GridRow {
                    Text(tr("Wortliste"))
                    Picker(tr("Wortliste"), selection: $draft.project) {
                        Text(tr("Allgemein")).tag("")
                        ForEach(model.projects) { project in Text(verbatim: project.name).tag(project.id) }
                    }.labelsHidden()
                }
                if !draft.detail.isEmpty || draft.existing?.value.string("detail").isEmpty == false {
                    GridRow {
                        Text(tr("Erklärung"))
                        TextField(tr("Nur lokal"), text: $draft.detail)
                    }
                }
            }.textFieldStyle(.roundedBorder)
            Toggle(tr("Beim Diktieren verwenden"), isOn: $draft.enabled).toggleStyle(WhisperSwitch()).controlSize(
                .small)
            HelpLine(
                tr(
                    "Trenne bis zu acht Varianten mit Kommas. Lässt du das Feld leer, ändert sich nur die Groß- und Kleinschreibung."
                ))
            if let error {
                Text(error).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Button(tr("Abbrechen")) { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button(tr("Sichern")) { save() }.keyboardShortcut(.defaultAction)
                    .buttonStyle(PrimaryButton()).disabled(draft.term.isEmpty || model.busy || model.isLocked)
            }
        }
        .padding(24).frame(width: 488).protectedWhileLocked(model.isLocked)
        .onAppear { focus = true }
        .onChange(of: model.privateMode || model.isLocked) { _, value in if value { dismiss() } }
    }

    private func save() {
        guard !model.isLocked, !model.closing, !model.busy, !model.privateMode else { return }
        do {
            try draft.save()
            saved(draft.project)
            dismiss()
        } catch { self.error = error.localizedDescription }
    }
}
