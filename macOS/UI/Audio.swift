import AVFoundation
import SwiftUI

private struct SegmentedWave: View {
    @ObservedObject var meter: InputLevel
    let enabled: Bool
    @Environment(\.accessibilityReduceMotion) private var reduce
    var body: some View {
        let level: CGFloat = enabled ? CGFloat(meter.value) : 0
        Canvas { ctx, size in
            let barCount = max(5, Int(size.width / 6))
            let step = size.width / CGFloat(barCount)
            for idx in 0..<barCount {
                let x = CGFloat(idx + 1) / CGFloat(barCount + 1)
                let arc: CGFloat = pow(sin(CGFloat.pi * x), 0.7)
                let h = min(
                    size.height, 3.2 + level * (size.height - 3.2) * arc * (0.79 + 0.21 * cos(97 * x + 3 * level)))
                let w = min(h, 3.1 + level * 0.75)
                let box = CGRect(
                    x: step * (CGFloat(idx) + 0.5) - w / 2, y: (size.height - h) / 2, width: w, height: h)
                ctx.fill(
                    Path(roundedRect: box, cornerRadius: w / 2),
                    with: .color(enabled ? .whisper : .secondary.opacity(0.45)))
            }
        }.frame(height: 26)
            .animation(reduce ? nil : .easeOut(duration: 0.075), value: level)
            .accessibilityElement().accessibilityLabel(tr("Mikrofonpegel")).accessibilityValue(
                enabled ? tr("{0} Prozent", Int(level * 100)) : tr("Aus"))
    }
}

struct MicrophoneControl: View {
    @EnvironmentObject private var model: AppModel

    private var device: String {
        if !model.microphoneAvailable {
            return model.devices.isEmpty ? tr("Kein Gerät verbunden") : tr("Bitte wähle ein anderes Gerät.")
        }
        return model.prefs.microphone.isEmpty ? model.defaultMicrophoneName : ""
    }

    var body: some View {
        VStack(spacing: 0) {
            PreferenceRow(tr("Mikrofon"), device, icon: "mic") {
                HStack(spacing: 9) {
                    let selected = model.prefs.microphone
                    let name =
                        selected.isEmpty
                        ? tr("Systemstandard")
                        : model.devices.first(where: { $0.uid == selected })?.name ?? tr("Nicht verbunden")
                    SettingMenu(tr("Mikrofon"), name, width: 222) {
                        Picker(tr("Mikrofon"), selection: $model.prefs.microphone) {
                            Text(tr("Systemstandard")).tag("")
                            ForEach(model.devices, id: \.uid) { device in Text(device.name).tag(device.uid) }
                            if !model.prefs.microphone.isEmpty && !model.microphoneAvailable {
                                Text(tr("Nicht verbunden")).tag(model.prefs.microphone)
                            }
                        }.labelsHidden().pickerStyle(.inline)
                    }
                    .onChange(of: model.prefs.microphone) { _, _ in model.stopMeter() }
                    Button {
                        model.updateSystem()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .buttonStyle(.borderless).help(tr("Mikrofone aktualisieren"))
                    .accessibilityLabel(tr("Mikrofone aktualisieren"))
                }
            }
            HStack(spacing: 13) {
                if model.hasMic {
                    let testing = model.phase == .listening && model.active?.probe == true
                    Text(model.metering || testing ? tr("Eingangspegel") : tr("Lokal · 12 Sek."))
                        .font(.system(size: 12)).foregroundStyle(Color.supportingText)
                        .fixedSize(horizontal: true, vertical: false)
                    SegmentedWave(meter: model.levels, enabled: model.metering || testing)
                    Button(model.metering ? tr("Test beenden") : tr("Pegel testen")) {
                        if model.metering { model.stopMeter() } else { model.microphoneAccess(test: true) }
                    }
                    .disabled(!model.microphoneAvailable && !model.metering)
                    #if SPOKELLO_DEV
                        .help(tr("Der Pegel ist simuliert. Dein Mikrofon bleibt aus."))
                    #else
                        .help(tr("Prüft den Ton auf deinem Mac, ohne ihn zu speichern oder zu senden."))
                    #endif
                } else if model.micPermission == .restricted {
                    InfoBadge(name: tr("Mikrofonzugriff auf diesem Mac eingeschränkt"))
                    Spacer()
                } else {
                    Text(tr("Erlaube den Zugriff für Diktate und den lokalen Pegeltest."))
                        .font(.system(size: 12)).foregroundStyle(Color.supportingText)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Button(
                        model.micPermission == .notDetermined ? tr("Mikrofon erlauben") : tr("Einstellungen öffnen")
                    ) {
                        model.microphoneAccess(test: false)
                    }
                    #if SPOKELLO_DEV
                        .accessibilityHint(tr("In der Vorschau bleiben deine Mac-Einstellungen unverändert."))
                    #else
                        .accessibilityHint(tr("Öffnet die Mikrofonfreigabe in macOS."))
                    #endif
                }
            }
            .padding(.horizontal, 16).padding(.bottom, 13)
        }.disabled(model.busy || model.keyBusy)
    }
}

struct ProcessingChoice: View {
    @EnvironmentObject private var model: AppModel
    var use: SpeechUse = .dictation
    private var route: Preferences { model.prefs.forUse(use) }

    var body: some View {
        if use != .meeting && route.supportsLive {
            PreferenceRow(tr("Verarbeitung"), icon: "waveform.path") {
                ChoiceStrip(
                    title: tr("Verarbeitung"),
                    selection: Binding(
                        get: { route.liveEnabled },
                        set: { enabled in
                            if use == .dictation {
                                model.prefs.live = enabled
                            } else {
                                model.prefs[use].live = enabled
                            }
                        }),
                    choices: [(false, tr("Nach dem Diktat")), (true, tr("Live"))], compact: true
                )
                .frame(width: 248)
                .help(tr("Live überträgt die Stimme schon beim Sprechen an OpenAI."))
            }
            if route.liveEnabled {
                FineLine()
                PreferenceRow(tr("Live-Vorschau"), SpeechCatalog.liveModel, icon: "speedometer") {
                    SettingMenu(tr("Live-Vorschau"), route.liveTempo.name, width: 248) {
                        ForEach(LiveTempo.allCases, id: \.self) { item in
                            Button(item.name) {
                                if use == .dictation {
                                    model.prefs.liveTempo = item
                                } else {
                                    model.prefs[use].tempo = item.rawValue
                                }
                            }
                        }
                    }.help(route.liveTempo.detail)
                }
                if !model.privateMode, model.settings.int("historyDays") != 0,
                    model.settings.string("audioMode") == "off"
                {
                    FineLine()
                    PreferenceRow(
                        tr("Live-Diktat bei Fehler retten"),
                        tr("Bis zu 2 Minuten im Arbeitsspeicher. Erneutes Senden nur nach Bestätigung."),
                        icon: "arrow.clockwise"
                    ) {
                        Toggle(
                            tr("Live-Diktat bei Fehler retten"),
                            isOn: Binding(
                                get: { model.prefs.keepLiveForRetry },
                                set: { active in
                                    model.prefs.keepLiveForRetry = active
                                    if !active { model.discardLiveRecovery() }
                                }
                            )
                        ).labelsHidden().toggleStyle(SpokelloSwitch())
                    }
                }
            }
        }
    }
}

struct LanguageControl: View {
    @EnvironmentObject private var model: AppModel
    var use: SpeechUse = .dictation
    var title: String?
    private var route: Preferences { model.prefs.forUse(use) }
    private var languages: [String] {
        get { route.languages }
        nonmutating set {
            if use == .dictation { model.prefs.languages = newValue } else { model.prefs[use].languages = newValue }
        }
    }
    private var display: String {
        if languages.isEmpty || route.usesAutomaticLanguage { return tr("Automatisch") }
        if languages.count > 2 { return tr("{0} Sprachen", languages.count) }
        return languages.map(name).formatted(.list(type: .and, width: .narrow).locale(AppLanguage.locale))
    }
    @UIState private var custom = ""
    @UIState private var adding = false
    private let options = [
        "de", "en", "es", "fr", "it", "nl", "pl", "pt", "tr", "ar", "zh", "ja", "ru", "uk", "sv", "el", "da", "ko",
        "hi", "cs", "fi",
    ]
    private func name(_ code: String) -> String {
        AppLanguage.locale.localizedString(forLanguageCode: code) ?? code
    }
    private var languageHint: String {
        let prefs = route
        if !prefs.languages.isEmpty && prefs.usesAutomaticLanguage {
            if prefs.languages.count > 1 {
                return tr(
                    "Dieses Modell erkennt die Sprache automatisch. Wähle genau eine Sprache, um sie vorzugeben.")
            }
            if prefs.isLocal {
                return tr("Lokales Whisper unterstützt dieses Kürzel nicht und erkennt die Sprache automatisch.")
            }
            return tr("Dieses Sprachkürzel wird nicht übermittelt. Die Sprache wird automatisch erkannt.")
        }
        return prefs.languages.count > 2 ? prefs.languages.map(name).joined(separator: " · ") : ""
    }
    private func toggle(_ code: String) {
        if !route.multipleLanguages {
            languages = languages == [code] ? [] : [code]
        } else if languages.contains(code) {
            languages.removeAll { $0 == code }
        } else {
            languages.append(code)
        }
    }
    var body: some View {
        VStack(spacing: 0) {
            PreferenceRow(
                title ?? tr("Sprachen"),
                languageHint,
                icon: "globe"
            ) {
                SettingMenu(title ?? tr("Sprachen"), display, width: 248) {
                    if use != .dictation {
                        Button(tr("Wie bei Diktaten")) { model.prefs[use].languages = nil }
                        Divider()
                    }
                    Button {
                        languages = []
                    } label: {
                        if languages.isEmpty {
                            Label(tr("Automatisch"), systemImage: "checkmark")
                        } else {
                            Text(tr("Automatisch"))
                        }
                    }
                    Divider()
                    ForEach(options + languages.filter { !options.contains($0) }, id: \.self) { code in
                        Button {
                            toggle(code)
                        } label: {
                            if languages.contains(code) {
                                Label(name(code), systemImage: "checkmark")
                            } else {
                                Text(name(code))
                            }
                        }
                    }
                    if !model.setup {
                        Divider()
                        Button(tr("Weitere Sprache hinzufügen …")) { adding = true }
                    }
                }
            }
            if adding {
                HStack {
                    Text(tr("Sprachkürzel")).font(.system(size: 13, weight: .medium))
                    Spacer()
                    TextField(tr("z. B. hu"), text: $custom).frame(width: 100).textFieldStyle(.roundedBorder)
                    Button(tr("Abbrechen")) {
                        custom = ""
                        adding = false
                    }
                    Button(tr("Hinzufügen")) {
                        let code = custom.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                        guard code.range(of: "^[a-z]{2,3}$", options: .regularExpression) != nil,
                            Locale(identifier: "de").localizedString(forLanguageCode: code) != nil
                        else {
                            model.report(tr("Bitte gib ein gültiges Sprachkürzel ein."), error: true)
                            return
                        }
                        if !languages.contains(code) { toggle(code) }
                        custom = ""
                        adding = false
                    }.disabled(custom.isEmpty)
                }.padding(.horizontal, 16).padding(.bottom, 12)
            }
        }.disabled(model.busy)
    }
}

struct TaskProcessing: View {
    @Environment(\.accessibilityReduceMotion) private var reduced
    @EnvironmentObject private var model: AppModel
    let use: SpeechUse
    private var route: Preferences { model.prefs.forUse(use) }
    private var selected: String {
        if use != .dictation && model.prefs[use].speech == nil { return tr("Wie bei Diktaten") }
        return model.local.rows.first { $0.id == route.batchModel }?.name ?? SpeechCatalog.title(route.batchModel)
    }
    private var status: String {
        let name =
            route.isLocal
            ? (model.local.rows.first { $0.id == route.batchModel }?.name ?? tr("Lokal")) : route.providerName
        if !model.speechReady(for: use) {
            return route.isLocal ? tr("Modell prüfen") : tr("{0} · Schlüssel fehlt", name)
        }
        if use != .dictation && model.prefs[use].speech == nil && !route.isLocal {
            return "\(name) · \(SpeechCatalog.title(route.batchModel))"
        }
        return route.isLocal ? tr("Lokal auf diesem Mac") : name
    }
    var body: some View {
        PanelGroup {
            PreferenceRow(tr("Sprachmodell"), status, icon: use.icon) {
                SettingMenu(tr("Sprachmodell"), selected, width: 248) {
                    if use != .dictation {
                        Button(tr("Wie bei Diktaten")) { model.prefs.assignSpeech(nil, to: use) }
                        Divider()
                    }
                    ForEach(SpeechCatalog.providers, id: \.self) { service in
                        let available = model.connected(service)
                        Menu(
                            available
                                ? SpeechCatalog.name(service)
                                : tr("{0} · Nicht verbunden", SpeechCatalog.name(service))
                        ) {
                            let ids = SpeechCatalog.models.filter { SpeechCatalog.provider($0) == service }
                            let preferred = model.prefs.preferredModel(service)
                            ForEach(ids.contains(preferred) ? ids : [preferred] + ids, id: \.self) { id in
                                Button(SpeechCatalog.title(id)) { model.prefs.assignSpeech(id, to: use) }
                            }
                        }.disabled(!available)
                    }
                    let local = model.local.rows.filter { model.local.ready($0.id) }
                    if !local.isEmpty {
                        Menu(tr("Lokal")) {
                            ForEach(local) { item in Button(item.name) { model.prefs.assignSpeech(item.id, to: use) }
                            }
                        }
                    }
                    Divider()
                    Button(tr("Anbieter und Modelle …")) { model.navigate(.account) }
                }
            }
            if route.supportsLive && use != .meeting {
                FineLine()
                ProcessingChoice(use: use)
            }
            FineLine()
            LanguageControl(use: use).id(use)
            if use != .dictation || !route.isLocal {
                FineLine()
                TextModelChoice(use: use)
            }
            if use == .meeting && !model.prefs.textChoice(for: .meeting).isEmpty {
                FineLine()
                PreferenceRow(
                    tr("Automatisch analysieren"),
                    tr(
                        "Sendet das fertige Transkript nach der Freigabe an {0}.",
                        SpeechCatalog.name(SpeechCatalog.provider(model.prefs.textChoice(for: .meeting)))),
                    icon: "text.badge.checkmark"
                ) {
                    Toggle(tr("Automatisch analysieren"), isOn: $model.prefs.automaticMeetingAnalysis)
                        .toggleStyle(SpokelloSwitch()).labelsHidden().controlSize(.small)
                        .disabled(!model.canUseText(.meeting))
                }
            }
        }
        .animation(reduced || ControlMotion.keyboard ? nil : ControlMotion.reveal, value: route.liveEnabled)
        .disabled(model.busy || model.keyBusy || model.transformBusy)
    }
}

struct TextModelChoice: View {
    @EnvironmentObject private var model: AppModel
    let use: SpeechUse
    private var title: String {
        switch use {
        case .meeting: tr("Analyse")
        case .note: tr("Zusammenfassung")
        case .dictation: tr("Textkorrektur")
        }
    }
    var body: some View {
        let active = model.prefs.textChoice(for: use)
        let provider = SpeechCatalog.provider(active)
        let previous = active.isEmpty ? tr("Lokal") : SpeechCatalog.name(provider)
        let service = !active.isEmpty && !model.connected(provider) ? tr("{0} · Schlüssel fehlt", previous) : previous
        let local =
            use == .dictation ? tr("Schnell") : use == .meeting ? tr("Lokale Vorschläge") : tr("Lokale Stichpunkte")
        PreferenceRow(title, service, icon: "text.badge.checkmark") {
            SettingMenu(title, active.isEmpty ? local : SpeechCatalog.title(active), width: 248) {
                Button(local) { model.prefs.assignText("", to: use) }
                Divider()
                ForEach(SpeechCatalog.textProviders, id: \.self) { service in
                    let available = model.connected(service)
                    Menu(
                        available
                            ? SpeechCatalog.name(service) : tr("{0} · Nicht verbunden", SpeechCatalog.name(service))
                    ) {
                        let models = SpeechCatalog.textModels + SpeechCatalog.chatModels
                        let custom = model.prefs.textModel
                        ForEach(
                            (models.contains(custom) ? models : [custom] + models).filter {
                                SpeechCatalog.provider($0) == service
                            }, id: \.self
                        ) { id in
                            Button(SpeechCatalog.title(id)) { model.prefs.assignText(id, to: use) }
                        }
                    }.disabled(!available)
                }
                Divider()
                Button(tr("Anbieter einrichten …")) { model.navigate(.account) }
            }
        }.help(
            use == .dictation
                ? tr("Eine zusätzliche Anfrage sendet Text und aktivierte Hinweise an den gewählten Dienst.")
                : tr("Für diese Aufgabe erhält der gewählte Dienst Text. Es können Kosten entstehen."))
    }
}

struct AudioSettings: View {
    @EnvironmentObject private var model: AppModel
    @UIState private var use: SpeechUse = .dictation
    var body: some View {
        PageColumn {
            PanelGroup { MicrophoneControl() }
            VStack(spacing: 12) {
                ChoiceStrip(
                    title: tr("Aufgabe"), selection: $use, choices: SpeechUse.allCases.map { ($0, $0.title) },
                    icon: { $0.icon })
                TaskProcessing(use: use).incomingContent(use)
            }
        }.onAppear {
            model.updateSystem()
            model.refreshKeyStatus(catalog: true)
            model.loadLocalModels()
        }
    }
}

struct ProbeTiming: View {
    let result: Fields

    var body: some View {
        let duration = result.int("durationMs", -1)
        let total = result.int("latencyMs", -1)
        let transcript = result.int("transcriptionMs", -1)
        let rewrite = result.int("rewriteMs", -1)
        let live = result.string("model") == SpeechCatalog.liveModel
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                if duration >= 0 {
                    Text(
                        tr(
                            "{0} s gesprochen",
                            (Double(duration) / 1000).formatted(
                                .number.precision(.fractionLength(1)).locale(AppLanguage.locale))))
                }
                if duration >= 0 && total >= 0 { Text("·") }
                if total >= 0 { Text(tr("{0} ms nach Aufnahmeende", total)) }
                if live, let tempo = LiveTempo(rawValue: result.string("liveDelay")) {
                    Text("·")
                    Text(tr("Vorschau · ") + tempo.name)
                }
            }
            if transcript >= 0 || rewrite >= 0 {
                HStack(spacing: 7) {
                    if total > 0, transcript >= 0, transcript <= total, rewrite <= total - transcript {
                        let width: CGFloat = 84
                        let scale = width / CGFloat(total)
                        HStack(spacing: 0) {
                            Color.whisper.frame(width: CGFloat(transcript) * scale)
                            if rewrite > 0 { Color.secondary.frame(width: CGFloat(rewrite) * scale) }
                        }
                        .frame(width: width, height: 4, alignment: .leading)
                        .background(Color.edge).clipShape(Capsule()).accessibilityHidden(true)
                    }
                    if transcript >= 0 {
                        Text("\(live ? tr("Live-Transkription (Restzeit)") : tr("Transkription")) \(transcript) ms")
                            .foregroundStyle(Color.whisper)
                    }
                    if transcript >= 0 && rewrite >= 0 { Text("·") }
                    if rewrite >= 0 { Text(tr("Textbearbeitung {0} ms", rewrite)) }
                }
            }
        }
        .font(.caption).monospacedDigit().foregroundStyle(Color.supportingText)
        .accessibilityElement(children: .combine)
    }
}

struct ProbeControl: View {
    @EnvironmentObject private var model: AppModel
    @UIState private var pressedJob: String?

    private var listening: Bool { model.active?.probe == true && model.phase == .listening }
    private var processing: Bool { model.active?.probe == true && model.phase == .processing }
    private var ready: Bool { model.speechReady && model.hasMic && model.microphoneAvailable }
    private var processingInfo: String {
        #if SPOKELLO_DEV
            if model.isolated { return tr("Probier’s aus. Das Mikrofon bleibt aus.") }
        #endif
        if model.prefs.isLocal { return tr("Lokale Probe auf diesem Mac, ohne Übertragung und ohne Verlauf.") }
        let start = model.prefs.liveEnabled ? tr("ab dem Start") : tr("nach dem Loslassen")
        var detail = tr("Erkennung {0} über {1}. ", start, model.prefs.providerName)
        if !model.prefs.advancedModes, let id = model.correctionModel(for: .dictation) {
            detail += tr("Textkorrektur über {0}. ", SpeechCatalog.name(SpeechCatalog.provider(id)))
        }
        return detail + tr("Kostenpflichtig, ohne Verlauf.")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            #if SPOKELLO_DEV
                HStack(spacing: 15) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(model.prefs.advancedModes ? tr("Zum Vorlesen · Originalgetreu") : tr("Zum Vorlesen"))
                            .font(.system(size: 13, weight: .semibold)).accessibilityAddTraits(.isHeader)
                        Text(tr("„Hast du morgen Zeit für einen Kaffee?“"))
                            .font(.system(size: 15, weight: .medium, design: .rounded))
                            .fixedSize(horizontal: false, vertical: true)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                    action
                }
            #else
                VStack(spacing: 12) {
                    action
                    Text(tr("„Hast du morgen Zeit für einen Kaffee?“"))
                        .font(.system(size: 16, weight: .medium, design: .rounded))
                        .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 12).frame(maxWidth: .infinity, minHeight: 50).panelSurface()
                }
            #endif
            if listening {
                if model.setup { SegmentedWave(meter: model.levels, enabled: true) }
                if !model.preview.isEmpty {
                    Text(model.preview).foregroundStyle(Color.supportingText).lineLimit(4)
                }
            } else if !processing {
                if !model.probeError.isEmpty {
                    Label(model.probeError, systemImage: "exclamationmark.circle")
                        .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                } else if let result = model.probeResults.first {
                    feedback(result)
                }
            }
            HelpLine(processingInfo, icon: "lock")
        }
        .padding(.horizontal, 12).padding(.bottom, 6)
    }

    @ViewBuilder private var action: some View {
        if !model.speechReady {
            Button(model.prefs.isLocal ? tr("Modell wählen") : tr("Schlüssel einrichten")) {
                if model.setup { model.goToStep(2) } else { model.navigate(.account) }
            }.buttonStyle(PrimaryButton()).disabled(model.busy || model.keyBusy)
        } else if !ready && model.setup {
            Button(tr("Mikrofon einrichten")) { model.goToStep(1) }.buttonStyle(PrimaryButton()).disabled(model.busy)
        } else {
            PressPad(
                label: listening ? tr("Probediktat beenden") : tr("Probediktat aufnehmen"),
                changed: { down in
                    if down { start() } else { end(cancelled: false) }
                },
                accessible: {
                    if listening { model.finishTaking() } else { start() }
                },
                interrupted: { end(cancelled: true) }
            ) {
                #if SPOKELLO_DEV
                    HStack(spacing: 8) {
                        if processing {
                            ProgressView().controlSize(.small).tint(Color.actionLabel)
                        } else {
                            Image(systemName: listening ? "waveform" : "mic.fill")
                        }
                        Text(
                            processing
                                ? tr("Wird verarbeitet …")
                                : listening ? tr("Aufnahme läuft") : tr("Zum Sprechen halten"))
                    }
                    .font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.actionLabel)
                    .frame(width: 188, height: 38)
                    .background(Color.whisperAction, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                #else
                    VStack(spacing: 13) {
                        let shortcut = model.active?.shortcut ?? model.prefs.exerciseKey
                        HStack(spacing: 12) {
                            ForEach(Array(shortcut.keys.enumerated()), id: \.offset) { _, key in
                                PracticeKey(symbol: key, pressed: listening)
                            }
                        }
                        .frame(height: 85)
                        HStack(spacing: 6) {
                            if processing { ProgressView().controlSize(.small) }
                            Text(
                                processing
                                    ? tr("Wird verarbeitet …")
                                    : listening ? tr("Aufnahme läuft") : tr("Zum Sprechen halten"))
                        }
                        .font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.whisper)
                    }
                #endif
            }
            .disabled(!ready || model.keyBusy || model.editingKey != nil || (model.busy && !listening))
            .help(tr("Gedrückt halten, sprechen und loslassen. Mit Esc brichst du ab."))
        }
    }

    private func start() {
        guard !model.busy else { return }
        #if SPOKELLO_DEV
            if model.isolated {
                model.probeResults = [["text": ExampleSentence.sample, "model": "Simulation"]]
                return
            }
        #endif
        model.startTaking(
            key: model.prefs.advancedModes ? model.prefs.shortcuts[0] : model.prefs.standardKey, test: true)
        pressedJob = model.active?.job
    }

    private func end(cancelled: Bool) {
        defer { pressedJob = nil }
        guard listening, let pressedJob, model.active?.job == pressedJob else { return }
        if cancelled { model.cancelListeningProbe() } else { model.finishTaking() }
    }

    @ViewBuilder private func feedback(_ result: Fields) -> some View {
        let text = result.string("text")
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            HelpLine(tr("Kein Text erkannt. Prüfe den Pegel und sprich noch einmal."), icon: "exclamationmark.circle")
        } else {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    let mode = model.prefs.key(for: result.string("mode"))?.name
                    Label(
                        mode.map { tr("Text erkannt · ") + $0 } ?? tr("Text erkannt"),
                        systemImage: "checkmark.circle.fill"
                    )
                    .font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.whisper)
                    Spacer()
                    Button(tr("Entfernen")) { model.probeResults = [] }.buttonStyle(TextAction())
                        .accessibilityLabel(tr("Testergebnis entfernen"))
                }
                Text(text).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                if !result.string("warning").isEmpty {
                    HelpLine(AppLanguage.coreMessage(result.string("warning")), icon: "exclamationmark.triangle")
                }
                ProbeTiming(result: result)
                let models = [
                    result.string("model"), result["rewriteMs"] is NSNumber ? result.string("textModel") : "",
                ].filter { !$0.isEmpty }
                if !models.isEmpty {
                    Text(models.joined(separator: " · ")).font(.caption)
                        .foregroundStyle(Color.supportingText).textSelection(.enabled)
                }
                let original = result.string("rawText")
                if !original.isEmpty && original != text {
                    DisclosureGroup(tr("Original vergleichen")) {
                        Text(original).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    }.disclosureGroupStyle(DetailButton())
                }
            }
        }
    }
}
