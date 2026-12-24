import SwiftUI

struct ModeChooser: View {
    @EnvironmentObject private var model: AppModel
    var body: some View {
        ChoiceStrip(
            title: tr("Bedienung"),
            selection: Binding(
                get: { model.prefs.activeStyle },
                set: { style in
                    model.clearPractice()
                    model.prefs.activeStyle = style
                }),
            choices: GestureStyle.allCases.map { ($0, $0.name) }, icon: { $0.icon }
        )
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

struct KeyEditor: View {
    @EnvironmentObject private var model: AppModel
    let item: Shortcut
    var body: some View {
        HStack(spacing: 8) {
            Button {
                model.startEditingKey(item.id)
            } label: {
                if model.editingKey == item.id {
                    Text(tr("Kürzel drücken …")).foregroundStyle(Color.whisper).font(
                        .system(size: 12, weight: .medium)
                    )
                    .padding(.horizontal, 10).frame(height: 26).background(
                        Color.whisper.opacity(0.11), in: Capsule())
                } else if !item.enabled {
                    Text(tr("Belegen & aktivieren")).font(.callout).foregroundStyle(Color.whisper)
                } else {
                    KeyCaps(shortcut: item)
                }
            }
            .buttonStyle(.plain).help(tr("Ändern · zum Abbrechen Esc drücken"))
            .accessibilityLabel(
                item.enabled
                    ? tr("{0} ändern, bisher {1}", item.name, item.spokenKeys)
                    : tr("{0} belegen und aktivieren", item.name))
            Menu {
                Button(tr("Kombination aufnehmen")) { model.startEditingKey(item.id) }
                Divider()
                Button(tr("Linke Wahltaste ⌥")) { model.chooseKey(item.id, code: 58, label: "⌥ links") }
                Button(tr("Rechte Wahltaste ⌥")) { model.chooseKey(item.id, code: 61, label: "⌥ rechts") }
                Button(tr("Fn / Globus")) { model.chooseKey(item.id, code: 63, label: "fn") }
                Divider()
                Button(tr("Standard wiederherstellen")) {
                    let original = Shortcut.defaults[item.unified == true ? 1 : item.id]
                    model.chooseKey(item.id, code: original.code, label: original.key, flags: original.flags)
                }
            } label: {
                Image(systemName: "ellipsis.circle").font(.system(size: 14, weight: .medium)).foregroundStyle(
                    .secondary)
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).frame(width: 22).accessibilityLabel(
                tr("Weitere Belegungen"))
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
            ForEach(model.prefs.editableShortcuts.filter { !compact || $0.id < 3 }) { key in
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
                        Text(key.name).font(.system(size: 13, weight: .semibold))
                        Spacer(minLength: 8)
                        KeyEditor(item: key)
                        if !compact {
                            Toggle(
                                tr("Aktiv"),
                                isOn: field(key, \.enabled)
                            ).labelsHidden().toggleStyle(SpokelloSwitch()).controlSize(.small).disabled(model.busy)
                        }
                    }
                    if !compact && key.enabled {
                        HStack(spacing: 14) {
                            if key.unified != true {
                                SettingMenu(
                                    tr("Bedienung"),
                                    key.customStyle?.name ?? tr("Standard · {0}", model.prefs.style.name),
                                    width: 176
                                ) {
                                    Picker(tr("Bedienung"), selection: field(key, \.customStyle)) {
                                        Text(tr("Standard · {0}", model.prefs.style.name)).tag(GestureStyle?.none)
                                        ForEach(GestureStyle.allCases) { type in Text(type.name).tag(Optional(type)) }
                                    }.pickerStyle(.inline).labelsHidden()
                                }
                            }
                            if key.unified != true { Spacer(minLength: 0) }
                            if key.id < 3 {
                                Text(tr("Ziel")).foregroundStyle(Color.supportingText)
                                    .padding(.leading, key.unified == true ? 46 : 0)
                                if key.unified == true { Spacer(minLength: 0) }
                                SettingMenu(tr("Ziel"), key.destination.name) {
                                    Picker(tr("Ziel"), selection: field(key, \.destination)) {
                                        ForEach(Destination.allCases) { value in Text(value.name).tag(value) }
                                    }.pickerStyle(.inline).labelsHidden()
                                }
                            }
                        }.disabled(model.busy)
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
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(tr("Standardbedienung")).font(.headline)
                    Spacer()
                    Toggle(tr("Erweitert"), isOn: Binding(get: { model.prefs.advancedModes }, set: model.setAdvanced))
                        .toggleStyle(SpokelloSwitch()).controlSize(.small).disabled(model.busy)
                }
                ModeChooser().help(model.prefs.activeStyle.hint)
                if !model.practiceLabel.isEmpty {
                    Label(model.practiceLabel, systemImage: model.practiceActive ? "keyboard" : "checkmark.circle")
                        .foregroundStyle(Color.whisper)
                }
            }
            if !model.shortcutError.isEmpty {
                HStack {
                    Text(model.shortcutError).foregroundStyle(Color.red)
                    Spacer()
                    Button(tr("Kürzel aktivieren")) { model.installKeys() }
                }
            }
            KeyboardList()
            PanelGroup {
                PreferenceRow(tr("Diktat bereithalten"), icon: "timer") {
                    let duration = model.prefs.timeout
                    SettingMenu(
                        tr("Dauer"),
                        duration % 60 == 0 ? tr("{0} Minuten", duration / 60) : tr("{0} Sekunden", duration)
                    ) {
                        Picker(tr("Dauer"), selection: $model.prefs.timeout) {
                            Text(tr("30 Sekunden")).tag(30)
                            Text(tr("90 Sekunden")).tag(90)
                            Text(tr("3 Minuten")).tag(180)
                            Text(tr("5 Minuten")).tag(300)
                        }.pickerStyle(.inline).labelsHidden()
                    }
                }
            }
        }
    }
}
