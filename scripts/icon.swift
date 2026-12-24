// App icon built from vector paths, using only AppKit and the system icon compiler.
import AppKit

let fm = FileManager.default
let developer = CommandLine.arguments.count == 3 && CommandLine.arguments.last == "--dev"
guard CommandLine.arguments.count == 2 || developer else { exit(64) }
let output = URL(fileURLWithPath: CommandLine.arguments[1]).standardizedFileURL
let folder = fm.temporaryDirectory.appendingPathComponent("Spokello-\(UUID().uuidString).iconset")
try fm.createDirectory(at: folder, withIntermediateDirectories: false)
defer { try? fm.removeItem(at: folder) }

func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> NSColor {
    .init(srgbRed: r / 255, green: g / 255, blue: b / 255, alpha: a)
}

func render(size: Int) throws -> Data {
    let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0,
        bitsPerPixel: 0)!
    let canvas = NSGraphicsContext(bitmapImageRep: bitmap)!
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current = canvas
    let cg = canvas.cgContext
    let ratio = CGFloat(size) / 1024
    cg.scaleBy(x: ratio, y: ratio)
    cg.setAllowsAntialiasing(true)
    let tile = NSBezierPath()
    tile.move(to: NSPoint(x: 404, y: 100))
    tile.line(to: NSPoint(x: 620, y: 100))
    tile.curve(
        to: NSPoint(x: 878, y: 146), controlPoint1: NSPoint(x: 784, y: 100), controlPoint2: NSPoint(x: 835, y: 104))
    tile.curve(
        to: NSPoint(x: 924, y: 404), controlPoint1: NSPoint(x: 920, y: 189), controlPoint2: NSPoint(x: 924, y: 240))
    tile.line(to: NSPoint(x: 924, y: 620))
    tile.curve(
        to: NSPoint(x: 878, y: 878), controlPoint1: NSPoint(x: 924, y: 784), controlPoint2: NSPoint(x: 920, y: 835))
    tile.curve(
        to: NSPoint(x: 620, y: 924), controlPoint1: NSPoint(x: 835, y: 920), controlPoint2: NSPoint(x: 784, y: 924))
    tile.line(to: NSPoint(x: 404, y: 924))
    tile.curve(
        to: NSPoint(x: 146, y: 878), controlPoint1: NSPoint(x: 240, y: 924), controlPoint2: NSPoint(x: 189, y: 920))
    tile.curve(
        to: NSPoint(x: 100, y: 620), controlPoint1: NSPoint(x: 104, y: 835), controlPoint2: NSPoint(x: 100, y: 784))
    tile.line(to: NSPoint(x: 100, y: 404))
    tile.curve(
        to: NSPoint(x: 146, y: 146), controlPoint1: NSPoint(x: 100, y: 240), controlPoint2: NSPoint(x: 104, y: 189))
    tile.curve(
        to: NSPoint(x: 404, y: 100), controlPoint1: NSPoint(x: 189, y: 104), controlPoint2: NSPoint(x: 240, y: 100))
    tile.close()
    cg.saveGState()
    cg.setShadow(offset: .init(width: 0, height: -16), blur: 22, color: rgb(8, 7, 12, 0.26).cgColor)
    rgb(15, 13, 25).setFill()
    tile.fill()
    cg.restoreGState()
    cg.saveGState()
    tile.addClip()
    let colors =
        developer
        ? [rgb(55, 32, 113), rgb(101, 70, 172), rgb(154, 126, 232)]
        : [rgb(15, 13, 25), rgb(34, 30, 49), rgb(73, 64, 89)]
    NSGradient(colors: colors)!.draw(in: tile.bounds, angle: 70)
    NSGradient(starting: rgb(156, 153, 169, 0.35), ending: rgb(146, 143, 160, 0))!
        .draw(
            fromCenter: NSPoint(x: 242, y: 960), radius: 0, toCenter: NSPoint(x: 242, y: 960), radius: 710,
            options: [])
    if size >= 64 {
        NSGradient(starting: rgb(255, 255, 255, 0.18), ending: rgb(255, 255, 255, 0))!
            .draw(from: NSPoint(x: 560, y: 923), to: NSPoint(x: 560, y: 837), options: [])
        rgb(255, 255, 255, 0.27).setStroke()
        tile.lineWidth = 8
        tile.stroke()
    }
    let heights: [CGFloat] = size <= 32 ? [136, 420, 210, 420, 136] : [108, 236, 448, 202, 448, 236, 108]
    let spacing: CGFloat = size <= 32 ? 116 : 86
    let width: CGFloat = size <= 32 ? 70 : 56
    for (i, height) in heights.enumerated() {
        let x = 512 + CGFloat(i - heights.count / 2) * spacing
        let bar = NSBezierPath(
            roundedRect: NSRect(x: x - width / 2, y: 512 - height / 2, width: width, height: height),
            xRadius: width / 2, yRadius: width / 2)
        cg.saveGState()
        cg.setShadow(offset: .init(width: 0, height: -9), blur: 14, color: rgb(1, 1, 5, 0.32).cgColor)
        (abs(i - heights.count / 2) == 1 ? rgb(229, 219, 255) : NSColor.white).setFill()
        bar.fill()
        cg.restoreGState()
    }
    cg.restoreGState()
    canvas.flushGraphics()
    return bitmap.representation(using: .png, properties: [:])!
}

for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let suffix = scale == 2 ? "@2x" : ""
        let path = folder.appendingPathComponent("icon_\(points)x\(points)\(suffix).png")
        try render(size: points * scale).write(to: path)
    }
}
let tool = Process()
tool.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
tool.arguments = ["-c", "icns", "-o", output.path, folder.path]
try tool.run()
tool.waitUntilExit()
if tool.terminationStatus != 0 { exit(tool.terminationStatus) }
