// Render the repository card with the exact icon of the reviewed Mac build.
import AppKit

guard CommandLine.arguments.count == 3,
    let icon = NSImage(contentsOfFile: CommandLine.arguments[1])
else {
    FileHandle.standardError.write(Data("swift scripts/social-preview.swift Icon.icns Spokello.png\n".utf8))
    exit(64)
}

let image = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: 1280, pixelsHigh: 640, bitsPerSample: 8,
    samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
    bytesPerRow: 0, bitsPerPixel: 0)!
let canvas = NSGraphicsContext(bitmapImageRep: image)!
NSGraphicsContext.saveGraphicsState()
defer { NSGraphicsContext.restoreGraphicsState() }
NSGraphicsContext.current = canvas
canvas.imageInterpolation = .high

func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> NSColor {
    .init(srgbRed: r / 255, green: g / 255, blue: b / 255, alpha: a)
}

func line(_ text: String, y: CGFloat, size: CGFloat, weight: NSFont.Weight, spacing: CGFloat, color: NSColor) {
    let label = NSAttributedString(
        string: text,
        attributes: [
            .font: NSFont.systemFont(ofSize: size, weight: weight),
            .kern: spacing, .foregroundColor: color,
        ])
    label.draw(at: NSPoint(x: (1280 - label.size().width) / 2, y: y))
}

let bounds = NSRect(x: 0, y: 0, width: 1280, height: 640)
NSGradient(colors: [rgb(9, 8, 14), rgb(39, 36, 52)])!.draw(in: bounds, angle: 90)
let light = NSGradient(starting: rgb(195, 175, 249, 0.18), ending: rgb(195, 175, 249, 0))!
let wave = NSGradient(colors: [rgb(162, 153, 183), .white, rgb(193, 184, 216)])!
for side: CGFloat in [-1, 1] {
    let center = NSPoint(x: 640 + side * 345, y: 445)
    light.draw(fromCenter: center, radius: 0, toCenter: center, radius: 325, options: [])
    for step in 0...61 {
        let t = CGFloat(step) / 61
        let x = 640 + side * (122 + 488 * t)
        let envelope = pow(sin(.pi * t), 0.82)
        let sample = 0.76 + 0.13 * cos(13 * t) + 0.08 * sin(29 * t) + 0.05 * sin(51 * t)
        let height = 5 + 228 * envelope * sample
        let bar = NSRect(x: x - 2.8, y: 445 - height / 2, width: 5.6, height: height)
        canvas.cgContext.setAlpha(0.13 + 0.84 * envelope)
        wave.draw(in: NSBezierPath(roundedRect: bar, xRadius: 2.8, yRadius: 2.8), angle: 90)
    }
    canvas.cgContext.setAlpha(1)
}
icon.draw(in: NSRect(x: 518, y: 323, width: 244, height: 244))
line("Spokello", y: 185, size: 119, weight: .bold, spacing: -5.3, color: .white)
line("Dictate where you type.", y: 124, size: 48, weight: .medium, spacing: -1.5, color: rgb(225, 222, 241))
line(
    "macOS    ·    Windows    ·    Linux    ·    Android", y: 59, size: 29, weight: .medium, spacing: -0.3,
    color: rgb(184, 179, 205))
canvas.flushGraphics()
guard let png = image.representation(using: .png, properties: [:]), png.count < 1_000_000 else { exit(65) }
try png.write(to: URL(fileURLWithPath: CommandLine.arguments[2]), options: .withoutOverwriting)
