import SwiftUI

struct Overview: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var updates = MacUpdates.shared

    private var missing: [(String, SectionID)] {
        var result: [(String, SectionID)] = []
        if !model.hasMic {
            result.append((tr("Mikrofon freigeben"), .general))
        } else if !model.microphoneAvailable {
            result.append((tr("Mikrofon wählen"), .audio))
        }
        if !model.insertionReady { result.append((tr("Einfügen erlauben"), .general)) }
        if model.needsInputAccess && !model.inputAccess { result.append((tr("Eingabeüberwachung"), .general)) }
        if !model.speechReady {
            result.append(
                (
                    model.prefs.isLocal ? tr("Lokales Modell prüfen") : tr("{0} verbinden", model.prefs.providerName),
                    .account
                ))
        }
        if !model.shortcutError.isEmpty { result.append((tr("Kürzel prüfen"), .shortcuts)) }
        return result
    }
    var body: some View {
        GeometryReader { geometry in
            let compact = geometry.size.height < 635
            let spacious = geometry.size.width >= 880 && geometry.size.height >= 735
            let shortcuts = model.prefs.visibleShortcuts.filter(\.enabled)
            let paused = model.privateMode || !model.settings.flag("stats")
            let showStatus = !missing.isEmpty || paused
            let content = VStack(alignment: .leading, spacing: compact ? 13 : 20) {
                if updates.showChanges, let release = updates.installed {
                    PanelGroup {
                        VStack(alignment: .leading, spacing: 9) {
                            HStack {
                                Label(tr("Spokello {0} ist installiert", release.version), systemImage: "checkmark.circle.fill")
                                    .font(.headline).foregroundStyle(Color.whisper)
                                    .accessibilityAddTraits(.isHeader)
                                Spacer()
                                Button { updates.showChanges = false } label: {
                                    Image(systemName: "xmark").frame(width: 24, height: 24)
                                }
                                .buttonStyle(.borderless).accessibilityLabel(tr("Schließen"))
                            }
                            ReleaseBullets(release: release)
                        }.padding(.horizontal, 17).padding(.vertical, 12)
                    }
                }
                if showStatus {
                    HStack(spacing: 10) {
                        if let next = missing.first {
                            Label(next.0, systemImage: next.1.icon).fontWeight(.medium)
                            if next.1 == .general {
                                PermissionAction()
                            } else {
                                Button(tr("Einrichten")) { model.navigate(next.1) }.buttonStyle(TextAction())
                            }
                        }
                        Spacer()
                        if paused {
                            Button(model.privateMode ? tr("Privatmodus aktiv") : tr("Statistik pausiert")) {
                                model.navigate(.privacy)
                            }.buttonStyle(TextAction())
                        }
                    }
                }
                StatsPanel(stats: model.stats, spacious: spacious, compact: compact).fixedSize(
                    horizontal: false, vertical: true)
                VStack(alignment: .leading, spacing: 7) {
                    heading(tr("Tastenkürzel"), tr("Anpassen"), .shortcuts)
                    PanelGroup {
                        if shortcuts.isEmpty {
                            PreferenceRow(tr("Keine aktiven Kürzel"), icon: "keyboard") {
                                Button(tr("Kürzel wählen")) { model.navigate(.shortcuts) }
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
                    // Keep the recent rows and their heading together at compact sizes.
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
            if updates.showChanges {
                ScrollView { content }
            } else {
                content
            }
        }
    }

    private func recent(_ rowCount: Int, compact: Bool, spacious: Bool) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            heading(tr("Zuletzt diktiert"), tr("Zum Verlauf"), .history)
            PanelGroup {
                ForEach(model.latest.prefix(rowCount)) { entry in
                    if entry.id != model.latest.first?.id { FineLine() }
                    HStack(spacing: 12) {
                        Text(entry.text.replacingOccurrences(of: "\n", with: " "))
                            .lineLimit(1).font(.system(size: 14))
                        Spacer()
                        Text(whenText(entry.time)).font(.caption).foregroundStyle(.secondary)
                            .fixedSize()
                        Button {
                            model.copyFromOverview(entry.id)
                        } label: {
                            Image(systemName: "doc.on.doc").frame(width: 24, height: 24)
                        }
                        .buttonStyle(.borderless).disabled(!model.canCopyLatest)
                        .accessibilityLabel(tr("Diktat kopieren"))
                        .help(tr("Kopieren"))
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
    @EnvironmentObject private var model: AppModel
    @UIState private var today = false
    @UIState private var showingApps = false
    private var numbers: Fields { today ? stats.fields("today") : stats }
    private var week: [(name: String, day: String, words: Int)] {
        let calendar = Calendar(identifier: .gregorian)
        let date = Date()
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        let entries = stats.rows("daily")
        return (-6...0).compactMap { value in
            guard let day = calendar.date(byAdding: .day, value: value, to: date) else { return nil }
            let id = formatter.string(from: day)
            let name = day.formatted(.dateTime.weekday(.abbreviated).locale(AppLanguage.locale)).replacingOccurrences(
                of: ".", with: "")
            let count = entries.first { $0.string("date") == id }?.int("words") ?? 0
            return (name, day.formatted(.dateTime.day().month(.wide).locale(AppLanguage.locale)), count)
        }
    }

    var body: some View {
        let barHeight: CGFloat = spacious ? 86 : compact ? 46 : 60
        let days = week
        let most = max(1, days.map(\.words).max() ?? 0)
        PanelGroup {
            HStack(spacing: 12) {
                ChoiceStrip(
                    title: tr("Zeitraum"), selection: $today,
                    choices: [(false, tr("Gesamt")), (true, tr("Heute"))], compact: true
                ).frame(width: 182)
                Spacer(minLength: 0)
                if !model.privateMode && !stats.rows("assistants").isEmpty {
                    Button(tr("KI-Apps")) { showingApps.toggle() }.buttonStyle(TextAction())
                        .popover(isPresented: $showingApps) { apps }
                }
                if !model.privateMode {
                    Button(action: model.copyLatest) {
                        Label(tr("Letztes Diktat kopieren"), systemImage: "doc.on.doc")
                            .lineLimit(1).minimumScaleFactor(0.8)
                    }.buttonStyle(SecondaryButton()).disabled(!model.canCopyLatest)
                        .help(
                            model.canCopyLatest
                                ? tr("Letztes Diktat kopieren") : tr("Kein Diktat zum Kopieren vorhanden."))
                }
            }.padding(.horizontal, 20).padding(.top, compact ? 10 : 15)
            HStack(alignment: .center, spacing: 30) {
                VStack(alignment: .leading, spacing: 9) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(countText(numbers.int("words")))
                            .font(.system(size: spacious ? 66 : compact ? 46 : 54, weight: .bold, design: .rounded))
                            .tracking(-1.4)
                            .lineLimit(1).minimumScaleFactor(0.52).monospacedDigit().foregroundStyle(Color.primary)
                        Text(tr("Wörter diktiert")).font(.system(size: 15, weight: .semibold))
                    }.accessibilityElement(children: .combine)
                }.frame(maxWidth: .infinity, alignment: .leading)
                VStack(alignment: .leading, spacing: 12) {
                    Text(tr("Wörter der letzten 7 Tage")).font(.system(size: 13, weight: .medium)).foregroundStyle(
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
                                .help(tr("{0} · {1} Wörter", item.day, countText(item.words)))
                                .accessibilityElement(children: .ignore)
                                .accessibilityLabel(tr("{0}, {1} Wörter", item.day, item.words))
                        }
                    }
                }.frame(minWidth: 234, maxWidth: spacious ? .infinity : 420)
            }.padding(.horizontal, 22).padding(.top, compact ? 5 : 8).padding(.bottom, compact ? 11 : 16)
            FineLine()
            HStack(spacing: 18) {
                value(tr("Diktate"), countText(numbers.int("dictations")), icon: "waveform")
                value(tr("Gesprochen"), durationText(numbers.int("durationMs") / 1000), icon: "mic")
                value(tr("Gespart · ca."), durationText(numbers.int("savedSeconds")), icon: "clock")
                    .help(
                        tr(
                            "Tippdauer bei {0} Wörtern pro Minute abzüglich der Diktierzeit. Wartezeit und Korrekturen sind nicht enthalten.",
                            stats.int("typingWpm", 45))
                    )
            }.padding(.horizontal, 22).padding(.vertical, compact ? 11 : 16)
        }
    }

    private var apps: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(tr("Bestätigte Übergaben")).font(.headline)
            ForEach(Array(stats.rows("assistants").enumerated()), id: \.offset) { _, row in
                let app = row.string("app")
                let count = row.int("dictations")
                Button {
                    showingApps = false
                    model.openHandoffs(to: app)
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(app).fontWeight(.medium)
                            Text(countText(count) + " " + (count == 1 ? tr("Diktat") : tr("Diktate")))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(row.int("words") == 1 ? tr("1 Wort") : tr("{0} Wörter", countText(row.int("words"))))
                        Text("≈ " + durationText(row.int("savedSeconds"))).monospacedDigit()
                            .foregroundStyle(Color.whisper)
                        Image(systemName: "chevron.right").font(.caption).accessibilityHidden(true)
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain).help(tr("Zum Verlauf"))
                .accessibilityHint(tr("Zum Verlauf"))
            }
            Text(tr("Diktate im Verlauf. Geschätzte Tippzeit abzüglich Aufnahme, Wartezeit und freiwillig einbezogener Bearbeitungszeit."))
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            let ms = stats.int("assistantEditMs")
            if ms > 0 {
                Text(tr("Einbezogene Bearbeitungszeit · {0}", ms < 1000 ? "\(ms) ms" : durationText(ms / 1000)))
                    .font(.callout).fixedSize(horizontal: false, vertical: true)
            }
            Button(tr("Zahlen als JSON sichern …")) {
                showingApps = false
                DispatchQueue.main.async { model.saveExport(meeting: nil, json: true) }
            }.buttonStyle(SecondaryButton()).help(tr("Für Codex oder Claude über MCP. Enthält keine Texte."))
        }.frame(width: 326).padding(18)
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
