import AppKit
import SwiftUI

/// Only describes the system UI. Effective access always comes from macOS.
enum InsertionGuide: String {
    case accessibility = "Bedienungshilfen"
    case deviceControl = "Gerätesteuerung und Datenzugriff"
    case selectedApps = "Umgehen von Schutzfunktionen für System und Apps"

    static let current = InsertionGuide(ProcessInfo.processInfo.operatingSystemVersion)

    var recovery: String {
        if self == .selectedApps {
            return tr("Schon eingerichtet? Prüfe über die Infotaste, ob die Ziel-App ausgewählt ist.")
                + "\n\n"
                + tr(
                    "Nach einem Update ohne Zugriff? Entferne nur den alten Spokello-Eintrag mit „−“ und füge die laufende App neu hinzu."
                )
        }
        return tr("Auch nach dem Neustart kein Zugriff? Entferne nur Spokello aus der Liste (−) ")
            + tr("und füge diese Kopie neu hinzu (+).")
    }

    init(_ version: OperatingSystemVersion) {
        switch (version.majorVersion, version.minorVersion) {
        case (27, 2): self = .deviceControl
        case (27, 3...), (28..., _): self = .selectedApps
        default: self = .accessibility
        }
    }
}

/// The same steps stay available when System Settings takes focus.
struct InsertionSteps: View {
    let guide: InsertionGuide
    let selectingApps: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if guide == .selectedApps && selectingApps {
                step(1, tr("Klicke neben Spokello auf die Infotaste."))
                step(2, tr("Füge unter „Apps“ mit „+“ die App hinzu, in der du diktieren möchtest."))
                step(3, tr("Bestätige die Auswahl in macOS."))
            } else {
                step(
                    1,
                    guide == .selectedApps
                        ? tr("Klicke unter der Liste auf „+“. Falls ein Menü erscheint, wähle „App auswählen …“.")
                        : tr("Klicke unter der Liste auf „+“, falls Spokello dort fehlt."))
                step(2, chooseApp)
                step(
                    3,
                    guide == .selectedApps
                        ? tr("Lege unter „Apps auswählen“ fest, wo du diktieren möchtest.")
                        : tr("Aktiviere den Schalter neben Spokello."))
            }
        }
        .font(.system(size: 13)).lineSpacing(2)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var chooseApp: String {
        let folder = Bundle.main.bundleURL.deletingLastPathComponent()
        if guide == .selectedApps && folder.lastPathComponent == "Applications" {
            return tr("Öffne „Programme“, wähle „Spokello.app“ und klicke auf „Hinzufügen“.")
        }
        return tr(
            "Wähle „Spokello.app“ im Ordner „{0}“ und bestätige die Auswahl.",
            FileManager.default.displayName(atPath: folder.path))
    }

    private func step(_ number: Int, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 13) {
            Text(String(number)).font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.whisper).frame(width: 21, height: 21)
                .background(Color.whisper.opacity(0.10), in: Circle())
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

@MainActor
final class AccessHelper {
    private var panel: NSPanel?

    func show(selectingApps: Bool) {
        close()
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        guard let visible = screen?.visibleFrame else { return }
        let window = Self.makePanel(selectingApps: selectingApps) { [weak self] in
            self?.close()
        }
        let x = max(visible.minX, visible.maxX - window.frame.width - 20)
        window.setFrameTopLeftPoint(NSPoint(x: x, y: visible.maxY - 20))
        panel = window
        window.orderFrontRegardless()
    }

    func close() {
        panel?.close()
        panel = nil
    }

    static func makePanel(
        guide: InsertionGuide = .current, selectingApps: Bool = false, dismiss: @escaping () -> Void
    ) -> NSPanel {
        let view = AccessCard(guide: guide, selectingApps: selectingApps, dismiss: dismiss)
        let host = AccessHost(rootView: view)
        let panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: host.fittingSize),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.title = "Spokello · \(AppLanguage.localized(guide.rawValue))"
        panel.isReleasedWhenClosed = false
        panel.isRestorable = false
        panel.isExcludedFromWindowsMenu = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.isMovableByWindowBackground = true
        panel.hidesOnDeactivate = false
        panel.animationBehavior = .none
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.contentView = host
        return panel
    }
}

private final class AccessHost: NSHostingView<AccessCard> {
    // The user normally clicks this panel while System Settings is active.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

private struct AccessCard: View {
    let guide: InsertionGuide
    let selectingApps: Bool
    let dismiss: () -> Void
    @UIState private var recovery = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Image(systemName: "text.cursor").foregroundStyle(Color.whisper).accessibilityHidden(true)
                Text(tr("Text in andere Apps einfügen"))
                    .font(.system(size: 15, weight: .semibold))
                    .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                Spacer()
                Button(action: dismiss) {
                    Image(systemName: "xmark").font(.system(size: 11, weight: .semibold))
                        .frame(width: 22, height: 22).background(Color.quiet, in: Circle())
                }.buttonStyle(.plain).accessibilityLabel(tr("Hilfe schließen")).help(tr("Schließen"))
            }
            Text(AppLanguage.localized(guide.rawValue))
                .font(.system(size: 12, weight: .medium)).foregroundStyle(Color.supportingText)
                .fixedSize(horizontal: false, vertical: true)
            ZStack(alignment: .topLeading) {
                InsertionSteps(guide: guide, selectingApps: selectingApps)
                    .opacity(recovery ? 0 : 1).accessibilityHidden(recovery)
                if !selectingApps {
                    Text(guide.recovery)
                        .opacity(recovery ? 1 : 0).accessibilityHidden(!recovery)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            if !selectingApps {
                Button(recovery ? tr("Zurück") : tr("Nach einem Update?")) {
                    recovery.toggle()
                }.buttonStyle(TextAction())
            }
        }
        .lineSpacing(2).font(.system(size: 13))
        .padding(18).frame(width: 342)
        .background(Color.surface, in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(Color.edge).allowsHitTesting(false))
    }
}
