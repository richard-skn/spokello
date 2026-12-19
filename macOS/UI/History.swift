import SwiftUI

struct HistoryView: View {
    @EnvironmentObject private var model: AppModel
    @UIState private var removing: LocalItem?
    @UIState private var resending: LocalItem?
    @UIState private var expanded = Set<String>()

    private var query: String { model.historyFilter.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func title(_ date: Date) -> String {
        if Calendar.current.isDateInToday(date) { return "Heute" }
        if Calendar.current.isDateInYesterday(date) { return "Gestern" }
        return date.formatted(.dateTime.day().month(.wide).year().locale(Locale(identifier: "de_DE")))
    }
    private func reload(more: Bool = false) {
        model.historyLimit = more ? model.historyLimit + 75 : 75
        do { try model.reloadHistory() } catch { model.showError(error) }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 14) {
                PageTitle("Verlauf")
                if model.historySearchPending {
                    ProgressView().controlSize(.small).accessibilityLabel("Diktate werden durchsucht")
                } else if !query.isEmpty {
                    Text("\(model.history.count)\(model.historyHasMore ? "+" : "") Treffer")
                        .monospacedDigit().foregroundStyle(Color.supportingText).fixedSize()
                }
                SearchBox(hint: "Diktat oder App suchen", text: $model.historyFilter)
                    .frame(width: 280)
                    .help("⌘F · Kombiniere Begriffe aus dem Diktat, dem Original und dem App-Namen.")
            }
            if model.privateMode || model.settings.int("historyDays") == 0 {
                HelpLine(
                    model.privateMode
                        ? "Im Privatmodus landen keine neuen Diktate im Verlauf."
                        : "Dein Textverlauf ist deaktiviert. Für Tonaufnahmen gelten eigene Einstellungen.",
                    icon: "hand.raised")
            }
            if model.historySearchPending {
                Spacer()
            } else if model.history.isEmpty {
                Spacer()
                if query.isEmpty {
                    EmptyMessage(
                        icon: "clock.arrow.circlepath", title: "Hier findest du deine Diktate",
                        hint:
                            "Nach einem Diktat kannst du den Text hier erneut einfügen, kopieren oder als Notiz sichern."
                    )
                } else {
                    EmptyMessage(
                        icon: "magnifyingglass", title: "Keine Treffer",
                        hint: "Probiere weniger Begriffe oder suche nach dem Namen der App.")
                }
                Spacer()
            } else {
                let rows = model.history
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        ForEach(Array(rows.enumerated()), id: \.element.id) { index, entry in
                            if index == 0
                                || !Calendar.current.isDate(rows[index - 1].time, inSameDayAs: entry.time)
                            {
                                Text(title(entry.time)).font(.system(size: 14, weight: .semibold))
                                    .accessibilityAddTraits(.isHeader).padding(.top, index == 0 ? 0 : 13)
                            }
                            row(entry)
                        }
                        if model.historyHasMore {
                            Button("Weitere Diktate laden") { reload(more: true) }.padding(.vertical, 8)
                        }
                    }.padding(.horizontal, 1).padding(.vertical, 2).padding(.bottom, 25)
                }
            }
        }
        .frame(maxWidth: 930).padding(.horizontal, 30).padding(.top, 7).frame(maxWidth: .infinity)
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
                Text("Die Verarbeitung läuft ohne API auf diesem Mac. Du entscheidest danach über das Ziel.")
            } else {
                Text(
                    "Die erneute Verarbeitung mit \(SpeechCatalog.title(model.prefs.batchModel)) kann Kosten verursachen. "
                        + (extra ? "Das Transkript geht zur kostenpflichtigen Textbearbeitung an OpenAI. " : "")
                        + "Es wird kein Chatkontext verwendet. Du entscheidest danach über das Ziel.")
            }
        }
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
                Text(item.time, style: .time).monospacedDigit().foregroundStyle(.secondary)
                Menu {
                    if !item.text.isEmpty {
                        Button("Als Notiz sichern") { save(item) }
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
                Text(HistoryMatch.preview(item.text, query: query, expanded: details, matchedElsewhere: [app]))
                    .font(.system(size: 14)).lineSpacing(3)
                    .lineLimit(details ? nil : 4).fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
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
                        model.copy(item.text)
                    } label: {
                        Label("Kopieren", systemImage: "doc.on.doc")
                    }
                    Button {
                        model.queueHistoryDraft(item)
                    } label: {
                        Label("Einfügen …", systemImage: "text.cursor")
                    }.disabled(model.busy)
                }
            }.buttonStyle(TextAction())
        }.padding(16).panelSurface()
    }
}
