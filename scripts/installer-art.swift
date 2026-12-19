// Shared by the Finder background and the small, standalone installer.
import AppKit

enum InstallerArt {
    static let size = NSSize(width: 640, height: 380)
    static let source = NSPoint(x: 151, y: 162)
    static let destination = NSPoint(x: 474, y: 162)
    static let instruction = "Ziehe Whisperless in den Ordner „Programme“."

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
        let stops = light ? [0xF7F9FC, 0xECF4FF, 0xFBFCFF] : [0x0E111B, 0x121B30, 0x101521]
        NSGradient(colors: stops.map { color($0) })!.draw(in: bounds, angle: 92)
        for (point, tint, radius) in [(source, 0x2861DF, 218.0), (destination, 0x2882F6, 220.0)] {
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
            color(light ? 0x2665BD : 0x72B6FF, 0.05 + 0.1 * t).setStroke()
            path.stroke()
        }
        text("Whisperless", y: 286, size: 33, weight: .semibold, ink: light ? 0x132A4F : 0xF6F9FF)
    }

    static func signal(time: Double, dragging: Bool, hover: Bool, light: Bool = false) {
        let y = source.y
        let phase = time * Double.pi * 2
        let pointer = (time / 3.2 + 0.45).truncatingRemainder(dividingBy: 1) * 1.5 - 0.25
        let bars = NSBezierPath()
        for i in 0..<23 {
            let t = Double(i) / 22
            let envelope = pow(sin(t * .pi), 0.85)
            let syllable = 0.57 + 0.25 * cos(14 * t - 0.625 * phase) + 0.18 * sin(32 * t - phase)
            let peak = exp(-50 * pow(t - pointer, 2))
            let h = 4 + envelope * (syllable * (dragging ? 78 : 56) + 22 * peak)
            let x = 218 + Double(i) * 7
            bars.appendRoundedRect(NSRect(x: x, y: y - h / 2, width: 4, height: h), xRadius: 2, yRadius: 2)
        }
        let cg = NSGraphicsContext.current!.cgContext
        cg.saveGState()
        cg.setShadow(offset: .zero, blur: dragging ? 12 : 8, color: color(0x378FFF, light ? 0.2 : 0.9).cgColor)
        color(0x478BE0).setFill()
        bars.fill()
        cg.restoreGState()
        cg.saveGState()
        bars.addClip()
        let colors = light ? [0x3984E3, 0x1849AA, 0x287AD8] : [0x518FF3, 0xBDEEFF, 0x659DF8]
        NSGradient(colors: colors.map { color($0) })!
            .draw(in: bars.bounds, angle: 0)
        cg.restoreGState()

        let arrow = NSBezierPath()
        arrow.lineCapStyle = .round
        arrow.lineJoinStyle = .round
        arrow.lineWidth = 3.5
        let end = 399.0 + (dragging ? 4 : 0) + 1.5 * sin(phase * 0.625)
        arrow.move(to: NSPoint(x: end - 11, y: y + 11))
        arrow.line(to: NSPoint(x: end, y: y))
        arrow.line(to: NSPoint(x: end - 11, y: y - 11))
        color(light ? 0x275BB1 : (hover ? 0xFFFFFF : 0xA9D6FF)).setStroke()
        arrow.stroke()
    }
}
