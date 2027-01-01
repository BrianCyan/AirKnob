import AppKit

enum Dial {
    // One 270° stroke and a short pointer, in an 18-point square.
    static func draw(_ volume: Int?, muted: Bool, ink: NSColor) {
        let center = NSPoint(x: 9, y: 8.5)
        let end = 225 - CGFloat(min(100, max(0, volume ?? 0))) * 2.7
        func stroke(_ path: NSBezierPath, opacity: CGFloat) {
            ink.withAlphaComponent(opacity).setStroke()
            path.lineCapStyle = .round
            path.lineWidth = 2.15
            path.stroke()
        }
        func arc(to angle: CGFloat, opacity: CGFloat) {
            let path = NSBezierPath()
            path.appendArc(withCenter: center, radius: 7.45, startAngle: 225, endAngle: angle, clockwise: true)
            stroke(path, opacity: opacity)
        }
        arc(to: -45, opacity: volume == nil ? 0.36 : 0.30)
        guard let volume else { return }
        let pointer = NSBezierPath()
        if muted {
            pointer.move(to: NSPoint(x: 3, y: 15))
            pointer.line(to: NSPoint(x: 15, y: 3))
        } else {
            if volume > 0 { arc(to: end, opacity: 1) }
            let radians = end * .pi / 180
            pointer.move(to: center)
            pointer.line(to: NSPoint(x: 9 + 3.8 * cos(radians), y: 8.5 + 3.8 * sin(radians)))
        }
        stroke(pointer, opacity: 1)
    }
}
