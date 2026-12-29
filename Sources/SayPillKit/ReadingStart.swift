import AppKit

/// Shows at once where SayPill is going to read. A circle grows and fades, and a dot pulses until the voice is ready. Then the dot becomes the line.
@MainActor final class ReadingStart {
    nonisolated static let radius: CGFloat = 9, circle: CGFloat = 32, ringSeconds = 0.9, landSeconds = 0.35
    struct Look: Equatable { var ring: CGFloat = 0, ringStrength: CGFloat = 0, dot: CGFloat = 1, strength: CGFloat = 1 }
    /// `t` seconds after the keys were pressed. The sizes are parts of the full ones.
    nonisolated static func look(_ t: Double, reduceMotion: Bool = false) -> Look {
        let t = max(t, 0)
        if reduceMotion { return Look(strength: min(t / 0.15, 1)) }
        let r = min(t / ringSeconds, 1), grown = 1 - pow(1 - r, 2.5)
        // Pops up a little too big, then breathes.
        let dot = t < 0.18 ? 1.2 * sin(t / 0.18 * .pi / 2) : 1 + 0.2 * cos((t - 0.18) / 0.85 * 2 * .pi)
        return Look(ring: grown, ringStrength: pow(1 - r, 0.8), dot: dot, strength: min(t / 0.08, 1))
    }
    /// How far the dot is on its way to the line, 0 to 1. It starts and ends softly.
    nonisolated static func way(_ t: Double) -> CGFloat { let x = min(max(t / landSeconds, 0), 1); return x * x * (3 - 2 * x) }

    /// In the window, from its top left.
    private let point: CGPoint, reduceMotion: Bool
    private let ring = CAShapeLayer(), dot = CALayer(), began = Date()
    /// Since when it goes to the line, or fades out where it is.
    private var landing: Date?
    var isLanding: Bool { landing != nil }

    init(at point: CGPoint, in root: CALayer, reduceMotion: Bool) {
        self.point = point; self.reduceMotion = reduceMotion
        ring.fillColor = nil; ring.strokeColor = ReadingLine.color.cgColor; ring.lineWidth = 3; ring.opacity = 0
        dot.backgroundColor = ReadingLine.color.withAlphaComponent(0.9).cgColor; dot.opacity = 0
        root.addSublayer(ring); root.addSublayer(dot)
    }
    func land() { landing = landing ?? Date() }
    func remove() { ring.removeFromSuperlayer(); dot.removeFromSuperlayer() }
    /// `target` is where the line begins in the same window, nil if that can't be seen. False when it's over.
    func draw(height: CGFloat, target: CGPoint?) -> Bool {
        let now = Date(), t = now.timeIntervalSince(began), look = Self.look(t, reduceMotion: reduceMotion), way = landing.map { Self.way(now.timeIntervalSince($0)) } ?? 0
        guard way < 1 else { remove(); return false }
        let r = Self.radius + (Self.circle - Self.radius) * look.ring
        ring.path = CGPath(ellipseIn: CGRect(x: point.x - r, y: height - point.y - r, width: 2 * r, height: 2 * r), transform: nil)
        ring.opacity = Float(look.ringStrength * (1 - way))
        var place = point, size = Self.radius * look.dot
        if let target, !reduceMotion {
            place.x += (target.x - point.x) * way; place.y += (target.y - point.y) * way
            size += (ReadingLine.height / 2 - size) * way
            dot.opacity = Float(look.strength)
        } else { dot.opacity = Float(look.strength * (1 - way)) }
        dot.frame = CGRect(x: place.x - size, y: height - place.y - size, width: 2 * size, height: 2 * size); dot.cornerRadius = size
        return true
    }
}
