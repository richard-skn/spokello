import SwiftUI

struct MeetingPage: View {
    @EnvironmentObject private var model: AppModel
    var body: some View { MeetingContent(session: model.meeting).id(model.meeting.draftID) }
}

private struct MeetingContent: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var session: MeetingSession
    @UIState private var confirmation: Confirmation?
    @UIState private var section = Section.notes
    @UIState private var allHighlights = false

    private enum Section: String, CaseIterable {
        case notes = "Stichpunkte"
        case decisions = "Entscheidungen"
        case tasks = "Aufgaben"

        var placeholder: String {
            switch self {
            case .notes: "Wichtige Punkte aus dem Gespräch …"
            case .decisions: "Was habt ihr entschieden?"
            case .tasks: "Wer übernimmt was bis wann?"
            }
        }
    }

    private enum Confirmation {
        case send(MeetingPlan)
        case saveText, discard
        var title: String {
            switch self {
            case .send(let plan): "Ton an \(plan.provider) senden?"
            case .saveText: "Bisherigen Text sichern und Ton löschen?"
            case .discard: "Meeting verwerfen?"
            }
        }
    }

    private var unavailable: Bool { !session.available(model) }

    var body: some View {
        PageColumn {
            PageTitle("Meetings", "Nimm bis zu 60 Minuten auf und halte Aufgaben und Entscheidungen fest.")
            if model.privateMode {
                PanelGroup {
                    PreferenceRow("Privatmodus aktiv", "Meetings sind währenddessen ausgeschaltet.", icon: "lock") {
                        Button("Datenschutz") { model.navigate(.privacy) }
                    }
                }
            } else {
                switch session.phase {
                case .idle, .choosing: preparation
                case .starting, .recording: capture
                case .stopped, .transcribing, .complete: processing
                }
                if let issue = session.issue {
                    HelpLine(issue, icon: "exclamationmark.triangle").foregroundStyle(Color.primary)
                }
                if session.missingAppAudio {
                    HelpLine(
                        "Von der gewählten App kam bisher kein hörbarer Ton. Prüfe ihre Audioausgabe.",
                        icon: "speaker.slash")
                }
                notes
                if !session.highlights.isEmpty { suggestions }
                if !session.transcript.isEmpty {
                    PanelGroup("Transkript · Beginn jedes Abschnitts in Minuten und Sekunden") {
                        Text(session.transcript).textSelection(.enabled).lineSpacing(3)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(16)
                    }
                }
            }
        }
        .alert(
            confirmation?.title ?? "",
            isPresented: Binding(get: { confirmation != nil }, set: { if !$0 { confirmation = nil } }),
            presenting: confirmation
        ) { action in
            Button("Abbrechen", role: .cancel) {}
            switch action {
            case .send(let plan):
                Button("An \(plan.provider) senden") { session.transcribe(plan, model: model) }
            case .saveText:
                Button("Text sichern") { session.saveNote(model) }
            case .discard:
                Button("Verwerfen", role: .destructive) { session.discard() }
            }
        } message: { action in
            switch action {
            case .send(let plan):
                Text(
                    "Stimmen alle Beteiligten der Übermittlung an \(plan.provider) zu? Die ausstehenden Tonabschnitte gehen zur Transkription an diesen Dienst. Das kann Kosten verursachen. Deine eigenen Notizen bleiben hier."
                )
            case .saveText:
                Text(
                    "Die Notiz enthält deine Einträge und bereits erkannten Text. Ausstehende Tonabschnitte gehen verloren."
                )
            case .discard:
                Text(
                    "Ton, Transkript und eigene Einträge werden gelöscht. Bereits gesendeter Ton lässt sich nicht zurückholen."
                )
            }
        }
        .onChange(of: model.prefs.microphone) { _, _ in session.consent = false }
        .onChange(of: model.isLocked) { _, locked in if locked { confirmation = nil } }
        .onDisappear {
            if session.phase == .idle || session.phase == .choosing { session.removeSource() }
        }
    }

    private var preparation: some View {
        VStack(alignment: .leading, spacing: 13) {
            PanelGroup {
                MeetingReminderRow()
                FineLine()
                MicrophoneControl()
                if #available(macOS 15.2, *) {
                    FineLine()
                    PreferenceRow(
                        session.sourceName.map { "App-Ton · \($0)" } ?? "App-Ton hinzufügen",
                        session.sourceName == nil
                            ? "Optional für Online-Meetings. Wähle in macOS genau eine App."
                            : "Alle Töne dieser App können hörbar sein, auch aus anderen Tabs. Verwende Kopfhörer.",
                        icon: "speaker.wave.2"
                    ) {
                        if session.phase == .choosing {
                            Button("Abbrechen") { session.removeSource() }
                        } else if session.sourceName != nil {
                            Button("Entfernen") { session.removeSource() }
                        } else {
                            Button("App wählen …") { session.chooseSource(model) }.disabled(unavailable)
                        }
                    }
                }
            }
            HelpLine(
                "Der Ton bleibt zunächst auf diesem Mac. Nur während der Aufnahme hält Whisperless den Bildschirm wach. Bei Sperre, Ruhezustand oder Beenden gehen ungesicherte Inhalte verloren.",
                icon: "lock")
            HStack(spacing: 16) {
                Toggle("Alle Beteiligten stimmen der Aufnahme zu.", isOn: $session.consent)
                    .toggleStyle(.checkbox).disabled(unavailable)
                Spacer()
                Button("Aufnahme starten") { session.start(model) }
                    .buttonStyle(PrimaryButton())
                    .disabled(!session.canStart(model))
            }
        }
    }

    private var capture: some View {
        PanelGroup {
            HStack(spacing: 12) {
                if session.recording {
                    Image(systemName: "record.circle.fill").foregroundStyle(.red).accessibilityHidden(true)
                } else {
                    ProgressView().controlSize(.small).accessibilityHidden(true)
                }
                Text(session.status).font(.headline)
                if session.recording {
                    Text(MeetingSession.clock(session.elapsed)).font(.title2.monospacedDigit())
                        .accessibilityLabel("Aufnahmedauer \(durationText(session.elapsed))")
                }
                Spacer()
                if session.recording {
                    Button("Beenden") { session.stop() }.buttonStyle(PrimaryButton())
                } else {
                    Button("Abbrechen") { session.cancelStart() }
                }
            }.padding(16)
            FineLine()
            MeetingMeter(name: "Mikrofon", input: session.micLevel)
            if let app = session.sourceName { MeetingMeter(name: app, input: session.appLevel) }
            FineLine()
            PreferenceRow(
                "Nur auf diesem Mac",
                "Der Bildschirm bleibt während der Aufnahme wach, höchstens 60 Minuten. Beim Sperren geht das Meeting verloren."
            ) {
                Button("Verwerfen …", role: .destructive) {
                    if session.recording { session.stop() } else { session.cancelStart() }
                    confirmation = .discard
                }
            }
        }
    }

    private var processing: some View {
        let plan = MeetingPlan(model.prefs)
        let inputs = session.sourceName.map { "Mikrofon und \($0)" } ?? "Mikrofon"
        let local = plan.local
        return VStack(alignment: .leading, spacing: 10) {
            PanelGroup {
                PreferenceRow(
                    session.status, "\(MeetingSession.clock(session.elapsed)) · \(inputs)", icon: "waveform"
                ) {
                    if session.phase == .transcribing {
                        Button("Abbrechen") { session.cancelTranscription() }
                    } else {
                        Button("Verwerfen …", role: .destructive) { confirmation = .discard }
                        Button("Als Notiz sichern") {
                            if session.phase == .stopped { confirmation = .saveText } else { session.saveNote(model) }
                        }
                        .buttonStyle(PrimaryButton())
                        .disabled(unavailable || (!session.hasNotes && session.transcript.isEmpty))
                    }
                }
                if session.phase == .transcribing {
                    ProgressView(value: Double(session.part), total: Double(max(1, session.count)))
                        .accessibilityLabel(session.status).padding([.horizontal, .bottom], 16)
                } else if session.phase == .stopped {
                    FineLine()
                    PreferenceRow(
                        local ? "Auf diesem Mac transkribieren" : "Transkription mit \(plan.provider)",
                        model.speechReady
                            ? (local
                                ? "Der Ton bleibt auf deinem Mac."
                                : "Erst nach deiner Bestätigung wird Ton gesendet.")
                            : "Richte zuerst die Spracherkennung unter „Anbieter“ ein.",
                        icon: local ? "laptopcomputer" : "cloud"
                    ) {
                        if model.speechReady {
                            let action = session.part == 0 ? "Transkribieren" : "Fortsetzen"
                            Button(local ? action : action + " …") {
                                if local {
                                    session.transcribe(plan, model: model)
                                } else {
                                    confirmation = .send(plan)
                                }
                            }
                            .buttonStyle(PrimaryButton()).disabled(unavailable)
                        } else {
                            Button("Anbieter") { model.navigate(.account) }
                        }
                    }
                }
            }
            HelpLine(
                session.phase == .complete
                    ? "Der Ton ist nicht mehr verfügbar. Sichere den Text vor dem Sperren, dem Bildschirmruhezustand oder dem Beenden als Notiz."
                    : "Der Bildschirm kann jetzt wieder in den Ruhezustand wechseln. Wie beim Sperren oder Beenden geht dann das ungesicherte Meeting verloren.",
                icon: "lock")
        }
    }

    private var entry: Binding<String> {
        switch section {
        case .notes: $session.notes
        case .decisions: $session.decisions
        case .tasks: $session.tasks
        }
    }

    private var suggestions: some View {
        let items = session.highlights
        return PanelGroup("Aus dem Transkript · lokal vorgeschlagen") {
            ForEach(items.prefix(allHighlights ? items.count : 3)) { item in
                if item != items.first { FineLine() }
                PreferenceRow(item.decision ? "Entscheidung" : "Aufgabe", item.sentence) {
                    Button("Übernehmen") {
                        session.accept(item)
                        section = item.decision ? .decisions : .tasks
                    }
                    .accessibilityLabel("Übernehmen, " + item.sentence)
                }
            }
            if items.count > 3 {
                FineLine()
                Button(allHighlights ? "Weniger anzeigen" : "\(items.count - 3) weitere Vorschläge") {
                    allHighlights.toggle()
                }.buttonStyle(TextAction()).padding(12)
            }
        }
    }

    private var notes: some View {
        PanelGroup {
            VStack(alignment: .leading, spacing: 14) {
                TextField("Titel des Meetings", text: $session.title)
                    .textFieldStyle(.plain).font(NoteStyle.title).accessibilityLabel("Titel des Meetings")
                ChoiceStrip(
                    title: "Abschnitt der Notiz", selection: $section,
                    choices: Section.allCases.map { ($0, $0.rawValue) })
                ZStack(alignment: .topLeading) {
                    if entry.wrappedValue.isEmpty {
                        Text(section.placeholder).foregroundStyle(Color.supportingText)
                            .padding(.top, 5).padding(.leading, 5)
                            .allowsHitTesting(false).accessibilityHidden(true)
                    }
                    TextEditor(text: entry).scrollContentBackground(.hidden).autocorrectionDisabled()
                        .accessibilityLabel(section.rawValue).id(section)
                }.font(NoteStyle.body).frame(minHeight: 124).padding(.horizontal, -4)
            }.padding(20)
            if session.phase == .idle, session.hasNotes || !session.title.isEmpty {
                FineLine()
                HStack {
                    Button("Verwerfen …", role: .destructive) { confirmation = .discard }.buttonStyle(TextAction())
                    Spacer()
                    Button("Als Notiz sichern") { session.saveNote(model) }
                        .buttonStyle(SecondaryButton()).disabled(unavailable || !session.hasNotes)
                }.padding(.horizontal, 16).padding(.vertical, 12)
            }
        }
    }
}

private struct MeetingReminderRow: View {
    @EnvironmentObject private var model: AppModel
    @UIState private var showApps = false
    private static let supported = MeetingDetection.supported

    var body: some View {
        PreferenceRow(
            "Anrufe erkennen",
            Self.supported
                ? (model.prefs.detectsMeetings
                    ? "Aktiv bei Mikrofonzugriff. Die Aufnahme startest du selbst."
                    : "Bei Mikrofonaktivität nachfragen. Die Aufnahme startest du selbst.")
                : "Die Erkennung benötigt die Audio-Prozessliste von macOS 14.2 oder neuer.",
            icon: "bell"
        ) {
            HStack(spacing: 14) {
                Button("Apps …") { showApps = true }.buttonStyle(TextAction())
                    .accessibilityLabel("Apps für die Anruferkennung")
                Toggle("Anrufe erkennen", isOn: $model.prefs.detectsMeetings)
                    .toggleStyle(.switch).controlSize(.small).labelsHidden()
            }.disabled(!Self.supported || !model.meeting.available(model))
        }
        .sheet(isPresented: $showApps) { MeetingAppsView().protectedWhileLocked(model.isLocked) }
        .onChange(of: model.isLocked) { _, locked in if locked { showApps = false } }
    }
}

struct MeetingAppsView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @UIState private var issue = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Anrufe erkennen").font(.title2.bold()).accessibilityAddTraits(.isHeader)
            Text(
                "Whisperless prüft auf diesem Mac, welche App das Mikrofon verwendet. Dabei liest es weder Ton noch Fenstertitel oder Webseiten aus."
            )
            Text(
                "Zoom, Teams, FaceTime, Webex, Slack, Discord, gängige Messenger und Browser sind bereits enthalten. Auch eine Sprachnachricht kann einen Hinweis auslösen."
            )
            .foregroundStyle(Color.supportingText)
            HStack {
                Text("Weitere Apps").font(.headline)
                Spacer()
                Button("App auswählen …", action: add).buttonStyle(SecondaryButton())
                    .disabled(!model.meeting.available(model))
            }
            if !model.prefs.meetingApps.isEmpty {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(model.prefs.meetingApps.keys.sorted(), id: \.self) { id in
                            let name = model.prefs.meetingApps[id] ?? id
                            FineLine()
                            PreferenceRow(
                                name, model.prefs.excludes(id) ? "Im Datenschutz ausgeschlossen" : "", icon: "app"
                            ) {
                                Button("Entfernen") {
                                    model.prefs.meetingApps[id] = nil
                                    issue = ""
                                }.buttonStyle(TextAction()).accessibilityLabel(name + " entfernen")
                            }
                        }
                    }
                }.frame(height: min(155, CGFloat(model.prefs.meetingApps.count) * 65))
            }
            if !issue.isEmpty { HelpLine(issue, icon: "info.circle") }
            HelpLine(
                "Im Privatmodus und für Apps mit „Kontext & Lernen aus“ bleiben Hinweise aus.", icon: "hand.raised")
            HStack {
                Spacer()
                Button("Fertig") { dismiss() }.buttonStyle(PrimaryButton()).keyboardShortcut(.defaultAction)
            }
        }.lineSpacing(2).fixedSize(horizontal: false, vertical: true).padding(24).frame(width: 498)
            .background(Color.page)
    }

    private func add() {
        issue = ""
        let draft = model.meeting.draftID
        guard let app = chooseApplication(), model.meeting.available(model), draft == model.meeting.draftID
        else { return }
        if app.id.caseInsensitiveCompare(Bundle.main.bundleIdentifier ?? "app.whisperless.macos") == .orderedSame {
            issue = "Whisperless ignoriert immer sein eigenes Mikrofon."
        } else if model.prefs.excludes(app.id) {
            issue = "Diese App ist unter Datenschutz ausgeschlossen."
        } else if MeetingHint.match(app.id, excluding: [], including: model.prefs.meetingApps) != nil {
            issue = "Diese App ist bereits enthalten."
        } else {
            model.prefs.meetingApps[app.id] = app.name
        }
    }
}

private struct MeetingMeter: View {
    let name: String
    @ObservedObject var input: InputLevel

    var body: some View {
        HStack(spacing: 12) {
            Text(name).lineLimit(1).frame(width: 115, alignment: .leading)
            ProgressView(value: input.value).accessibilityLabel(name + ", Pegel")
                .accessibilityValue("\(Int(input.value * 100)) Prozent")
        }.padding(.horizontal, 16).padding(.vertical, 12)
    }
}
