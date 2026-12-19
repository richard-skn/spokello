import SwiftUI

struct ModeChooser: View {
    @EnvironmentObject private var model: AppModel
    var body: some View {
        HStack(spacing: 4) {
            ForEach(GestureStyle.allCases) { style in
                let active = model.prefs.activeStyle == style
                Button {
                    model.clearPractice()
                    model.prefs.activeStyle = style
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: style.icon).accessibilityHidden(true)
                        Text(style.name)
                    }
                    .font(.system(size: 13, weight: active ? .semibold : .medium))
                    .foregroundStyle(active ? Color.whisper : Color.secondary)
                    .frame(maxWidth: .infinity, minHeight: 34)
                    .background(
                        active ? Color.surface : .clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(active ? Color.edge : .clear)
                    )
                    .shadow(color: .black.opacity(active ? 0.10 : 0), radius: 1.5, y: 1)
                    .contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected : [])
            }
        }
        .padding(4).background(Color.quiet, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .disabled(model.busy)
    }
}

struct PressPad<Content: View>: View {
    let label: String
    let changed: (Bool) -> Void
    let accessible: () -> Void
    var interrupted: (() -> Void)? = nil
    @ViewBuilder let content: () -> Content
    @UIState private var pressing = false
    @FocusState private var focused: Bool
    @Environment(\.isEnabled) private var enabled
    static func acceptsSpace(
        _ phase: KeyPress.Phases, modifiers: EventModifiers, enabled: Bool, pressing: Bool
    ) -> Bool {
        // A new modifier must not strand a key-down that we already handled.
        phase == .up ? pressing : enabled && modifiers.isEmpty
    }

    private func press(_ down: Bool) {
        guard down != pressing, enabled || !down else { return }
        pressing = down
        changed(down)
    }
    private func interrupt() {
        guard pressing else { return }
        pressing = false
        if let interrupted { interrupted() } else { changed(false) }
    }
    var body: some View {
        content().contentShape(Rectangle())
            .opacity(enabled ? 1 : 0.5)
            .gesture(DragGesture(minimumDistance: 0).onChanged { _ in press(true) }.onEnded { _ in press(false) })
            .focusable(enabled).focused($focused)
            .onKeyPress(.space, phases: [.down, .repeat, .up]) { event in
                guard Self.acceptsSpace(event.phase, modifiers: event.modifiers, enabled: enabled, pressing: pressing)
                else { return .ignored }
                if event.phase != .repeat { press(event.phase == .down) }
                return .handled
            }
            .onChange(of: focused) { _, active in if !active { interrupt() } }
            .onDisappear { interrupt() }
            .accessibilityElement(children: .ignore).accessibilityLabel(label)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { if enabled { accessible() } }
    }
}

struct PracticeStrip: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduce
    private var example: Shortcut {
        var key = model.prefs.exerciseKey
        key.customStyle = model.prefs.activeStyle
        return key
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 18) {
                PressPad(
                    label: "Tastenkürzel ausprobieren",
                    changed: { pressed in
                        model.practice(example, down: pressed)
                    },
                    accessible: {
                        model.practice(example, down: true)
                        model.practice(example, down: false)
                    }
                ) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 15, style: .continuous)
                            .fill(model.practiceActive ? Color.whisperAction : Color.surface)
                            .shadow(color: .black.opacity(0.06), radius: 2, y: 1)
                            .overlay(
                                RoundedRectangle(cornerRadius: 15, style: .continuous).stroke(.primary.opacity(0.07)))
                        SoundSymbol().frame(width: 33, height: 28)
                            .foregroundStyle(model.practiceActive ? Color.actionLabel : Color.whisper)
                    }
                    .frame(width: 64, height: 59)
                    .scaleEffect(model.practiceActive && !reduce ? 0.94 : 1)
                    .animation(reduce ? nil : .easeOut(duration: 0.12), value: model.practiceActive)
                }
                .help("Hier drücken und die gewählte Bedienart ausprobieren")
                VStack(alignment: .leading, spacing: 5) {
                    Text(model.practiceLabel.isEmpty ? "Probiere es hier aus" : model.practiceLabel)
                        .font(.system(size: 14, weight: .semibold))
                    Text(model.prefs.activeStyle.hint).foregroundStyle(.secondary).fixedSize(
                        horizontal: false, vertical: true)
                    Text("Hier kannst du deine Kürzel testen. Das Mikrofon bleibt aus.").font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                if !model.practiceLabel.isEmpty {
                    Button("Test zurücksetzen") { model.clearPractice() }
                }
            }
        }
        .padding(.horizontal, 18).padding(.vertical, 15)
        .background(Color.whisper.opacity(0.055), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.whisper.opacity(0.10)))
        .disabled(model.busy)
    }
}

struct KeyEditor: View {
    @EnvironmentObject private var model: AppModel
    let item: Shortcut
    var body: some View {
        HStack(spacing: 8) {
            Button {
                model.startEditingKey(item.id)
            } label: {
                if model.editingKey == item.id {
                    Text("Kürzel drücken …").foregroundStyle(Color.whisper).font(.system(size: 12, weight: .medium))
                        .padding(.horizontal, 10).frame(height: 26).background(
                            Color.whisper.opacity(0.11), in: Capsule())
                } else if !item.enabled {
                    Text("Belegen & aktivieren").font(.callout).foregroundStyle(Color.whisper)
                } else {
                    KeyCaps(shortcut: item)
                }
            }
            .buttonStyle(.plain).help("Ändern · zum Abbrechen Esc drücken")
            .accessibilityLabel(
                item.enabled
                    ? "\(item.name) ändern, bisher \(item.spokenKeys)" : "\(item.name) belegen und aktivieren")
            Menu {
                Button("Kombination aufnehmen") { model.startEditingKey(item.id) }
                Divider()
                Button("Linke Wahltaste ⌥") { model.chooseKey(item.id, code: 58, label: "⌥ links") }
                Button("Rechte Wahltaste ⌥") { model.chooseKey(item.id, code: 61, label: "⌥ rechts") }
                Button("Fn / Globus") { model.chooseKey(item.id, code: 63, label: "fn") }
                Divider()
                Button("Standard wiederherstellen") {
                    let original = Shortcut.defaults[item.unified == true ? 1 : item.id]
                    model.chooseKey(item.id, code: original.code, label: original.key, flags: original.flags)
                }
            } label: {
                Image(systemName: "chevron.down").font(.system(size: 10, weight: .medium)).foregroundStyle(.secondary)
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).frame(width: 15).accessibilityLabel(
                "Weitere Belegungen")
        }.disabled(model.busy)
    }
}

struct KeyboardList: View {
    @EnvironmentObject private var model: AppModel
    var compact = false

    private func field<T>(_ key: Shortcut, _ path: WritableKeyPath<Shortcut, T>) -> Binding<T> {
        Binding(
            get: { key[keyPath: path] },
            set: { value in
                var edited = key
                edited[keyPath: path] = value
                if model.updateKey(edited) { model.endEditingKey() }
            })
    }

    var body: some View {
        PanelGroup {
            ForEach(model.prefs.visibleShortcuts.filter { !compact || $0.id < 3 }) { key in
                if key.id > 0 { FineLine() }
                VStack(alignment: .leading, spacing: 13) {
                    HStack(spacing: 12) {
                        if compact {
                            Image(systemName: key.icon).font(.system(size: 14, weight: .medium)).foregroundStyle(
                                Color.whisper
                            ).frame(width: 22).accessibilityHidden(true)
                        } else {
                            MiniIcon(name: key.icon)
                        }
                        VStack(alignment: .leading, spacing: 3) {
                            Text(key.name).font(.system(size: 13, weight: .semibold))
                            if !compact { Text(key.detail).font(.system(size: 12)).foregroundStyle(.secondary) }
                        }
                        Spacer(minLength: 8)
                        KeyEditor(item: key)
                        if !compact {
                            Toggle(
                                "Aktiv",
                                isOn: field(key, \.enabled)
                            ).labelsHidden().toggleStyle(.switch).controlSize(.small).disabled(model.busy)
                        }
                    }
                    if !compact && key.enabled {
                        HStack(spacing: 14) {
                            if key.unified != true {
                                Picker("Bedienung", selection: field(key, \.customStyle)) {
                                    Text("Standard · \(model.prefs.style.name)").tag(GestureStyle?.none)
                                    ForEach(GestureStyle.allCases) { type in Text(type.name).tag(Optional(type)) }
                                }.frame(maxWidth: .infinity)
                            }
                            if key.id < 3 {
                                Picker("Ziel", selection: field(key, \.destination)) {
                                    ForEach(Destination.allCases) { value in Text(value.name).tag(value) }
                                }.frame(maxWidth: .infinity)
                            }
                        }.pickerStyle(.menu).disabled(model.busy)
                    }
                }.padding(.horizontal, 16).padding(.vertical, compact ? 10 : 15)
            }
        }
    }
}

struct ShortcutSettings: View {
    @EnvironmentObject private var model: AppModel
    var body: some View {
        PageColumn {
            PageTitle(
                "Tastenkürzel",
                model.prefs.advancedModes
                    ? "Wähle für jeden Modus eine Taste und ein Ziel."
                    : "Ein Kürzel für persönliche Nachrichten, längere Texte und KI-Anfragen.")
            if !model.shortcutError.isEmpty {
                HStack {
                    Text(model.shortcutError).foregroundStyle(Color.red)
                    Spacer()
                    Button("Erneut prüfen") { model.installKeys() }
                }
            }
            VStack(alignment: .leading, spacing: 12) {
                Text("Standardbedienung").font(.headline)
                ModeChooser()
                PracticeStrip()
            }
            VStack(alignment: .leading, spacing: 9) {
                Text(model.prefs.advancedModes ? "Modi und Ziele" : "Dein Kürzel").font(.headline)
                KeyboardList()
                HelpLine(
                    "Klicke zum Ändern auf die Tasten. Esc bricht eine laufende Aufnahme ab. Einzelne Sondertasten können eine zusätzliche Freigabe benötigen."
                )
            }
            PanelGroup {
                PreferenceRow(
                    "Erweitert", "Originalgetreu, Intelligent korrigiert und KI-Prompt getrennt belegen.",
                    icon: "slider.horizontal.3"
                ) {
                    Toggle(
                        "Getrennte Modi", isOn: Binding(get: { model.prefs.advancedModes }, set: model.setAdvanced)
                    )
                    .labelsHidden().toggleStyle(.switch).controlSize(.small).disabled(model.busy)
                }
                FineLine()
                PreferenceRow(
                    "Diktat bereithalten",
                    "Wenn ein Feld fehlt, bleibt der Text so lange in der Menüleiste verfügbar."
                ) {
                    Picker("Dauer", selection: $model.prefs.timeout) {
                        Text("30 Sekunden").tag(30)
                        Text("90 Sekunden").tag(90)
                        Text("3 Minuten").tag(180)
                        Text("5 Minuten").tag(300)
                    }.labelsHidden()
                }
            }
            HelpLine(
                "Whisperless folgt dem aktiven Textfeld und sendet nie selbst ab. Bei unklarem Ziel findest du den Text in der Menüleiste.",
                icon: "checkmark.shield")
        }
    }
}
