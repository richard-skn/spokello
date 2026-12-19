// Shared by the Finder background and the small, standalone installer.
import AppKit

enum InstallerArt {
    static let size = NSSize(width: 640, height: 380)
    static let source = NSPoint(x: 151, y: 162)
    static let destination = NSPoint(x: 474, y: 162)
    static let instruction = "Ziehe Whisperless in den Ordner „Programme“."
    static let cycle = 3.2
    static let signalBounds = NSRect(x: 201, y: 91, width: 216, height: 142)

    static func color(_ hex: Int, _ alpha: CGFloat = 1) -> NSColor {
        NSColor(
            srgbRed: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: alpha)
    }

    static func text(
        _ text: String, x: CGFloat = 320, y: CGFloat, size: CGFloat,
        weight: NSFont.Weight, ink: Int
    ) {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color(ink),
        ]
        let width = text.size(withAttributes: attributes).width
        text.draw(at: NSPoint(x: round(x - width * 0.5), y: y), withAttributes: attributes)
    }

    static func backdrop(extendBelow: CGFloat = 0, light: Bool = false) {
        let bounds = NSRect(x: 0, y: -extendBelow, width: size.width, height: size.height + extendBelow)
        let stops = light ? [0xF9F7FD, 0xF1EDFB, 0xFEFDFF] : [0x101013, 0x1D1929, 0x141318]
        NSGradient(colors: stops.map { color($0) })!.draw(in: bounds, angle: 92)
        for (point, tint, radius) in [(source, 0x825CD8, 221.0), (destination, 0x9061C4, 225.0)] {
            NSGradient(starting: color(tint, light ? 0.11 : 0.21), ending: color(tint, 0))!
                .draw(fromCenter: point, radius: 0, toCenter: point, radius: radius, options: [])
        }
        // Thin, tapering echoes continue the signal behind the two icons.
        for i in 0..<35 {
            let t = CGFloat(i) / 34
            let path = NSBezierPath()
            path.lineWidth = 0.65
            for x in stride(from: 0, through: 640, by: 2) {
                let f = CGFloat(x) / 640
                let amplitude = pow(abs(2 * f - 1), 2) * 84
                let y = source.y + amplitude * sin(13 * f + 2.2 * t - 1.3) * (0.22 + 0.78 * t)
                let point = NSPoint(x: CGFloat(x), y: y)
                if x == 0 { path.move(to: point) } else { path.line(to: point) }
            }
            color(light ? 0x7858B1 : 0xB59AF5, 0.04 + 0.09 * t).setStroke()
            path.stroke()
        }
        text("Whisperless", y: 286, size: 33, weight: .semibold, ink: light ? 0x261E36 : 0xFBFAFD)
    }

    static func signal(time: Double, dragging: Bool, hover: Bool) {
        let y = source.y
        let step = (time / cycle).truncatingRemainder(dividingBy: 1)
        let phase = step * Double.pi * 2
        let pointer = (step + 0.45).truncatingRemainder(dividingBy: 1) * 1.6 - 0.3
        let bars = NSBezierPath()
        for i in 0..<23 {
            let t = Double(i) / 22
            let envelope = pow(sin(t * .pi), 0.85)
            let syllable = 0.54 + 0.27 * cos(14 * t - 2 * phase) + 0.19 * sin(32 * t - 3 * phase)
            let peak = exp(-62 * pow(t - pointer, 2))
            let h = 4 + envelope * (syllable * (dragging ? 81 : 61) + 22 * peak)
            let x = 218 + Double(i) * 7
            bars.appendRoundedRect(NSRect(x: x, y: y - h / 2, width: 4, height: h), xRadius: 2, yRadius: 2)
        }
        let cg = NSGraphicsContext.current!.cgContext
        cg.saveGState()
        cg.setShadow(offset: .zero, blur: dragging ? 12 : 8, color: color(0x9167ED, dragging ? 0.95 : 0.76).cgColor)
        color(0xAD91FA).setFill()
        bars.fill()
        cg.restoreGState()
        cg.saveGState()
        bars.addClip()
        let peakX = bars.bounds.minX + pointer * bars.bounds.width
        let colors = [0xA380F7, 0xE8DCFF, 0xA380F7]
        NSGradient(colors: colors.map { color($0) })!
            .draw(
                from: NSPoint(x: peakX - 55, y: y), to: NSPoint(x: peakX + 55, y: y),
                options: [.drawsBeforeStartingLocation, .drawsAfterEndingLocation])
        cg.restoreGState()

        let arrow = NSBezierPath()
        arrow.lineCapStyle = .round
        arrow.lineJoinStyle = .round
        arrow.lineWidth = 3.5
        let end = 399.0 + (dragging ? 4 : 0) + 1.5 * sin(phase * 2)
        arrow.move(to: NSPoint(x: end - 11, y: y + 11))
        arrow.line(to: NSPoint(x: end, y: y))
        arrow.line(to: NSPoint(x: end - 11, y: y - 11))
        color(hover ? 0xFFFFFF : 0xC7B4FF).setStroke()
        arrow.stroke()
    }
}
