import AVFoundation
import SwiftUI

struct SegmentedWave: View {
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
        }.frame(height: 43)
            .animation(reduce ? nil : .easeOut(duration: 0.075), value: level)
            .accessibilityElement().accessibilityLabel("Mikrofonpegel").accessibilityValue(
                "\(Int(level*100)) Prozent")
    }
}

struct MicrophoneControl: View {
    @EnvironmentObject private var model: AppModel
    var body: some View {
        PanelGroup {
            PreferenceRow("Mikrofon", icon: "mic") {
                HStack(spacing: 9) {
                    Picker("Mikrofon", selection: $model.prefs.microphone) {
                        Text("Systemstandard").tag("")
                        ForEach(model.devices, id: \.uid) { device in Text(device.name).tag(device.uid) }
                        if !model.prefs.microphone.isEmpty && !model.microphoneAvailable {
                            Text("Nicht verbunden").tag(model.prefs.microphone)
                        }
                    }.labelsHidden().frame(width: 235).disabled(model.busy)
                        .onChange(of: model.prefs.microphone) { _, _ in model.stopMeter() }
                    Button {
                        model.updateSystem()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .buttonStyle(.borderless).help("Mikrofone aktualisieren").accessibilityLabel(
                        "Mikrofone aktualisieren")
                }
            }
            FineLine()
            HStack(spacing: 18) {
                SegmentedWave(meter: model.levels, enabled: model.metering)
                Button {
                    if model.metering { model.stopMeter() } else { model.microphoneAccess(test: true) }
                } label: {
                    Label(
                        model.metering
                            ? "Test beenden"
                            : model.hasMic
                                ? "Pegel testen"
                                : model.micPermission == .notDetermined ? "Mikrofon erlauben" : "Freigabe öffnen",
                        systemImage: model.metering ? "stop.fill" : "waveform")
                }.disabled(model.busy).controlSize(.large)
            }.padding(.horizontal, 16).padding(.vertical, 10)
        }
    }
}

struct ProcessingChoice: View {
    @EnvironmentObject private var model: AppModel
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            PanelGroup {
                PreferenceRow("Verarbeitung", icon: "waveform") {
                    Picker("Verarbeitung", selection: $model.prefs.live) {
                        Text("Nach dem Diktat").tag(false)
                        Text("Live").tag(true)
                    }.pickerStyle(.segmented).labelsHidden().frame(width: 234)
                        .disabled(model.busy || model.keyBusy)
                }
                if model.prefs.live {
                    FineLine()
                    PreferenceRow("Live-Tempo", model.prefs.liveTempo.detail, icon: "speedometer") {
                        Picker("Live-Tempo", selection: $model.prefs.liveTempo) {
                            ForEach(LiveTempo.allCases, id: \.self) { item in
                                Text(item.name).tag(item)
                            }
                        }.labelsHidden().frame(width: 145).disabled(model.busy)
                    }
                }
            }
            HelpLine(
                model.prefs.live
                    ? "OpenAI erhält Audio bereits beim Sprechen. Ein Abbruch stoppt weitere Pakete. Im Chat erscheint nur das fertige Ergebnis."
                    : "Erst beim Loslassen oder Beenden geht die Aufnahme an OpenAI. Vorher kannst du sie mit Esc verwerfen.",
                icon: "lock")
        }
    }
}

struct LanguageControl: View {
    @EnvironmentObject private var model: AppModel
    @UIState private var custom = ""
    private let options = [
        "de", "en", "es", "fr", "it", "nl", "pl", "pt", "tr", "ar", "zh", "ja", "ru", "uk", "sv", "el", "da", "ko",
        "hi", "cs", "fi",
    ]
    private func name(_ code: String) -> String {
        Locale(identifier: "de").localizedString(forLanguageCode: code) ?? code
    }
    private func toggle(_ code: String) {
        if model.prefs.languages.contains(code) {
            model.prefs.languages.removeAll { $0 == code }
        } else {
            model.prefs.languages.append(code)
        }
    }
    var body: some View {
        PanelGroup {
            PreferenceRow("Sprachen", "Eine oder mehrere Sprachen für dein Diktat.", icon: "globe") {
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
            if !model.setup {
                FineLine()
                HStack {
                    Text("Weitere Sprachkürzel").font(.system(size: 13, weight: .medium))
                    Spacer()
                    TextField("z. B. hu", text: $custom).frame(width: 100).textFieldStyle(.roundedBorder)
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
                    }.disabled(custom.isEmpty)
                }.padding(.horizontal, 16).padding(.vertical, 12)
                if !model.prefs.languages.isEmpty {
                    Text(model.prefs.languages.map(name).joined(separator: " · "))
                        .font(.caption).foregroundStyle(.secondary).padding(.horizontal, 16).padding(.bottom, 13)
                }
            }
        }.disabled(model.busy)
    }
}

struct AudioSettings: View {
    @EnvironmentObject private var model: AppModel
    var body: some View {
        PageColumn {
            PageTitle("Audio & Sprache", "Wähle, wie und wann Whisperless deine Stimme verarbeitet.")
            VStack(alignment: .leading, spacing: 10) {
                MicrophoneControl()
                HelpLine(
                    "Der Pegeltest dauert maximal zwölf Sekunden. Er bleibt auf deinem Mac und speichert keine Aufnahme.",
                    icon: "desktopcomputer")
            }
            LanguageControl()
            ProcessingChoice()
            PanelGroup("Anzeige") {
                PreferenceRow(
                    "Aufnahmeleiste", "Das Symbol neben dem Pegel zeigt, wohin dein Diktat geht.",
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
            Button("Probediktat öffnen") { model.navigate(.practice) }.controlSize(.large)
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
        .font(.caption).monospacedDigit().foregroundStyle(.secondary)
        .accessibilityElement(children: .combine)
    }
}

struct ProbeControl: View {
    @EnvironmentObject private var model: AppModel
    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            Picker("Modus", selection: $model.probeMode) {
                ForEach(model.prefs.shortcuts.prefix(3)) { key in Text(key.name).tag(key.id) }
            }.pickerStyle(.segmented).labelsHidden().disabled(model.busy)
            PanelGroup {
                VStack(spacing: 12) {
                    if model.phase == .listening && model.active?.probe == true {
                        SegmentedWave(meter: model.levels, enabled: true)
                    } else {
                        Text("„Verschiebe den Test auf Freitag um 14 Uhr. Bitte die alte Version nicht löschen.“")
                            .font(.system(size: 16, weight: .medium, design: .rounded)).multilineTextAlignment(
                                .center
                            )
                            .fixedSize(horizontal: false, vertical: true).lineSpacing(3).frame(
                                maxWidth: 485, minHeight: 43)
                    }
                    if !model.keyPresent {
                        Button("OpenAI-Schlüssel einrichten") {
                            if model.setup { model.goToStep(2) } else { model.navigate(.account) }
                        }.buttonStyle(PrimaryButton())
                    } else if !model.hasMic {
                        Button("Mikrofon freigeben") { model.microphoneAccess(test: false) }.buttonStyle(
                            PrimaryButton())
                    } else if !model.microphoneAvailable && !model.busy {
                        Button("Mikrofon wählen") {
                            if model.setup { model.goToStep(1) } else { model.navigate(.audio) }
                        }.buttonStyle(PrimaryButton())
                    } else {
                        PressPad(
                            label: "Probediktat aufnehmen",
                            changed: { down in
                                if down {
                                    model.startTaking(key: model.prefs.shortcuts[model.probeMode], test: true)
                                } else if model.active?.probe == true {
                                    model.finishTaking()
                                }
                            },
                            accessible: {
                                if model.active?.probe == true {
                                    model.finishTaking()
                                } else {
                                    model.startTaking(key: model.prefs.shortcuts[model.probeMode], test: true)
                                }
                            },
                            interrupted: { model.cancelListeningProbe() }
                        ) {
                            HStack(spacing: 8) {
                                if model.phase == .processing {
                                    ProgressView().controlSize(.small).colorScheme(.dark)
                                } else {
                                    Image(systemName: "mic.fill")
                                }
                                Text(
                                    model.phase == .processing
                                        ? "Wird verarbeitet …"
                                        : model.phase == .listening ? "Aufnahme läuft" : "Zum Sprechen halten")
                            }.font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                                .padding(.horizontal, 20).frame(height: 36)
                                .background(
                                    Color.whisperAction, in: RoundedRectangle(cornerRadius: 10)
                                )
                        }.disabled(model.phase == .processing || model.keyBusy)
                    }
                    Text(model.prefs.model + (model.probeMode == 0 ? "" : "  ·  \(model.prefs.textModel)"))
                        .font(.caption).foregroundStyle(.secondary).lineLimit(2).textSelection(.enabled)
                    if !model.preview.isEmpty { Text(model.preview).foregroundStyle(.secondary).lineLimit(4) }
                }.padding(18).frame(maxWidth: .infinity)
            }
            HelpLine(
                model.prefs.live
                    ? "OpenAI erhält die Probe live ab dem Start. Es entstehen Kosten. Verlauf und Statistik bleiben unverändert."
                    : "Nach dem Loslassen verarbeitet OpenAI die Probe kostenpflichtig. Verlauf und Statistik bleiben unverändert.",
                icon: "info.circle")
            ForEach(Array(model.probeResults.enumerated()), id: \.offset) { index, result in
                PanelGroup(index == 0 ? "Letzter Test" : "Vorheriger Test") {
                    VStack(alignment: .leading, spacing: 9) {
                        let mode = model.prefs.shortcuts.first { $0.mode == result.string("mode") }
                        let requested = [result.string("model"), mode?.id == 0 ? "" : result.string("textModel")]
                            .filter { !$0.isEmpty }.joined(separator: "  ·  ")
                        Text(mode?.name ?? "Diktat").font(.headline)
                        Text("Angefordert · \(requested)").font(.caption).foregroundStyle(.secondary).textSelection(
                            .enabled)
                        ProbeTiming(result: result)
                        if !result.string("warning").isEmpty {
                            Text(result.string("warning")).foregroundStyle(.orange)
                        }
                        Text(result.string("text")).textSelection(.enabled).fixedSize(
                            horizontal: false, vertical: true)
                        if result.string("rawText") != result.string("text") {
                            DisclosureGroup("Original anzeigen") {
                                Text(result.string("rawText")).textSelection(.enabled).frame(
                                    maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }.padding(15)
                }
            }
        }
    }
}

struct ProbePage: View {
    @EnvironmentObject private var model: AppModel
    var body: some View {
        PageColumn {
            PageTitle(
                "Probediktat",
                "Sprich einen eigenen Satz oder nutze das Beispiel. Die letzten zwei Ergebnisse bleiben zum Vergleichen im Arbeitsspeicher."
            )
            ProcessingChoice()
            ProbeControl()
            if !model.probeResults.isEmpty {
                Button("Testergebnisse entfernen") { model.probeResults = [] }
            }
            HelpLine(
                "Wenn dieses Fenster aktiv ist, landen auch deine Diktierkürzel im Testbereich. Bei einem Diktat gilt eine Höchstdauer von acht Minuten.",
                icon: "keyboard")
        }
    }
}
