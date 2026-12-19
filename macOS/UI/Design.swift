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

    // Neutral surfaces and inverted controls keep the waveform and the text in focus.
    static let whisper = InterfaceTone(normal: (0x6244A8, 0xC7B4FF), increased: (0x442780, 0xE4DBFF))
    static let whisperAction = InterfaceTone(normal: (0x18181B, 0xF5F4F7), increased: (0x000000, 0xFFFFFF))
    static let actionLabel = InterfaceTone(normal: (0xFFFFFF, 0x17161A), increased: (0xFFFFFF, 0x000000))
    static let supportingText = InterfaceTone(normal: (0x56555C, 0xBBBAC2), increased: (0x303034, 0xEAE9EF))
    static let page = InterfaceTone(normal: (0xF8F8F9, 0x141416), increased: (0xFAFAFA, 0x0A0A0C))
    static let navigation = InterfaceTone(normal: (0xF0F0F2, 0x1A1A1D), increased: (0xF6F6F7, 0x161617))
    static let surface = InterfaceTone(normal: (0xFFFFFF, 0x212124), increased: (0xFFFFFF, 0x1C1C1F))
    static let edge = InterfaceTone(normal: (0xE2E1E5, 0x363639), increased: (0x838189, 0x93929A))
}

extension Color {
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
    var body: some View {
        HStack(spacing: 9) {
            WhisperMark(size: size * 1.78, animated: animated)
            Text("Whisperless").font(.system(size: size, weight: .bold)).tracking(-0.55)
        }.accessibilityElement(children: .combine)
    }
}

/// One short wave when the mark appears. It never starts a repeating timer.
struct WhisperMark: View {
    let size: CGFloat
    var animated = true
    @Environment(\.accessibilityReduceMotion) private var reduced
    @UIState private var pulse = false

    var body: some View {
        let tile = RoundedRectangle(cornerRadius: size * 0.267, style: .continuous)
        HStack(spacing: size * 0.035) {
            ForEach(0..<7, id: \.self) { index in
                let arch = 1 - CGFloat(abs(index - 3)) * 0.263
                let height = pulse ? (index.isMultiple(of: 2) ? 0.97 : 0.45) : 1.0
                Capsule().fill(Color.white).frame(width: size * 0.069, height: size * 0.56 * arch * height)
                    .animation(
                        reduced || !animated ? nil : .easeInOut(duration: 0.2).delay(Double(index) * 0.038),
                        value: pulse)
            }
        }
        .frame(width: size, height: size)
        .background(
            LinearGradient(
                colors: [
                    Color(white: 0.29), Color(white: 0.125), Color(white: 0.04),
                ], startPoint: .topLeading, endPoint: .bottomTrailing), in: tile
        )
        .overlay(tile.stroke(.white.opacity(0.27), lineWidth: 0.7))
        .shadow(color: .black.opacity(0.17), radius: size * 0.10, y: size * 0.055)
        .accessibilityHidden(true)
        .task(id: reduced) {
            guard animated, !reduced else {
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
        let heights: [CGFloat] = [0.22, 0.47, 0.72, 1, 0.72, 0.47, 0.22]
        var path = Path()
        let width = rect.width / 10.7
        for (idx, h) in heights.enumerated() {
            let x = rect.midX + CGFloat(idx - 3) * rect.width / 6.7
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

struct PageTitle: View {
    let title: String
    var subtitle: String = ""
    init(_ title: String, _ subtitle: String = "") {
        self.title = title
        self.subtitle = subtitle
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 26, weight: .bold)).tracking(-0.75).accessibilityAddTraits(.isHeader)
            if !subtitle.isEmpty {
                Text(subtitle).foregroundStyle(Color.supportingText).fixedSize(horizontal: false, vertical: true)
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct PageColumn<Content: View>: View {
    @ViewBuilder let content: () -> Content
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 23) { content() }
                .frame(maxWidth: 850, alignment: .leading)
                .padding(.horizontal, 30).padding(.top, 7).padding(.bottom, 34)
                .frame(maxWidth: .infinity, alignment: .center)
        }
    }
}

extension View {
    func panelSurface(radius: CGFloat = 17) -> some View {
        let outline = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return background {
            outline.fill(Color.surface)
                .shadow(color: .black.opacity(0.035), radius: 1, y: 1)
                .shadow(color: .black.opacity(0.035), radius: 7, y: 3)
        }
        .overlay(outline.strokeBorder(Color.edge, lineWidth: 1).allowsHitTesting(false))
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
                Image(systemName: icon).font(.system(size: 15, weight: .medium)).foregroundStyle(.secondary).frame(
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

struct FineLine: View {
    var body: some View { Rectangle().fill(Color.edge).frame(height: 1).padding(.horizontal, 16) }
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

struct SearchBox: View {
    @EnvironmentObject private var model: AppModel
    let hint: String
    @Binding var text: String
    @FocusState private var focused: Bool
    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
            TextField(hint, text: Binding(get: { text }, set: { text = model.searchInput($0) }))
                .textFieldStyle(.plain).focused($focused).onSubmit { focused = false }
            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.plain).accessibilityLabel("Suche löschen")
            }
        }
        .padding(.horizontal, 11).frame(height: 33)
        .background(Color.quiet, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(
                focused ? Color.whisper : .clear, lineWidth: 1.5))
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
            Text(hint).foregroundStyle(.secondary).multilineTextAlignment(.center).lineSpacing(2).frame(maxWidth: 350)
                .fixedSize(horizontal: false, vertical: true)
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

struct TextAction: ButtonStyle {
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(Color.whisper)
            .opacity(enabled ? (configuration.isPressed ? 0.62 : 1) : 0.5)
            .contentShape(Rectangle())
    }
}

struct PrimaryButton: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 13, weight: .semibold))
            .padding(.horizontal, 17).frame(minHeight: 36)
            .foregroundStyle(Color.actionLabel)
            .background(Color.whisperAction, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .opacity(enabled ? (configuration.isPressed ? 0.79 : 1) : 0.45).contentShape(Rectangle())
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

func durationText(_ seconds: Int) -> String {
    let s = max(0, seconds)
    if s < 60 { return "\(s) Sek." }
    if s < 3600 { return "\(s/60) Min." }
    return "\(s/3600) Std. \((s/60)%60) Min."
}

func whenText(_ date: Date) -> String {
    let cal = Calendar.current
    let f = DateFormatter()
    f.locale = Locale(identifier: "de_DE")
    f.dateFormat =
        cal.isDateInToday(date)
        ? "'Heute,' HH:mm" : cal.isDateInYesterday(date) ? "'Gestern,' HH:mm" : "d. MMM, HH:mm"
    return f.string(from: date)
}

func countText(_ value: Int) -> String { value.formatted(.number.locale(Locale(identifier: "de_DE"))) }
