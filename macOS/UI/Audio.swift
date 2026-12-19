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
            .accessibilityElement().accessibilityLabel("Mikrofonpegel").accessibilityValue(
                enabled ? "\(Int(level * 100)) Prozent" : "Aus")
    }
}

struct MicrophoneControl: View {
    @EnvironmentObject private var model: AppModel

    private var device: String {
        if !model.microphoneAvailable {
            return model.devices.isEmpty ? "Kein Gerät verbunden" : "Bitte wähle ein anderes Gerät."
        }
        return model.prefs.microphone.isEmpty ? model.defaultMicrophoneName : ""
    }

    var body: some View {
        VStack(spacing: 0) {
            PreferenceRow("Mikrofon", device, icon: "mic") {
                HStack(spacing: 9) {
                    let selected = model.prefs.microphone
                    let name =
                        selected.isEmpty
                        ? "Systemstandard"
                        : model.devices.first(where: { $0.uid == selected })?.name ?? "Nicht verbunden"
                    SettingMenu("Mikrofon", name, width: 222) {
                        Picker("Mikrofon", selection: $model.prefs.microphone) {
                            Text("Systemstandard").tag("")
                            ForEach(model.devices, id: \.uid) { device in Text(device.name).tag(device.uid) }
                            if !model.prefs.microphone.isEmpty && !model.microphoneAvailable {
                                Text("Nicht verbunden").tag(model.prefs.microphone)
                            }
                        }.labelsHidden().pickerStyle(.inline)
                    }
                    .onChange(of: model.prefs.microphone) { _, _ in model.stopMeter() }
                    Button {
                        model.updateSystem()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .buttonStyle(.borderless).help("Mikrofone aktualisieren")
                    .accessibilityLabel("Mikrofone aktualisieren")
                }
            }
            HStack(spacing: 13) {
                if model.hasMic {
                    let testing = model.phase == .listening && model.active?.probe == true
                    Text(model.metering || testing ? "Eingangspegel" : "Lokal · 12 Sek.")
                        .font(.system(size: 12)).foregroundStyle(Color.supportingText)
                        .fixedSize(horizontal: true, vertical: false)
                    SegmentedWave(meter: model.levels, enabled: model.metering || testing)
                    Button(model.metering ? "Test beenden" : "Pegel testen") {
                        if model.metering { model.stopMeter() } else { model.microphoneAccess(test: true) }
                    }
                    .disabled(!model.microphoneAvailable && !model.metering)
                    .help("Prüft den Ton auf deinem Mac, ohne ihn zu speichern oder zu senden.")
                } else if model.micPermission == .restricted {
                    InfoBadge(name: "Mikrofonzugriff auf diesem Mac eingeschränkt")
                    Spacer()
                } else {
                    Text("Erlaube den Zugriff für Diktate und den lokalen Pegeltest.")
                        .font(.system(size: 12)).foregroundStyle(Color.supportingText)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Button(model.micPermission == .notDetermined ? "Mikrofon erlauben" : "Einstellungen öffnen") {
                        model.microphoneAccess(test: false)
                    }.accessibilityHint("Öffnet die Mikrofonfreigabe in macOS.")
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
            PreferenceRow("Verarbeitung", icon: "waveform.path") {
                ChoiceStrip(
                    title: "Verarbeitung",
                    selection: Binding(
                        get: { route.liveEnabled },
                        set: { enabled in
                            if use == .dictation {
                                model.prefs.live = enabled
                            } else {
                                model.prefs[use].live = enabled
                            }
                        }),
                    choices: [(false, "Nach dem Diktat"), (true, "Live")], compact: true
                )
                .frame(width: 248)
                .help("Live überträgt die Stimme schon beim Sprechen an OpenAI.")
            }
            if route.liveEnabled {
                FineLine()
                PreferenceRow("Live-Vorschau", SpeechCatalog.liveModel, icon: "speedometer") {
                    SettingMenu("Live-Vorschau", route.liveTempo.name, width: 248) {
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
            }
        }
    }
}

struct LanguageControl: View {
    @EnvironmentObject private var model: AppModel
    var use: SpeechUse = .dictation
    private var route: Preferences { model.prefs.forUse(use) }
    private var languages: [String] {
        get { route.languages }
        nonmutating set {
            if use == .dictation { model.prefs.languages = newValue } else { model.prefs[use].languages = newValue }
        }
    }
    private var display: String {
        if languages.isEmpty || route.usesAutomaticLanguage { return "Automatisch" }
        if languages.count > 2 { return "\(languages.count) Sprachen" }
        return languages.map(name).joined(separator: ", ")
    }
    @UIState private var custom = ""
    @UIState private var adding = false
    private let options = [
        "de", "en", "es", "fr", "it", "nl", "pl", "pt", "tr", "ar", "zh", "ja", "ru", "uk", "sv", "el", "da", "ko",
        "hi", "cs", "fi",
    ]
    private func name(_ code: String) -> String {
        Locale(identifier: "de").localizedString(forLanguageCode: code) ?? code
    }
    private var languageHint: String {
        let prefs = route
        if !prefs.languages.isEmpty && prefs.usesAutomaticLanguage {
            if prefs.languages.count > 1 {
                return "Dieses Modell erkennt die Sprache automatisch. Wähle genau eine Sprache, um sie vorzugeben."
            }
            if prefs.isLocal {
                return "Lokales Whisper unterstützt dieses Kürzel nicht und erkennt die Sprache automatisch."
            }
            return "Dieses Sprachkürzel wird nicht übermittelt. Die Sprache wird automatisch erkannt."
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
                "Sprachen",
                languageHint,
                icon: "globe"
            ) {
                SettingMenu("Sprachen", display, width: 248) {
                    if use != .dictation {
                        Button("Wie bei Diktaten") { model.prefs[use].languages = nil }
                        Divider()
                    }
                    Button {
                        languages = []
                    } label: {
                        if languages.isEmpty {
                            Label("Automatisch", systemImage: "checkmark")
                        } else {
                            Text("Automatisch")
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
                        Button("Weitere Sprache hinzufügen …") { adding = true }
                    }
                }
            }
            if adding {
                HStack {
                    Text("Sprachkürzel").font(.system(size: 13, weight: .medium))
                    Spacer()
                    TextField("z. B. hu", text: $custom).frame(width: 100).textFieldStyle(.roundedBorder)
                    Button("Abbrechen") {
                        custom = ""
                        adding = false
                    }
                    Button("Hinzufügen") {
                        let code = custom.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                        guard code.range(of: "^[a-z]{2,3}$", options: .regularExpression) != nil,
                            Locale(identifier: "de").localizedString(forLanguageCode: code) != nil
                        else {
                            model.report("Bitte gib ein gültiges Sprachkürzel ein.", error: true)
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
    @EnvironmentObject private var model: AppModel
    let use: SpeechUse
    private var route: Preferences { model.prefs.forUse(use) }
    private var selected: String {
        if use != .dictation && model.prefs[use].speech == nil { return "Wie bei Diktaten" }
        return model.local.rows.first { $0.id == route.batchModel }?.name ?? SpeechCatalog.title(route.batchModel)
    }
    private var status: String {
        let name =
            route.isLocal
            ? (model.local.rows.first { $0.id == route.batchModel }?.name ?? "Lokal") : route.providerName
        if !model.speechReady(for: use) { return route.isLocal ? "Modell prüfen" : "\(name) · Schlüssel fehlt" }
        if use != .dictation && model.prefs[use].speech == nil && !route.isLocal {
            return "\(name) · \(SpeechCatalog.title(route.batchModel))"
        }
        return route.isLocal ? "Lokal auf diesem Mac" : name
    }
    var body: some View {
        PanelGroup {
            PreferenceRow("Sprachmodell", status, icon: use.icon) {
                SettingMenu("Sprachmodell", selected, width: 248) {
                    if use != .dictation {
                        Button("Wie bei Diktaten") { model.prefs.assignSpeech(nil, to: use) }
                        Divider()
                    }
                    ForEach(SpeechCatalog.providers, id: \.self) { service in
                        let available = model.connected(service)
                        Menu(SpeechCatalog.name(service) + (available ? "" : " · Nicht verbunden")) {
                            let ids = SpeechCatalog.models.filter { SpeechCatalog.provider($0) == service }
                            let preferred = model.prefs.preferredModel(service)
                            ForEach(ids.contains(preferred) ? ids : [preferred] + ids, id: \.self) { id in
                                Button(SpeechCatalog.title(id)) { model.prefs.assignSpeech(id, to: use) }
                            }
                        }.disabled(!available)
                    }
                    let local = model.local.rows.filter { model.local.ready($0.id) }
                    if !local.isEmpty {
                        Menu("Lokal") {
                            ForEach(local) { item in Button(item.name) { model.prefs.assignSpeech(item.id, to: use) }
                            }
                        }
                    }
                    Divider()
                    Button("Anbieter und Modelle …") { model.navigate(.account) }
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
                    "Automatisch analysieren",
                    "Sendet das fertige Transkript nach der Freigabe an \(SpeechCatalog.name(SpeechCatalog.provider(model.prefs.textChoice(for: .meeting)))).",
                    icon: "text.badge.checkmark"
                ) {
                    Toggle("Automatisch analysieren", isOn: $model.prefs.automaticMeetingAnalysis)
                        .toggleStyle(.switch).labelsHidden().controlSize(.small)
                        .disabled(!model.canUseText(.meeting))
                }
            }
        }.disabled(model.busy || model.keyBusy || model.transformBusy)
    }
}

struct TextModelChoice: View {
    @EnvironmentObject private var model: AppModel
    let use: SpeechUse
    private var title: String {
        switch use {
        case .meeting: "Analyse"
        case .note: "Zusammenfassung"
        case .dictation: "Textkorrektur"
        }
    }
    var body: some View {
        let active = model.prefs.textChoice(for: use)
        let provider = SpeechCatalog.provider(active)
        let previous = active.isEmpty ? "Lokal" : SpeechCatalog.name(provider)
        let service = !active.isEmpty && !model.connected(provider) ? "\(previous) · Schlüssel fehlt" : previous
        let local = use == .dictation ? "Schnell" : use == .meeting ? "Lokale Vorschläge" : "Lokale Stichpunkte"
        PreferenceRow(title, service, icon: "text.badge.checkmark") {
            SettingMenu(title, active.isEmpty ? local : SpeechCatalog.title(active), width: 248) {
                Button(local) { model.prefs.assignText("", to: use) }
                Divider()
                ForEach(["openai", "groq", "mistral"], id: \.self) { service in
                    let available = model.connected(service)
                    Menu(SpeechCatalog.name(service) + (available ? "" : " · Nicht verbunden")) {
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
                Button("Anbieter einrichten …") { model.navigate(.account) }
            }
        }.help(
            use == .dictation
                ? "Eine zusätzliche Anfrage sendet Text und aktivierte Hinweise an den gewählten Dienst."
                : "Für diese Aufgabe erhält der gewählte Dienst Text. Es können Kosten entstehen.")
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
                    title: "Aufgabe", selection: $use, choices: SpeechUse.allCases.map { ($0, $0.title) },
                    icon: { $0.icon })
                TaskProcessing(use: use)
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
                if duration >= 0 { Text("\(Double(duration) / 1000, specifier: "%.1f") s gesprochen") }
                if duration >= 0 && total >= 0 { Text("·") }
                if total >= 0 { Text("\(total) ms nach Aufnahmeende") }
                if live, let tempo = LiveTempo(rawValue: result.string("liveDelay")) {
                    Text("·")
                    Text("Vorschau · " + tempo.name)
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
                        Text("\(live ? "Live-Transkription (Restzeit)" : "Transkription") \(transcript) ms")
                            .foregroundStyle(Color.whisper)
                    }
                    if transcript >= 0 && rewrite >= 0 { Text("·") }
                    if rewrite >= 0 { Text("Textbearbeitung \(rewrite) ms") }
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
        if model.prefs.isLocal { return "Lokale Probe auf diesem Mac, ohne Übertragung und ohne Verlauf." }
        let start = model.prefs.liveEnabled ? "ab dem Start" : "nach dem Loslassen"
        var detail = "Erkennung \(start) über \(model.prefs.providerName). "
        if !model.prefs.advancedModes, let id = model.correctionModel(for: .dictation) {
            detail += "Textkorrektur über \(SpeechCatalog.name(SpeechCatalog.provider(id))). "
        }
        return detail + "Kostenpflichtig, ohne Verlauf."
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 15) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(model.prefs.advancedModes ? "Zum Vorlesen · Originalgetreu" : "Zum Vorlesen")
                        .font(.system(size: 13, weight: .semibold)).accessibilityAddTraits(.isHeader)
                    Text("„Hast du morgen Zeit für einen Kaffee?“")
                        .font(.system(size: 15, weight: .medium, design: .rounded))
                        .fixedSize(horizontal: false, vertical: true)
                }.frame(maxWidth: .infinity, alignment: .leading)
                action
            }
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
        .padding(16)
    }

    @ViewBuilder private var action: some View {
        if !model.speechReady {
            Button(model.prefs.isLocal ? "Modell wählen" : "Schlüssel einrichten") {
                if model.setup { model.goToStep(2) } else { model.navigate(.account) }
            }.buttonStyle(PrimaryButton()).disabled(model.busy || model.keyBusy)
        } else if !ready && model.setup {
            Button("Mikrofon einrichten") { model.goToStep(1) }.buttonStyle(PrimaryButton()).disabled(model.busy)
        } else {
            PressPad(
                label: listening ? "Probediktat beenden" : "Probediktat aufnehmen",
                changed: { down in
                    if down { start() } else { end(cancelled: false) }
                },
                accessible: {
                    if listening { model.finishTaking() } else { start() }
                },
                interrupted: { end(cancelled: true) }
            ) {
                HStack(spacing: 8) {
                    if processing {
                        ProgressView().controlSize(.small).tint(Color.actionLabel)
                    } else {
                        Image(systemName: listening ? "waveform" : "mic.fill")
                    }
                    Text(processing ? "Wird verarbeitet …" : listening ? "Aufnahme läuft" : "Zum Sprechen halten")
                }
                .font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.actionLabel)
                .frame(width: 188, height: 38)
                .background(Color.whisperAction, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            }
            .disabled(!ready || model.keyBusy || (model.busy && !listening))
            .help("Gedrückt halten, sprechen und loslassen. Mit Esc brichst du ab.")
        }
    }

    private func start() {
        guard !model.busy else { return }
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
            HelpLine("Kein Text erkannt. Prüfe den Pegel und sprich noch einmal.", icon: "exclamationmark.circle")
        } else {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    let mode = model.prefs.key(for: result.string("mode"))?.name
                    Label(mode.map { "Text erkannt · " + $0 } ?? "Text erkannt", systemImage: "checkmark.circle.fill")
                        .font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.whisper)
                    Spacer()
                    Button("Entfernen") { model.probeResults = [] }.buttonStyle(TextAction())
                        .accessibilityLabel("Testergebnis entfernen")
                }
                Text(text).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                if !result.string("warning").isEmpty {
                    HelpLine(result.string("warning"), icon: "exclamationmark.triangle")
                } else if !result.string("rewriteWarning").isEmpty {
                    HelpLine("Ausgangstext verwendet. " + result.string("rewriteWarning"), icon: "info.circle")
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
                    DisclosureGroup("Original vergleichen") {
                        Text(original).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    }.disclosureGroupStyle(DetailButton())
                }
            }
        }
    }
}
