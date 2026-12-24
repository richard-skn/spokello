import SwiftUI

// Use the State property wrapper on Command Line Tools SDKs without the optional SwiftUI macro plug-in.
typealias UIState<Value> = SwiftUI.State<Value>

extension View {
    /// Keep the same view and its unsaved edits mounted behind an opaque, immediate cover.
    func protectedWhileLocked(_ locked: Bool) -> some View {
        self.disabled(locked)
            .allowsHitTesting(!locked)
            .accessibilityHidden(locked)
            .opacity(locked ? 0 : 1)
            .overlay {
                if locked { Color.page.ignoresSafeArea().accessibilityHidden(true).transition(.identity) }
            }
            .animation(nil, value: locked)
    }
}

/// The same resolved sRGB colors drive the native views and the contrast checks.
struct InterfaceTone {
    let normal: (light: UInt32, dark: UInt32)
    let increased: (light: UInt32, dark: UInt32)

    func value(dark: Bool, strong: Bool) -> NSColor {
        let pair = strong ? increased : normal
        let rgb = dark ? pair.dark : pair.light
        return NSColor(
            srgbRed: CGFloat((rgb >> 16) & 255) / 255,
            green: CGFloat((rgb >> 8) & 255) / 255, blue: CGFloat(rgb & 255) / 255, alpha: 1)
    }

    var dynamic: Color {
        Color(
            nsColor: NSColor(name: nil) { appearance in
                // A named NSAppearance can resolve to standard Aqua when the system setting is off.
                let dark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
                return self.value(dark: dark, strong: NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast)
            })
    }

    // Keep Iris surfaces stable and give the selected text more contrast in Dark Mode.
    static let whisper = InterfaceTone(normal: (0x6546AC, 0xDACBFF), increased: (0x442780, 0xE4DBFF))
    static let whisperAction = InterfaceTone(normal: (0x2D233E, 0xE9E1FF), increased: (0x000000, 0xFFFFFF))
    static let actionLabel = InterfaceTone(normal: (0xFFFFFF, 0x171324), increased: (0xFFFFFF, 0x000000))
    static let supportingText = InterfaceTone(normal: (0x4E4B5D, 0xC1BECF), increased: (0x303034, 0xEAE9EF))
    static let page = InterfaceTone(normal: (0xF7F6FD, 0x17161E), increased: (0xFAFAFA, 0x0A0A0C))
    static let navigation = InterfaceTone(normal: (0xEBE9FA, 0x1F1D2A), increased: (0xF6F6F7, 0x161617))
    static let surface = InterfaceTone(normal: (0xFEFEFF, 0x26242F), increased: (0xFFFFFF, 0x1C1C1F))
    static let selectedRow = InterfaceTone(normal: (0xE6DFFF, 0x393152), increased: (0xE6DFFF, 0x393152))
    static let edge = InterfaceTone(normal: (0xDAD7E8, 0x43414F), increased: (0x838189, 0x93929A))
}

extension Color {
    static let selectedRow = InterfaceTone.selectedRow.dynamic
    static let whisper = InterfaceTone.whisper.dynamic
    static let whisperAction = InterfaceTone.whisperAction.dynamic
    static let actionLabel = InterfaceTone.actionLabel.dynamic
    static let supportingText = InterfaceTone.supportingText.dynamic
    static let page = InterfaceTone.page.dynamic
    static let navigation = InterfaceTone.navigation.dynamic
    static let surface = InterfaceTone.surface.dynamic
    static let edge = InterfaceTone.edge.dynamic
    static let quiet = Color.primary.opacity(0.05)
}

struct Wordmark: View {
    var size: CGFloat = 17
    var animated = false
    var continuous = false
    var body: some View {
        HStack(spacing: 9) {
            SpokelloMark(size: size * 1.78, animated: animated, continuous: continuous)
            Text("Spokello").font(.system(size: size, weight: .bold))
        }.accessibilityElement(children: .combine)
    }
}

private let compactWave: [CGFloat] = [0.32, 1, 0.50, 1, 0.32]

/// Decorative animation without a repeating timer. Continuous marks use Core Animation.
struct SpokelloMark: View {
    let size: CGFloat
    var animated = true
    var continuous = false
    @Environment(\.accessibilityReduceMotion) private var reduced
    @UIState private var pulse = false

    var body: some View {
        let tile = RoundedRectangle(cornerRadius: size * 0.267, style: .continuous)
        // The icon artwork spans 824 units, excluding the transparent outer margin.
        let unit = size / 824
        let small = size <= 32
        let bars: [CGFloat] = small ? compactWave.map { $0 * 440 } : [108, 236, 448, 202, 448, 236, 108]
        let iris = Color(red: 229 / 255, green: 219 / 255, blue: 1)
        HStack(spacing: (small ? 46 : 30) * unit) {
            ForEach(bars.indices, id: \.self) { index in
                let offset = abs(index - bars.count / 2)
                let height: CGFloat = pulse ? (offset.isMultiple(of: 2) ? 0.45 : 0.97) : 1
                Capsule().fill(offset == 1 ? iris : Color.white)
                    .frame(width: (small ? 70 : 56) * unit, height: bars[index] * unit * height)
                    .animation(
                        reduced || !animated ? nil : .easeInOut(duration: 0.2).delay(Double(index) * 0.038),
                        value: pulse)
            }
        }
        .frame(width: size, height: size)
        .opacity(continuous ? 0 : 1)
        .overlay {
            if continuous {
                VoiceTrace(size: size, heights: bars, iris: iris)
                    .frame(width: small ? size : 466, height: small ? size : 116)
                    .allowsHitTesting(false)
            }
        }
        .background(
            LinearGradient(
                colors: [
                    Color(red: 73 / 255, green: 64 / 255, blue: 89 / 255),
                    Color(red: 15 / 255, green: 13 / 255, blue: 25 / 255),
                ], startPoint: .topLeading, endPoint: .bottomTrailing), in: tile
        )
        .overlay(tile.stroke(.white.opacity(0.27), lineWidth: 0.7))
        .shadow(color: .black.opacity(0.17), radius: size * 0.10, y: size * 0.055)
        .accessibilityHidden(true)
        .task(id: reduced) {
            guard animated, !continuous, !reduced else {
                pulse = false
                return
            }
            do {
                try await Task.sleep(for: .milliseconds(110))
                pulse = true
                try await Task.sleep(for: .milliseconds(310))
                pulse = false
            } catch { pulse = false }
        }
    }
}

struct SoundSymbol: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let width = rect.width * 70 / 534
        for (idx, h) in compactWave.enumerated() {
            let x = rect.midX + CGFloat(idx - 2) * rect.width * 116 / 534
            let bar = CGRect(
                x: x - width / 2, y: rect.midY - h * rect.height / 2, width: width, height: h * rect.height)
            path.addRoundedRect(in: bar, cornerSize: CGSize(width: width / 2, height: width / 2))
        }
        return path
    }
}

struct KeyCaps: View {
    let shortcut: Shortcut
    var big = false
    var body: some View {
        HStack(spacing: 4) {
            ForEach(Array(shortcut.keys.enumerated()), id: \.offset) { _, key in
                Text(key)
                    .font(.system(size: big ? 16 : 12.5, weight: .medium, design: .rounded))
                    .padding(.horizontal, big ? 6 : 4)
                    .frame(minWidth: big ? 35 : 24, minHeight: big ? 35 : 23)
                    .background(Color.surface, in: RoundedRectangle(cornerRadius: big ? 8 : 6, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: big ? 8 : 6, style: .continuous).stroke(Color.edge))
                    .shadow(color: .black.opacity(0.12), radius: 0, y: 1.5)
            }
        }.accessibilityElement(children: .ignore).accessibilityLabel(shortcut.spokenKeys)
    }
}

enum NoteStyle {
    static let title = Font.system(size: 22, weight: .semibold)
    static let body = Font.system(size: 15)
}

struct PageColumn<Content: View>: View {
    var maxWidth: CGFloat = 930
    @ViewBuilder let content: () -> Content
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 19) { content() }
                .frame(maxWidth: maxWidth, alignment: .leading)
                .padding(.horizontal, 30).padding(.top, 7).padding(.bottom, 34)
                .frame(maxWidth: .infinity, alignment: .center)
        }
    }
}

extension View {
    func panelSurface(radius: CGFloat = 14) -> some View {
        let outline = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return background {
            outline.fill(Color.surface)
                .shadow(color: .black.opacity(0.055), radius: 1.5, y: 1)
                .shadow(color: .black.opacity(0.04), radius: 9, y: 4)
        }
        .overlay(outline.strokeBorder(Color.edge.opacity(0.78), lineWidth: 0.7).allowsHitTesting(false))
    }
}

struct PanelGroup<Content: View>: View {
    var title: String
    @ViewBuilder let content: () -> Content
    init(_ title: String = "", @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !title.isEmpty {
                Text(title).font(.system(size: 14, weight: .semibold)).accessibilityAddTraits(.isHeader)
            }
            VStack(alignment: .leading, spacing: 0) { content() }
                .frame(maxWidth: .infinity, alignment: .leading)
                .panelSurface()
        }
    }
}

struct PreferenceRow<Accessory: View>: View {
    let title: String
    let subtitle: String
    let icon: String
    @ViewBuilder let accessory: () -> Accessory
    init(
        _ title: String, _ subtitle: String = "", icon: String = "", @ViewBuilder accessory: @escaping () -> Accessory
    ) {
        self.title = title
        self.subtitle = subtitle
        self.icon = icon
        self.accessory = accessory
    }
    var body: some View {
        HStack(spacing: 13) {
            if !icon.isEmpty {
                Image(systemName: icon).font(.system(size: 15, weight: .medium)).foregroundStyle(Color.whisper).frame(
                    width: 21
                )
                .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 13, weight: .medium))
                if !subtitle.isEmpty {
                    Text(subtitle).font(.system(size: 12)).foregroundStyle(Color.supportingText).lineSpacing(1.5)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
            accessory().fixedSize(horizontal: true, vertical: false)
        }.padding(.horizontal, 16).padding(.vertical, 13)
    }
}

struct SettingMenu<Content: View>: View {
    let title: String
    let value: String
    let width: CGFloat
    @ViewBuilder let content: () -> Content
    init(_ title: String, _ value: String, width: CGFloat = 214, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.value = value
        self.width = width
        self.content = content
    }

    var body: some View {
        Menu(content: content) {
            HStack(spacing: 6) {
                Text(verbatim: value).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 2)
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 10, weight: .medium))
                    .accessibilityHidden(true)
            }
            .foregroundStyle(.primary).font(.system(size: 13))
            .padding(.horizontal, 10).frame(width: width, height: 29)
            .background(Color.quiet, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .contentShape(Rectangle())
        }
        .menuIndicator(.hidden).menuStyle(.button).buttonStyle(.plain)
        .frame(width: width, alignment: .trailing)
        .accessibilityLabel(title).accessibilityValue(value).help(value)
    }
}

struct FineLine: View {
    var body: some View { Divider().padding(.horizontal, 16) }
}

struct MiniIcon: View {
    let name: String
    var color: Color = .whisper
    var body: some View {
        Image(systemName: name).font(.system(size: 16, weight: .medium))
            .foregroundStyle(color).frame(width: 35, height: 35)
            .background(color.opacity(0.10), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// Keep short, related options equally wide even when the native picker sizes to its text.
struct ChoiceStrip<Value: Hashable>: View {
    let title: String
    @Binding var selection: Value
    let choices: [(Value, String)]
    var icon: (Value) -> String? = { _ in nil }
    var compact = false
    @FocusState private var focus: Value?
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Namespace private var marker
    @Environment(\.colorScheme) private var scheme
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        HStack(spacing: 3) {
            ForEach(choices, id: \.0) { value, name in
                let selected = selection == value
                Button {
                    selection = value
                    focus = value
                } label: {
                    HStack(spacing: 6) {
                        if let symbol = icon(value) { Image(systemName: symbol).accessibilityHidden(true) }
                        Text(name).lineLimit(1)
                    }
                    .font(.system(size: compact ? 12 : 13, weight: selected ? .semibold : .medium))
                    .foregroundStyle(selected ? Color.whisper : Color.supportingText)
                    .frame(maxWidth: .infinity, minHeight: compact ? 26 : 32)
                    .background {
                        let shape = RoundedRectangle(cornerRadius: compact ? 7 : 9, style: .continuous)
                        if selected {
                            shape.fill(scheme == .dark ? Color.selectedRow : Color.surface)
                                .shadow(color: .black.opacity(0.10), radius: 2, y: 1)
                                .matchedGeometryEffect(id: "choice", in: marker)
                                .transition(.identity)
                        }
                        if focus == value {
                            shape.fill(selected ? Color.whisper.opacity(0.08) : Color.primary.opacity(0.10))
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .focusable().focused($focus, equals: value).focusEffectDisabled()
                .accessibilityLabel(name).accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .animation(reduced || ControlMotion.keyboard ? nil : ControlMotion.selection, value: selection)
        .padding(3)
        .background(Color.quiet, in: RoundedRectangle(cornerRadius: compact ? 10 : 12, style: .continuous))
        .accessibilityElement(children: .contain).accessibilityLabel(title)
        .onKeyPress(keys: [.leftArrow, .rightArrow]) { key in
            guard enabled, let focus, let index = choices.firstIndex(where: { $0.0 == focus }) else {
                return .ignored
            }
            let next = index + (key.key == .rightArrow ? 1 : -1)
            if choices.indices.contains(next) {
                selection = choices[next].0
                self.focus = choices[next].0
            }
            return .handled
        }
        .opacity(enabled ? 1 : 0.52)
    }
}

/// Contextual help keeps links out of the primary flow, including during setup.
struct HelpButton<Content: View>: View {
    @EnvironmentObject private var model: AppModel
    let title: String
    @ViewBuilder var content: () -> Content
    @UIState private var open = false

    var body: some View {
        Button {
            open = true
        } label: {
            Label(tr("Hilfe"), systemImage: "questionmark.circle")
        }
        .buttonStyle(SecondaryButton()).fixedSize().accessibilityLabel(tr("Hilfe zu {0}", title))
        .popover(isPresented: $open, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 13) {
                HStack {
                    Text(title).font(.headline).accessibilityAddTraits(.isHeader)
                    Spacer()
                    Button {
                        open = false
                    } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                    }.buttonStyle(.plain).accessibilityLabel(tr("Hilfe schließen")).keyboardShortcut(.cancelAction)
                }
                content()
            }
            .font(.system(size: 13)).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
            .padding(18).frame(width: 360, alignment: .leading)
            .protectedWhileLocked(model.isLocked)
        }
        .onChange(of: model.isLocked) { _, locked in if locked { open = false } }
    }
}

struct SecondaryButton: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        let outline = RoundedRectangle(cornerRadius: 9, style: .continuous)
        configuration.label
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(Color.primary)
            .padding(.horizontal, 13).frame(minHeight: 34)
            .background(Color.surface, in: outline)
            .overlay(outline.strokeBorder(Color.edge))
            .opacity(enabled ? 1 : 0.48)
            .controlPress(configuration.isPressed && enabled, opacity: 0.62)
            .contentShape(Rectangle())
    }
}

struct SearchBox: View {
    @EnvironmentObject private var model: AppModel
    let hint: String
    @Binding var text: String
    @FocusState private var focused: Bool
    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
            TextField(hint, text: Binding(get: { text }, set: { text = model.searchInput($0) }))
                .textFieldStyle(.plain).accessibilityLabel(hint).focused($focused).onSubmit { focused = false }
                .onChange(of: model.searchRequest) { _, _ in focused = true }
                .onKeyPress(.escape) {
                    guard focused else { return .ignored }
                    if text.isEmpty { focused = false } else { text = "" }
                    return .handled
                }
            if !text.isEmpty {
                Button {
                    text = ""
                    focused = true
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.plain).accessibilityLabel(tr("Suche löschen"))
            }
        }
        .padding(.horizontal, 11).frame(height: 33)
        .background(Color.quiet, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(
                focused ? Color.supportingText : .clear, lineWidth: 1))
    }
}

struct EmptyMessage: View {
    let icon: String
    let title: String
    let hint: String
    var body: some View {
        VStack(spacing: 9) {
            Image(systemName: icon).font(.system(size: 26, weight: .light)).foregroundStyle(Color.whisper)
                .accessibilityHidden(true)
                .frame(width: 52, height: 52)
                .background(Color.whisper.opacity(0.08), in: Circle())
                .padding(.bottom, 4)
            Text(title).font(.system(size: 16, weight: .semibold))
            if !hint.isEmpty {
                Text(hint).foregroundStyle(.secondary).multilineTextAlignment(.center).lineSpacing(2)
                    .frame(maxWidth: 350).fixedSize(horizontal: false, vertical: true)
            }
        }.padding(.vertical, 28).frame(maxWidth: .infinity)
    }
}

struct HelpLine: View {
    let message: String
    var icon = "info.circle"
    init(_ text: String, icon: String = "info.circle") {
        message = text
        self.icon = icon
    }
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            Image(systemName: icon).accessibilityHidden(true)
            Text(message).fixedSize(horizontal: false, vertical: true).lineSpacing(2)
        }.font(.system(size: 12)).foregroundStyle(Color.supportingText)
    }
}

struct DetailButton: DisclosureGroupStyle {
    @Environment(\.accessibilityReduceMotion) private var reduced
    func makeBody(configuration: Configuration) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                configuration.isExpanded.toggle()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold)).frame(width: 12)
                        .rotationEffect(.degrees(configuration.isExpanded ? 90 : 0)).accessibilityHidden(true)
                    configuration.label
                }
            }.buttonStyle(TextAction())
                .accessibilityValue(configuration.isExpanded ? tr("Geöffnet") : tr("Geschlossen"))
            if configuration.isExpanded {
                configuration.content.transition(.asymmetric(insertion: .opacity, removal: .identity))
            }
        }
        .animation(reduced || ControlMotion.keyboard ? nil : ControlMotion.reveal, value: configuration.isExpanded)
    }
}

struct TextAction: ButtonStyle {
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12.5, weight: .medium))
            .foregroundStyle(configuration.role == .destructive ? Color.red : Color.primary)
            .padding(.horizontal, 10).frame(minHeight: 26)
            .background(Color.quiet, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .opacity(enabled ? 1 : 0.5)
            .controlPress(configuration.isPressed && enabled, opacity: 0.62)
            .contentShape(Rectangle())
    }
}

struct PrimaryButton: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 13, weight: .semibold))
            .padding(.horizontal, 17).frame(minHeight: 36)
            .foregroundStyle(Color.actionLabel)
            .background(Color.whisperAction, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .opacity(enabled ? 1 : 0.45)
            .controlPress(configuration.isPressed && enabled, opacity: 0.79).contentShape(Rectangle())
    }
}

struct InfoBadge: View {
    let name: String
    var good: Bool = false
    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(good ? Color.green : Color.orange).frame(width: 7, height: 7)
            Text(name).font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
        }.accessibilityElement(children: .combine)
    }
}

/// A single native blur per main region. Increased contrast also uses an opaque surface.
struct WorkspaceMaterial: View {
    enum Role { case sidebar, content, setup }
    let role: Role
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let background: Color = role == .sidebar ? .navigation : .page
        let solid = opaque || contrast == .increased
        ZStack {
            if !solid {
                Frost(material: role == .sidebar ? .sidebar : .underWindowBackground)
            }
            background.opacity(solid ? 1 : tint)
        }.allowsHitTesting(false).accessibilityHidden(true)
    }

    private var tint: Double {
        switch role {
        case .sidebar: scheme == .dark ? 0.72 : 0.75
        case .content: 0.94
        case .setup: 0.84
        }
    }
}

private struct Frost: NSViewRepresentable {
    let material: NSVisualEffectView.Material
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = .behindWindow
        view.state = .followsWindowActiveState
        return view
    }
    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        if view.material != material { view.material = material }
    }
}

func durationText(_ seconds: Int, compact: Bool = false) -> String {
    let s = max(0, seconds)
    if s < 60 { return tr("{0} Sek.", s) }
    if s < 3600 {
        let minutes = tr("{0} Min.", s / 60)
        if compact || s % 60 == 0 { return minutes }
        return minutes + " " + tr("{0} Sek.", s % 60)
    }
    return tr("{0} Std. {1} Min.", s / 3600, (s / 60) % 60)
}

func whenText(_ date: Date) -> String {
    let cal = Calendar.current
    let time = date.formatted(.dateTime.hour().minute().locale(AppLanguage.locale))
    let separator = [.chinese, .japanese].contains(AppLanguage.current) ? " " : ", "
    if cal.isDateInToday(date) { return tr("Heute") + separator + time }
    if cal.isDateInYesterday(date) { return tr("Gestern") + separator + time }
    return date.formatted(.dateTime.day().month(.abbreviated).hour().minute().locale(AppLanguage.locale))
}

func countText(_ value: Int) -> String { value.formatted(.number.locale(AppLanguage.locale)) }

extension LocalItem {
    var monthKey: String {
        let parts = Calendar(identifier: .gregorian).dateComponents([.year, .month], from: time)
        return String(format: "%04d-%02d", parts.year ?? 0, parts.month ?? 0)
    }

    var monthLabel: String {
        time.formatted(.dateTime.month(.wide).year().locale(AppLanguage.locale))
    }
}

struct SortChoices: View {
    @Binding var oldest: Bool
    var body: some View {
        Picker(tr("Sortierung"), selection: $oldest) {
            Text(tr("Neueste zuerst")).tag(false)
            Text(tr("Älteste zuerst")).tag(true)
        }.pickerStyle(.inline)
    }
}
