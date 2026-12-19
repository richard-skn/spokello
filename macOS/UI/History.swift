import SwiftUI

struct HistoryView: View {
    @EnvironmentObject private var model: AppModel
    @UIState private var removing: LocalItem?
    @UIState private var resending: LocalItem?
    @UIState private var expanded = Set<String>()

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
            HStack(spacing: 19) {
                PageTitle("Verlauf")
                SearchBox(hint: "Diktate durchsuchen", text: $model.historyFilter).frame(width: 230)
            }
            if model.privateMode || model.settings.int("historyDays") == 0 {
                HelpLine(
                    model.privateMode
                        ? "Im Privatmodus landen keine neuen Diktate im Verlauf."
                        : "Dein Textverlauf ist deaktiviert. Für Tonaufnahmen gelten eigene Einstellungen.",
                    icon: "hand.raised")
            }
            if model.history.isEmpty {
                Spacer()
                if model.historyFilter.isEmpty {
                    EmptyMessage(
                        icon: "clock.arrow.circlepath", title: "Hier findest du deine Diktate",
                        hint:
                            "Nach einem Diktat kannst du den Text hier erneut einfügen, kopieren oder als Notiz sichern."
                    )
                } else {
                    EmptyMessage(
                        icon: "magnifyingglass", title: "Keine Treffer", hint: "Probiere einen kürzeren Suchbegriff.")
                }
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        ForEach(Array(model.history.enumerated()), id: \.element.id) { index, entry in
                            if index == 0
                                || !Calendar.current.isDate(model.history[index - 1].time, inSameDayAs: entry.time)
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
        .frame(maxWidth: 900).padding(.horizontal, 29).padding(.top, 7).frame(maxWidth: .infinity)
        .task(id: model.historyFilter) {
            try? await Task.sleep(for: .milliseconds(150))
            if !Task.isCancelled { reload() }
        }
        .onChange(of: model.isLocked) { _, locked in
            if locked {
                removing = nil
                resending = nil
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
            let extra = !model.prefs.supportsLive && model.textProcessingEnabled && item.value.string("mode") != "raw"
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
                if !app.isEmpty { Text("·  \(app)").foregroundStyle(.secondary).lineLimit(1) }
                Spacer()
                if value.flag("failed") { Text("Fehlgeschlagen").foregroundStyle(.orange) }
                Text(item.time, style: .time).monospacedDigit().foregroundStyle(.secondary)
                Menu {
                    if !item.text.isEmpty {
                        Button("Als Notiz sichern") { save(item) }
                        Button("Ziel zum Einfügen wählen …") {
                            model.queueHistoryDraft(item)
                        }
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
                Text(item.text).font(.system(size: 14)).lineSpacing(3)
                    .lineLimit(details ? nil : 4).fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
            }
            if details {
                if value.string("rawText") != item.text && !value.string("rawText").isEmpty {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("Original").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        Text(value.string("rawText")).textSelection(.enabled).fixedSize(
                            horizontal: false, vertical: true)
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(12)
                        .background(Color.quiet, in: RoundedRectangle(cornerRadius: 9))
                }
                if !item.text.isEmpty && value.string("rawText") == item.text && mode?.mode != "raw" {
                    HelpLine("Der Text entspricht der ursprünglichen Erkennung.", icon: "equal")
                }
                Text(
                    [value.string("model"), item.projectID.map { model.project($0) } ?? "", durationText(seconds)]
                        .filter { !$0.isEmpty }.joined(separator: "  ·  ")
                ).textSelection(.enabled).foregroundStyle(.secondary).font(.callout)
            }
            HStack(spacing: 16) {
                Button {
                    if details { expanded.remove(item.id) } else { expanded.insert(item.id) }
                } label: {
                    Label(details ? "Weniger" : "Details", systemImage: details ? "chevron.up" : "chevron.down")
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
            }.font(.callout).buttonStyle(.borderless)
        }.padding(16)
            .background(Color.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.edge))
    }
}
