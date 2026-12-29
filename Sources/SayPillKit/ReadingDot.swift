import AppKit

/// The dot that becomes the line. When reading starts, it glows at the mouse until the voice is ready, then it flies to the first word.
/// When someone skips, the line pulls together into it, and it leaps to the new place as soon as the voice is ready there.
@MainActor final class ReadingDot {
    nonisolated static let radius: CGFloat = 5, circle: CGFloat = 24, ringSeconds = 0.9, gatherSeconds = 0.22, flySeconds = 0.42, leapSeconds = 0.55, landSeconds = 0.4, fadeSeconds = 0.25
    /// If the new place isn't in sight yet, for example because the page still scrolls, it waits that long for it.
    nonisolated static let patience = 1.0
    enum Phase { case waiting, flying, landed, fading }
    private(set) var phase = Phase.waiting

    nonisolated static func ease(_ x: Double) -> CGFloat { let x = min(max(x, 0), 1); return x * x * (3 - 2 * x) }
    nonisolated static func out(_ x: Double) -> CGFloat { let x = min(max(x, 0), 1); return 1 - (1 - x) * (1 - x) }
    /// Pops up a little too big.
    nonisolated static func pop(_ t: Double) -> CGFloat { t < 0.18 ? 1.2 * sin(max(t, 0) / 0.18 * .pi / 2) : 1 + 0.2 * exp(-(t - 0.18) * 9) }
    /// On its way, 0 to 1. At the start it flies over the text in a curve, in a leap it curves to the side it skips to. `y` counts from the top.
    nonisolated static func place(_ k: CGFloat, from a: CGPoint, to b: CGPoint, leap side: CGFloat?) -> CGPoint {
        let bow = sin(.pi * k), far = hypot(b.x - a.x, b.y - a.y), line = CGPoint(x: a.x + (b.x - a.x) * k, y: a.y + (b.y - a.y) * k)
        guard let side else { return CGPoint(x: line.x, y: line.y - min(30, 8 + far * 0.35) * bow) }
        return CGPoint(x: line.x + side * min(40, 12 + far * 0.3) * bow, y: line.y - 8 * bow)
    }

    /// From the top left: in the window at the start, on the page in a leap, because the page may move meanwhile.
    private let origin: CGPoint, side: CGFloat?, reduceMotion: Bool, gather: Double
    /// The line it is made of: how long, and in which direction the text runs.
    private let length: CGFloat, way: CGFloat
    private let clock: () -> Double, began: Double
    private let ring = CAShapeLayer(), halo = CALayer(), dot = CALayer(), tail = CAGradientLayer(), ghosts = (0..<13).map { _ in CALayer() }
    private var asked: Double?, since = 0.0, offset: CGFloat, from = CGPoint.zero, to = CGPoint.zero
    /// Where it is in the window now.
    private(set) var place: CGPoint
    var isLeap: Bool { side != nil }
    /// As long as this is true, the line isn't there.
    var isHolding: Bool { phase == .waiting || phase == .flying }

    /// At the mouse, when reading starts.
    init(at point: CGPoint, in root: CALayer, reduceMotion: Bool, clock: @escaping () -> Double = { ProcessInfo.processInfo.systemUptime }) {
        origin = point; place = point; side = nil; self.reduceMotion = reduceMotion; gather = 0; length = 0; way = 1; offset = 0; self.clock = clock; began = clock()
        build(in: root)
    }
    /// From the head of the line, when someone skips. `length` 0: it was on its way already and changes its direction.
    init(leapFrom point: CGPoint, back: Bool, length: CGFloat, way: CGFloat, offset: CGFloat, in root: CALayer, clock: @escaping () -> Double = { ProcessInfo.processInfo.systemUptime }) {
        origin = CGPoint(x: point.x, y: point.y + offset); place = point; side = back ? -1 : 1; reduceMotion = false; gather = length > 0 ? Self.gatherSeconds : 0
        self.length = length; self.way = way; self.offset = offset; self.clock = clock; began = clock()
        build(in: root)
    }
    private func build(in root: CALayer) {
        ring.fillColor = nil; ring.strokeColor = ReadingLine.color.cgColor
        for layer in [halo, dot] + ghosts { layer.backgroundColor = ReadingLine.color.cgColor }
        tail.colors = [ReadingLine.color.withAlphaComponent(0).cgColor, ReadingLine.color.cgColor]
        tail.startPoint = CGPoint(x: way > 0 ? 0 : 1, y: 0.5); tail.endPoint = CGPoint(x: way > 0 ? 1 : 0, y: 0.5); tail.cornerRadius = ReadingLine.height / 2
        for layer in all { layer.opacity = 0; root.addSublayer(layer) }
    }
    private var all: [CALayer] { [ring, halo, tail] + ghosts.reversed() + [dot] }
    func remove() { for layer in all { layer.removeFromSuperlayer() } }

    /// The voice is ready. It goes as soon as it knows where to.
    func land() { asked = asked ?? clock() }
    /// Someone skips again while it is still at the old place. False if it has left already.
    func stay() -> Bool { guard phase == .waiting, isLeap else { return false }; asked = nil; return true }

    /// `offset` is where the page is, nil if nobody knows. `target` is where the line begins in the window, nil if that can't be seen. False when it's over.
    func draw(in size: CGSize, offset new: CGFloat?, target: CGPoint?) -> Bool {
        let now = clock(), t = now - began
        if let new { offset = new }
        if let target { to = target }
        if phase == .waiting, let asked, t >= gather {
            if reduceMotion || target == nil && now - max(asked, began + gather) > Self.patience { phase = .fading; since = now } else if target != nil {
                phase = .flying; since = now
                from = CGPoint(x: place.x, y: min(max(place.y, -20), size.height + 20))  // the page may have moved far away
            }
        }
        if phase == .flying, now - since >= (isLeap ? Self.leapSeconds : Self.flySeconds) { phase = .landed; since = now }
        if phase == .landed && now - since >= Self.landSeconds || phase == .fading && now - since >= Self.fadeSeconds { remove(); return false }

        for layer in all { layer.opacity = 0 }
        let d = now - since
        switch phase {
        case .waiting, .fading:
            place = isLeap ? CGPoint(x: origin.x, y: origin.y - offset) : origin
            let strength = phase == .fading ? 1 - Self.ease(d / Self.fadeSeconds) : 1
            if reduceMotion { circle(dot, place, Self.radius, 0.95 * strength * min(t / 0.15, 1), size); return true }
            if t < gather {
                let g = Self.out(t / gather), long = length * (1 - g), height = ReadingLine.height
                tail.frame = CGRect(x: way > 0 ? place.x - long : place.x, y: size.height - place.y - height / 2, width: long, height: height); tail.opacity = 1
                circle(dot, place, height / 2 + (Self.radius - height / 2) * g, 0.95, size)
                return true
            }
            let scale = isLeap ? 1 : Self.pop(t), breath = 0.5 - 0.5 * cos((t - gather) * 5), glow = isLeap ? Self.ease((t - gather) / 0.15) : 1
            circle(halo, place, (Self.radius + 4 + 2.6 * breath) * scale, (0.15 + 0.1 * breath) * glow * strength, size)
            circle(dot, place, Self.radius * scale, 0.95 * strength, size)
        case .flying:
            let k = Self.ease(d / (isLeap ? Self.leapSeconds : Self.flySeconds)), big = Self.radius - 3 * k
            func at(_ k: CGFloat) -> CGPoint { var p = Self.place(max(k, 0), from: from, to: to, leap: side); p.x = min(max(p.x, 6), max(size.width - 6, 6)); return p }
            place = at(k)
            for (i, ghost) in ghosts.enumerated() { circle(ghost, at(k - CGFloat(i + 1) * 0.028), big * (1 - CGFloat(i + 1) / 15), 0.26, size) }
            circle(dot, place, big, 0.95, size)
        case .landed:
            place = to
            let k = d / Self.landSeconds
            hoop(to, 3 + 9 * Self.out(k), 0.8 * (1 - k), 2, size)
        }
        if !isLeap, t < Self.ringSeconds, phase != .landed {
            let k = t / Self.ringSeconds
            hoop(origin, 6 + (Self.circle - 6) * (1 - pow(1 - k, 2.5)), pow(1 - k, 0.8) * (phase == .flying ? 1 - Self.ease(d / Self.flySeconds) : 1), 2.5, size)
        }
        return true
    }
    private func circle(_ layer: CALayer, _ p: CGPoint, _ r: CGFloat, _ strength: CGFloat, _ size: CGSize) {
        layer.frame = CGRect(x: p.x - r, y: size.height - p.y - r, width: 2 * r, height: 2 * r); layer.cornerRadius = r; layer.opacity = Float(strength)
    }
    private func hoop(_ p: CGPoint, _ r: CGFloat, _ strength: CGFloat, _ width: CGFloat, _ size: CGSize) {
        ring.path = CGPath(ellipseIn: CGRect(x: p.x - r, y: size.height - p.y - r, width: 2 * r, height: 2 * r), transform: nil); ring.lineWidth = width; ring.opacity = Float(strength)
    }
}
