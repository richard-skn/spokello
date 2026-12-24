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
            case .notes: tr("Wichtige Punkte aus dem Gespräch …")
            case .decisions: tr("Was habt ihr entschieden?")
            case .tasks: tr("Wer übernimmt was bis wann?")
            }
        }
    }

    private enum Confirmation {
        case send(MeetingPlan)
        case saveText, discard
        var title: String {
            switch self {
            case .send(let plan):
                plan.automaticText.isEmpty
                    ? tr("Ton an {0} senden?", plan.provider) : tr("Transkribieren und analysieren?")
            case .saveText: tr("Bisherigen Text sichern und Ton löschen?")
            case .discard: tr("Meeting verwerfen?")
            }
        }
    }

    private var unavailable: Bool { !session.available(model) }

    var body: some View {
        PageColumn {
            if model.privateMode {
                PanelGroup {
                    PreferenceRow(
                        tr("Privatmodus aktiv"), tr("Meetings sind währenddessen ausgeschaltet."), icon: "lock"
                    ) {
                        Button(tr("Datenschutz")) { model.navigate(.privacy) }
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
                        tr("Von der gewählten App kam bisher kein hörbarer Ton. Prüfe ihre Audioausgabe."),
                        icon: "speaker.slash")
                }
                if session.phase != .idle || session.hasUnsavedContent || writing {
                    notes
                }
                if session.phase == .complete && !session.transcript.isEmpty {
                    ReportView(
                        source: session.transcript, analysis: session.analysis, accept: session.accept,
                        title: session.title)
                }
                if !session.highlights.isEmpty { suggestions }
                if session.phase == .idle { library }
                if !session.transcript.isEmpty {
                    PanelGroup(tr("Transkript")) {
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
            Button(tr("Abbrechen"), role: .cancel) {}
            switch action {
            case .send(let plan):
                Button(plan.local ? tr("Transkribieren und analysieren") : tr("Übertragung freigeben")) {
                    session.transcribe(plan, model: model)
                }
            case .saveText:
                Button(tr("Text sichern")) { session.saveNote(model) }
            case .discard:
                Button(tr("Verwerfen"), role: .destructive) { session.discard() }
            }
        } message: { action in
            switch action {
            case .send(let plan):
                let provider = SpeechCatalog.name(SpeechCatalog.provider(plan.automaticText))
                let message =
                    plan.local
                    ? tr("Die Transkription läuft auf diesem Mac.")
                    : tr("Der ausstehende Ton geht an {0}.", plan.provider)
                let analysis =
                    plan.automaticText.isEmpty ? "" : tr(" Danach erhält {0} das Transkript zur Analyse.", provider)
                Text(tr("{0}{1} Stimmen alle Beteiligten zu? Es können API-Kosten entstehen.", message, analysis))
            case .saveText:
                Text(
                    tr(
                        "Die Notiz enthält deine Einträge und bereits erkannten Text. Ausstehende Tonabschnitte gehen verloren."
                    )
                )
            case .discard:
                Text(
                    tr(
                        "Ton, Transkript und eigene Einträge werden gelöscht. Bereits gesendeter Ton lässt sich nicht zurückholen."
                    )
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
                Toggle(tr("Anrufe erkennen"), isOn: $model.prefs.detectsMeetings)
                    .toggleStyle(SpokelloSwitch()).controlSize(.small)
                    .disabled(!MeetingDetection.supported || unavailable)
                    .help(tr("Erkennt Mikrofonaktivität von Anruf-Apps ab macOS 14.2."))
                Button {
                    showApps = true
                } label: {
                    Image(systemName: "slider.horizontal.3")
                }
                .buttonStyle(.plain).accessibilityLabel(tr("Apps für die Anruferkennung")).help(tr("Apps auswählen"))
                .disabled(unavailable)
                Spacer(minLength: 0)
                if session.armedFor == nil {
                    Button(tr("Automatisch …")) { preparationMode = .automatic }.buttonStyle(SecondaryButton())
                        .disabled(!MeetingDetection.supported || unavailable)
                        .help(tr("Den nächsten Anruf einer bestimmten App vorab freigeben."))
                }
                Button {
                    preparationMode = .manual
                } label: {
                    Label(tr("Aufnahme starten"), systemImage: "record.circle")
                }.buttonStyle(PrimaryButton()).disabled(unavailable)
            }
            if let armed = session.armedFor {
                PanelGroup {
                    PreferenceRow(
                        tr("Nächster Anruf · {0}", armed.app), tr("Automatischer Start freigegeben"),
                        icon: "clock.badge.checkmark"
                    ) {
                        Button(tr("Deaktivieren")) { session.removeSource() }
                    }
                }
            } else if let suggestion = session.suggestion {
                Label(tr("{0} erkannt", suggestion.app), systemImage: "phone").foregroundStyle(Color.whisper)
            }
            DisclosureGroup(tr("Anruferkennung prüfen")) {
                MeetingInspection(detection: model.meetingDetection, session: session, showApps: $showApps)
            }.disclosureGroupStyle(DetailButton())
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
                Text(tr("Gespeicherte Meetings")).font(.headline)
                Spacer()
                if !session.hasUnsavedContent {
                    Button(writing ? tr("Schließen") : tr("Neue Mitschrift")) { writing.toggle() }
                        .buttonStyle(TextAction()).disabled(unavailable)
                }
            }
            if entries.isEmpty && !writing && !session.hasUnsavedContent {
                EmptyMessage(icon: "person.2", title: tr("Noch keine Meetings"), hint: "")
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
                                .dateTime.day().month(.abbreviated).year().locale(AppLanguage.locale))
                        )
                        .foregroundStyle(Color.supportingText).font(.callout)
                        Image(systemName: "chevron.right").foregroundStyle(Color.whisper)
                    }.padding(16).frame(maxWidth: .infinity).panelSurface().contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
            if more {
                Button(tr("Weitere Meetings")) {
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
                        .accessibilityLabel(tr("Aufnahmedauer {0}", durationText(session.elapsed)))
                }
                Spacer()
                if session.recording {
                    Button(tr("Beenden")) { session.stop() }.buttonStyle(PrimaryButton())
                } else {
                    Button(tr("Abbrechen")) { session.cancelStart() }
                }
            }.padding(16)
            FineLine()
            MeetingMeter(name: tr("Mikrofon"), input: session.micLevel)
            if let app = session.sourceName { MeetingMeter(name: app, input: session.appLevel) }
        }
    }

    private var processing: some View {
        let plan = MeetingPlan(model.prefs)
        let inputs = session.sourceName.map { tr("Mikrofon und {0}", $0) } ?? tr("Mikrofon")
        let local = plan.local
        return VStack(alignment: .leading, spacing: 10) {
            PanelGroup {
                PreferenceRow(
                    session.status, session.phase == .transcribing ? inputs : "\(MeetingSession.clock(session.elapsed)) · \(inputs)",
                    icon: "waveform"
                ) {
                    if session.phase == .transcribing {
                        Button(tr("Abbrechen")) { session.cancelTranscription() }
                    } else {
                        Button(tr("Verwerfen …"), role: .destructive) { confirmation = .discard }
                        Button(tr("Als Notiz sichern")) {
                            if session.phase == .stopped { confirmation = .saveText } else { session.saveNote(model) }
                        }
                        .buttonStyle(PrimaryButton())
                        .disabled(unavailable || (!session.hasNotes && session.transcript.isEmpty))
                    }
                }
                if session.phase == .transcribing {
                    // A one-part meeting has no measurable intermediate progress.
                    ProgressView(value: session.count > 1 ? Double(session.part) : nil, total: Double(max(1, session.count)))
                        .progressViewStyle(.linear)
                        .accessibilityLabel(session.status).padding([.horizontal, .bottom], 16)
                } else if session.phase == .stopped {
                    FineLine()
                    PreferenceRow(
                        local ? tr("Auf diesem Mac transkribieren") : tr("Transkription mit {0}", plan.provider),
                        model.speechReady(for: .meeting)
                            ? SpeechCatalog.title(plan.model)
                            : tr("Richte zuerst die Spracherkennung unter „Anbieter“ ein."),
                        icon: local ? "laptopcomputer" : "cloud"
                    ) {
                        if model.speechReady(for: .meeting) {
                            let action = session.part == 0 ? tr("Transkribieren") : tr("Fortsetzen")
                            Button(local && plan.automaticText.isEmpty ? action : action + " …") {
                                if local && plan.automaticText.isEmpty {
                                    session.transcribe(plan, model: model)
                                } else {
                                    confirmation = .send(plan)
                                }
                            }
                            .buttonStyle(PrimaryButton()).disabled(unavailable)
                        } else {
                            Button(tr("Anbieter")) { model.navigate(.account) }
                        }
                    }
                }
            }
            HelpLine(tr("Ungesicherte Inhalte gehen beim Sperren, Ruhezustand oder Beenden verloren."), icon: "lock")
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
        return PanelGroup(tr("Aus dem Transkript · lokal vorgeschlagen")) {
            ForEach(items.prefix(allHighlights ? items.count : 3)) { item in
                if item != items.first { FineLine() }
                PreferenceRow(item.decision ? tr("Entscheidung") : tr("Aufgabe"), item.sentence) {
                    Button(tr("Übernehmen")) {
                        session.accept(item)
                        section = item.decision ? .decisions : .tasks
                    }
                    .accessibilityLabel(tr("Übernehmen, ") + item.sentence)
                }
            }
            if items.count > 3 {
                FineLine()
                Button(allHighlights ? tr("Weniger anzeigen") : tr("{0} weitere Vorschläge", items.count - 3)) {
                    allHighlights.toggle()
                }.buttonStyle(TextAction()).padding(12)
            }
        }
    }

    private var notes: some View {
        PanelGroup {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top) {
                    TextField(tr("Titel des Meetings"), text: $session.title, axis: .vertical)
                        .lineLimit(1...3)
                        .textFieldStyle(.plain).font(NoteStyle.title).accessibilityLabel(tr("Titel des Meetings"))
                        .onChange(of: session.title) { _, title in
                            if title.contains(where: \.isNewline) {
                                session.title = title.split(whereSeparator: \.isNewline).joined(separator: " ")
                            }
                        }
                    if !session.active, session.hasNotes || !session.transcript.isEmpty {
                        AppointmentButton(title: session.title, summary: session.noteSummary, transcript: session.transcript)
                    }
                }
                ChoiceStrip(
                    title: tr("Abschnitt der Notiz"), selection: $section,
                    choices: Section.allCases.map { ($0, AppLanguage.localized($0.rawValue)) })
                ZStack(alignment: .topLeading) {
                    if entry.wrappedValue.isEmpty {
                        Text(section.placeholder).foregroundStyle(Color.supportingText)
                            .padding(.top, 5).padding(.leading, 5)
                            .allowsHitTesting(false).accessibilityHidden(true)
                    }
                    TextEditor(text: entry).scrollContentBackground(.hidden).autocorrectionDisabled()
                        .accessibilityLabel(AppLanguage.localized(section.rawValue)).id(section)
                }.font(NoteStyle.body).frame(minHeight: 124).padding(.horizontal, -4)
            }.padding(20)
            if session.phase == .idle, session.hasNotes || !session.title.isEmpty {
                FineLine()
                HStack {
                    Button(tr("Verwerfen …"), role: .destructive) { confirmation = .discard }.buttonStyle(
                        TextAction())
                    Spacer()
                    Button(tr("Als Notiz sichern")) { session.saveNote(model) }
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
            Text(tr("Anrufe erkennen")).font(.title2.bold()).accessibilityAddTraits(.isHeader)
            Text(
                tr(
                    "Spokello prüft auf diesem Mac, welche App das Mikrofon verwendet. Die Erkennung hört keinen Ton ab."
                )
            )
            Text(
                tr(
                    "Zoom, Teams, FaceTime, Webex, Slack, Discord, gängige Messenger und Browser sind bereits enthalten. Auch eine Sprachnachricht kann einen Hinweis auslösen."
                )
            )
            .foregroundStyle(Color.supportingText)
            if model.prefs.detectsMeetings {
                Toggle(tr("Plattform im Browser erkennen"), isOn: $model.prefs.recognizesMeetingSites)
                    .toggleStyle(SpokelloSwitch()).disabled(!model.meeting.available(model))
                HelpLine(
                    tr(
                        "Bei einem Mikrofonhinweis die Adresse der aktiven Browserseite lokal prüfen, etwa für Google Meet oder Teams. Keine Speicherung und kein automatischer Aufnahmestart."
                    ))
            }
            HStack {
                Text(tr("Weitere Apps")).font(.headline)
                Spacer()
                Button(tr("App auswählen …"), action: add).buttonStyle(SecondaryButton())
                    .disabled(!model.meeting.available(model))
            }
            if !model.prefs.meetingApps.isEmpty {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(model.prefs.meetingApps.keys.sorted(), id: \.self) { id in
                            let name = model.prefs.meetingApps[id] ?? id
                            FineLine()
                            PreferenceRow(
                                name, model.prefs.excludes(id) ? tr("Im Datenschutz ausgeschlossen") : "", icon: "app"
                            ) {
                                Button(tr("Entfernen")) {
                                    model.prefs.meetingApps[id] = nil
                                    issue = ""
                                }.buttonStyle(TextAction()).accessibilityLabel(tr("{0} entfernen", name))
                            }
                        }
                    }
                }.frame(height: min(155, CGFloat(model.prefs.meetingApps.count) * 65))
            }
            if !issue.isEmpty { HelpLine(issue, icon: "info.circle") }
            HelpLine(
                tr("Privatmodus und App-Ausnahmen unter „Datenschutz“ haben Vorrang."), icon: "hand.raised")
            HStack {
                Spacer()
                Button(tr("Fertig")) { dismiss() }.buttonStyle(PrimaryButton()).keyboardShortcut(.defaultAction)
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
            issue = tr("Spokello ignoriert immer sein eigenes Mikrofon.")
        } else if model.prefs.excludes(app.id) {
            issue = tr("Diese App ist unter Datenschutz ausgeschlossen.")
        } else if MeetingHint.match(app.id, excluding: [], including: model.prefs.meetingApps) != nil {
            issue = tr("Diese App ist bereits enthalten.")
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
            ProgressView(value: input.value).accessibilityLabel(tr("{0}, Pegel", name))
                .accessibilityValue(tr("{0} Prozent", Int(input.value * 100)))
        }.padding(.horizontal, 16).padding(.vertical, 12)
    }
}
