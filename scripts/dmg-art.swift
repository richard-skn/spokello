// Finder layout for Whisperless. Writes only to the disposable, mounted HFS+ image.
import AppKit

guard CommandLine.arguments.count == 2 else { exit(2) }
let volume = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
guard let properties = try? volume.resourceValues(forKeys: [.isVolumeKey, .volumeNameKey]),
    properties.isVolume == true, properties.volumeName == "Whisperless"
else {
    fputs("Das eingehängte Whisperless-Image fehlt.\n", stderr)
    exit(2)
}
let file = volume.appendingPathComponent(".background.tiff")
let size = NSSize(width: 640, height: 380)
let blue = NSColor(srgbRed: 39 / 255, green: 91 / 255, blue: 177 / 255, alpha: 1)
let ink = NSColor(srgbRed: 25 / 255, green: 28 / 255, blue: 38 / 255, alpha: 1)

func paint() throws {
    guard
        let image = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 1280, pixelsHigh: 760,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0), let context = NSGraphicsContext(bitmapImageRep: image)
    else { throw CocoaError(.fileWriteUnknown) }
    NSGraphicsContext.current = context
    context.cgContext.scaleBy(x: 2, y: 2)
    NSColor(srgbRed: 248 / 255, green: 249 / 255, blue: 251 / 255, alpha: 1).setFill()
    NSRect(origin: .zero, size: size).fill()
    func title(_ text: String, _ y: CGFloat, _ font: NSFont, _ color: NSColor) {
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        text.draw(at: NSPoint(x: (640 - text.size(withAttributes: attrs).width) / 2, y: y), withAttributes: attrs)
    }
    title("Whisperless", 302, .systemFont(ofSize: 31, weight: .bold), ink)
    title("Ziehe die App in den Ordner „Programme“.", 272, .systemFont(ofSize: 16), ink.withAlphaComponent(0.75))

    blue.set()
    let arrow = NSBezierPath()
    arrow.lineWidth = 4
    arrow.lineCapStyle = .round
    arrow.lineJoinStyle = .round
    arrow.move(to: NSPoint(x: 257, y: 162))
    arrow.line(to: NSPoint(x: 357, y: 162))
    arrow.move(to: NSPoint(x: 345, y: 174))
    arrow.line(to: NSPoint(x: 357, y: 162))
    arrow.line(to: NSPoint(x: 345, y: 150))
    arrow.stroke()
    for (i, height) in [12.0, 25, 42, 54, 34, 22, 10].enumerated() {
        let bar = NSRect(x: CGFloat(269 + 8 * i), y: 162 - height / 2, width: 4, height: height)
        NSBezierPath(roundedRect: bar, xRadius: 2, yRadius: 2).fill()
    }
    NSGraphicsContext.current = nil
    image.size = size
    guard let bytes = image.tiffRepresentation(using: .lzw, factor: 1) else { throw CocoaError(.fileWriteUnknown) }
    try bytes.write(to: file, options: .withoutOverwriting)
}

extension Data {
    mutating func words(_ values: UInt32...) {
        for value in values { Swift.withUnsafeBytes(of: value.bigEndian) { append(contentsOf: $0) } }
    }
    mutating func record(_ name: String, _ key: String, _ data: Data) {
        words(UInt32(name.utf16.count))
        append(name.data(using: .utf16BigEndian)!)
        append(contentsOf: key.utf8)
        if key.hasSuffix("blob") { words(UInt32(data.count)) }
        append(data)
    }
}

// Finder uses a classic version-2 volume alias. Never include the host's temporary path.
func backgroundAlias() throws -> Data {
    let attrs = try FileManager.default.attributesOfItem(atPath: file.path)
    guard let inode = attrs[.systemFileNumber] as? NSNumber, let created = attrs[.creationDate] as? Date,
        let birth = try volume.resourceValues(forKeys: [.volumeCreationDateKey]).volumeCreationDate
    else { throw CocoaError(.fileReadUnknown) }
    func epoch(_ date: Date) -> UInt32 { UInt32(date.timeIntervalSince1970 + 2_082_844_800) }
    var alias = Data()
    alias.words(0, 2)
    alias.append(contentsOf: [0, 0, 11])
    alias.append(contentsOf: "Whisperless".utf8)
    alias.count = 38
    alias.words(epoch(birth), 0x482b_0005, 2)
    alias.append(UInt8(file.lastPathComponent.utf8.count))
    alias.append(contentsOf: file.lastPathComponent.utf8)
    alias.count = 114
    alias.words(inode.uint32Value, epoch(created), 0, 0, .max)
    alias.count = 150
    for (tag, path) in [(18, "/" + file.lastPathComponent), (19, "/Volumes/Whisperless")] {
        alias.words(UInt32(tag << 16 | path.utf8.count))
        alias.append(contentsOf: path.utf8)
        if alias.count % 2 != 0 { alias.append(0) }
    }
    alias.words(0xffff_0000)
    alias[4] = UInt8(alias.count >> 8)
    alias[5] = UInt8(truncatingIfNeeded: alias.count)
    return alias
}

// Fixed single-page Finder store. Format references are listed in docs/BUILD.md.
func layout() throws {
    func plist(_ dict: [String: Any]) throws -> Data {
        try PropertyListSerialization.data(fromPropertyList: dict, format: .binary, options: 0)
    }
    var store = Data()
    store.words(1, 0x4275_6431, 2048, 2048, 2048)  // Bud1 header
    store.count = 36
    store.words(2, 1, 6, 1, 4096)  // DSDB tree with six records
    store.count = 2052
    store.words(3, 0, 2048 + 11, 32 + 5, 4096 + 12)
    store.count = 2052 + 8 + 256 * 4
    store.words(1)
    store.append(4)
    store.append(contentsOf: "DSDB".utf8)
    store.words(1)
    for power in 0..<32 {
        if (6...10).contains(power) || (13...30).contains(power) {
            store.words(1, 1 << power)
        } else {
            store.words(0)
        }
    }
    store.count = 4100
    store.words(0, 6)
    store.record(
        ".", "bwspblob",
        try plist([
            "WindowBounds": "{{240, 155}, {640, 380}}", "ShowStatusBar": false, "ShowToolbar": false,
            "ShowSidebar": false, "ContainerShowSidebar": false, "ShowPathbar": false, "ShowTabView": false,
        ]))
    store.record(".", "icvltype", Data("icnv".utf8))
    store.record(
        ".", "icvpblob",
        try plist([
            "viewOptionsVersion": 1, "backgroundType": 2, "backgroundImageAlias": try backgroundAlias(),
            "arrangeBy": "none", "iconSize": 112.0, "textSize": 14.0, "labelOnBottom": true,
            "showIconPreview": true, "showItemInfo": false, "scrollPositionX": 0.0, "scrollPositionY": 0.0,
        ]))
    store.record(".", "vstltype", Data("icnv".utf8))
    for (name, x) in [("Applications", 474), ("Whisperless.app", 151)] {
        var position = Data()
        position.words(UInt32(x), 218, .max, 0xffff_0000)
        store.record(name, "Ilocblob", position)
    }
    guard store.count <= 8196 else { throw CocoaError(.fileWriteOutOfSpace) }
    store.count = 8196
    try store.write(to: volume.appendingPathComponent(".DS_Store"), options: .withoutOverwriting)
}

do {
    try paint()
    try layout()
} catch {
    fputs("Die Finder-Darstellung konnte nicht erstellt werden.\n", stderr)
    exit(1)
}
