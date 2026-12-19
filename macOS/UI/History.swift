import SwiftUI

struct HistoryView: View {
    @EnvironmentObject private var model: AppModel
    @UIState private var removing: LocalItem?
    @UIState private var resending: LocalItem?
    @UIState private var editing: LocalItem?
    @UIState private var topID: String?
    @UIState private var jumpOffset = 0
    @UIState private var expanded = Set<String>()

    private var query: String { model.historyFilter.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func title(_ date: Date) -> String {
        if Calendar.current.isDateInToday(date) { return "Heute" }
        if Calendar.current.isDateInYesterday(date) { return "Gestern" }
        return date.formatted(.dateTime.day().month(.wide).year().locale(Locale(identifier: "de_DE")))
    }
    private func reload(more: Bool = false, offset: Int = 0) {
        if !more {
            jumpOffset = offset
            topID = nil
        }
        do {
            try model.showHistory(offset: offset, more: more)
            expanded.formIntersection(model.history.map(\.id))
        } catch {
            model.showError(error)
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 10) {
                SearchBox(hint: "Diktat oder App suchen", text: $model.historyFilter)
                    .help("⌘F · Suche auch im Original und im App-Namen.")
                if model.historySearchPending {
                    ProgressView().controlSize(.small).accessibilityLabel("Suche läuft")
                }
                Menu {
                    SortChoices(oldest: $model.historyOldest)
                } label: {
                    Label(
                        model.historyOldest ? "Älteste zuerst" : "Neueste zuerst", systemImage: "arrow.up.arrow.down")
                }.menuStyle(.borderlessButton).fixedSize().accessibilityLabel("Verlauf sortieren")
                Toggle(isOn: $model.historyArchived) {
                    Label(
                        model.historyArchived ? "Im Archiv" : "Archiv",
                        systemImage: model.historyArchived ? "archivebox.fill" : "archivebox")
                }
                .toggleStyle(.button).buttonStyle(TextAction())
                .help(model.historyArchived ? "Zurück zum Verlauf" : "Archiv anzeigen")
            }
            if model.privateMode || model.settings.int("historyDays") == 0 {
                HelpLine(model.privateMode ? "Privatmodus aktiv" : "Textverlauf deaktiviert", icon: "hand.raised")
            }
            if model.historySearchPending {
                Spacer()
            } else if model.history.isEmpty {
                Spacer()
                EmptyMessage(
                    icon: query.isEmpty
                        ? (model.historyArchived ? "archivebox" : "clock.arrow.circlepath") : "magnifyingglass",
                    title: query.isEmpty
                        ? (model.historyArchived ? "Archiv leer" : "Noch keine Diktate") : "Keine Treffer", hint: "")
                Spacer()
            } else {
                HStack(alignment: .top, spacing: 9) {
                    entries
                    if model.historyMonths.count > 1 {
                        monthRail
                    }
                }
            }
        }
        .frame(maxWidth: 930).padding(.horizontal, 30).padding(.top, 7).frame(maxWidth: .infinity)
        .onChange(of: model.historyArchived) { _, _ in reload() }
        .onChange(of: model.historyOldest) { _, _ in reload() }
        .sheet(item: $model.retryResult) { item in
            VStack(alignment: .leading, spacing: 14) {
                Text("Erneute Transkription").font(.headline)
                if !item.warning.isEmpty { HelpLine(item.warning, icon: "exclamationmark.triangle") }
                ScrollView {
                    Text(verbatim: item.text).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                }
                HStack {
                    Button("Schließen") { model.retryResult = nil }.keyboardShortcut(.cancelAction)
                    Spacer()
                    Button("Kopieren") { model.copy(item.text) }.buttonStyle(PrimaryButton())
                }
            }.padding(22).frame(width: 490, height: 360).protectedWhileLocked(model.isLocked)
        }
        .sheet(item: $editing) { entry in
            HistoryEditor(item: entry)
                .protectedWhileLocked(model.isLocked)
                .interactiveDismissDisabled()
        }
        .task(id: model.historyFilter) {
            if model.historySearchPending && !query.isEmpty { try? await Task.sleep(for: .milliseconds(120)) }
            guard !Task.isCancelled, !model.isLocked else { return }
            expanded.removeAll()
            reload()
        }
        .onChange(of: model.isLocked) { _, locked in
            if locked {
                removing = nil
                resending = nil
                editing = nil
            } else if model.historySearchPending {
                reload()
            }
        }
        .alert(
            "Diktat löschen?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
            presenting: removing
        ) { item in
            Button("Abbrechen", role: .cancel) {}
            Button("Nur Diktat löschen", role: .destructive) { remove(item, forget: false) }
            Button("Auch Lernbelege löschen", role: .destructive) { remove(item, forget: true) }
        } message: { _ in
            Text(
                "Text und Ton werden gelöscht. Unabhängig gesicherte Notizen und die Statistik bleiben erhalten. Du kannst zusätzlich die Lernbelege dieses Diktats entfernen."
            )
        }
        .alert(
            model.prefs.isLocal
                ? "Ton auf diesem Mac erneut erkennen?" : "Ton erneut an \(model.prefs.providerName) senden?",
            isPresented: Binding(get: { resending != nil }, set: { if !$0 { resending = nil } }),
            presenting: resending
        ) { item in
            Button("Abbrechen", role: .cancel) {}
            Button("Erneut transkribieren") { model.retryAudio(item) }
        } message: { item in
            let extra = model.correctDictations && item.value.string("mode") != "raw"
            if model.prefs.isLocal {
                Text("Die Verarbeitung läuft ohne API auf diesem Mac. Du kannst das Ergebnis anschließend kopieren.")
            } else {
                Text(
                    "Die erneute Verarbeitung mit \(SpeechCatalog.title(model.prefs.batchModel)) kann Kosten verursachen. "
                        + (extra
                            ? "Das Transkript geht zur kostenpflichtigen Textbearbeitung an \(SpeechCatalog.name(SpeechCatalog.provider(model.prefs.textChoice(for:.dictation)))). "
                            : "")
                        + "Es wird kein Chatkontext verwendet. Du kannst das Ergebnis anschließend kopieren.")
            }
        }
    }

    private var entries: some View {
        let rows = model.history
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                if model.historyOffset > 0 {
                    Button("Vorherige Einträge") {
                        reload(offset: max(0, model.historyOffset - AppModel.historyPageSize))
                    }
                    .buttonStyle(TextAction())
                }
                ForEach(Array(rows.enumerated()), id: \.element.id) { index, item in
                    VStack(alignment: .leading, spacing: 9) {
                        let favorite = item.value.flag("favorite")
                        if index == 0 || favorite != rows[index - 1].value.flag("favorite")
                            || (!favorite && !Calendar.current.isDate(rows[index - 1].time, inSameDayAs: item.time))
                        {
                            Text(favorite ? "Favoriten" : title(item.time))
                                .font(.system(size: 14, weight: .semibold))
                                .accessibilityAddTraits(.isHeader).padding(.top, index == 0 ? 0 : 10)
                        }
                        row(item)
                    }.id(item.id)
                }
                if model.historyHasMore {
                    Button("Weitere Diktate laden") { reload(more: true) }
                        .buttonStyle(TextAction()).padding(.vertical, 8)
                        .onAppear { if model.historyHasMore && !model.historySearchPending { reload(more: true) } }
                }
            }.scrollTargetLayout().padding(.horizontal, 3).padding(.bottom, 25)
        }
        .scrollPosition(id: $topID, anchor: .top)
        .id("\(jumpOffset)-\(model.historyArchived)-\(model.historyOldest)-\(query)")

    }

    private var monthRail: some View {
        let months = model.historyMonths
        let visible = model.history.first { $0.id == topID } ?? model.history.first
        let current = visible.map { $0.value.flag("favorite") ? "favorites" : $0.monthKey }
        return ScrollViewReader { proxy in
            ScrollView(showsIndicators: false) {
                LazyVStack(spacing: 3) {
                    ForEach(Array(months.enumerated()), id: \.element.id) { index, month in
                        let pinned = month.id == "favorites"
                        let year = Calendar.current.component(.year, from: month.time)
                        let previous = index > 0 ? months[index - 1] : nil
                        if !pinned
                            && (previous?.id == "favorites"
                                || previous.map({ Calendar.current.component(.year, from: $0.time) }) != year)
                        {
                            Text(String(year)).font(.caption.bold()).foregroundStyle(Color.supportingText)
                                .padding(.top, 5)
                        }
                        Button {
                            let offset = months.prefix(index).reduce(0) { $0 + $1.value.int("count") }
                            if offset == model.historyOffset {
                                topID = model.history.first?.id
                            } else {
                                reload(offset: offset)
                            }
                        } label: {
                            HStack(spacing: 5) {
                                Capsule().fill(current == month.id ? Color.whisper : Color.edge)
                                    .frame(width: 3, height: 16)
                                if pinned {
                                    Image(systemName: "star.fill")
                                } else {
                                    Text(
                                        month.time.formatted(
                                            .dateTime.month(.abbreviated).locale(Locale(identifier: "de_DE"))))
                                }
                            }
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(current == month.id ? Color.whisper : Color.supportingText)
                            .frame(width: 50, height: 25, alignment: .leading)
                            .background(
                                current == month.id ? Color.quiet : .clear, in: RoundedRectangle(cornerRadius: 6)
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).id(month.id)
                        .accessibilityLabel(pinned ? "Favoriten" : month.monthLabel)
                        .accessibilityAddTraits(current == month.id ? .isSelected : [])
                        .help(pinned ? "Favoriten" : month.monthLabel)
                    }
                }
            }.frame(width: 50)
                .onChange(of: current) { _, id in if let id { proxy.scrollTo(id, anchor: .center) } }
        }
    }

    private func mark(_ item: LocalItem, _ field: String) {
        let enabled = !item.value.flag(field)
        if field == "favorite" && enabled { model.historyOffset = 0 }
        _ = model.change("markHistory", ["id": item.id, "field": field, "enabled": enabled])
    }

    private func remove(_ item: LocalItem, forget: Bool) {
        guard !model.busy else { return }
        model.stopPlayback()
        if forget { model.observing?.stopObserving() }
        if model.change("deleteHistory", ["id": item.id, "forget": forget]) {
            expanded.remove(item.id)
            for draft in model.pending where draft.recordID == item.id { model.forgetDraft(draft.id) }
        }
    }

    private func save(_ item: LocalItem) {
        var values: Fields = ["origin": "dictation", "text": item.text, "sourceId": item.id]
        if let project = item.projectID { values["projectId"] = project }
        do {
            let saved = try Core.object("saveNote", values)
            model.refresh()
            model.noteToOpen = saved.string("id")
            model.navigate(.notes)
        } catch { model.showError(error) }
    }

    private func row(_ item: LocalItem) -> some View {
        let value = item.value
        let details = expanded.contains(item.id)
        let app = value.string("sourceApp")
        let mode = model.prefs.key(for: value.string("mode"))
        let seconds = Int((Double(value.int("durationMs")) / 1000).rounded())
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 9) {
                Image(systemName: mode?.icon ?? "waveform").foregroundStyle(Color.whisper)
                Text(mode?.name ?? "Diktat").fontWeight(.medium)
                if !app.isEmpty {
                    (Text("·  ") + Text(HistoryMatch.preview(app, query: query, expanded: true)))
                        .foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                if value.flag("failed") { Text("Fehlgeschlagen").foregroundStyle(.orange) }
                if value.flag("favorite") {
                    Text(whenText(item.time)).foregroundStyle(Color.supportingText)
                } else {
                    Text(item.time, style: .time).monospacedDigit().foregroundStyle(.secondary)
                }
                Button {
                    mark(item, "favorite")
                } label: {
                    Image(systemName: value.flag("favorite") ? "star.fill" : "star").frame(width: 24, height: 24)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(value.flag("favorite") ? "Aus Favoriten entfernen" : "Favorisieren")
                .help(value.flag("favorite") ? "Aus Favoriten entfernen" : "Favorisieren")
                Menu {
                    Button(value.flag("archived") ? "Zurück in den Verlauf" : "Archivieren") {
                        mark(item, "archived")
                    }
                    if value.flag("hasAudio") { Button("Erneut transkribieren …") { resending = item } }
                    Divider()
                    Button("Diktat löschen …", role: .destructive) { removing = item }
                } label: {
                    Image(systemName: "ellipsis").frame(width: 23, height: 19)
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).frame(width: 23).accessibilityLabel(
                    "Weitere Aktionen"
                )
                .disabled(model.busy)
            }.font(.system(size: 12))
            if item.text.isEmpty {
                Text(value.flag("failed") ? "Es liegt kein fertiges Transkript vor." : "Kein Text gespeichert.")
                    .foregroundStyle(.secondary)
            } else {
                let preview = HistoryMatch.preview(
                    item.text, query: query, expanded: details, matchedElsewhere: [app])
                if details {
                    Text(preview).font(.system(size: 14)).lineSpacing(3).textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    Button {
                        expanded.insert(item.id)
                    } label: {
                        Text(preview).font(.system(size: 14)).lineSpacing(3).lineLimit(3)
                            .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityHint("Vollständiges Diktat anzeigen")
                }
            }
            let original = value.string("rawText")
            let originalMatch = !query.isEmpty && value.flag("matchedOriginal")
            if original != item.text && !original.isEmpty && (details || originalMatch) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(originalMatch ? "Treffer im Original" : "Original")
                        .font(.caption.weight(.semibold)).foregroundStyle(Color.supportingText)
                    Text(
                        HistoryMatch.preview(
                            original, query: query, expanded: details, matchedElsewhere: [item.text, app])
                    )
                    .lineLimit(details ? nil : 3).textSelection(.enabled).fixedSize(
                        horizontal: false, vertical: true)
                }.frame(maxWidth: .infinity, alignment: .leading).padding(12)
                    .background(Color.quiet, in: RoundedRectangle(cornerRadius: 9))
            }
            if details {
                if !item.text.isEmpty && value.string("rawText") == item.text && mode?.mode != "raw" {
                    HelpLine("Der Text entspricht der ursprünglichen Erkennung.", icon: "equal")
                }
                Text(
                    [value.string("model"), item.projectID.map { model.project($0) } ?? "", durationText(seconds)]
                        .filter { !$0.isEmpty }.joined(separator: "  ·  ")
                ).textSelection(.enabled).foregroundStyle(.secondary).font(.callout)
            }
            HStack(spacing: 9) {
                Button(details ? "Weniger" : "Details") {
                    if details { expanded.remove(item.id) } else { expanded.insert(item.id) }
                }
                Spacer()
                if value.flag("hasAudio") {
                    Button {
                        model.play(item)
                    } label: {
                        Label(
                            model.playingID == item.id ? "Beenden" : "Anhören",
                            systemImage: model.playingID == item.id ? "stop.fill" : "play.fill")
                    }.disabled(model.busy)
                    if value.flag("failed") {
                        Button("Erneut transkribieren …") { resending = item }.disabled(model.busy)
                    }
                }
                if !item.text.isEmpty {
                    Button {
                        editing = item
                    } label: {
                        Image(systemName: "pencil").frame(width: 14)
                    }.accessibilityLabel("Diktat bearbeiten").help("Bearbeiten").disabled(model.busy)
                    Button {
                        save(item)
                    } label: {
                        Image(systemName: "note.text.badge.plus").frame(width: 14)
                    }.accessibilityLabel("Als Notiz sichern").help("Als Notiz sichern").disabled(model.busy)
                    Button {
                        model.copy(item.text)
                    } label: {
                        Label("Kopieren", systemImage: "doc.on.doc")
                    }
                }
            }.buttonStyle(TextAction())
        }.padding(16).panelSurface()
    }
}

private struct HistoryEditor: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let item: LocalItem
    @UIState private var text: String
    @UIState private var error = ""

    init(item: LocalItem) {
        self.item = item
        _text = UIState(wrappedValue: item.text)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Diktat bearbeiten").font(.title2.bold())
            TextEditor(text: $text).font(NoteStyle.body).scrollContentBackground(.hidden)
                .padding(10).panelSurface().frame(height: 220).accessibilityLabel("Diktat")
            if !error.isEmpty { Text(error).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
            HStack {
                Button("Kopieren") { model.copy(text) }.disabled(text.isEmpty)
                Spacer()
                Button("Abbrechen") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Sichern") {
                    guard !model.isLocked, !model.closing, !model.busy else { return }
                    do {
                        try Core.call("editHistory", ["id": item.id, "previous": item.text, "text": text])
                        model.refreshAfterWrite(model.reload)
                        dismiss()
                    } catch { self.error = error.localizedDescription }
                }.keyboardShortcut(.defaultAction)
                    .disabled(model.busy || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }.padding(22).frame(width: 525)
    }
}
