import SwiftUI

struct HistoryView: View {
    @EnvironmentObject private var model: AppModel
    @UIState private var removing: LocalItem?
    @UIState private var resending: LocalItem?
    @UIState private var editing: LocalItem?
    @UIState private var word: KnowledgeDraft?
    @UIState private var showDelivery = false
    @UIState private var topID: String?
    @UIState private var jumpOffset = 0
    @UIState private var expanded = Set<String>()

    private var query: String { model.historyFilter.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func title(_ date: Date) -> String {
        if Calendar.current.isDateInToday(date) { return tr("Heute") }
        if Calendar.current.isDateInYesterday(date) { return tr("Gestern") }
        return date.formatted(.dateTime.day().month(.wide).year().locale(AppLanguage.locale))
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
                SearchBox(hint: tr("Diktat oder App suchen"), text: $model.historyFilter)
                    .help(tr("⌘F · Suche auch im Original und im App-Namen."))
                if model.historySearchPending {
                    ProgressView().controlSize(.small).accessibilityLabel(tr("Suche läuft"))
                }
                Menu {
                    SortChoices(oldest: $model.historyOldest)
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "arrow.up.arrow.down").accessibilityHidden(true)
                        Text(model.historyOldest ? tr("Älteste zuerst") : tr("Neueste zuerst"))
                        Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold))
                            .accessibilityHidden(true)
                    }
                    .font(.system(size: 12.5, weight: .medium))
                    .padding(.horizontal, 11).frame(height: 33)
                    .background(Color.quiet, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .contentShape(Rectangle())
                }
                .menuStyle(.button).menuIndicator(.hidden).buttonStyle(.plain).fixedSize()
                .accessibilityLabel(tr("Verlauf sortieren"))
                .accessibilityValue(model.historyOldest ? tr("Älteste zuerst") : tr("Neueste zuerst"))
                Toggle(isOn: $model.historyArchived) {
                    Label(tr("Archiv"), systemImage: model.historyArchived ? "archivebox.fill" : "archivebox")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(model.historyArchived ? Color.whisper : Color.primary)
                        .padding(.horizontal, 10).frame(minWidth: 94, minHeight: 33)
                        .background(
                            model.historyArchived ? Color.selectedRow : Color.quiet,
                            in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                        ).contentShape(Rectangle())
                }
                .toggleStyle(.button).buttonStyle(.plain).fixedSize()
                .help(model.historyArchived ? tr("Zurück zum Verlauf") : tr("Archiv anzeigen"))
                if !model.privateMode, model.settings.flag("stats"), model.settings.int("historyDays") != 0 {
                    Button { showDelivery = true } label: {
                        Image(systemName: "chart.bar").frame(width: 33, height: 33)
                            .background(Color.quiet, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityLabel(tr("Einfügen nach App")).help(tr("Einfügen nach App"))
                }
            }
            if let app = model.historyAssistant {
                HStack {
                    Label(tr("Bestätigte Übergaben") + " · " + app, systemImage: "checkmark.circle")
                        .font(.callout)
                    Spacer()
                    Button(tr("Alle Diktate")) { model.historyAssistant = nil }.buttonStyle(TextAction())
                }
            }
            if model.privateMode || model.settings.int("historyDays") == 0 {
                HelpLine(
                    model.privateMode ? tr("Privatmodus aktiv") : tr("Textverlauf deaktiviert"), icon: "hand.raised")
            }
            if model.historySearchPending {
                Spacer()
            } else if model.history.isEmpty {
                Spacer()
                EmptyMessage(
                    icon: query.isEmpty
                        ? (model.historyArchived ? "archivebox" : "clock.arrow.circlepath") : "magnifyingglass",
                    title: query.isEmpty && model.historyAssistant == nil
                        ? (model.historyArchived ? tr("Archiv leer") : tr("Noch keine Diktate"))
                        : tr("Keine Treffer"), hint: "")
                Spacer()
            } else {
                GeometryReader { area in
                    HStack(alignment: .top, spacing: 12) {
                        entries
                        if model.historyMonths.count > 1 {
                            monthRail(compact: area.size.width < 668)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: 930).padding(.horizontal, 30).padding(.top, 7).frame(maxWidth: .infinity)
        .onChange(of: model.historyAssistant) { _, _ in reload() }
        .onChange(of: model.historyArchived) { _, _ in reload() }
        .onChange(of: model.historyOldest) { _, _ in reload() }
        .sheet(isPresented: $showDelivery) {
            DeliveryReport().protectedWhileLocked(model.isLocked)
        }
        .sheet(item: $model.retryResult) { item in
            VStack(alignment: .leading, spacing: 14) {
                Text(tr("Erneute Transkription")).font(.headline)
                if !item.warning.isEmpty { HelpLine(item.warning, icon: "exclamationmark.triangle") }
                ScrollView {
                    Text(verbatim: item.text).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                }
                HStack {
                    Button(tr("Schließen")) { model.retryResult = nil }.keyboardShortcut(.cancelAction)
                    Spacer()
                    Button(tr("Kopieren")) { model.copy(item.text) }.buttonStyle(PrimaryButton())
                }
            }.padding(22).frame(width: 490, height: 360).protectedWhileLocked(model.isLocked)
        }
        .sheet(item: $word) { draft in
            WordEditor(draft: draft) { _ in model.report(tr("Begriff gesichert.")) }
        }
        .sheet(item: $editing) { entry in
            HistoryEditor(item: entry)
                .protectedWhileLocked(model.isLocked)
                .interactiveDismissDisabled()
        }
        .task(id: model.liveRecoveryRequest) {
            guard let id = model.liveRecoveryRequest, id == model.liveRecovery, !model.isLocked else { return }
            model.liveRecoveryRequest = nil
            resending = LocalItem(["id":id,"mode":"raw","recoverLive":true])
        }
        .onChange(of: model.liveRecovery) { _, id in
            if let item = resending, item.value.flag("recoverLive"), item.id != id { resending = nil }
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
                word = nil
            } else if model.historySearchPending {
                reload()
            }
        }
        .alert(
            tr("Diktat löschen?"), isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
            presenting: removing
        ) { item in
            Button(tr("Abbrechen"), role: .cancel) {}
            Button(tr("Nur Diktat löschen"), role: .destructive) { remove(item, forget: false) }
            Button(tr("Auch Lernbelege löschen"), role: .destructive) { remove(item, forget: true) }
        } message: { _ in
            Text(
                tr(
                    "Text und Ton werden gelöscht. Unabhängig gesicherte Notizen und die Statistik bleiben erhalten. Du kannst zusätzlich die Lernbelege dieses Diktats entfernen."
                )
            )
        }
        .alert(
            model.prefs.isLocal
                ? tr("Ton auf diesem Mac erneut erkennen?")
                : tr("Ton erneut an {0} senden?", model.prefs.providerName),
            isPresented: Binding(get: { resending != nil }, set: { if !$0 { resending = nil } }),
            presenting: resending
        ) { item in
            Button(tr("Abbrechen"), role: .cancel) {}
            Button(tr("Erneut transkribieren")) { model.retryAudio(item) }
        } message: { item in
            let extra = model.correctDictations && item.value.string("mode") != "raw"
            let limit = item.value.flag("recoverLive")
                ? "\n\n" + tr("Du hast einen Versuch. Danach löscht Spokello die Aufnahme, auch wenn die Erkennung scheitert.")
                : ""
            if model.prefs.isLocal {
                Text(
                    tr(
                        "Die Verarbeitung läuft ohne API auf diesem Mac. Du kannst das Ergebnis anschließend kopieren."
                    ) + limit)
            } else {
                Text(
                    tr(
                        "Die erneute Verarbeitung mit {0} kann Kosten verursachen. ",
                        SpeechCatalog.title(model.prefs.batchModel))
                        + (extra
                            ? tr(
                                "Das Transkript geht zur kostenpflichtigen Textbearbeitung an {0}. ",
                                SpeechCatalog.name(SpeechCatalog.provider(model.prefs.textChoice(for: .dictation))))
                            : "")
                        + tr("Es wird kein Chatkontext verwendet. Du kannst das Ergebnis anschließend kopieren.") + limit)
            }
        }
    }

    private var entries: some View {
        let rows = model.history
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                if model.historyOffset > 0 {
                    Button(tr("Vorherige Einträge")) {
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
                            Text(favorite ? tr("Favoriten") : title(item.time))
                                .font(.system(size: 14, weight: .semibold))
                                .accessibilityAddTraits(.isHeader).padding(.top, index == 0 ? 0 : 10)
                        }
                        row(item)
                    }.id(item.id)
                }
                if model.historyHasMore {
                    Button(tr("Weitere Diktate laden")) { reload(more: true) }
                        .buttonStyle(TextAction()).padding(.vertical, 8)
                        .onAppear { if model.historyHasMore && !model.historySearchPending { reload(more: true) } }
                }
            }.scrollTargetLayout().padding(.horizontal, 3).padding(.bottom, 25)
        }
        .scrollPosition(id: $topID, anchor: .top)
        .id("\(jumpOffset)-\(model.historyArchived)-\(model.historyOldest)-\(query)")

    }

    private func monthRail(compact: Bool) -> some View {
        let months = model.historyMonths
        let visible = model.history.first { $0.id == topID } ?? model.history.first
        let current = visible.map { $0.value.flag("favorite") ? "favorites" : $0.monthKey }
        return ScrollViewReader { proxy in
            ScrollView(showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(months.enumerated()), id: \.element.id) { index, month in
                        let pinned = month.id == "favorites"
                        let year = String(month.id.prefix(4))
                        let selected = current == month.id
                        let previous = index > 0 ? months[index - 1] : nil
                        if !pinned && previous?.id.prefix(4) != month.id.prefix(4) {
                            Text(verbatim: year).font(.system(size: 12, weight: .semibold)).monospacedDigit()
                                .foregroundStyle(Color.supportingText)
                                .padding(.leading, 11).padding(.top, index == 0 ? 0 : 12).padding(.bottom, 4)
                                .accessibilityAddTraits(.isHeader)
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
                                if pinned {
                                    Image(systemName: "star.fill").font(.caption)
                                    if !compact { Text(tr("Favoriten")) }
                                } else {
                                    Text(
                                        month.time.formatted(
                                            .dateTime.month(compact ? .abbreviated : .wide)
                                                .locale(AppLanguage.locale)))
                                }
                            }
                            .font(.system(size: 12, weight: selected ? .semibold : .regular))
                            .lineLimit(1).minimumScaleFactor(0.86)
                            .foregroundStyle(selected ? Color.whisper : Color.supportingText)
                            .padding(.leading, 11).padding(.trailing, 5)
                            .frame(maxWidth: .infinity, minHeight: 27, alignment: .leading)
                            .background(
                                selected ? Color.selectedRow : .clear,
                                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                            )
                            .overlay(alignment: .leading) {
                                if selected {
                                    Capsule().fill(Color.whisper).frame(width: 3, height: 15).padding(.leading, 3)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).id(month.id)
                        .accessibilityLabel(pinned ? tr("Favoriten") : month.monthLabel)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                        .help(pinned ? tr("Favoriten") : month.monthLabel)
                    }
                }
            }.frame(width: compact ? 58 : 94)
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

    private func copyStored(_ item: LocalItem) {
        guard !model.isLocked, !model.closing, !model.privateMode else { return }
        do {
            let selection: Fields = ["id": item.id, "archived": item.value.flag("archived")]
            guard let text = try Core.call("dictationText", selection) as? String,
                text.utf8.elementsEqual(item.text.utf8)
            else {
                try model.reloadHistory()
                model.report(tr("Das Diktat hat sich geändert. Prüfe den Verlauf."), error: true)
                return
            }
            model.copy(text)
        } catch { model.showError(error) }
    }

    private func deliveryLabel(_ status: String) -> some View {
        let (title, icon) = switch status {
        case "confirmed": (tr("Einfügen bestätigt"), "checkmark.circle")
        case "manual": (tr("Entwurf manuell eingefügt"), "checkmark.circle")
        case "uncertain", "manualUncertain":
            (tr("Einfügen nicht bestätigt. Prüfe, ob der Text schon im Feld steht."), "exclamationmark.triangle")
        case "draft", "prepared": (tr("Als Entwurf bereitgestellt"), "doc")
        case "note", "manualNote": (tr("An Notiz übergeben"), "note.text")
        case "retry": (tr("Erneut transkribiert · kein Einfügeversuch"), "arrow.clockwise")
        default: (tr("Übergabe nicht erfasst"), "questionmark.circle")
        }
        return Label(title, systemImage: icon)
            .font(.caption)
            .foregroundStyle(status == "uncertain" || status == "manualUncertain" ? Color.orange : Color.supportingText)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func row(_ item: LocalItem) -> some View {
        let value = item.value
        let details = expanded.contains(item.id)
        let app = value.string("assistant").isEmpty ? value.string("sourceApp") : value.string("assistant")
        let mode = model.prefs.key(for: value.string("mode"))
        let seconds = Int((Double(value.int("durationMs")) / 1000).rounded())
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 9) {
                Image(systemName: mode?.icon ?? "waveform").foregroundStyle(Color.whisper)
                Text(mode?.name ?? tr("Diktat")).fontWeight(.medium)
                if !app.isEmpty {
                    (Text("·  ") + Text(HistoryMatch.preview(app, query: query, expanded: true)))
                        .foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                if value.flag("failed") { Text(tr("Fehlgeschlagen")).foregroundStyle(.orange) }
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
                .accessibilityLabel(value.flag("favorite") ? tr("Aus Favoriten entfernen") : tr("Favorisieren"))
                .help(value.flag("favorite") ? tr("Aus Favoriten entfernen") : tr("Favorisieren"))
                Menu {
                    Button(value.flag("archived") ? tr("Zurück in den Verlauf") : tr("Archivieren")) {
                        mark(item, "archived")
                    }
                    if !model.privateMode && !value.flag("failed") && !item.text.isEmpty {
                        Button(tr("Ins Wörterbuch …")) {
                            guard !model.isLocked, !model.privateMode else { return }
                            var draft = KnowledgeDraft(scope: item.projectID ?? "")
                            let original = value.string("rawText")
                            draft.reference = original.isEmpty ? item.text : original
                            word = draft
                        }
                    }
                    if value.flag("hasAudio") { Button(tr("Erneut transkribieren …")) { resending = item } }
                    Divider()
                    Button(tr("Diktat löschen …"), role: .destructive) { removing = item }
                } label: {
                    Image(systemName: "ellipsis").frame(width: 23, height: 19)
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).frame(width: 23).accessibilityLabel(
                    tr("Weitere Aktionen")
                )
                .disabled(model.busy)
            }.font(.system(size: 12))
            if !value.flag("failed"), !item.text.isEmpty, !model.privateMode {
                deliveryLabel(value.string("delivery"))
            }
            if value.flag("failed") {
                let reason = value.string("failureReason")
                if !reason.isEmpty {
                    Text(AppLanguage.coreMessage(reason))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text(tr("Es liegt kein fertiges Transkript vor.")).foregroundStyle(.secondary)
                }
            }
            if item.id == model.liveRecovery && !model.privateMode {
                HStack(spacing: 10) {
                    Button(tr("Live-Diktat retten …")) { model.openRecovery(item.id) }
                        .buttonStyle(TextAction()).foregroundStyle(Color.whisper).disabled(model.busy)
                    Button(tr("Verwerfen")) { model.discardLiveRecovery() }
                        .buttonStyle(TextAction())
                }
                Text(tr("Der Ton bleibt bis zu 2 Minuten im Arbeitsspeicher. Ein neues Diktat verwirft ihn."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            if item.text.isEmpty {
                if !value.flag("failed") {
                    Text(tr("Kein Text gespeichert.")).foregroundStyle(.secondary)
                }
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
                    }.buttonStyle(.plain).accessibilityHint(tr("Vollständiges Diktat anzeigen"))
                }
            }
            let original = value.string("rawText")
            let originalMatch = !query.isEmpty && value.flag("matchedOriginal")
            if original != item.text && !original.isEmpty && (details || originalMatch) {
                VStack(alignment: .leading, spacing: 7) {
                    if details, !item.text.isEmpty {
                        WordingChanges(original: original, text: item.text)
                        Divider()
                    }
                    HStack {
                        Text(originalMatch ? tr("Treffer im Original") : tr("Original"))
                            .font(.caption.weight(.semibold)).foregroundStyle(Color.supportingText)
                        Spacer()
                        if details, !model.privateMode {
                            Button(tr("Original kopieren")) { model.copy(original) }.buttonStyle(TextAction())
                        }
                    }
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
                    HelpLine(tr("Der Text entspricht der ursprünglichen Erkennung."), icon: "equal")
                }
                Text(
                    [value.string("model"), item.projectID.map { model.project($0) } ?? "", durationText(seconds)]
                        .filter { !$0.isEmpty }.joined(separator: "  ·  ")
                ).textSelection(.enabled).foregroundStyle(.secondary).font(.callout)
            }
            HStack(spacing: 9) {
                Button(details ? tr("Weniger") : tr("Details")) {
                    if details { expanded.remove(item.id) } else { expanded.insert(item.id) }
                }
                Spacer()
                if value.flag("failed"), let code = value["failureCode"] as? String, !model.privateMode {
                    Text(code).font(.system(.caption, design: .monospaced)).foregroundStyle(.secondary)
                    Button(tr("Fehler melden …")) { model.previewIssue(code: code) }
                        .disabled(!model.canPreviewIssue)
                }
                if value.flag("hasAudio") {
                    Button {
                        model.play(item)
                    } label: {
                        Label(
                            model.playingID == item.id ? tr("Beenden") : tr("Anhören"),
                            systemImage: model.playingID == item.id ? "stop.fill" : "play.fill")
                    }.disabled(model.busy)
                    if value.flag("failed") {
                        Button(tr("Erneut transkribieren …")) { resending = item }.disabled(model.busy)
                    }
                }
                if !item.text.isEmpty {
                    Button {
                        editing = item
                    } label: {
                        Image(systemName: "pencil").frame(width: 14)
                    }.accessibilityLabel(tr("Diktat bearbeiten")).help(tr("Bearbeiten")).disabled(model.busy)
                    Button {
                        save(item)
                    } label: {
                        Image(systemName: "note.text.badge.plus").frame(width: 14)
                    }.accessibilityLabel(tr("Als Notiz sichern")).help(tr("Als Notiz sichern")).disabled(model.busy)
                    Button {
                        copyStored(item)
                    } label: {
                        Label(tr("Kopieren"), systemImage: "doc.on.doc")
                    }.disabled(model.privateMode)
                }
            }.buttonStyle(TextAction())
        }.padding(16).panelSurface()
    }
}

private struct DeliveryReport: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @UIState private var rows: [LocalItem] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(tr("Einfügen nach App")).font(.headline)
            Text(tr("Automatisches Einfügen im gesamten Verlauf, gruppiert nach der App beim Start. Die Zeit läuft vom Loslassen bis zur Bestätigung."))
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if rows.isEmpty {
                        Text(tr("Noch keine automatischen Übergaben im Verlauf.")).foregroundStyle(.secondary)
                    }
                    ForEach(rows.indices, id: \.self) { index in
                        let item = rows[index].value
                        let app = item.string("app")
                        let total = item.int("total")
                        let count = item.int("confirmed")
                        let percent = (count * 100 + total / 2) / max(total, 1)
                        if index > 0 { Divider() }
                        VStack(alignment: .leading, spacing: 4) {
                            Text(verbatim: app.isEmpty ? tr("Ohne App-Zuordnung") : app).fontWeight(.medium)
                            HStack {
                                Text(tr("{0} von {1} bestätigt · {2} %", count, total, percent))
                                Spacer()
                                if let ms = item["avgWaitMs"] as? Int { Text(tr("Ø {0} ms", ms)) }
                            }.monospacedDigit()
                            Text(tr("Entwürfe {0} · Unklar {1}", item.int("draft"), item.int("uncertain")))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack {
                Spacer()
                Button(tr("Schließen")) { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }.padding(22).frame(width: 490, height: 380)
            .onAppear {
                do { rows = try Core.list("deliveryStats") }
                catch {
                    dismiss()
                    model.showError(error)
                }
            }
    }
}

// Keep one running sum. Gaps over ten seconds count as inactive in full.
struct EditingTime {
    private var last: TimeInterval?
    private var total: TimeInterval = 0

    private func gap(_ now: TimeInterval) -> TimeInterval {
        guard let last, (0...10).contains(now - last) else { return 0 }
        return now - last
    }

    mutating func changed(at now: TimeInterval) {
        total += gap(now)
        last = now
    }

    mutating func pause() { last = nil }

    func milliseconds(at now: TimeInterval) -> Int {
        Int(min(86400, total + gap(now)) * 1000)
    }
}

private struct HistoryEditor: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let item: LocalItem
    @UIState private var text: String
    @UIState private var error = ""
    @UIState private var includeTime = false
    @UIState private var timing = EditingTime()
    private var canTime: Bool {
        !model.isLocked && !model.privateMode && !model.closing && model.settings.flag("stats")
            && model.settings.int("historyDays") != 0 && !item.value.string("assistant").isEmpty
    }

    init(item: LocalItem) {
        self.item = item
        _text = UIState(wrappedValue: item.text)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(tr("Diktat bearbeiten")).font(.title2.bold())
            TextEditor(text: $text).font(NoteStyle.body).scrollContentBackground(.hidden)
                .padding(10).panelSurface().frame(height: 220).accessibilityLabel(tr("Diktat"))
                .onChange(of: text) { _, _ in
                    if includeTime && canTime { timing.changed(at: ProcessInfo.processInfo.systemUptime) }
                }
            if canTime {
                Toggle(tr("Bearbeitungszeit in „KI-Apps“ abziehen"), isOn: $includeTime)
                    .toggleStyle(.checkbox)
                if includeTime {
                    HelpLine(tr("Ab der nächsten Änderung bis zum Speichern. Pausen über 10 Sekunden und Zeit außerhalb dieses Fensters zählen nicht."))
                }
            }
            if !error.isEmpty { Text(error).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
            HStack {
                Button(tr("Kopieren")) { model.copy(text) }.disabled(text.isEmpty)
                Spacer()
                Button(tr("Abbrechen")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(tr("Sichern")) {
                    guard !model.isLocked, !model.privateMode, !model.closing, !model.busy else { return }
                    do {
                        var fields: Fields = ["id": item.id, "previous": item.text, "text": text]
                        if includeTime && canTime && text != item.text {
                            fields["editMs"] = timing.milliseconds(at: ProcessInfo.processInfo.systemUptime)
                        }
                        try Core.call("editHistory", fields)
                        model.refreshAfterWrite(model.reload)
                        dismiss()
                    } catch { self.error = error.localizedDescription }
                }.keyboardShortcut(.defaultAction)
                    .disabled(model.busy || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }.padding(22).frame(width: 525)
            .onChange(of: includeTime) { _, _ in timing = EditingTime() }
            .onChange(of: canTime) { _, eligible in
                if !eligible { includeTime = false; timing = EditingTime() }
            }
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in
                if includeTime { timing.pause() }
            }
    }
}
