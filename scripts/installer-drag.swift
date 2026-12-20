import AppKit

final class InstallerSource: NSImageView, NSDraggingSource {
    fileprivate let source: URL
    private let onDragging: (Bool) -> Void
    private let destination: InstallerDestination
    private var anchor: NSPoint?
    private var preview: NSImageView?
    var allowsExternalCopy = true

    init(
        frame: NSRect, source: URL, onDragging: @escaping (Bool) -> Void,
        destination: InstallerDestination
    ) {
        self.source = source
        self.onDragging = onDragging
        self.destination = destination
        super.init(frame: frame)
        image = NSWorkspace.shared.icon(forFile: source.path)
        imageScaling = .scaleProportionallyUpOrDown
        setAccessibilityLabel(tr("Spokello in den Programme-Ordner ziehen"))
    }

    required init?(coder: NSCoder) { nil }
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
    override func mouseDown(with event: NSEvent) {
        cancelOperation(nil)
        guard isEnabled else { return }
        anchor = convert(event.locationInWindow, from: nil)
        window?.makeFirstResponder(self)
    }
    override var acceptsFirstResponder: Bool { true }

    // Keep local movement in the window. Only a drag leaving it needs a Finder pasteboard.
    override func mouseDragged(with event: NSEvent) {
        guard let anchor, let image, let parent = superview else { return }
        let point = parent.convert(event.locationInWindow, from: nil)
        let origin = NSPoint(x: point.x - anchor.x, y: point.y - anchor.y)
        if parent.bounds.contains(point) {
            if preview == nil {
                let ghost = NSImageView(frame: frame)
                ghost.image = image
                ghost.imageScaling = imageScaling
                ghost.alphaValue = 0.82
                ghost.setAccessibilityElement(false)
                parent.addSubview(ghost)
                preview = ghost
                onDragging(true)
            }
            preview?.setFrameOrigin(origin)
            destination.highlightTarget(destination.frame.contains(point))
        } else {
            cancelOperation(nil)
            guard allowsExternalCopy else { return }
            guard InstallerCopy.valid(source) else {
                NSSound.beep()
                return
            }
            let item = NSDraggingItem(pasteboardWriter: source as NSURL)
            item.setDraggingFrame(NSRect(origin: convert(origin, from: parent), size: bounds.size), contents: image)
            beginDraggingSession(with: [item], event: event, source: self)
        }
    }

    override func mouseUp(with event: NSEvent) {
        let overFolder =
            preview != nil && destination.bounds.contains(destination.convert(event.locationInWindow, from: nil))
        cancelOperation(nil)
        if overFolder { destination.performClick(nil) }
    }

    override func cancelOperation(_ sender: Any?) {
        anchor = nil
        preview?.removeFromSuperview()
        preview = nil
        onDragging(false)
        destination.highlightTarget(false)
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext)
        -> NSDragOperation
    {
        .copy
    }

    func draggingSession(_ session: NSDraggingSession, willBeginAt screenPoint: NSPoint) {
        onDragging(true)
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        cancelOperation(nil)
    }
}

final class InstallerDestination: NSButton {
    private let source: URL
    fileprivate let highlightTarget: (Bool) -> Void
    private let onInstall: () -> Bool

    init(
        frame: NSRect, source: URL, onHover: @escaping (Bool) -> Void,
        onInstall: @escaping () -> Bool
    ) {
        self.source = source
        self.highlightTarget = onHover
        self.onInstall = onInstall
        super.init(frame: frame)
        title = tr("Installieren")
        setAccessibilityLabel(title)
        image = NSWorkspace.shared.icon(forFile: "/Applications")
        imagePosition = .imageOnly
        isBordered = false
        target = self
        action = #selector(install)
        registerForDraggedTypes([.fileURL])
    }

    required init?(coder: NSCoder) { nil }
    override var mouseDownCanMoveWindow: Bool { false }
    override func draw(_ dirtyRect: NSRect) {
        image?.draw(
            in: bounds, from: .zero, operation: .sourceOver, fraction: isHighlighted ? 0.75 : 1,
            respectFlipped: true, hints: nil)
    }

    @objc private func install() { _ = onInstall() }

    private func accepts(_ sender: NSDraggingInfo) -> Bool {
        guard isEnabled, source.isFileURL, sender.draggingSourceOperationMask.contains(.copy),
            let origin = sender.draggingSource as? InstallerSource, origin.source == source,
            let items = sender.draggingPasteboard.pasteboardItems, items.count == 1
        else { return false }
        return items[0].string(forType: .fileURL) == source.absoluteString
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard accepts(sender) else { return [] }
        highlightTarget(true)
        return .copy
    }

    override func draggingExited(_ sender: NSDraggingInfo?) { highlightTarget(false) }
    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool { accepts(sender) }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        highlightTarget(false)
        return accepts(sender) && onInstall()
    }
}
