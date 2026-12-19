import SwiftUI
import UniformTypeIdentifiers

struct GeneralPage: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        PageColumn {
            PageTitle("Allgemein")
            PanelGroup("Auf diesem Mac") {
                LoginRow()
                FineLine()
                PreferenceRow("Erscheinungsbild", icon: "circle.lefthalf.filled") {
                    Picker("Erscheinungsbild", selection: $model.prefs.appearance) {
                        Text("System").tag("system")
                        Text("Hell").tag("light")
                        Text("Dunkel").tag("dark")
                    }.pickerStyle(.segmented).frame(width: 215).labelsHidden()
                }
                FineLine()
                PreferenceRow(
                    "Einrichtung wiederholen", "Deine bestehenden Einstellungen bleiben erhalten.",
                    icon: "slider.horizontal.3"
                ) {
                    Button("Einrichtung öffnen") { model.goToStep(0) }.disabled(model.busy)
                }
            }
            PanelGroup("Einfügen") {
                PreferenceRow(
                    "Einfügefenster anzeigen",
                    model.prefs.showInsertionPanel
                        ? "Öffnet die Zielauswahl, wenn das Feld fehlt oder das Einfügen unklar bleibt."
                        : "Ohne eindeutige Bestätigung bleibt das Diktat still in der Menüleiste.",
                    icon: "text.bubble"
                ) {
                    Toggle("Einfügefenster anzeigen", isOn: $model.prefs.showInsertionPanel)
                        .toggleStyle(.switch).controlSize(.small).labelsHidden()
                }
                FineLine()
                PreferenceRow(
                    "Unsichere Korrekturen prüfen",
                    model.prefs.reviewCorrections
                        ? "Bei Zweifeln kannst du die Korrektur vor dem Einfügen prüfen."
                        : "Bei Zweifeln fügt Whisperless deinen ursprünglichen Wortlaut ein.",
                    icon: "text.badge.checkmark"
                ) {
                    Toggle("Unsichere Korrekturen prüfen", isOn: $model.prefs.reviewCorrections)
                        .toggleStyle(.switch).controlSize(.small).labelsHidden()
                }
            }
            PanelGroup("Systemzugriff") {
                PreferenceRow(
                    "Berechtigungen",
                    model.permissionsReady
                        ? "Mikrofon und Einfügen sind freigegeben."
                        : "Prüfe den Mikrofonzugriff und die Freigabe zum Einfügen.",
                    icon: model.permissionsReady ? "checkmark.shield" : "shield"
                ) {
                    Button("Verwalten …") { model.navigate(.permissions) }
                }
            }
            PanelGroup("Über die App") {
                HStack(spacing: 16) {
                    Wordmark(size: 16)
                    Spacer()
                    Text((Bundle.main.infoDictionary?["WhisperlessVersion"] as? String) ?? "Lokaler Test")
                        .foregroundStyle(.secondary).textSelection(.enabled)
                }.padding(16)
            }
            HelpLine(
                "Wenn du das Fenster schließt, bleiben deine Kürzel aktiv. Über das Symbol in der Menüleiste öffnest oder beendest du Whisperless.",
                icon: "menubar.rectangle")
        }.onAppear { model.updateSystem() }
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
        Menu {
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
        } label: {
            Text(description(current))
        }
        .frame(width: 157).accessibilityLabel(name).accessibilityValue(description(current))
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
    private var exceptions: [String] { Array(Set(model.prefs.excluded + model.prefs.disableLearning)).sorted() }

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
            PageTitle("Datenschutz", "Du legst fest, was auf deinem Mac bleibt und was ein Diktat ergänzt.")
            PanelGroup {
                PreferenceRow(
                    "Privatmodus",
                    "Pausiert Verlauf, Tonablage, Statistik und Lernen. Chat und Wörterbuch bleiben ungenutzt. Bewusst gesicherte Notizen bleiben möglich.",
                    icon: "hand.raised"
                ) {
                    toggle("Privatmodus", "privateMode")
                }
            }
            VStack(alignment: .leading, spacing: 10) {
                HelpLine(
                    model.prefs.isLocal
                        ? "Lokale Modelle verarbeiten die Sprache auf diesem Mac. Die lokale Datenbank ist durch macOS-Dateirechte geschützt und hat keine eigene Verschlüsselung."
                        : "Die Spracherkennung läuft auch im Privatmodus über \(model.prefs.providerName). Die lokale Datenbank ist durch macOS-Dateirechte geschützt und hat keine eigene Verschlüsselung.",
                    icon: "lock")
                if !model.prefs.isLocal && model.textProcessingEnabled {
                    Link(
                        "Datenverarbeitung bei OpenAI ↗",
                        destination: URL(string: "https://developers.openai.com/api/docs/guides/your-data")!
                    )
                    .font(.callout)
                }
            }
            retention
            context
            apps
            statistics
            PanelGroup("Daten löschen") {
                PreferenceRow(
                    "Lokal gespeicherte Inhalte", "Notizen löschst du einzeln direkt in den Notizen.", icon: "trash"
                ) {
                    Menu("Auswählen") {
                        clear(
                            "clearText", "Verlaufstexte löschen",
                            "Ton, Notizen, Wörterbuch und Zähler bleiben bestehen.")
                        clear(
                            "clearAudio", "Aufnahmen löschen", "Nur die gespeicherten Tonaufnahmen werden gelöscht.")
                        clear(
                            "clearHistory", "Gesamten Verlauf löschen",
                            "Alle Verlaufstexte und Aufnahmen werden gelöscht. Notizen, Wörterbuch und Zähler bleiben bestehen."
                        )
                        Divider()
                        clear(
                            "clearKnowledge", "Wörterbuch löschen",
                            "Alle Einträge, Lernbelege und Sperren aller Projekte werden gelöscht. Aus bestehendem Verlauf können erneut Vorschläge entstehen."
                        )
                        clear(
                            "resetStats", "Statistik zurücksetzen", "Alle Tageswerte und Wortzähler werden entfernt.")
                    }.frame(width: 157)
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
            PreferenceRow("Textverlauf", "Original, Ergebnis und App-Name", icon: "text.alignleft") {
                RetentionPicker(
                    name: "Textverlauf", current: model.settings.int("historyDays"), disabledAllowed: true
                ) {
                    changeDays("historyDays", $0)
                }
            }
            FineLine()
            PreferenceRow("Tonaufnahmen", "Zum Anhören oder erneuten Transkribieren.", icon: "waveform") {
                Picker("Tonaufnahmen", selection: Binding(get: { audioMode }, set: changeAudio)) {
                    Text("Aus").tag("off")
                    Text("Nur bei Fehlern").tag("failures")
                    Text("Alle Diktate").tag("all")
                }.labelsHidden().frame(width: 157)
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

    private var context: some View {
        PanelGroup("Erkennung verbessern") {
            PreferenceRow(
                "Aktuelles Gespräch berücksichtigen",
                "Bei aktiver OpenAI-Verarbeitung können bis zu 480 Zeichen des offenen Feldes an OpenAI gehen. Das kann Text anderer Personen einschließen.",
                icon: "bubble.left"
            ) {
                Toggle(
                    "Kontext",
                    isOn: Binding(
                        get: { model.prefs.useContext },
                        set: { enable in
                            model.prefs.useContext = enable
                            if !enable {
                                model.projectLinks.removeAll()
                                model.lastContext = nil
                            }
                        })
                ).toggleStyle(.switch).controlSize(.small).labelsHidden()
            }
            FineLine()
            PreferenceRow(
                "Wörterbuch nutzen",
                "Schreibweisen lokal anwenden. Bei aktiver OpenAI-Verarbeitung erhält OpenAI auch passende Begriffe und Hinweise.",
                icon: "book.closed"
            ) {
                Toggle("Wörterbuch", isOn: $model.prefs.useDictionary).toggleStyle(.switch).controlSize(.small)
                    .labelsHidden()
            }
            FineLine()
            PreferenceRow(
                "Aus Diktaten lernen",
                "Projektbegriffe lernen und persönliche Vorschläge bilden. Bei einem Projekt kann Whisperless fünf Sekunden nach dem Einfügen eine einzelne Korrektur im selben Feld vergleichen.",
                icon: "text.badge.checkmark"
            ) {
                toggle("Aus Diktaten lernen", "learning")
            }
            FineLine()
            let available = model.settings.flag("learning") && model.settings.int("historyDays") != 0
            PreferenceRow(
                "Korrekturen ohne Projekt vorschlagen",
                available
                    ? "Nach fünf Sekunden vergleicht Whisperless dein Diktat im selben Feld. Eine geänderte Schreibweise bleibt bis zum Beenden ein Vorschlag. Nur du kannst sie sichern."
                    : "Dafür müssen „Aus Diktaten lernen“ und der Textverlauf eingeschaltet sein.",
                icon: "text.badge.plus"
            ) {
                Toggle(
                    "Korrekturen ohne Projekt vorschlagen",
                    isOn: Binding(get: { model.prefs.learnPersonalCorrections }, set: personalCorrections)
                ).toggleStyle(.switch).controlSize(.small).labelsHidden()
                    .disabled(!available && !model.prefs.learnPersonalCorrections)
            }
        }.disabled(model.privateMode)
    }

    private func personalCorrections(_ enabled: Bool) {
        guard !model.busy, !model.isLocked, !model.closing, !model.privateMode else { return }
        guard !enabled || (model.settings.flag("learning") && model.settings.int("historyDays") != 0) else { return }
        if !enabled {
            model.observing?.stopObserving()
            model.observing = nil
            model.prefs.learnPersonalCorrections = false
            model.suggestions.removeAll { $0.value.flag("correction") }
        }
        do {
            try Core.call("suggestions", ["discardCorrections": true])
            if enabled { model.prefs.learnPersonalCorrections = true }
        } catch { model.showError(error) }
    }

    private var apps: some View {
        VStack(alignment: .leading, spacing: 9) {
            PanelGroup("Ausnahmen je App") {
                PreferenceRow(
                    "App ausschließen",
                    "Die Transkription und deine Fristen gelten weiter. Ausnahmen sperren das Lernen oder zusätzlich alle Kontexthinweise.",
                    icon: "app.dashed"
                ) {
                    Button("App auswählen …") {
                        let panel = NSOpenPanel()
                        panel.allowedContentTypes = [.application]
                        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
                        panel.canChooseDirectories = false
                        panel.allowsMultipleSelection = false
                        guard panel.runModal() == .OK, let url = panel.url,
                            let id = Bundle(url: url)?.bundleIdentifier,
                            !model.busy, !model.prefs.excludes(id)
                        else { return }
                        updateApp(id, rule: "all")
                    }
                }
                ForEach(exceptions, id: \.self) { id in
                    FineLine()
                    PreferenceRow(id) {
                        HStack {
                            Picker(
                                "Ausnahme für \(id)",
                                selection: Binding(
                                    get: {
                                        model.prefs.excludes(id) ? "all" : "learning"
                                    }, set: { updateApp(id, rule: $0) })
                            ) {
                                Text("Kontext & Lernen aus").tag("all")
                                Text("Nur Lernen aus").tag("learning")
                            }.labelsHidden().frame(width: 178)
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
        if rule == "learning" { prefs.disableLearning.append(bundle) }
        model.observing?.stopObserving()
        model.prefs = prefs
    }

    private var statistics: some View {
        PanelGroup("Statistik") {
            PreferenceRow(
                "Wörter und Diktierzeit zählen", "Tageswerte bleiben auch beim Löschen des Verlaufs erhalten.",
                icon: "chart.bar"
            ) {
                toggle("Statistik", "stats")
            }
            FineLine()
            PreferenceRow("Dein Tipptempo", "Grundlage für die geschätzte Zeitersparnis.", icon: "keyboard") {
                Button("\(model.settings.int("typingWpm")) Wörter/Min.") {
                    input = String(model.settings.int("typingWpm"))
                    editTempo = true
                }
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
