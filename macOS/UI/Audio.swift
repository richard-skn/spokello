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
    var showPermission = false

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
                    Picker("Mikrofon", selection: $model.prefs.microphone) {
                        Text("Systemstandard").tag("")
                        ForEach(model.devices, id: \.uid) { device in Text(device.name).tag(device.uid) }
                        if !model.prefs.microphone.isEmpty && !model.microphoneAvailable {
                            Text("Nicht verbunden").tag(model.prefs.microphone)
                        }
                    }.labelsHidden().frame(width: 225)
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
                    if showPermission { InfoBadge(name: "Erlaubt", good: true) }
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

private struct ProcessingChoice: View {
    @EnvironmentObject private var model: AppModel
    var body: some View {
        PreferenceRow(
            "Verarbeitung",
            model.prefs.isLocal
                ? "Die Spracherkennung läuft nach dem Loslassen auf diesem Mac."
                : model.prefs.liveEnabled
                    ? "OpenAI empfängt Audio sofort und zeigt vorläufige Wörter. Erst das fertige Diktat wird formatiert und eingefügt."
                    : "Die Aufnahme geht erst am Ende an \(model.prefs.providerName). Bis dahin verwirfst du sie mit Esc.",
            icon: "waveform"
        ) {
            if model.prefs.supportsLive {
                Picker("Verarbeitung", selection: $model.prefs.live) {
                    Text("Nach dem Diktat").tag(false)
                    Text("Live").tag(true)
                }.pickerStyle(.segmented).labelsHidden().frame(width: 234)
                    .disabled(model.busy || model.keyBusy)
            } else {
                Text("Nach dem Diktat").font(.callout).help("Live ist in Whisperless mit OpenAI verfügbar.")
            }
        }
        if model.prefs.liveEnabled {
            DisclosureGroup("Live-Tempo · \(model.prefs.liveTempo.name)") {
                HStack {
                    Text(model.prefs.liveTempo.detail)
                        .foregroundStyle(Color.supportingText).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Picker("Live-Tempo", selection: $model.prefs.liveTempo) {
                        ForEach(LiveTempo.allCases, id: \.self) { item in
                            Text(item.name).tag(item)
                        }
                    }
                    .labelsHidden().frame(width: 145).disabled(model.busy)
                }.padding(.top, 7)
            }.font(.system(size: 12)).padding(.leading, 50).padding(.trailing, 16).padding(.bottom, 13)
        }
    }
}

struct LanguageControl: View {
    @EnvironmentObject private var model: AppModel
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
        let prefs = model.prefs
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
        if model.prefs.languages.contains(code) {
            model.prefs.languages.removeAll { $0 == code }
        } else {
            model.prefs.languages.append(code)
        }
    }
    var body: some View {
        VStack(spacing: 0) {
            PreferenceRow(
                "Sprachen",
                languageHint,
                icon: "globe"
            ) {
                Menu {
                    Button {
                        model.prefs.languages = []
                    } label: {
                        if model.prefs.languages.isEmpty {
                            Label("Automatisch", systemImage: "checkmark")
                        } else {
                            Text("Automatisch")
                        }
                    }
                    Divider()
                    ForEach(options + model.prefs.languages.filter { !options.contains($0) }, id: \.self) { code in
                        Button {
                            toggle(code)
                        } label: {
                            if model.prefs.languages.contains(code) {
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
                } label: {
                    Text(
                        model.prefs.languages.isEmpty
                            ? "Automatisch"
                            : model.prefs.languages.count > 2
                                ? "\(model.prefs.languages.count) Sprachen"
                                : model.prefs.languages.map(name).joined(separator: ", ")
                    )
                    .lineLimit(1)
                }.frame(width: 200)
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
                        if !model.prefs.languages.contains(code) { model.prefs.languages.append(code) }
                        custom = ""
                        adding = false
                    }.disabled(custom.isEmpty)
                }.padding(.horizontal, 16).padding(.bottom, 12)
            }
        }.disabled(model.busy)
    }
}

struct AudioSettings: View {
    @EnvironmentObject private var model: AppModel
    var body: some View {
        PageColumn {
            PageTitle("Audio & Sprache", "Halte die Taste oder ein Diktierkürzel. Das Ergebnis erscheint nur hier.")
            PanelGroup {
                MicrophoneControl()
                FineLine()
                ProbeControl()
            }
            PanelGroup {
                ProcessingChoice()
                FineLine()
                LanguageControl()
                FineLine()
                PreferenceRow(
                    "Aufnahmeleiste", "Der Pfeil zeigt das Ziel. Bei „?“ ist das Feld noch offen.",
                    icon: "waveform.path"
                ) {
                    HStack(spacing: 12) {
                        Button("Vorschau") { model.overlay.preview() }
                            .help("Drei Sekunden mit Beispielpegel anzeigen. Dein Mikrofon bleibt aus.")
                            .disabled(model.metering || !model.pending.isEmpty)
                        Toggle("Aufnahmeleiste", isOn: $model.prefs.showLevels).labelsHidden().toggleStyle(.switch)
                            .controlSize(.small)
                    }.disabled(model.busy)
                }
            }
        }.onAppear { model.updateSystem() }
            .onDisappear { model.overlay.endPreview() }
    }
}

struct ProbeTiming: View {
    let result: Fields

    var body: some View {
        let duration = result.int("durationMs", -1)
        let total = result.int("latencyMs", -1)
        let transcript = result.int("transcriptionMs", -1)
        let rewrite = result.int("rewriteMs", -1)
        let live = result.string("model") == "gpt-live-transcribe"
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                if duration >= 0 { Text("\(Double(duration) / 1000, specifier: "%.1f") s gesprochen") }
                if duration >= 0 && total >= 0 { Text("·") }
                if total >= 0 { Text("\(total) ms nach Aufnahmeende") }
                if live, let tempo = LiveTempo(rawValue: result.string("liveDelay")) {
                    Text("·")
                    Text(tempo.name)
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

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 15) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Zum Vorlesen")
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
            HelpLine(
                model.prefs.isLocal
                    ? "Lokale Probe auf diesem Mac, ohne Übertragung und ohne Verlauf."
                    : model.prefs.liveEnabled
                        ? "Kostenpflichtige Erkennung ab dem Start über OpenAI. Die Probe bleibt aus dem Verlauf."
                        : "Erkennung nach dem Loslassen über \(model.prefs.providerName). \(model.prefs.supportsLive || !model.textProcessingEnabled ? "" : "Text an OpenAI. ")Kostenpflichtig, ohne Verlauf.",
                icon: "lock")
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
                    Label("Text erkannt", systemImage: "checkmark.circle.fill")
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
                DisclosureGroup("Details") {
                    VStack(alignment: .leading, spacing: 6) {
                        ProbeTiming(result: result)
                        let models = [
                            result.string("model"), result["rewriteMs"] is NSNumber ? result.string("textModel") : "",
                        ]
                        .filter { !$0.isEmpty }
                        if !models.isEmpty {
                            Text(models.joined(separator: " · ")).font(.caption)
                                .foregroundStyle(Color.supportingText).textSelection(.enabled)
                        }
                        let original = result.string("rawText")
                        if !original.isEmpty && original != text {
                            Text("Original").font(.caption.bold())
                            Text(original).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(.top, 5)
                }
            }
        }
    }
}
