import AppKit
import Combine
import SwiftUI

/// The voice bars of the pill. They look like `Waveform`, but macOS moves them by itself: SayPill only says where they go, ten times a second.
/// SwiftUI would draw the pill again for every picture on the screen, for hours in a long dictation.
struct PillWave: View {
    let meter: LevelMeter
    var name = String(localized: "Listening")
    @Environment(\.layoutDirection) private var direction
    var body: some View {
        Layers(meter: meter, isFromRight: direction == .rightToLeft).frame(width: WaveLayers.size.width, height: WaveLayers.size.height)
            .allowsHitTesting(false).accessibilityElement(children: .ignore).accessibilityLabel(name)
    }
    private struct Layers: NSViewRepresentable {
        let meter: LevelMeter, isFromRight: Bool
        func makeNSView(context: Context) -> WaveLayers { let view = WaveLayers(); view.isFromRight = isFromRight; view.follow(meter); return view }
        func updateNSView(_ view: WaveLayers, context: Context) { view.isFromRight = isFromRight; view.follow(meter) }
    }
}

/// The three dots while SayPill writes. They go on even if the app is busy.
struct PillDots: View {
    var name = String(localized: "Writing…")
    var body: some View {
        Layers().frame(width: DotLayers.size.width, height: DotLayers.size.height)
            .allowsHitTesting(false).accessibilityElement(children: .ignore).accessibilityLabel(name)
    }
    private struct Layers: NSViewRepresentable {
        func makeNSView(context: Context) -> DotLayers { DotLayers() }
        func updateNSView(_ view: DotLayers, context: Context) {}
    }
}

/// White shapes that macOS animates. Clicks go to the pill.
class PillLayers: NSView {
    let shapes: [CALayer]
    init(frame: NSRect, count: Int) {
        shapes = (0..<count).map { _ in let one = CALayer(); one.backgroundColor = .white; return one }
        super.init(frame: frame)
        wantsLayer = true
        for one in shapes { layer?.addSublayer(one) }
    }
    required init?(coder: NSCoder) { fatalError("not from a file") }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

final class WaveLayers: PillLayers {
    static let count = 14, size = CGSize(width: 14 * 3 + 13 * 3, height: 19)
    var isFromRight = false
    private weak var meter: LevelMeter?
    private var changes: AnyCancellable?
    private var levels = [Float](repeating: 0, count: WaveLayers.count)

    init() { super.init(frame: CGRect(origin: .zero, size: Self.size), count: Self.count); for one in shapes { one.cornerRadius = 1.5 } }
    required init?(coder: NSCoder) { fatalError("not from a file") }

    func follow(_ meter: LevelMeter) {
        guard meter !== self.meter else { return show(levels, seconds: 0) }
        self.meter = meter
        show(meter.levels, seconds: 0)
        changes = meter.$levels.dropFirst().sink { [weak self] new in MainActor.assumeIsolated { self?.show(new, seconds: 0.08) } }
    }
    static func bar(_ i: Int, _ level: Float, isFromRight: Bool) -> CGRect {
        let height = 3 + 16 * CGFloat(level), place = isFromRight ? count - 1 - i : i
        return CGRect(x: CGFloat(place) * 6, y: (size.height - height) / 2, width: 3, height: height)
    }
    private func show(_ new: [Float], seconds: Double) {
        levels = new
        CATransaction.begin(); defer { CATransaction.commit() }
        if seconds > 0 { CATransaction.setAnimationDuration(seconds); CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .linear)) } else { CATransaction.setDisableActions(true) }
        for (i, one) in shapes.enumerated() where i < new.count {
            let bar = Self.bar(i, new[i], isFromRight: isFromRight)
            if one.frame != bar { one.frame = bar }
        }
    }
}

final class DotLayers: PillLayers {
    static let size = CGSize(width: 30, height: 6), period = 2 * Double.pi / 7
    init() {
        super.init(frame: CGRect(origin: .zero, size: Self.size), count: 3)
        CATransaction.begin(); CATransaction.setDisableActions(true); defer { CATransaction.commit() }
        for (i, one) in shapes.enumerated() { one.frame = CGRect(x: CGFloat(i) * 12, y: 0, width: 6, height: 6); one.cornerRadius = 3; one.opacity = Float(Self.strength(i, at: Date().timeIntervalSinceReferenceDate)) }
    }
    required init?(coder: NSCoder) { fatalError("not from a file") }
    static func strength(_ i: Int, at time: Double) -> Double { 0.35 + 0.65 * max(0, sin(time * 7 - Double(i) * 0.9)) }

    /// macOS drops animations of layers that are in no window.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil else { return }
        let now = Date().timeIntervalSinceReferenceDate, steps = 48
        for (i, one) in shapes.enumerated() {
            let move = CAKeyframeAnimation(keyPath: "opacity")
            move.values = (0...steps).map { Self.strength(i, at: now + Self.period * Double($0) / Double(steps)) }
            move.duration = Self.period; move.repeatCount = .infinity; move.isRemovedOnCompletion = false
            one.add(move, forKey: "wave")
        }
    }
}
