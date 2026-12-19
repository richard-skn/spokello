import SwiftUI

/// These are actual controls. Practice runs the same gesture state machine as dictation
/// in its own lane; it never starts an input device.
struct PracticeKeyboard: View {
    @EnvironmentObject private var model: AppModel
    let shortcut: Shortcut

    var body: some View {
        PressPad(
            label: "Tastenkürzel ausprobieren, \(shortcut.spokenKeys)",
            changed: { model.practice(shortcut, down: $0) },
            accessible: {
                model.practice(shortcut, down: true)
                model.practice(shortcut, down: false)
            }
        ) {
            HStack(spacing: 12) {
                ForEach(Array(shortcut.keys.enumerated()), id: \.offset) { _, symbol in
                    PracticeKey(symbol: symbol, pressed: model.practiceActive)
                }
            }.padding(.vertical, 11)
        }
        .accessibilityValue(model.practiceLabel)
        .help("Hier drücken oder die Tasten auf der Tastatur ausprobieren. Das Mikrofon bleibt aus.")
        .disabled(model.busy || model.editingKey != nil)
    }
}

private struct PracticeKey: View {
    let symbol: String
    let pressed: Bool
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduced

    private var modifier: String? {
        ["⌃": "control", "⌥": "option", "⌘": "command", "⇧": "shift"][symbol]
    }

    var body: some View {
        let tile = RoundedRectangle(cornerRadius: 17, style: .continuous)
        let light = scheme == .light
        let depth: CGFloat = reduced ? 4 : (pressed ? 1 : 6)
        let colors =
            pressed
            ? [Color.whisperAction, Color(red: 0.13, green: 0.28, blue: 0.57)]
            : [Color(white: light ? 1 : 0.27), Color(white: light ? 0.977 : 0.215)]
        ZStack {
            if let modifier {
                VStack(alignment: .trailing, spacing: 0) {
                    Text(symbol).font(.system(size: 24, weight: .medium))
                    Spacer()
                    Text(modifier).font(.system(size: 13, weight: .medium))
                }.frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.horizontal, 12).padding(.vertical, 10)
            } else {
                Text(symbol).font(.system(size: symbol.count > 2 ? 17 : 32, weight: .medium))
                    .lineLimit(2).minimumScaleFactor(0.65).multilineTextAlignment(.center).padding(5)
            }
        }
        .frame(width: modifier == nil ? 79 : 91, height: 76)
        .foregroundStyle(pressed ? Color.white : Color.primary)
        .background(LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom), in: tile)
        .overlay(tile.strokeBorder(.white.opacity(light ? 0.76 : 0.14), lineWidth: 1))
        .overlay(tile.stroke(Color.black.opacity(light ? 0.095 : 0.6), lineWidth: 0.75))
        .background {
            tile.fill(pressed ? Color(red: 0.1, green: 0.21, blue: 0.41) : Color(white: light ? 0.82 : 0.11))
                .overlay(tile.stroke(Color.black.opacity(0.16), lineWidth: 0.75))
                .offset(y: depth)
                .shadow(color: .black.opacity(light ? 0.10 : 0.28), radius: 3, y: 2)
                .shadow(color: .black.opacity(light ? 0.06 : 0.25), radius: 12, y: 6)
        }
        .offset(y: 4 - depth)
        .animation(reduced ? nil : .easeOut(duration: 0.11), value: pressed)
    }
}

/// Compact illustrations identify each task. Decorative status icons aren't controls.
struct SetupArtwork: View {
    let step: Int
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Group {
            switch step {
            case 1: symbol("mic.fill", badge: model.permissionsReady ? "checkmark" : "text.cursor")
            case 2: symbol("key.fill", badge: model.keyPresent ? "checkmark" : "lock.fill")
            case 3: WhisperMark(size: 74)
            default: menu
            }
        }.accessibilityHidden(true)
    }

    private func symbol(_ name: String, badge: String) -> some View {
        let plate = RoundedRectangle(cornerRadius: 22, style: .continuous)
        return Image(systemName: name).font(.system(size: 37, weight: .medium))
            .foregroundStyle(Color.whisper.gradient)
            .frame(width: 80, height: 80)
            .background(Color.surface.gradient, in: plate)
            .overlay(plate.strokeBorder(Color.edge))
            .shadow(color: .black.opacity(0.09), radius: 7, y: 4)
            .overlay(alignment: .bottomTrailing) {
                Image(systemName: badge).font(.system(size: 16, weight: .bold)).foregroundStyle(.white)
                    .frame(width: 34, height: 34).background(Color.whisperAction.gradient, in: Circle())
                    .overlay(Circle().strokeBorder(Color.page, lineWidth: 2))
                    .offset(x: 8, y: 6)
            }
    }

    private var menu: some View {
        VStack(spacing: 7) {
            HStack(spacing: 17) {
                Image(systemName: "battery.100percent")
                SoundSymbol().fill(Color.white).frame(width: 24, height: 20)
                    .padding(.horizontal, 8).frame(height: 31)
                    .background(Color.whisperAction, in: RoundedRectangle(cornerRadius: 7))
                Image(systemName: "wifi")
                Image(systemName: "magnifyingglass")
                Image(systemName: "switch.2")
            }
            .font(.system(size: 17, weight: .medium))
            .padding(.vertical, 7).padding(.horizontal, 24)
            .background(Color.surface, in: RoundedRectangle(cornerRadius: 13))
            .overlay(RoundedRectangle(cornerRadius: 13).stroke(Color.edge))
            .shadow(color: .black.opacity(0.08), radius: 7, y: 4)
            Image(systemName: "cursorarrow").font(.system(size: 24)).offset(x: -30)
        }
    }
}
