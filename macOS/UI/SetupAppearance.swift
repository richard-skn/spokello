import SwiftUI

private enum SetupFallback: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var setupFallback: Bool {
        get { self[SetupFallback.self] }
        set { self[SetupFallback.self] = newValue }
    }
    var opaqueNavigation: Bool { setupFallback || accessibilityReduceTransparency }
    var reduceEffectsMotion: Bool { setupFallback || accessibilityReduceMotion }
}

/// The system owns the glass, including the user's preferred tint.
struct NavigationSurface: ViewModifier {
    @Environment(\.opaqueNavigation) private var opaque
    @Environment(\.colorSchemeContrast) private var contrast

    @ViewBuilder func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        if opaque || contrast == .increased {
            content.background(Color.navigation, in: shape)
                .overlay(shape.strokeBorder(Color.edge))
        } else {
            #if compiler(>=6.2)
                if #available(macOS 26, *) {
                    content.glassEffect(.regular, in: shape)
                } else {
                    content.background(WorkspaceMaterial(role: .sidebar).clipShape(shape))
                }
            #else
                content.background(WorkspaceMaterial(role: .sidebar).clipShape(shape))
            #endif
        }
    }
}

struct SetupBackdrop: View {
    @Environment(\.opaqueNavigation) private var opaque
    @Environment(\.colorSchemeContrast) private var contrast
    var body: some View {
        Color.page.overlay {
            if !opaque && contrast == .standard {
                RadialGradient(
                    colors: [Color.whisper.opacity(0.12), .clear],
                    center: .topTrailing, startRadius: 0, endRadius: 480)
            }
        }.ignoresSafeArea().allowsHitTesting(false)
    }
}

struct SetupNavigationButton: ButtonStyle {
    var iconOnly = false
    @Environment(\.opaqueNavigation) private var opaque
    @Environment(\.colorSchemeContrast) private var contrast

    @ViewBuilder func makeBody(configuration: Configuration) -> some View {
        let label = configuration.label.font(.system(size: 13, weight: .medium))
            .foregroundStyle(Color.primary)
            .padding(.horizontal, iconOnly ? 0 : 14).frame(width: iconOnly ? 35 : nil, height: 35)
            .contentShape(Capsule()).controlPress(configuration.isPressed, opacity: 0.7)
        #if compiler(>=6.2)
            if #available(macOS 26, *), !opaque, contrast == .standard {
                label.glassEffect(.regular.interactive(), in: Capsule())
            } else {
                label.background(Color.surface, in: Capsule()).overlay(Capsule().strokeBorder(Color.edge))
            }
        #else
            label.background(Color.surface, in: Capsule()).overlay(Capsule().strokeBorder(Color.edge))
        #endif
    }
}

enum SetupStep: Int, CaseIterable {
    case language = 0
    case recognition = -1
    case permissions = 1
    case configuration = 2
    case practice = 3
    case finish = 4

    var setupID: Int { self == .recognition ? 0 : rawValue }
}

/// Keep the bars on the compositor. No per-frame timer, layout work or audio input.
struct VoiceTrace: NSViewRepresentable {
    let size: CGFloat
    let heights: [CGFloat]
    let iris: Color
    @Environment(\.reduceEffectsMotion) private var reduced

    func makeNSView(context: Context) -> WaveView {
        let view = WaveView()
        view.wantsLayer = true
        view.layer?.addSublayer(view.wave)
        return view
    }

    func updateNSView(_ view: WaveView, context: Context) {
        let accent = Color.whisper.resolve(in: context.environment).cgColor
        guard view.reduced != reduced || view.accent != accent || view.size != size else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        view.reduced = reduced
        view.accent = accent
        view.size = size
        view.wave.sublayers = nil
        let small = size <= 32
        let center = small ? CGPoint(x: size / 2, y: size / 2) : CGPoint(x: 233, y: 58)
        let unit = size / 824
        let duration = 2.4
        let now = CACurrentMediaTime()
        let start = now - now.truncatingRemainder(dividingBy: duration)
        func bar(_ x: CGFloat, _ width: CGFloat, _ height: CGFloat, _ color: CGColor, phase: Double, outer: Bool) {
            let bar = CALayer()
            bar.bounds.size = CGSize(width: width, height: height)
            bar.position = CGPoint(x: center.x + x, y: center.y)
            bar.backgroundColor = color
            bar.cornerRadius = width / 2
            view.wave.addSublayer(bar)
            guard !reduced else { return }
            let pulse = CAKeyframeAnimation(keyPath: "transform.scale.y")
            pulse.values = (0...48).map { index in
                let t = Double(index) * .pi / 24 - phase
                return 0.96 + (outer ? 0.16 : 0.19) * sin(t) + 0.08 * sin(2 * t + (outer ? 0.75 : 0.4))
            }
            pulse.beginTime = start
            pulse.duration = duration
            pulse.repeatCount = .infinity
            bar.add(pulse, forKey: "voice")
        }
        let light = iris.resolve(in: context.environment).cgColor
        for index in heights.indices {
            let offset = index - heights.count / 2
            bar(
                CGFloat(offset) * (small ? 116 : 86) * unit, (small ? 70 : 56) * unit, heights[index] * unit,
                abs(offset) == 1 ? light : NSColor.white.cgColor, phase: Double(index) * 0.82, outer: false)
        }
        guard !small else { return }
        let trace: [CGFloat] = [4, 5, 10, 20, 12, 19, 33, 57, 31, 18, 35, 68, 93, 72, 44, 18, 29, 16, 8, 5]
        for i in trace.indices {
            let x = 64 + CGFloat(i) * 8.5
            let distance = (x / center.x - 0.60) / 0.40
            let alpha = 0.72 - abs(distance) * (distance < 0 ? 0.46 : 0.62)
            let color = accent.copy(alpha: alpha) ?? accent
            bar(x, 4.4, trace[i], color, phase: Double(i) * 0.43, outer: true)
            bar(-x, 4.4, trace[trace.count - 1 - i], color, phase: Double(i) * 0.43, outer: true)
        }
    }

    final class WaveView: NSView {
        let wave = CALayer()
        var reduced = false
        var size: CGFloat = 0
        var accent: CGColor?

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            #if !DEV_CHECK
                let center = NotificationCenter.default
                let name = NSWindow.didChangeOcclusionStateNotification
                center.removeObserver(self, name: name, object: nil)
                if let window {
                    center.addObserver(self, selector: #selector(visibilityChanged), name: name, object: window)
                }
                visibilityChanged()
            #endif
        }

        @objc private func visibilityChanged() {
            wave.speed = window?.occlusionState.contains(.visible) == true ? 1 : 0
        }
    }
}

struct ExampleSentence: View {
    static var sample: String { tr("Hast du morgen Zeit für einen Kaffee?") }
    @Environment(\.reduceEffectsMotion) private var reduced
    @Binding var replay: Int
    @UIState private var count = Self.sample.count

    var body: some View {
        HStack(spacing: 0) {
            Text(verbatim: String(Self.sample.prefix(reduced ? Self.sample.count : count)))
                .font(.system(size: 18)).lineLimit(1).minimumScaleFactor(0.8)
                .accessibilityLabel(Self.sample)
            Capsule().fill(Color.whisper).frame(width: 2, height: 23).padding(.leading, 2)
            Spacer(minLength: 6)
            if !reduced {
                Button {
                    replay += 1
                } label: {
                    Image(systemName: "arrow.counterclockwise").font(.system(size: 15, weight: .medium))
                        .frame(width: 32, height: 32).contentShape(Rectangle())
                }.buttonStyle(.plain).foregroundStyle(Color.whisper)
                    .accessibilityLabel(tr("Beispiel wiederholen")).help(tr("Beispiel wiederholen"))
            }
        }
        .padding(.leading, 20).padding(.trailing, 11).frame(width: 446, height: 62)
        .panelSurface(radius: 17)
        .task(id: replay) {
            guard !reduced else { return }
            count = 0
            let total = Self.sample.count
            let clock = ContinuousClock()
            let start = clock.now.advanced(by: .milliseconds(210))
            do {
                for index in 1...total {
                    try await clock.sleep(until: start.advanced(by: .milliseconds(900 * index / total)))
                    count = index
                }
            } catch {}
        }
    }
}
