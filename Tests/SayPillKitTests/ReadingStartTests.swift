import AppKit
import Testing
@testable import SayPillKit

@MainActor @Suite struct ReadingStartTests {
    @Test func theCircleGrowsAndIsGone() {
        let looks = stride(from: 0, through: 1.2, by: 0.05).map { ReadingStart.look($0) }
        for (a, b) in zip(looks, looks.dropFirst()) { #expect(b.ring >= a.ring && b.ringStrength <= a.ringStrength) }
        #expect(looks[1].ring > 0 && looks[1].ringStrength > 0.8)
        #expect(looks.last!.ring == 1 && looks.last!.ringStrength == 0)
    }
    @Test func theDotPulsesForAsLongAsItTakes() {
        #expect(ReadingStart.look(0).strength == 0 && ReadingStart.look(0.1).strength == 1)
        let sizes = stride(from: 20.0, to: 21, by: 0.05).map { ReadingStart.look($0).dot }
        #expect(sizes.max()! > 1.15 && sizes.min()! < 0.85)
        // Without a jump after it popped up.
        #expect(abs(ReadingStart.look(0.1799).dot - ReadingStart.look(0.1801).dot) < 0.01)
    }
    @Test func nothingMovesWithLessMotion() {
        for t in [0.2, 0.5, 3, 20] { #expect(ReadingStart.look(t, reduceMotion: true) == ReadingStart.Look()) }
    }
    @Test func theDotBecomesTheLine() async throws {
        #expect(ReadingStart.way(0) == 0 && ReadingStart.way(ReadingStart.landSeconds) == 1)
        let root = CALayer(), start = ReadingStart(at: CGPoint(x: 100, y: 50), in: root, reduceMotion: false), dot = root.sublayers![1]
        try await Task.sleep(for: .milliseconds(300))
        #expect(start.draw(height: 200, target: nil))
        #expect(abs(dot.frame.midX - 100) < 0.01 && abs(dot.frame.midY - 150) < 0.01 && dot.frame.width > 10)
        start.land()
        try await Task.sleep(for: .milliseconds(200))
        if start.draw(height: 200, target: CGPoint(x: 20, y: 60)) { #expect(dot.frame.midX < 99 && dot.frame.midY < 150) }
        try await Task.sleep(for: .milliseconds(300))
        #expect(!start.draw(height: 200, target: CGPoint(x: 20, y: 60)))
        #expect(root.sublayers?.isEmpty ?? true)
    }
}
