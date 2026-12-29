import SwiftUI
import UniformTypeIdentifiers

@MainActor
func chooseApplication() -> (id: String, name: String)? {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.application]
    panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
    panel.canChooseDirectories = false
    panel.allowsMultipleSelection = false
    guard panel.runModal() == .OK, let url = panel.url, let id = Bundle(url: url)?.bundleIdentifier,
        !id.isEmpty, id.utf8.count <= 255,
        id.rangeOfCharacter(from: .whitespacesAndNewlines.union(.controlCharacters)) == nil
    else { return nil }
    let name = url.deletingPathExtension().lastPathComponent.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !name.isEmpty, name.rangeOfCharacter(from: .controlCharacters) == nil else { return nil }
    return (id, String(name.prefix(64)))
}

struct AppLanguageMenu: View {
    @EnvironmentObject private var model: AppModel
    var width: CGFloat = 214

    var body: some View {
        SettingMenu(tr("Sprache der App"), model.prefs.interfaceLanguage.name, width: width) {
            Picker(tr("Sprache der App"), selection: $model.prefs.interfaceLanguage) {
                ForEach(AppLanguage.allCases) { language in
                    Text(language.name).tag(language)
                }
            }.pickerStyle(.inline)
        }
        .disabled(model.busy || model.keyBusy || model.isLocked)
    }
}

struct GeneralPage: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        PageColumn {
            PermissionControls(title: tr("Berechtigungen"))
            PanelGroup(tr("Auf diesem Mac")) {
                LoginRow()
                FineLine()
                PreferenceRow(tr("Sprache der App"), icon: "globe") {
                    AppLanguageMenu()
                }
                FineLine()
                PreferenceRow(tr("Erscheinungsbild"), icon: "circle.lefthalf.filled") {
                    ChoiceStrip(
                        title: tr("Erscheinungsbild"), selection: $model.prefs.appearance,
                        choices: [("system", tr("System")), ("light", tr("Hell")), ("dark", tr("Dunkel"))],
                        compact: true
                    ).frame(width: 242)
                }
                FineLine()
                PreferenceRow(
                    tr("Aufnahmeleiste"), icon: "waveform.path"
                ) {
                    HStack(spacing: 12) {
                        Button(tr("Vorschau")) { model.overlay.preview() }
                            .help(tr("Drei Sekunden mit Beispielpegel anzeigen. Dein Mikrofon bleibt aus."))
                            .disabled(model.metering || !model.pending.isEmpty)
                        Toggle(tr("Aufnahmeleiste"), isOn: $model.prefs.showLevels).labelsHidden().toggleStyle(SpokelloSwitch())
                        .controlSize(.small)
                    }.disabled(model.busy)
                }
                FineLine()
                PreferenceRow(tr("Einrichtung wiederholen"), icon: "slider.horizontal.3") {
                    Button(tr("Einrichtung öffnen")) { model.goToStep(0) }.disabled(model.busy)
                        .buttonStyle(TextAction())
                }
                if !model.privateMode {
                    FineLine()
                    PreferenceRow(tr("Diagnosebericht"), icon: "stethoscope") {
                        HStack(spacing: 14) {
                            Button(tr("Protokoll öffnen")) { model.showingDiagnosticLog = true }
                            Button(tr("Fehler melden …")) { model.previewIssue() }
                                .disabled(model.lastIssue == nil)
                        }
                        .buttonStyle(TextAction()).disabled(!model.canPreviewIssue)
                    }
                }
            }
            PanelGroup(tr("Diktate")) {
                PreferenceRow(tr("Im ursprünglichen Textfeld einfügen"), icon: "pin") {
                    Toggle(tr("Im ursprünglichen Textfeld einfügen"), isOn: $model.prefs.keepInitialField)
                        .disabled(model.busy)
                        .help(
                            tr(
                                "Beim Einsetzen über das App-Menü kann Spokello kurz zum ursprünglichen Fenster wechseln. Ändert sich das Feld, bleibt dein Diktat als Entwurf erhalten."
                            ))
                }
                FineLine()
                PreferenceRow(
                    tr("Auch nach erfolgreichem Einfügen kopieren"),
                    model.privateMode
                        ? tr("Im Privatmodus wird nichts automatisch kopiert.")
                        : tr("Wenn das Einfügen scheitert oder unklar bleibt, wird das Diktat automatisch kopiert."),
                    icon: "doc.on.doc"
                ) {
                    Toggle(
                        tr("Auch nach erfolgreichem Einfügen kopieren"),
                        isOn: model.privateMode ? .constant(false) : $model.prefs.copyDictations
                    )
                    .disabled(model.privateMode || model.busy)
                    .help(tr("Ersetzt nach einem Diktat den Inhalt der Zwischenablage. Im Privatmodus aus."))
                }
                FineLine()
                PreferenceRow(tr("Einfügefenster anzeigen"), icon: "text.bubble") {
                    Toggle(tr("Einfügefenster anzeigen"), isOn: $model.prefs.showInsertionPanel)
                        .help(tr("Öffnet die Zielauswahl, wenn das Textfeld fehlt oder das Einfügen unklar bleibt."))
                }
                FineLine()
                PreferenceRow(tr("Einsetzen über das App-Menü"), icon: "doc.on.clipboard") {
                    Toggle(
                        tr("Einsetzen über das App-Menü"),
                        isOn: model.privateMode ? .constant(false) : $model.prefs.chatMenuPaste
                    )
                    .disabled(model.busy || model.privateMode)
                    .help(tr("Verwendet bei Bedarf kurz die Zwischenablage. Andere Apps können den Text mitlesen."))
                }
                FineLine()
                PreferenceRow(tr("Unsichere Korrekturen prüfen"), icon: "text.badge.checkmark") {
                    Toggle(tr("Unsichere Korrekturen prüfen"), isOn: $model.prefs.reviewCorrections)
                        .help(tr("Bei Zweifeln die Korrektur vor dem Einfügen prüfen."))
                }
            }.toggleStyle(SpokelloSwitch()).controlSize(.small).labelsHidden()
            UpdateSettings()
            PanelGroup {
                HStack(spacing: 16) {
                    Wordmark(size: 16)
                    Spacer()
                    let info = Bundle.main.infoDictionary ?? [:]
                    let version = info.string("CFBundleShortVersionString", tr("Lokaler Test"))
                    Text(info.string(InstallerCopy.versionKey, version))
                        .foregroundStyle(.secondary).textSelection(.enabled)
                }.padding(16)
            }
        }.id(model.prefs.interfaceLanguage).onAppear { model.updateSystem() }
            .onDisappear { model.overlay.endPreview() }
    }
}

private struct UpdateSettings: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var updates = MacUpdates.shared

    var body: some View {
        PanelGroup(tr("Updates")) {
            PreferenceRow(
                updates.privateGitHub ? tr("GitHub · Privat") : "GitHub", updates.status,
                icon: "arrow.triangle.2.circlepath"
            ) {
                HStack(spacing: 10) {
                    if updates.checking {
                        ProgressView().controlSize(.small)
                    } else if updates.awaitingApproval {
                        Button(tr("Beim Beenden installieren")) { updates.approve() }
                    } else if updates.readyVersion != nil {
                        Button(tr("Jetzt neu starten"), action: updates.restart).disabled(!model.canRestartForUpdate)
                    } else if updates.manualDownload {
                        Button(tr("Zum Download")) {
                            if let url = URL(string: "https://github.com/richard-skn/spokello/releases") {
                                NSWorkspace.shared.open(url)
                            }
                        }
                    } else {
                        Button(tr("Jetzt prüfen")) { updates.check() }
                    }
                    Menu {
                        Toggle(
                            tr("Privater Zugriff über GitHub CLI"),
                            isOn: Binding(
                                get: { updates.privateGitHub }, set: updates.setPrivateGitHub
                            ))
                    } label: {
                        Image(systemName: "ellipsis.circle").frame(width: 22, height: 22)
                    }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).frame(width: 22)
                    .disabled(updates.checking).accessibilityLabel(tr("GitHub-Zugriff"))
                    .help(tr("Nur bei einem privaten Repository nötig. Die Anmeldung erfolgt über die GitHub CLI."))
                }
            }
            FineLine()
            PreferenceRow(
                tr("Automatisch aktualisieren"), icon: "clock"
            ) {
                Toggle(
                    tr("Automatisch aktualisieren"),
                    isOn: Binding(get: { updates.automatic }, set: updates.setAutomatic)
                ).toggleStyle(SpokelloSwitch()).controlSize(.small).labelsHidden()
            }
            .help(tr("Beim Start und alle sechs Stunden prüfen. Geprüfte Updates beim Beenden installieren."))
            if let release = updates.installed {
                FineLine()
                DisclosureGroup(tr("Neu in Spokello {0}", release.version)) {
                    ReleaseBullets(release: release).padding(.top, 8)
                }
                .font(.system(size: 13, weight: .medium)).padding(.horizontal, 18).padding(.vertical, 13)
            }
        }.disabled(!updates.available)
    }
}

struct ReleaseBullets: View {
    let release: InstalledRelease

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(release.bullets, id: \.self) { text in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("•").foregroundStyle(Color.whisper).accessibilityHidden(true)
                    Text(verbatim: text).fixedSize(horizontal: false, vertical: true)
                }
            }
        }.font(.system(size: 13)).frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct PendingDeletion: Identifiable {
    let id = UUID()
    let title: String
    let message: String
    var label = tr("Löschen")
    let confirm: () -> Void
}

private struct RetentionPicker: View {
    @EnvironmentObject private var model: AppModel
    let name: String
    let current: Int
    let disabledAllowed: Bool
    let apply: (Int) -> Void
    @UIState private var custom = false
    @UIState private var input = ""

    func description(_ value: Int) -> String {
        switch value {
        case 0: tr("Aus")
        case -1: tr("Unbegrenzt")
        case 1: tr("1 Tag")
        default: tr("{0} Tage", countText(value))
        }
    }
    var body: some View {
        SettingMenu(name, description(current), width: 180) {
            ForEach((disabledAllowed ? [0] : []) + [1, 7, 30, 90, 365, -1], id: \.self) { days in
                Button {
                    apply(days)
                } label: {
                    if days == current {
                        Label(description(days), systemImage: "checkmark")
                    } else {
                        Text(description(days))
                    }
                }
            }
            Divider()
            Button(tr("Andere Dauer …")) {
                input = current > 0 ? String(current) : ""
                custom = true
            }
        }
        .popover(isPresented: $custom) {
            VStack(alignment: .leading, spacing: 13) {
                Text(tr("Eigene Aufbewahrungsdauer")).font(.headline)
                HStack {
                    TextField(tr("1 bis 36.500"), text: $input).textFieldStyle(.roundedBorder)
                    Text(tr("Tage"))
                }
                HStack {
                    Button(tr("Abbrechen")) { custom = false }.keyboardShortcut(.cancelAction)
                    Spacer()
                    Button(tr("Übernehmen")) {
                        guard let n = Int(input), (1...36500).contains(n) else { return }
                        custom = false
                        DispatchQueue.main.async { apply(n) }
                    }.keyboardShortcut(.defaultAction).disabled(!(1...36500).contains(Int(input) ?? 0))
                }
            }.frame(width: 238).padding(17).protectedWhileLocked(model.isLocked)
        }
    }
}

struct PrivacyPage: View {
    @EnvironmentObject private var model: AppModel
    @UIState private var action: PendingDeletion?
    @UIState private var editTempo = false
    @UIState private var input = ""
    private var audioMode: String { model.settings.string("audioMode", "off") }
    private var exceptions: [String] { Array(Set(model.prefs.excluded)).sorted() }

    private func changeDays(_ field: String, _ days: Int) {
        let old = model.settings.int(field)
        let kind = field == "historyDays" ? tr("Verlaufstexte") : tr("Aufnahmen")
        if days == old { return }
        if days == 0 || (days > 0 && (old == -1 || days < old)) {
            action = PendingDeletion(
                title: tr("Aufbewahrung verkürzen?"),
                message: days == 0
                    ? tr("Alle {0} werden jetzt gelöscht. Andere Daten bleiben erhalten.", kind)
                    : tr(
                        "Ältere {0} außerhalb der neuen Frist werden jetzt gelöscht. Diese Änderung kannst du nicht rückgängig machen.",
                        kind),
                label: tr("Ändern und löschen")
            ) { model.storage(field, days) }
        } else {
            model.storage(field, days)
        }
    }

    private func changeAudio(_ mode: String) {
        guard audioMode != mode else { return }
        if mode == "off" || audioMode == "all" {
            action = PendingDeletion(
                title: tr("Gespeicherte Aufnahmen entfernen?"),
                message: mode == "off"
                    ? tr("Alle lokalen Tonaufnahmen werden sofort gelöscht. Die Texte bleiben erhalten.")
                    : tr(
                        "Der Ton aller erfolgreichen Diktate wird gelöscht. Nur Aufnahmen von Fehlversuchen bleiben erhalten."
                    ),
                label: tr("Ändern und löschen")
            ) { model.storage("audioMode", mode) }
        } else {
            model.storage("audioMode", mode)
        }
    }

    private func toggle(_ title: String, _ key: String) -> some View {
        Toggle(
            title,
            isOn: Binding(
                get: { model.settings.flag(key) },
                set: { enabled in
                    guard key == "privateMode" else {
                        model.storage(key, enabled)
                        return
                    }
                    let meeting = enabled && model.meeting.hasUnsavedContent ? model.meeting.draftID : nil
                    let drafts = model.pendingDictationIDs
                    guard meeting != nil || !drafts.isEmpty else {
                        model.storage(key, enabled)
                        return
                    }
                    var messages: [String] = []
                    if meeting != nil {
                        messages.append(tr("Ungesicherter Ton und alle Einträge dieses Meetings gehen verloren."))
                    }
                    if !drafts.isEmpty {
                        messages.append(
                            tr("Beim Wechsel des Privatmodus gehen die Diktatentwürfe verloren. Kopiere sie vorher oder sichere sie als Notiz.")
                        )
                    }
                    action = PendingDeletion(
                        title: meeting != nil
                            ? tr("Meeting verwerfen und Privatmodus aktivieren?") : tr("Entwürfe verwerfen?"),
                        message: messages.joined(separator: "\n\n"),
                        label: enabled ? tr("Verwerfen und aktivieren") : tr("Verwerfen")
                    ) {
                        guard meeting == nil || meeting == model.meeting.draftID else { return }
                        model.storage(key, enabled, discardMeeting: meeting, discardDrafts: drafts)
                    }
                })
        )
        .labelsHidden().toggleStyle(SpokelloSwitch()).controlSize(.small)
    }
    private func clear(_ job: String, _ title: String, _ details: String) -> some View {
        Button(title + " …", role: .destructive) {
            action = PendingDeletion(title: title + "?", message: details) {
                guard !model.busy else { return }
                model.stopPlayback()
                model.observing?.stopObserving()
                if job == "clearKnowledge" {
                    model.projectLinks.removeAll()
                    model.lastContext = nil
                }
                model.change(job, message: tr("Gelöscht."))
            }
        }
    }

    var body: some View {
        PageColumn {
            PanelGroup {
                PreferenceRow(tr("Privatmodus"), icon: "hand.raised") {
                    HStack(spacing: 17) {
                        HelpButton(title: tr("Datenschutz")) {
                            Text(
                                tr(
                                    "Der Privatmodus pausiert Verlauf, Tonablage, Statistik, Kontext und automatisches Kopieren. Du kannst weiterhin bewusst Notizen sichern."
                                )
                            )
                            Text(
                                tr(
                                    "Die gewählten Dienste bleiben aktiv. Bei API-Anbietern gelten deren Bedingungen. Für Offline-Diktate wähle ein lokales Modell."
                                )
                            )
                            Text(
                                tr(
                                    "Die lokale Datenbank nutzt macOS-Dateirechte und hat keine eigene Verschlüsselung."
                                ))
                            Text(
                                tr(
                                    "Die Aufbewahrungsdauer gilt auch für Favoriten und archivierte Diktate. Notizen bleiben davon unabhängig."
                                )
                            )
                        }
                        toggle(tr("Privatmodus"), "privateMode")
                    }
                }
            }
            retention
            context
            apps
            statistics
            PanelGroup(tr("Daten löschen")) {
                PreferenceRow(
                    tr("Lokal gespeicherte Inhalte"), icon: "trash"
                ) {
                    Menu(tr("Auswählen")) {
                        clear(
                            "clearText", tr("Verlaufstexte löschen"),
                            tr("Ton, Notizen und Zähler bleiben bestehen."))
                        clear(
                            "clearAudio", tr("Aufnahmen löschen"),
                            tr("Nur die gespeicherten Tonaufnahmen werden gelöscht."))
                        clear(
                            "clearHistory", tr("Gesamten Verlauf löschen"),
                            tr(
                                "Alle Verlaufstexte und Aufnahmen werden gelöscht. Notizen und Zähler bleiben bestehen."
                            )
                        )
                        Divider()
                        clear(
                            "clearKnowledge", tr("Wörterbuch leeren"),
                            tr(
                                "Löscht alle allgemeinen und projektspezifischen Wörter, Ersetzungen, Sperren und früheren Lernbelege. Notizen, Projekte und Verlauf bleiben erhalten."
                            )
                        )
                        clear(
                            "resetStats", tr("Statistik zurücksetzen"),
                            tr("Alle Tageswerte und Wortzähler werden entfernt."))
                    }.frame(width: 180)
                }
            }
        }
        .disabled(model.busy)
        .onChange(of: model.isLocked) { _, locked in
            if locked { action = nil }
        }
        .alert(
            action?.title ?? "", isPresented: Binding(get: { action != nil }, set: { if !$0 { action = nil } }),
            presenting: action
        ) { item in
            Button(tr("Abbrechen"), role: .cancel) {}
            Button(item.label, role: .destructive) { if !model.isLocked { item.confirm() } }
        } message: { item in
            Text(item.message)
        }
    }

    private var retention: some View {
        PanelGroup(tr("Speicherung")) {
            PreferenceRow(tr("Textverlauf"), icon: "text.alignleft") {
                RetentionPicker(
                    name: tr("Textverlauf"), current: model.settings.int("historyDays"), disabledAllowed: true
                ) {
                    changeDays("historyDays", $0)
                }
            }
            FineLine()
            PreferenceRow(tr("Tonaufnahmen"), icon: "waveform") {
                SettingMenu(
                    tr("Tonaufnahmen"),
                    ["failures": tr("Nur bei Fehlern"), "all": tr("Alle Diktate")][audioMode] ?? tr("Aus"),
                    width: 180
                ) {
                    Picker(tr("Tonaufnahmen"), selection: Binding(get: { audioMode }, set: changeAudio)) {
                        Text(tr("Aus")).tag("off")
                        Text(tr("Nur bei Fehlern")).tag("failures")
                        Text(tr("Alle Diktate")).tag("all")
                    }.pickerStyle(.inline).labelsHidden()
                }
            }
            if audioMode != "off" {
                FineLine()
                PreferenceRow(tr("Ton behalten"), icon: "clock") {
                    RetentionPicker(
                        name: tr("Ton behalten"), current: model.settings.int("audioDays"), disabledAllowed: false
                    ) {
                        changeDays("audioDays", $0)
                    }
                }
            }
        }.disabled(model.privateMode)
    }

    private var contextDetail: String {
        guard let id = model.correctionModel(for: .dictation) else {
            return tr("Erst bei aktiver Textkorrektur verfügbar.")
        }
        let text = SpeechCatalog.name(SpeechCatalog.provider(id))
        return tr("Bis zu 480 Zeichen rund um den Cursor zur Textkorrektur an {0} senden.", text)
    }

    private var context: some View {
        PanelGroup(tr("Erkennung verbessern")) {
            PreferenceRow(
                tr("Aktuelles Gespräch berücksichtigen"),
                contextDetail,
                icon: "bubble.left"
            ) {
                Toggle(
                    tr("Kontext"),
                    isOn: Binding(
                        get: { model.correctDictations && !model.privateMode && model.prefs.useContext },
                        set: { model.prefs.useContext = $0 })
                ).toggleStyle(SpokelloSwitch()).controlSize(.small).labelsHidden()
            }
            if model.prefs.useContext {
                FineLine()
                PreferenceRow(
                    tr("Schreibweisen aus dem Chat"),
                    tr(
                        "Bis zu sechs Begriffe wie „OpenAI“ aus sichtbaren Nachrichten in ChatGPT oder Claude im Browser. Sie zählen zum Zeichenlimit."
                    ),
                    icon: "textformat.abc"
                ) {
                    Toggle(tr("Schreibweisen aus dem Chat"), isOn: $model.prefs.useChatTerms)
                        .toggleStyle(SpokelloSwitch()).controlSize(.small).labelsHidden()
                }
            }
        }.disabled(model.privateMode || !model.correctDictations)
    }

    private var apps: some View {
        VStack(alignment: .leading, spacing: 9) {
            PanelGroup(tr("Ausnahmen je App")) {
                PreferenceRow(
                    tr("Kontext und Anruferkennung ausschließen"),
                    icon: "app.dashed"
                ) {
                    Button(tr("App auswählen …")) {
                        guard let id = chooseApplication()?.id, !model.busy, !model.isLocked,
                            !model.prefs.excludes(id)
                        else { return }
                        updateApp(id, rule: "all")
                    }.buttonStyle(TextAction())
                }
                ForEach(exceptions, id: \.self) { id in
                    FineLine()
                    PreferenceRow(id) {
                        HStack {
                            Text(tr("Kontext aus")).foregroundStyle(Color.supportingText)
                            Button {
                                updateApp(id, rule: "")
                            } label: {
                                Image(systemName: "minus.circle")
                            }
                            .buttonStyle(.borderless).accessibilityLabel(tr("Ausnahme löschen"))
                        }
                    }
                }
            }
        }
    }

    private func updateApp(_ bundle: String, rule: String) {
        guard !model.busy else { return }
        var prefs = model.prefs
        prefs.excluded.removeAll { $0.caseInsensitiveCompare(bundle) == .orderedSame }
        prefs.disableLearning.removeAll { $0.caseInsensitiveCompare(bundle) == .orderedSame }
        if rule == "all" { prefs.excluded.append(bundle) }
        model.observing?.stopObserving()
        model.prefs = prefs
    }

    private var statistics: some View {
        PanelGroup(tr("Statistik")) {
            PreferenceRow(
                tr("Wörter und Diktierzeit zählen"),
                tr("Bei bestätigter Übergabe auch KI-App und Wartezeit je Verlaufseintrag speichern."),
                icon: "chart.bar"
            ) {
                toggle(tr("Statistik"), "stats")
            }
            FineLine()
            PreferenceRow(tr("Tipptempo"), icon: "keyboard") {
                Button(tr("{0} Wörter/Min.", model.settings.int("typingWpm"))) {
                    input = String(model.settings.int("typingWpm"))
                    editTempo = true
                }
                .buttonStyle(TextAction())
                .popover(isPresented: $editTempo) {
                    VStack(alignment: .leading, spacing: 13) {
                        Text(tr("Wörter pro Minute")).font(.headline)
                        TextField(tr("1 bis 500"), text: $input).textFieldStyle(.roundedBorder)
                        HStack {
                            Button(tr("Abbrechen")) { editTempo = false }.keyboardShortcut(.cancelAction)
                            Spacer()
                            Button(tr("Sichern")) {
                                guard let speed = Int(input), (1...500).contains(speed) else { return }
                                model.storage("typingWpm", speed)
                                editTempo = false
                            }.keyboardShortcut(.defaultAction).disabled(!(1...500).contains(Int(input) ?? 0))
                        }
                    }.frame(width: 214).padding(17).protectedWhileLocked(model.isLocked)
                }
                TypingTestButton()
            }
        }.disabled(model.privateMode)
    }
}
