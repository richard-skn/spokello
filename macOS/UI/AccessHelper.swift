import AppKit
import SwiftUI

/// Offers only the running application. No general pasteboard or permission prompt.
@MainActor
final class AccessHelper {
    private var panel: NSPanel?
    private var timer: Timer?

    fileprivate static var runningApp: URL? {
        let bundle = Bundle.main
        let url = bundle.bundleURL.resolvingSymlinksInPath()
        let binary = url.appendingPathComponent("Contents/MacOS/Whisperless")
        guard bundle.bundleIdentifier == "app.whisperless.macos",
            bundle.object(forInfoDictionaryKey: "CFBundlePackageType") as? String == "APPL",
            bundle.executableURL?.resolvingSymlinksInPath() == binary,
            NSRunningApplication.current.executableURL?.resolvingSymlinksInPath() == binary,
            FileManager.default.isExecutableFile(atPath: binary.path), isLocalApp(url)
        else { return nil }
        return url
    }

    private static func isLocalApp(_ url: URL) -> Bool {
        guard url.isFileURL, url.host?.isEmpty != false, url.query == nil, url.fragment == nil,
            url.lastPathComponent == "Whisperless.app",
            let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .volumeIsLocalKey, .isSymbolicLinkKey])
        else { return false }
        return values.isDirectory == true && values.volumeIsLocal == true && values.isSymbolicLink == false
    }

    static func dragItem(for url: URL) -> NSPasteboardItem? {
        guard url == runningApp else { return nil }
        let writer = NSPasteboardItem()
        guard writer.setString(url.absoluteString, forType: .fileURL) else { return nil }
        return writer
    }

    func show(onGranted: @escaping () -> Void) {
        close()
        guard Self.runningApp != nil else { return }
        if MacTextTarget.trusted {
            onGranted()
            return
        }
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        guard let visible = screen?.visibleFrame else { return }
        let window = Self.makePanel(icon: NSApp.applicationIconImage) { [weak self] in self?.close() }
        let x = max(visible.minX, visible.maxX - window.frame.width - 20)
        window.setFrameTopLeftPoint(NSPoint(x: x, y: visible.maxY - 20))
        panel = window
        window.orderFrontRegardless()
        let deadline = Date().addingTimeInterval(120)
        let check = Timer(timeInterval: 1, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self, self.timer === timer else {
                    timer.invalidate()
                    return
                }
                if MacTextTarget.trusted {
                    self.close()
                    onGranted()
                } else if Date() >= deadline {
                    self.close()
                }
            }
        }
        timer = check
        RunLoop.main.add(check, forMode: .common)
    }

    func close() {
        timer?.invalidate()
        timer = nil
        panel?.close()
        panel = nil
    }

    static func makePanel(icon: NSImage, dismiss: @escaping () -> Void) -> NSPanel {
        let view = AccessCard(icon: icon, dismiss: dismiss)
        let host = AccessHost(rootView: view)
        let panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: host.fittingSize),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.title = "Whisperless · Bedienungshilfen"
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
    let icon: NSImage
    let dismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 6) {
                Image(systemName: "lock.shield").foregroundStyle(Color.whisper)
                Text("Bedienungshilfen").font(.headline)
                Spacer()
                Button(action: dismiss) {
                    Image(systemName: "xmark").font(.system(size: 11, weight: .semibold))
                        .frame(width: 22, height: 22).background(Color.quiet, in: Circle())
                }.buttonStyle(.plain).accessibilityLabel("Hilfe schließen").help("Schließen")
            }
            HStack(spacing: 14) {
                DraggableIcon(icon: icon)
                    .frame(width: 76, height: 76)
                    .background(Color.whisper.opacity(0.06), in: RoundedRectangle(cornerRadius: 17))
                    .overlay(
                        RoundedRectangle(cornerRadius: 17)
                            .stroke(Color.whisper.opacity(0.54), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                            .allowsHitTesting(false))
                VStack(alignment: .leading, spacing: 5) {
                    Text("Whisperless").font(.system(size: 16, weight: .semibold))
                    Text("Zieh das Symbol in die Liste und aktiviere dort den Zugriff.")
                        .fixedSize(horizontal: false, vertical: true).lineSpacing(2)
                }
            }
            Divider()
            VStack(alignment: .leading, spacing: 7) {
                Text("Fehlt die App? Nutze „+“ unter der Liste.")
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Button {
                    guard let url = AccessHelper.runningApp else { return }
                    NSWorkspace.shared.activateFileViewerSelecting([url])
                } label: {
                    Label("Im Finder zeigen", systemImage: "folder")
                }.buttonStyle(.link)
            }.font(.system(size: 12))
        }
        .padding(17).frame(width: 316)
        .background(Color.surface, in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(Color.edge).allowsHitTesting(false))
    }
}

private struct DraggableIcon: NSViewRepresentable {
    let icon: NSImage
    func makeNSView(context: Context) -> NSImageView {
        let view = DragSource()
        view.image = icon
        view.imageScaling = .scaleProportionallyUpOrDown
        view.setAccessibilityLabel("Whisperless in die Liste der Bedienungshilfen ziehen")
        view.toolTip = "Whisperless in die Liste ziehen"
        return view
    }
    func updateNSView(_ nsView: NSImageView, context: Context) {}
}

private final class DragSource: NSImageView, NSDraggingSource {
    override var intrinsicContentSize: NSSize { NSSize(width: 76, height: 76) }
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
    override func mouseDown(with event: NSEvent) {}
    override func mouseDragged(with event: NSEvent) {
        guard let url = AccessHelper.runningApp, let writer = AccessHelper.dragItem(for: url), let image else {
            return
        }
        let item = NSDraggingItem(pasteboardWriter: writer)
        item.setDraggingFrame(bounds, contents: image)
        beginDraggingSession(with: [item], event: event, source: self)
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext)
        -> NSDragOperation
    {
        context == .outsideApplication ? [.copy, .link] : []
    }
}
