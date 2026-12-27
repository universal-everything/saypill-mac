import SwiftUI

/// The arrow keys have just jumped back or ahead in the text that is being read.
struct Jump: Equatable { var isBack: Bool, at = Date() }

/// Shows that next to the pill for a moment, on the side it goes to: three arrows, one after the other, like the waveform.
struct JumpBubble: View {
    let jump: Jump
    /// Two thirds as high as the pill.
    static let size = CGSize(width: 36, height: 25.5), gap: CGFloat = 4
    /// How long it stays after the last key.
    static let seconds = 0.8
    /// On both sides, so that the pill stays in the middle of its window.
    static let room = 2 * (size.width + gap)
    @Environment(\.accessibilityReduceMotion) private var calm

    var body: some View {
        TimelineView(.animation(paused: calm)) { now in arrows(calm ? 1 : now.date.timeIntervalSince(jump.at)) }
            .offset(x: jump.isBack ? -1.5 : 1.5)  // arrows look too far back when they are exactly in the middle
            .frame(width: Self.size.width, height: Self.size.height)
            .background(Capsule().fill(.black.opacity(0.92))).overlay(Capsule().strokeBorder(.white.opacity(0.22), lineWidth: 1))
            .allowsHitTesting(false).accessibilityHidden(true)
    }
    private func arrows(_ t: Double) -> some View {
        HStack(spacing: 1) {
            ForEach(0..<3, id: \.self) { i in
                let since = t - 0.03 - Double(jump.isBack ? 2 - i : i) * 0.11, come = min(max(since / 0.12, 0), 1), swing = sin(min(max(since / 0.32, 0), 1) * .pi)
                Arrow(isBack: jump.isBack).stroke(.white, style: StrokeStyle(lineWidth: 2.3, lineCap: .round, lineJoin: .round))
                    .frame(width: 5, height: 10).scaleEffect(y: 0.75 + 0.25 * come + 0.22 * swing).opacity(come)
            }
        }
    }
    private struct Arrow: Shape {
        let isBack: Bool
        func path(in r: CGRect) -> Path {
            let tail = isBack ? r.maxX : r.minX, tip = isBack ? r.minX : r.maxX
            return Path { $0.move(to: CGPoint(x: tail, y: r.minY)); $0.addLine(to: CGPoint(x: tip, y: r.midY)); $0.addLine(to: CGPoint(x: tail, y: r.maxY)) }
        }
    }
}
