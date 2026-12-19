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
            let compact = geometry.size.height < 635
            let spacious = geometry.size.width >= 880 && geometry.size.height >= 735
            let shortcuts = model.prefs.visibleShortcuts.filter(\.enabled)
            let paused = model.privateMode || !model.settings.flag("stats")
            let showStatus = !missing.isEmpty || paused
            VStack(alignment: .leading, spacing: compact ? 13 : 20) {
                if showStatus {
                    HStack(spacing: 10) {
                        if let next = missing.first {
                            Label(next.0, systemImage: next.1.icon).fontWeight(.medium)
                            Button("Einrichten") { model.navigate(next.1) }.buttonStyle(TextAction())
                        }
                        Spacer()
                        if paused {
                            Button(model.privateMode ? "Privatmodus aktiv" : "Statistik pausiert") {
                                model.navigate(.privacy)
                            }.buttonStyle(TextAction())
                        }
                    }
                }
                StatsPanel(stats: model.stats, spacious: spacious, compact: compact).fixedSize(
                    horizontal: false, vertical: true)
                VStack(alignment: .leading, spacing: 7) {
                    heading("Tastenkürzel", "Anpassen", .shortcuts)
                    PanelGroup {
                        if shortcuts.isEmpty {
                            PreferenceRow("Keine aktiven Kürzel", icon: "keyboard") {
                                Button("Kürzel wählen") { model.navigate(.shortcuts) }
                            }
                        } else {
                            ForEach(shortcuts) { key in
                                if key.id != shortcuts.first?.id { FineLine() }
                                HStack(spacing: 12) {
                                    Image(systemName: key.icon).frame(width: 22).foregroundStyle(Color.whisper)
                                    Text(key.name).font(.system(size: 14, weight: .medium))
                                    Spacer()
                                    Text((key.customStyle ?? model.prefs.style).name)
                                        .foregroundStyle(.secondary).font(.callout)
                                    KeyCaps(shortcut: key)
                                }.padding(.horizontal, 18).padding(.vertical, compact ? 7 : 11)
                            }
                        }
                    }
                }
                if !model.privateMode && !model.latest.isEmpty {
                    // Fit the whole group, including its heading. A pending dictation can reduce the available height.
                    ViewThatFits(in: .vertical) {
                        if model.latest.count >= 3 { recent(3, compact: compact, spacious: spacious) }
                        if model.latest.count >= 2 { recent(2, compact: compact, spacious: spacious) }
                        recent(1, compact: compact, spacious: spacious)
                        Color.clear.frame(height: 0).accessibilityHidden(true)
                    }
                    .layoutPriority(-1)
                }
            }
            .frame(maxWidth: 1090, alignment: .leading).padding(.horizontal, 30).padding(.top, 7).padding(.bottom, 14)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
    }

    private func recent(_ rowCount: Int, compact: Bool, spacious: Bool) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            heading("Zuletzt diktiert", "Zum Verlauf", .history)
            PanelGroup {
                ForEach(model.latest.prefix(rowCount)) { entry in
                    if entry.id != model.latest.first?.id { FineLine() }
                    HStack(spacing: 12) {
                        Text(entry.text.isEmpty ? "Aufnahme ohne Text" : entry.text)
                            .lineLimit(1).font(.system(size: 14))
                        Spacer()
                        Text(whenText(entry.time)).font(.caption).foregroundStyle(.secondary)
                            .fixedSize()
                        if !entry.text.isEmpty {
                            Button {
                                model.copy(entry.text)
                            } label: {
                                Image(systemName: "doc.on.doc").frame(width: 24, height: 24)
                            }
                            .buttonStyle(.borderless).accessibilityLabel("Diktat kopieren")
                            .help("Kopieren")
                        }
                    }.padding(.horizontal, 18).padding(.vertical, spacious ? 14 : compact ? 6 : 10)
                }
            }
        }.fixedSize(horizontal: false, vertical: true)
    }

    private func heading(_ title: String, _ action: String, _ page: SectionID) -> some View {
        HStack {
            Text(title).font(.system(size: 15, weight: .semibold)).accessibilityAddTraits(.isHeader)
            Spacer()
            Button(action) { model.navigate(page) }.buttonStyle(TextAction())
        }
    }
}

private struct StatsPanel: View {
    let stats: Fields
    let spacious: Bool
    let compact: Bool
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
        let barHeight: CGFloat = spacious ? 105 : compact ? 60 : 77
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
                            .font(.system(size: spacious ? 66 : compact ? 46 : 54, weight: .bold, design: .rounded))
                            .tracking(-1.4)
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
            }.padding(.horizontal, 22).padding(.vertical, compact ? 12 : 20)
            FineLine()
            HStack(spacing: 18) {
                value("Diktate", countText(numbers.int("dictations")), icon: "waveform")
                value("Gesprochen", durationText(numbers.int("durationMs") / 1000), icon: "mic")
                value("Gespart · ca.", durationText(numbers.int("savedSeconds")), icon: "clock")
                    .help(
                        "Tippdauer bei \(stats.int("typingWpm",45)) Wörtern pro Minute abzüglich der Diktierzeit. Wartezeit und Korrekturen sind nicht enthalten."
                    )
            }.padding(.horizontal, 22).padding(.vertical, compact ? 11 : 16)
        }
    }

    private func value(_ label: String, _ text: String, icon: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Label(label, systemImage: icon).font(.system(size: 13)).foregroundStyle(.secondary).lineLimit(1)
            Text(text).font(.system(size: spacious ? 25 : compact ? 19 : 21, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.76)
        }.frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
    }
}
