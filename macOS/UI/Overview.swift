import SwiftUI

struct Overview: View {
    @EnvironmentObject private var model: AppModel

    private var missing: [(String, SectionID)] {
        var result: [(String, SectionID)] = []
        if !model.hasMic {
            result.append(("Mikrofon freigeben", .permissions))
        } else if !model.microphoneAvailable {
            result.append(("Mikrofon wählen", .audio))
        }
        if !model.granted { result.append(("Einfügen erlauben", .permissions)) }
        if !model.speechReady {
            result.append(
                (model.prefs.isLocal ? "Lokales Modell prüfen" : "\(model.prefs.providerName) verbinden", .account))
        }
        if !model.shortcutError.isEmpty { result.append(("Kürzel prüfen", .shortcuts)) }
        return result
    }
    var body: some View {
        GeometryReader { geometry in
            dashboard(spacious: geometry.size.width >= 880 && geometry.size.height >= 735)
        }
    }

    private func dashboard(spacious: Bool) -> some View {
        PageColumn(maxWidth: 1090) {
            HStack {
                PageTitle("Übersicht")
                Button {
                    model.navigate(.audio)
                } label: {
                    Label("Mikrofon testen", systemImage: "mic")
                }
                .buttonStyle(SecondaryButton()).fixedSize()
            }
            if let next = missing.first {
                HStack(spacing: 13) {
                    MiniIcon(name: next.1.icon)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(model.permissionsReady ? "Einrichtung fortsetzen" : "Freigabe fehlt").font(.headline)
                        Text(missing.map(\.0).joined(separator: "  ·  ")).font(.system(size: 12)).foregroundStyle(
                            .secondary
                        )
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                    Button(model.permissionsReady ? "Einrichten" : "Berechtigungen") {
                        model.navigate(model.permissionsReady ? next.1 : .permissions)
                    }.buttonStyle(PrimaryButton())
                }.padding(15)
                    .background(
                        Color.whisper.opacity(0.055), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            if model.privateMode || !model.settings.flag("stats") {
                PanelGroup {
                    PreferenceRow(
                        model.privateMode ? "Privatmodus aktiv" : "Statistik pausiert",
                        "Neue Diktate werden aktuell nicht gezählt.", icon: "hand.raised"
                    ) {
                        Button("Datenschutz") { model.navigate(.privacy) }
                    }
                }
            }
            StatsPanel(stats: model.stats, spacious: spacious)
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Deine Kürzel").font(.system(size: 16, weight: .semibold)).accessibilityAddTraits(.isHeader)
                    Spacer()
                    Button("Anpassen") { model.navigate(.shortcuts) }.buttonStyle(TextAction())
                }
                PanelGroup {
                    let enabled = model.prefs.visibleShortcuts.filter(\.enabled)
                    if enabled.isEmpty {
                        PreferenceRow(
                            "Keine aktiven Kürzel", "Aktiviere ein Kürzel, um in anderen Apps zu diktieren.",
                            icon: "keyboard"
                        ) {
                            Button("Kürzel wählen") { model.navigate(.shortcuts) }
                        }
                    } else {
                        ForEach(enabled) { key in
                            if key.id != enabled.first?.id { FineLine() }
                            HStack(spacing: 12) {
                                Image(systemName: key.icon).font(.system(size: 15, weight: .medium)).frame(width: 23)
                                    .foregroundStyle(Color.whisper)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(key.name).font(.system(size: 14, weight: .medium))
                                    Text(key.detail(correcting: model.correctDictations)).font(.system(size: 13))
                                        .foregroundStyle(Color.supportingText)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                Spacer()
                                Text((key.customStyle ?? model.prefs.style).name).foregroundStyle(.secondary).font(
                                    .callout)
                                KeyCaps(shortcut: key)
                            }.padding(.horizontal, 18).padding(.vertical, 15)
                        }
                    }
                }
            }
            if !model.privateMode && !model.latest.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Zuletzt diktiert").font(.system(size: 16, weight: .semibold))
                        Spacer()
                        Button("Zum Verlauf") { model.navigate(.history) }.buttonStyle(TextAction())
                    }
                    PanelGroup {
                        ForEach(model.latest) { entry in
                            if entry.id != model.latest.first?.id { FineLine() }
                            HStack(spacing: 12) {
                                Text(entry.text.isEmpty ? "Aufnahme ohne Text" : entry.text).lineLimit(1)
                                    .font(.system(size: 14)).truncationMode(.tail)
                                Spacer()
                                Text(whenText(entry.time)).font(.caption).foregroundStyle(.secondary).fixedSize()
                                if !entry.text.isEmpty {
                                    Button {
                                        model.copy(entry.text)
                                    } label: {
                                        Image(systemName: "doc.on.doc")
                                    }
                                    .buttonStyle(.borderless).accessibilityLabel("Diktat kopieren").help("Kopieren")
                                }
                            }.padding(.horizontal, 18).padding(.vertical, spacious ? 17 : 14)
                        }
                    }
                }
            }
        }
    }
}

private struct StatsPanel: View {
    let stats: Fields
    let spacious: Bool
    @UIState private var today = false
    private var numbers: Fields { today ? stats.fields("today") : stats }
    private var week: [(name: String, day: String, words: Int)] {
        let calendar = Calendar(identifier: .gregorian)
        let date = Date()
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = Locale(identifier: "de_DE")
        let entries = stats.rows("daily")
        return (-6...0).compactMap { value in
            guard let day = calendar.date(byAdding: .day, value: value, to: date) else { return nil }
            formatter.dateFormat = "yyyy-MM-dd"
            let id = formatter.string(from: day)
            formatter.dateFormat = "EEE"
            let name = formatter.string(from: day).replacingOccurrences(of: ".", with: "")
            let count = entries.first { $0.string("date") == id }?.int("words") ?? 0
            formatter.dateFormat = "d. MMMM"
            return (name, formatter.string(from: day), count)
        }
    }

    var body: some View {
        let barHeight: CGFloat = spacious ? 105 : 77
        let days = week
        let most = max(1, days.map(\.words).max() ?? 0)
        PanelGroup {
            HStack(alignment: .center, spacing: 30) {
                VStack(alignment: .leading, spacing: 9) {
                    ChoiceStrip(
                        title: "Zeitraum", selection: $today,
                        choices: [(false, "Gesamt"), (true, "Heute")], compact: true
                    ).frame(width: 182)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(countText(numbers.int("words")))
                            .font(.system(size: spacious ? 66 : 54, weight: .bold, design: .rounded)).tracking(-1.4)
                            .lineLimit(1).minimumScaleFactor(0.52).monospacedDigit().foregroundStyle(Color.primary)
                        Text("Wörter diktiert").font(.system(size: 15, weight: .semibold))
                    }.accessibilityElement(children: .combine)
                }.frame(maxWidth: .infinity, alignment: .leading)
                VStack(alignment: .leading, spacing: 12) {
                    Text("Wörter der letzten 7 Tage").font(.system(size: 13, weight: .medium)).foregroundStyle(
                        .secondary)
                    HStack(alignment: .bottom, spacing: 9) {
                        ForEach(Array(days.enumerated()), id: \.offset) { index, item in
                            VStack(spacing: 9) {
                                ZStack(alignment: .bottom) {
                                    Capsule().fill(Color.quiet)
                                    Capsule().fill(index == 6 ? Color.whisper : Color.primary.opacity(0.46))
                                        .frame(
                                            height: item.words == 0
                                                ? 0 : max(5, CGFloat(item.words) / CGFloat(most) * barHeight))
                                }.frame(width: spacious ? 18 : 15, height: barHeight)
                                Text(item.name).font(.system(size: 12, weight: index == 6 ? .semibold : .regular))
                                    .foregroundStyle(index == 6 ? Color.primary : Color.secondary)
                            }.frame(maxWidth: .infinity)
                                .help("\(item.day) · \(countText(item.words)) Wörter")
                                .accessibilityElement(children: .ignore)
                                .accessibilityLabel("\(item.day), \(item.words) Wörter")
                        }
                    }
                }.frame(minWidth: 234, maxWidth: spacious ? .infinity : 420)
            }.padding(.horizontal, 22).padding(.vertical, 20)
            FineLine()
            HStack(spacing: 18) {
                value("Diktate", countText(numbers.int("dictations")), icon: "waveform")
                value("Gesprochen", durationText(numbers.int("durationMs") / 1000), icon: "mic")
                value("Gespart · ca.", durationText(numbers.int("savedSeconds")), icon: "clock")
                    .help(
                        "Tippdauer bei \(stats.int("typingWpm",45)) Wörtern pro Minute abzüglich der Diktierzeit. Wartezeit und Korrekturen sind nicht enthalten."
                    )
            }.padding(.horizontal, 22).padding(.top, 16)
            Text(
                "Schätzung bei \(stats.int("typingWpm",45)) getippten Wörtern pro Minute, abzüglich deiner Sprechzeit."
            )
            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 22).padding(.top, 8).padding(.bottom, 15)
        }
    }

    private func value(_ label: String, _ text: String, icon: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Label(label, systemImage: icon).font(.system(size: 13)).foregroundStyle(.secondary).lineLimit(1)
            Text(text).font(.system(size: spacious ? 25 : 21, weight: .semibold, design: .rounded)).monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.76)
        }.frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
    }
}
