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

struct GeneralPage: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        PageColumn {
            PanelGroup("Auf diesem Mac") {
                LoginRow()
                FineLine()
                PreferenceRow("Erscheinungsbild", icon: "circle.lefthalf.filled") {
                    ChoiceStrip(
                        title: "Erscheinungsbild", selection: $model.prefs.appearance,
                        choices: [("system", "System"), ("light", "Hell"), ("dark", "Dunkel")], compact: true
                    ).frame(width: 242)
                }
                FineLine()
                PreferenceRow(
                    "Aufnahmeleiste", icon: "waveform.path"
                ) {
                    HStack(spacing: 12) {
                        Button("Vorschau") { model.overlay.preview() }
                            .help("Drei Sekunden mit Beispielpegel anzeigen. Dein Mikrofon bleibt aus.")
                            .disabled(model.metering || !model.pending.isEmpty)
                        Toggle("Aufnahmeleiste", isOn: $model.prefs.showLevels).labelsHidden().toggleStyle(.switch)
                            .controlSize(.small)
                    }.disabled(model.busy)
                }
                FineLine()
                PreferenceRow("Einrichtung wiederholen", icon: "slider.horizontal.3") {
                    Button("Einrichtung öffnen") { model.goToStep(0) }.disabled(model.busy)
                        .buttonStyle(TextAction())
                }
            }
            PanelGroup("Diktate") {
                PreferenceRow("Automatisch kopieren", icon: "doc.on.doc") {
                    Toggle(
                        "Diktate automatisch kopieren",
                        isOn: model.privateMode ? .constant(false) : $model.prefs.copyDictations
                    )
                    .disabled(model.privateMode || model.busy)
                    .help("Ersetzt nach einem Diktat den Inhalt der Zwischenablage. Im Privatmodus aus.")
                }
                FineLine()
                PreferenceRow("Einfügefenster anzeigen", icon: "text.bubble") {
                    Toggle("Einfügefenster anzeigen", isOn: $model.prefs.showInsertionPanel)
                        .help("Öffnet die Zielauswahl, wenn das Textfeld fehlt oder das Einfügen unklar bleibt.")
                }
                FineLine()
                PreferenceRow("Einsetzen über das App-Menü", icon: "doc.on.clipboard") {
                    Toggle(
                        "Einsetzen über das App-Menü",
                        isOn: model.privateMode ? .constant(false) : $model.prefs.chatMenuPaste
                    )
                    .disabled(model.busy || model.privateMode)
                    .help("Verwendet bei Bedarf kurz die Zwischenablage. Andere Apps können den Text mitlesen.")
                }
                FineLine()
                PreferenceRow("Unsichere Korrekturen prüfen", icon: "text.badge.checkmark") {
                    Toggle("Unsichere Korrekturen prüfen", isOn: $model.prefs.reviewCorrections)
                        .help("Bei Zweifeln die Korrektur vor dem Einfügen prüfen.")
                }
            }.toggleStyle(.switch).controlSize(.small).labelsHidden()
            UpdateSettings()
            PanelGroup {
                HStack(spacing: 16) {
                    Wordmark(size: 16)
                    Spacer()
                    Text((Bundle.main.infoDictionary?["WhisperlessVersion"] as? String) ?? "Lokaler Test")
                        .foregroundStyle(.secondary).textSelection(.enabled)
                }.padding(16)
            }
        }.onAppear { model.updateSystem() }
            .onDisappear { model.overlay.endPreview() }
    }
}

private struct UpdateSettings: View {
    @ObservedObject private var updates = MacUpdates.shared

    var body: some View {
        PanelGroup("Updates") {
            PreferenceRow(
                updates.privateGitHub ? "GitHub · Privat" : "GitHub", updates.status,
                icon: "arrow.triangle.2.circlepath"
            ) {
                HStack(spacing: 10) {
                    if updates.checking {
                        ProgressView().controlSize(.small)
                    } else if updates.awaitingApproval {
                        Button("Beim Beenden installieren") { updates.approve() }
                    } else if updates.manualDownload {
                        Button("Zum Download") {
                            if let url = URL(string: "https://github.com/richard-skn/whisperless/releases") {
                                NSWorkspace.shared.open(url)
                            }
                        }
                    } else {
                        Button("Jetzt prüfen") { updates.check() }
                    }
                    Menu {
                        Toggle(
                            "Privater Zugriff über GitHub CLI",
                            isOn: Binding(
                                get: { updates.privateGitHub }, set: updates.setPrivateGitHub
                            ))
                    } label: {
                        Image(systemName: "ellipsis.circle").frame(width: 22, height: 22)
                    }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).frame(width: 22)
                    .disabled(updates.checking).accessibilityLabel("GitHub-Zugriff")
                    .help("Nur bei einem privaten Repository nötig. Die Anmeldung erfolgt über die GitHub CLI.")
                }
            }
            FineLine()
            PreferenceRow(
                "Automatisch aktualisieren", icon: "clock"
            ) {
                Toggle(
                    "Automatisch aktualisieren",
                    isOn: Binding(get: { updates.automatic }, set: updates.setAutomatic)
                ).toggleStyle(.switch).controlSize(.small).labelsHidden()
            }
            .help("Beim Start und alle sechs Stunden prüfen. Geprüfte Updates beim Beenden installieren.")
        }.disabled(!updates.available)
    }
}

private struct PendingDeletion: Identifiable {
    let id = UUID()
    let title: String
    let message: String
    var label = "Löschen"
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
        case 0: "Aus"
        case -1: "Unbegrenzt"
        case 1: "1 Tag"
        default: "\(countText(value)) Tage"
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
            Button("Andere Dauer …") {
                input = current > 0 ? String(current) : ""
                custom = true
            }
        }
        .popover(isPresented: $custom) {
            VStack(alignment: .leading, spacing: 13) {
                Text("Eigene Aufbewahrungsdauer").font(.headline)
                HStack {
                    TextField("1 bis 36.500", text: $input).textFieldStyle(.roundedBorder)
                    Text("Tage")
                }
                HStack {
                    Button("Abbrechen") { custom = false }.keyboardShortcut(.cancelAction)
                    Spacer()
                    Button("Übernehmen") {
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
        let kind = field == "historyDays" ? "Verlaufstexte" : "Aufnahmen"
        if days == old { return }
        if days == 0 || (days > 0 && (old == -1 || days < old)) {
            action = PendingDeletion(
                title: "Aufbewahrung verkürzen?",
                message: days == 0
                    ? "Alle \(kind) werden jetzt gelöscht. Andere Daten bleiben erhalten."
                    : "Ältere \(kind) außerhalb der neuen Frist werden jetzt gelöscht. Diese Änderung kannst du nicht rückgängig machen.",
                label: "Ändern und löschen"
            ) { model.storage(field, days) }
        } else {
            model.storage(field, days)
        }
    }

    private func changeAudio(_ mode: String) {
        guard audioMode != mode else { return }
        if mode == "off" || audioMode == "all" {
            action = PendingDeletion(
                title: "Gespeicherte Aufnahmen entfernen?",
                message: mode == "off"
                    ? "Alle lokalen Tonaufnahmen werden sofort gelöscht. Die Texte bleiben erhalten."
                    : "Der Ton aller erfolgreichen Diktate wird gelöscht. Nur Aufnahmen von Fehlversuchen bleiben erhalten.",
                label: "Ändern und löschen"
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
                    if key == "privateMode", enabled, model.meeting.hasUnsavedContent {
                        let draft = model.meeting.draftID
                        action = PendingDeletion(
                            title: "Meeting verwerfen und Privatmodus aktivieren?",
                            message: "Ungesicherter Ton und alle Einträge dieses Meetings gehen verloren.",
                            label: "Verwerfen und aktivieren"
                        ) {
                            guard draft == model.meeting.draftID else { return }
                            model.storage(key, true, discardMeeting: draft)
                        }
                    } else {
                        model.storage(key, enabled)
                    }
                })
        )
        .labelsHidden().toggleStyle(.switch).controlSize(.small)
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
                model.change(job, message: "Gelöscht.")
            }
        }
    }

    var body: some View {
        PageColumn {
            PanelGroup {
                PreferenceRow("Privatmodus", icon: "hand.raised") {
                    HStack(spacing: 17) {
                        HelpButton(title: "Datenschutz") {
                            Text(
                                "Der Privatmodus pausiert Verlauf, Tonablage, Statistik, Kontext und automatisches Kopieren. Du kannst weiterhin bewusst Notizen sichern."
                            )
                            Text(
                                "Die gewählten Dienste bleiben aktiv. Bei API-Anbietern gelten deren Bedingungen. Für Offline-Diktate wähle ein lokales Modell."
                            )
                            Text("Die lokale Datenbank nutzt macOS-Dateirechte und hat keine eigene Verschlüsselung.")
                            Text(
                                "Die Aufbewahrungsdauer gilt auch für Favoriten und archivierte Diktate. Notizen bleiben davon unabhängig."
                            )
                        }
                        toggle("Privatmodus", "privateMode")
                    }
                }
            }
            retention
            context
            apps
            statistics
            PanelGroup("Daten löschen") {
                PreferenceRow(
                    "Lokal gespeicherte Inhalte", icon: "trash"
                ) {
                    Menu("Auswählen") {
                        clear(
                            "clearText", "Verlaufstexte löschen",
                            "Ton, Notizen und Zähler bleiben bestehen.")
                        clear(
                            "clearAudio", "Aufnahmen löschen", "Nur die gespeicherten Tonaufnahmen werden gelöscht.")
                        clear(
                            "clearHistory", "Gesamten Verlauf löschen",
                            "Alle Verlaufstexte und Aufnahmen werden gelöscht. Notizen und Zähler bleiben bestehen."
                        )
                        Divider()
                        clear(
                            "clearKnowledge", "Frühere Sprachdaten löschen",
                            "Entfernt die gespeicherten Begriffe und Korrekturen aus früheren Versionen. Deine Notizen bleiben erhalten."
                        )
                        clear(
                            "resetStats", "Statistik zurücksetzen", "Alle Tageswerte und Wortzähler werden entfernt.")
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
            Button("Abbrechen", role: .cancel) {}
            Button(item.label, role: .destructive) { if !model.isLocked { item.confirm() } }
        } message: { item in
            Text(item.message)
        }
    }

    private var retention: some View {
        PanelGroup("Speicherung") {
            PreferenceRow("Textverlauf", icon: "text.alignleft") {
                RetentionPicker(
                    name: "Textverlauf", current: model.settings.int("historyDays"), disabledAllowed: true
                ) {
                    changeDays("historyDays", $0)
                }
            }
            FineLine()
            PreferenceRow("Tonaufnahmen", icon: "waveform") {
                SettingMenu(
                    "Tonaufnahmen", ["failures": "Nur bei Fehlern", "all": "Alle Diktate"][audioMode] ?? "Aus",
                    width: 180
                ) {
                    Picker("Tonaufnahmen", selection: Binding(get: { audioMode }, set: changeAudio)) {
                        Text("Aus").tag("off")
                        Text("Nur bei Fehlern").tag("failures")
                        Text("Alle Diktate").tag("all")
                    }.pickerStyle(.inline).labelsHidden()
                }
            }
            if audioMode != "off" {
                FineLine()
                PreferenceRow("Ton behalten", icon: "clock") {
                    RetentionPicker(
                        name: "Ton behalten", current: model.settings.int("audioDays"), disabledAllowed: false
                    ) {
                        changeDays("audioDays", $0)
                    }
                }
            }
        }.disabled(model.privateMode)
    }

    private var contextDetail: String {
        guard let id = model.correctionModel(for: .dictation) else {
            return "Erst bei aktiver Textkorrektur verfügbar."
        }
        let text = SpeechCatalog.name(SpeechCatalog.provider(id))
        let recipients = model.prefs.provider == "openai" && text != "OpenAI" ? "OpenAI und " + text : text
        return "Bis zu 480 Zeichen aus dem aktiven Gespräch an \(recipients) senden."
    }

    private var context: some View {
        PanelGroup("Erkennung verbessern") {
            PreferenceRow(
                "Aktuelles Gespräch berücksichtigen",
                contextDetail,
                icon: "bubble.left"
            ) {
                Toggle(
                    "Kontext",
                    isOn: Binding(
                        get: { model.correctDictations && !model.privateMode && model.prefs.useContext },
                        set: { model.prefs.useContext = $0 })
                ).toggleStyle(.switch).controlSize(.small).labelsHidden()
            }
        }.disabled(model.privateMode || !model.correctDictations)
    }

    private var apps: some View {
        VStack(alignment: .leading, spacing: 9) {
            PanelGroup("Ausnahmen je App") {
                PreferenceRow(
                    "Kontext und Anruferkennung ausschließen",
                    icon: "app.dashed"
                ) {
                    Button("App auswählen …") {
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
                            Text("Kontext aus").foregroundStyle(Color.supportingText)
                            Button {
                                updateApp(id, rule: "")
                            } label: {
                                Image(systemName: "minus.circle")
                            }
                            .buttonStyle(.borderless).accessibilityLabel("Ausnahme löschen")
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
        PanelGroup("Statistik") {
            PreferenceRow(
                "Wörter und Diktierzeit zählen",
                icon: "chart.bar"
            ) {
                toggle("Statistik", "stats")
            }
            FineLine()
            PreferenceRow("Tipptempo", icon: "keyboard") {
                Button("\(model.settings.int("typingWpm")) Wörter/Min.") {
                    input = String(model.settings.int("typingWpm"))
                    editTempo = true
                }
                .buttonStyle(TextAction())
                .popover(isPresented: $editTempo) {
                    VStack(alignment: .leading, spacing: 13) {
                        Text("Wörter pro Minute").font(.headline)
                        TextField("1 bis 500", text: $input).textFieldStyle(.roundedBorder)
                        HStack {
                            Button("Abbrechen") { editTempo = false }.keyboardShortcut(.cancelAction)
                            Spacer()
                            Button("Sichern") {
                                guard let speed = Int(input), (1...500).contains(speed) else { return }
                                model.storage("typingWpm", speed)
                                editTempo = false
                            }.keyboardShortcut(.defaultAction).disabled(!(1...500).contains(Int(input) ?? 0))
                        }
                    }.frame(width: 214).padding(17).protectedWhileLocked(model.isLocked)
                }
            }
        }.disabled(model.privateMode)
    }
}
