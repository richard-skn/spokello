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
    @UIState private var preparationMode: CaptureChoice?
    @UIState private var showApps = false
    @UIState private var writing = false
    @UIState private var entries: [LocalItem] = []
    @UIState private var record: LocalItem?
    @UIState private var limit = 50
    @UIState private var more = false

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
            case .send(let plan):
                plan.automaticText.isEmpty ? "Ton an \(plan.provider) senden?" : "Transkribieren und analysieren?"
            case .saveText: "Bisherigen Text sichern und Ton löschen?"
            case .discard: "Meeting verwerfen?"
            }
        }
    }

    private var unavailable: Bool { !session.available(model) }

    var body: some View {
        PageColumn {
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
                if session.phase != .idle || session.hasUnsavedContent || writing {
                    notes
                }
                if session.phase == .complete && !session.transcript.isEmpty {
                    ReportView(source: session.transcript, analysis: session.analysis, accept: session.accept)
                }
                if !session.highlights.isEmpty { suggestions }
                if session.phase == .idle { library }
                if !session.transcript.isEmpty {
                    PanelGroup("Transkript") {
                        Text(session.transcript).textSelection(.enabled).lineSpacing(3)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(16)
                    }
                }
            }
        }
        .onAppear { refreshRecords() }
        .sheet(item: $preparationMode) { choice in
            CapturePreparation(session: session, automatic: choice == .automatic).protectedWhileLocked(model.isLocked)
        }
        .sheet(item: $record) { item in
            SavedMeeting(record: item).protectedWhileLocked(model.isLocked)
        }
        .sheet(isPresented: $showApps) { MeetingAppsView().protectedWhileLocked(model.isLocked) }
        .alert(
            confirmation?.title ?? "",
            isPresented: Binding(get: { confirmation != nil }, set: { if !$0 { confirmation = nil } }),
            presenting: confirmation
        ) { action in
            Button("Abbrechen", role: .cancel) {}
            switch action {
            case .send(let plan):
                Button(plan.local ? "Transkribieren und analysieren" : "Übertragung freigeben") {
                    session.transcribe(plan, model: model)
                }
            case .saveText:
                Button("Text sichern") { session.saveNote(model) }
            case .discard:
                Button("Verwerfen", role: .destructive) { session.discard() }
            }
        } message: { action in
            switch action {
            case .send(let plan):
                let provider = SpeechCatalog.name(SpeechCatalog.provider(plan.automaticText))
                let message =
                    plan.local
                    ? "Die Transkription läuft auf diesem Mac." : "Der ausstehende Ton geht an \(plan.provider)."
                let analysis =
                    plan.automaticText.isEmpty ? "" : " Danach erhält \(provider) das Transkript zur Analyse."
                Text("\(message)\(analysis) Stimmen alle Beteiligten zu? Es können API-Kosten entstehen.")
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
        .onChange(of: model.isLocked) { _, locked in
            if locked {
                confirmation = nil
                preparationMode = nil
                showApps = false
                record = nil
                entries = []
            } else {
                refreshRecords()
            }
        }
        .onDisappear {
            if session.armedFor == nil && (session.phase == .idle || session.phase == .choosing) {
                session.removeSource()
            }
        }
    }

    private var preparation: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(spacing: 12) {
                Toggle("Anrufe erkennen", isOn: $model.prefs.detectsMeetings)
                    .toggleStyle(.switch).controlSize(.small)
                    .disabled(!MeetingDetection.supported || unavailable)
                    .help("Erkennt Mikrofonaktivität von Anruf-Apps ab macOS 14.2.")
                Button {
                    showApps = true
                } label: {
                    Image(systemName: "slider.horizontal.3")
                }
                .buttonStyle(.plain).accessibilityLabel("Apps für die Anruferkennung").help("Apps auswählen")
                .disabled(unavailable)
                Spacer(minLength: 0)
                if session.armedFor == nil {
                    Button("Automatisch …") { preparationMode = .automatic }.buttonStyle(SecondaryButton())
                        .disabled(!MeetingDetection.supported || unavailable)
                        .help("Den nächsten Anruf einer bestimmten App vorab freigeben.")
                }
                Button {
                    preparationMode = .manual
                } label: {
                    Label("Aufnahme starten", systemImage: "record.circle")
                }.buttonStyle(PrimaryButton()).disabled(unavailable)
            }
            if let armed = session.armedFor {
                PanelGroup {
                    PreferenceRow(
                        "Nächster Anruf · \(armed.app)", "Automatischer Start freigegeben",
                        icon: "clock.badge.checkmark"
                    ) {
                        Button("Deaktivieren") { session.removeSource() }
                    }
                }
            } else if let suggestion = session.suggestion {
                Label("\(suggestion.app) erkannt", systemImage: "phone").foregroundStyle(Color.whisper)
            }
        }
    }

    private func refreshRecords() {
        guard !model.isLocked, !model.privateMode else {
            entries = []
            return
        }
        do {
            let next = try Core.list("meetings", ["limit": 51, "offset": limit - 50])
            entries = Array(entries.prefix(limit - 50)) + next.prefix(50)
            more = next.count > 50
        } catch { model.showError(error) }
    }

    private var library: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Gespeicherte Meetings").font(.headline)
                Spacer()
                if !session.hasUnsavedContent {
                    Button(writing ? "Schließen" : "Neue Mitschrift") { writing.toggle() }
                        .buttonStyle(TextAction()).disabled(unavailable)
                }
            }
            if entries.isEmpty && !writing && !session.hasUnsavedContent {
                EmptyMessage(icon: "person.2", title: "Noch keine Meetings", hint: "")
                    .frame(maxWidth: .infinity).padding(.top, 70)
            }
            ForEach(entries) { item in
                Button {
                    record = item
                } label: {
                    HStack(spacing: 13) {
                        MeetingIdentity(id: item.value.string("sourceId"))
                        VStack(alignment: .leading, spacing: 6) {
                            Text(verbatim: item.title).font(.headline).lineLimit(1)
                            Text(verbatim: item.text.replacingOccurrences(of: "\n", with: " ")).lineLimit(1)
                                .foregroundStyle(Color.supportingText)
                        }.frame(maxWidth: .infinity, alignment: .leading)
                        Text(
                            item.time.formatted(
                                .dateTime.day().month(.abbreviated).year().locale(Locale(identifier: "de_DE")))
                        )
                        .foregroundStyle(Color.supportingText).font(.callout)
                        Image(systemName: "chevron.right").foregroundStyle(Color.whisper)
                    }.padding(16).frame(maxWidth: .infinity).panelSurface().contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
            if more {
                Button("Weitere Meetings") {
                    limit += 50
                    refreshRecords()
                }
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
                        model.speechReady(for: .meeting)
                            ? SpeechCatalog.title(plan.model)
                            : "Richte zuerst die Spracherkennung unter „Anbieter“ ein.",
                        icon: local ? "laptopcomputer" : "cloud"
                    ) {
                        if model.speechReady(for: .meeting) {
                            let action = session.part == 0 ? "Transkribieren" : "Fortsetzen"
                            Button(local && plan.automaticText.isEmpty ? action : action + " …") {
                                if local && plan.automaticText.isEmpty {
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
            HelpLine("Ungesicherte Inhalte gehen beim Sperren, Ruhezustand oder Beenden verloren.", icon: "lock")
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
                "Privatmodus und App-Ausnahmen unter „Datenschutz“ haben Vorrang.", icon: "hand.raised")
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
