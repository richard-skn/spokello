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
        PanelGroup("Deine Notizen") {
            TextField("Titel des Meetings", text: $session.title)
                .textFieldStyle(.plain).font(.headline).padding(16)
            FineLine()
            Picker("Abschnitt", selection: $section) {
                ForEach(Section.allCases, id: \.self) { item in Text(item.rawValue).tag(item) }
            }.labelsHidden().pickerStyle(.segmented).padding(.horizontal, 16).padding(.top, 12)
            TextEditor(text: entry).scrollContentBackground(.hidden)
                .font(.body).frame(minHeight: 100).padding(12).id(section)
                .accessibilityLabel(section.rawValue).autocorrectionDisabled()
            if session.phase == .idle, session.hasNotes || !session.title.isEmpty {
                FineLine()
                HStack {
                    Button("Verwerfen …", role: .destructive) { confirmation = .discard }
                    Spacer()
                    Button("Als Notiz sichern") { session.saveNote(model) }
                        .disabled(unavailable || !session.hasNotes)
                }.padding(12)
            }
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
