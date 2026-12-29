import AppKit
import Testing
@testable import SayPillKit

@MainActor @Suite struct ReadingDotTests {
    private final class Clock { var now = 100.0 }
    private let clock = Clock(), root = CALayer(), size = CGSize(width: 400, height: 200)
    private func start(reduceMotion: Bool = false) -> ReadingDot { ReadingDot(at: CGPoint(x: 100, y: 50), in: root, reduceMotion: reduceMotion, clock: { [clock] in clock.now }) }
    private func leap(back: Bool = false, length: CGFloat = 80) -> ReadingDot { ReadingDot(leapFrom: CGPoint(x: 200, y: 60), back: back, length: length, way: 1, offset: 300, in: root, clock: { [clock] in clock.now }) }
    /// The dot itself is on top of everything else.
    private var dot: CALayer { root.sublayers!.last! }
    private func shown() -> Int { (root.sublayers ?? []).filter { $0.opacity > 0.01 }.count }
    private func isNear(_ a: CGPoint, _ b: CGPoint) -> Bool { hypot(a.x - b.x, a.y - b.y) < 0.01 }

    @Test func itGlowsAtTheMouseForAsLongAsItTakes() {
        let sign = start()
        for t in [0.1, 0.5, 2, 30] {
            clock.now = 100 + t
            #expect(sign.draw(in: size, offset: 0, target: nil) && sign.isHolding && !sign.isLeap)
            // Layers count from the bottom.
            #expect(isNear(CGPoint(x: dot.frame.midX, y: dot.frame.midY), CGPoint(x: 100, y: 150)) && dot.opacity > 0.9 && dot.frame.width < 13)
        }
        #expect(shown() == 2)  // the circle is over
    }
    @Test func itPopsUpWithoutAJump() {
        #expect(ReadingDot.pop(0) == 0 && ReadingDot.pop(0.18) > 1.15 && abs(ReadingDot.pop(2) - 1) < 0.01)
        #expect(abs(ReadingDot.pop(0.1799) - ReadingDot.pop(0.1801)) < 0.01)
    }
    @Test func itFliesToTheFirstWord() {
        let sign = start(), target = CGPoint(x: 20, y: 90)
        clock.now += 1; _ = sign.draw(in: size, offset: 0, target: target)
        #expect(sign.phase == .waiting)  // not before the voice is ready
        sign.land(); _ = sign.draw(in: size, offset: 0, target: target)
        #expect(sign.phase == .flying && isNear(sign.place, CGPoint(x: 100, y: 50)))
        clock.now += ReadingDot.flySeconds / 2; _ = sign.draw(in: size, offset: 0, target: target)
        #expect(sign.place.x < 99 && sign.place.x > 21 && sign.place.y < 70 && shown() > 5)  // above the straight way, with a tail
        clock.now += ReadingDot.flySeconds; #expect(sign.draw(in: size, offset: 0, target: target))
        #expect(sign.phase == .landed && !sign.isHolding && isNear(sign.place, target))
        clock.now += ReadingDot.landSeconds + 0.01; #expect(!sign.draw(in: size, offset: 0, target: target))
        #expect(root.sublayers?.isEmpty ?? true)
    }
    @Test func nothingMovesWithLessMotion() {
        let sign = start(reduceMotion: true)
        for t in [0.2, 0.5, 3, 20] { clock.now = 100 + t; #expect(sign.draw(in: size, offset: 0, target: nil) && isNear(sign.place, CGPoint(x: 100, y: 50)) && dot.frame.width == 10 && shown() == 1) }
        sign.land(); #expect(sign.draw(in: size, offset: 0, target: CGPoint(x: 20, y: 90)))
        #expect(sign.phase == .fading && isNear(sign.place, CGPoint(x: 100, y: 50)))
        clock.now += ReadingDot.fadeSeconds + 0.01; #expect(!sign.draw(in: size, offset: 0, target: CGPoint(x: 20, y: 90)))
        #expect(root.sublayers?.isEmpty ?? true)
    }

    @Test func theLineBecomesTheDotBeforeItLeaps() {
        let sign = leap(), target = CGPoint(x: 100, y: 140)
        sign.land()  // the voice is ready at once
        clock.now += ReadingDot.gatherSeconds / 2; _ = sign.draw(in: size, offset: 300, target: target)
        #expect(sign.phase == .waiting && isNear(sign.place, CGPoint(x: 200, y: 60)))
        clock.now += ReadingDot.gatherSeconds; _ = sign.draw(in: size, offset: 300, target: target)
        #expect(sign.phase == .flying)
        clock.now += ReadingDot.leapSeconds + 0.01; _ = sign.draw(in: size, offset: 300, target: target)
        #expect(sign.phase == .landed && isNear(sign.place, target))
    }
    @Test func itCurvesToTheSideItSkipsTo() {
        let a = CGPoint(x: 200, y: 60), b = CGPoint(x: 200, y: 160)
        #expect(ReadingDot.place(0.5, from: a, to: b, leap: 1).x > 220 && ReadingDot.place(0.5, from: b, to: a, leap: -1).x < 180)
        for side: CGFloat? in [nil, 1, -1] { #expect(isNear(ReadingDot.place(0, from: a, to: b, leap: side), a) && isNear(ReadingDot.place(1, from: a, to: b, leap: side), b)) }
    }
    @Test func severalSkipsAreOneLeap() {
        let sign = leap(), target = CGPoint(x: 100, y: 140)
        sign.land(); #expect(sign.stay())  // skips again before it has left
        clock.now += 3; _ = sign.draw(in: size, offset: 300, target: target)
        #expect(sign.phase == .waiting)
        sign.land(); _ = sign.draw(in: size, offset: 300, target: target)
        #expect(sign.phase == .flying && !sign.stay())
        #expect(!start().stay())  // the start is no leap
    }
    @Test func itStaysAtItsWordWhileThePageScrolls() {
        let sign = leap()
        clock.now += 1; _ = sign.draw(in: size, offset: 340, target: nil)
        #expect(isNear(sign.place, CGPoint(x: 200, y: 20)))
        _ = sign.draw(in: size, offset: nil, target: nil)  // nobody knows where the page is
        #expect(isNear(sign.place, CGPoint(x: 200, y: 20)))
        // Far away by now: it comes in from the edge.
        _ = sign.draw(in: size, offset: 5000, target: nil); sign.land(); _ = sign.draw(in: size, offset: 5000, target: CGPoint(x: 50, y: 100))
        #expect(sign.phase == .flying && sign.place.y >= -20)
    }
    @Test func itFadesIfTheNewPlaceStaysOutOfSight() {
        let sign = leap()
        clock.now += 5; sign.land()
        clock.now += ReadingDot.patience - 0.1; _ = sign.draw(in: size, offset: 300, target: nil); #expect(sign.phase == .waiting)
        clock.now += 0.2; _ = sign.draw(in: size, offset: 300, target: nil); #expect(sign.phase == .fading && !sign.isHolding)
        clock.now += ReadingDot.fadeSeconds + 0.01; #expect(!sign.draw(in: size, offset: 300, target: nil))
    }
}
