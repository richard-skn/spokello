// Finder layout for Whisperless. Writes only to the disposable, mounted HFS+ image.
import AppKit

guard CommandLine.arguments.count == 2 else { exit(2) }
let volume = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
guard let properties = try? volume.resourceValues(forKeys: [.isVolumeKey, .volumeNameKey]),
    properties.isVolume == true, properties.volumeName == "Whisperless Setup"
else {
    fputs("Das eingehängte Whisperless-Image fehlt.\n", stderr)
    exit(2)
}
let file = volume.appendingPathComponent(".background.tiff")
// Finder can reserve space for always-visible tabs and path/status bars.
let size = NSSize(width: 640, height: 494)

func paint() throws {
    guard
        let image = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 1280, pixelsHigh: Int(size.height) * 2,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0), let context = NSGraphicsContext(bitmapImageRep: image)
    else { throw CocoaError(.fileWriteUnknown) }
    NSGraphicsContext.current = context
    context.cgContext.scaleBy(x: 2, y: 2)
    context.cgContext.translateBy(x: 0, y: size.height - InstallerArt.size.height)
    InstallerArt.backdrop(extendBelow: size.height - InstallerArt.size.height, light: true)
    InstallerArt.text(InstallerArt.instruction, y: 256, size: 16, weight: .regular, ink: 0x374F74)
    InstallerArt.signal(time: 0.25, dragging: false, hover: false, light: true)
    NSGraphicsContext.current = nil
    image.size = size
    guard let bytes = image.tiffRepresentation(using: .lzw, factor: 1) else { throw CocoaError(.fileWriteUnknown) }
    try bytes.write(to: file, options: .withoutOverwriting)
}

extension Data {
    mutating func integer<T: FixedWidthInteger>(_ value: T) {
        Swift.withUnsafeBytes(of: value.bigEndian) { append(contentsOf: $0) }
    }
    mutating func words(_ values: UInt32...) {
        for value in values { integer(value) }
    }
    mutating func aliasField(_ tag: UInt16, _ payload: Data) {
        integer(tag)
        integer(UInt16(payload.count))
        append(payload)
        if payload.count % 2 != 0 { append(0) }
    }
    mutating func record(_ name: String, _ key: String, _ data: Data) {
        words(UInt32(name.utf16.count))
        append(name.data(using: .utf16BigEndian)!)
        append(contentsOf: key.utf8)
        if key.hasSuffix("blob") { words(UInt32(data.count)) }
        append(data)
    }
}

// Match mac_alias's version-2 record for a file at the root of the HFS+ image.
// Only the final mount name belongs in the alias, never the host's temporary path.
func backgroundAlias() throws -> Data {
    let attrs = try FileManager.default.attributesOfItem(atPath: file.path)
    guard let inode = attrs[.systemFileNumber] as? NSNumber, let created = attrs[.creationDate] as? Date,
        let birth = try volume.resourceValues(forKeys: [.volumeCreationDateKey]).volumeCreationDate
    else { throw CocoaError(.fileReadUnknown) }
    let volumeName = properties.volumeName!
    let filename = file.lastPathComponent
    func epoch(_ date: Date) -> TimeInterval { date.timeIntervalSince1970 + 2_082_844_800 }
    var alias = Data()
    alias.words(0, 2)
    alias.append(contentsOf: [0, 0, UInt8(volumeName.utf8.count)])
    alias.append(contentsOf: volumeName.utf8)
    alias.count = 38
    alias.words(UInt32(epoch(birth)), 0x482b_0000, 2)  // H+, local disk, root CNID
    alias.append(UInt8(filename.utf8.count))
    alias.append(contentsOf: filename.utf8)
    alias.count = 114
    alias.words(inode.uint32Value, UInt32(epoch(created)), 0, 0, .max)
    alias.count = 150
    alias.aliasField(0, Data(volumeName.utf8))
    for (tag, date) in [(16, birth), (17, created)] {
        var timestamp = Data()
        timestamp.integer(UInt64(epoch(date) * 65536))
        alias.aliasField(UInt16(tag), timestamp)
    }
    alias.aliasField(2, Data("\(volumeName):\(filename)".utf8))
    for (tag, name) in [(14, filename), (15, volumeName)] {
        var unicode = Data()
        unicode.integer(UInt16(name.utf16.count))
        unicode.append(name.data(using: .utf16BigEndian)!)
        alias.aliasField(UInt16(tag), unicode)
    }
    alias.aliasField(18, Data("/\(filename)".utf8))
    alias.aliasField(19, Data("/Volumes/\(volumeName)".utf8))
    alias.words(0xffff_0000)
    alias[4] = UInt8(alias.count >> 8)
    alias[5] = UInt8(truncatingIfNeeded: alias.count)
    return alias
}

// Mirror ds_store's single-leaf allocator and dmgbuild's icon-view records.
// Buddy offsets start after the four-byte version. The 4 KiB page occupies
// an 8 KiB allocation in ds_store, with no internal levels above the leaf.
func layout() throws {
    func plist(_ dict: [String: Any]) throws -> Data {
        try PropertyListSerialization.data(fromPropertyList: dict, format: .binary, options: 0)
    }
    var store = Data()
    store.words(1, 0x4275_6431, 2048, 2048, 2048)  // Bud1 header
    store.words(0x100c, 0x87, 0x200b, 0)  // Bud1 reserved header
    store.words(2, 0, 6, 1, 4096)  // DSDB tree with six records
    store.count = 2052
    store.words(3, 0, 2048 + 11, 32 + 5, 8192 + 13)
    store.count = 2052 + 8 + 256 * 4
    store.words(1)
    store.append(4)
    store.append(contentsOf: "DSDB".utf8)
    store.words(1)
    for power in 0..<32 {
        if (6...10).contains(power) || power == 12 || (14...30).contains(power) {
            store.words(1, 1 << power)
        } else {
            store.words(0)
        }
    }
    let leaf = 8192 + 4
    store.count = leaf
    store.words(0, 6)
    store.record(
        ".", "bwspblob",
        try plist([
            "WindowBounds": "{{240, 155}, {640, 494}}", "ShowStatusBar": false, "ShowToolbar": false,
            "ShowSidebar": false, "ContainerShowSidebar": false, "ShowPathbar": false, "ShowTabView": false,
            "PreviewPaneVisibility": false, "SidebarWidth": 180,
        ]))
    store.record(".", "icvltype", Data("icnv".utf8))
    store.record(
        ".", "icvpblob",
        try plist([
            "viewOptionsVersion": 1, "backgroundType": 2, "backgroundImageAlias": try backgroundAlias(),
            "backgroundColorRed": 1.0, "backgroundColorGreen": 1.0, "backgroundColorBlue": 1.0,
            "gridOffsetX": 0.0, "gridOffsetY": 0.0, "gridSpacing": 100.0,
            "arrangeBy": "none", "iconSize": 112.0, "textSize": 14.0, "labelOnBottom": true,
            "showIconPreview": true, "showItemInfo": false, "scrollPositionX": 0.0, "scrollPositionY": 0.0,
        ]))
    store.record(".", "vSrnlong", Data([0, 0, 0, 1]))
    for (name, x) in [("Applications", 474), ("Whisperless.app", 151)] {
        var position = Data()
        position.words(UInt32(x), 218, .max, 0xffff_0000)
        store.record(name, "Ilocblob", position)
    }
    guard store.count <= leaf + 4096 else { throw CocoaError(.fileWriteOutOfSpace) }
    store.count = leaf + 8192
    try store.write(to: volume.appendingPathComponent(".DS_Store"), options: .withoutOverwriting)
}

do {
    try paint()
    try layout()
} catch {
    fputs("Die Finder-Darstellung konnte nicht erstellt werden.\n", stderr)
    exit(1)
}
