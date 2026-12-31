import CoreGraphics
import Foundation
import Testing
@testable import SayPillKit

@Suite struct ReadingLineTests {
    @Test func everyPassageKnowsItsPlace() {
        let lines = [ScreenLine(text: "The shop is open. It closes", box: CGRect(x: 100, y: 50, width: 270, height: 16)), ScreenLine(text: "at 8 today. Come in.", box: CGRect(x: 100, y: 74, width: 200, height: 16))]
        var path = ReadingPath(lines, at: CGPoint(x: 105, y: 55))!
        let pieces = path.take(height: 600, final: true)
        #expect(pieces.map(\.text) == ["The shop is open.", "It closes at 8 today.", "Come in."])
        #expect(pieces[0].spots.map(\.from) == [100] && pieces[0].spots[0].to == 260, "without the full stop")
        #expect(pieces[1].spots.map(\.from) == [280, 100] && pieces[1].spots.map(\.top) == [50, 74], "it goes on in the next line")
        #expect(pieces[1].spots.map(\.letters) == [8, 11.5], "numbers take longer")
        #expect(pieces[2].spots.map(\.from) == [220])
    }
    @Test func aHeadingAboveAPictureIsRead() {
        func heading(_ y: CGFloat) -> [String] { var path = ReadingPath([ScreenLine(text: "By the river", box: CGRect(x: 100, y: y, width: 120, height: 20))], at: CGPoint(x: 105, y: y + 5))!; return path.take(height: 600, final: false).map(\.text) }
        #expect(heading(200) == ["By the river"] && heading(500) == [], "further down, the text may go on below the window")
    }
    @Test func theLowestLinesAreReadInTime() {
        func texts(_ end: String) -> [[String]] {
            var path = ReadingPath([ScreenLine(text: "The shop is open.", box: CGRect(x: 100, y: 540, width: 170, height: 16)), ScreenLine(text: end, box: CGRect(x: 100, y: 565, width: 170, height: 16))], at: CGPoint(x: 105, y: 545))!
            return [path.take(height: 600, final: false).map(\.text), path.take(height: 600, final: false, visible: true).map(\.text)]
        }
        #expect(texts("It closes at eight.") == [[], ["The shop is open.", "It closes at eight."]])
        #expect(texts("It closes at eight and") == [[], ["The shop is open."]], "the rest is below the window")
    }
    @Test func startsInTheMiddleOfALine() {
        let line = ScreenLine(text: "One is here. Two is there.", box: CGRect(x: 0, y: 50, width: 260, height: 16))
        var path = ReadingPath([line], at: CGPoint(x: 200, y: 55))!
        #expect(path.take(height: 600, final: true).map { $0.spots.map(\.from) } == [[130]])
    }
    @Test func arabicRunsToTheLeft() {
        let edges = ScreenLine(text: "مرحبا", box: CGRect(x: 100, y: 0, width: 50, height: 10)).letterEdges
        #expect(edges.first == 150 && edges.last == 100)
    }
    @Test func runsWithTheVoice() {
        let spots = [Spot(from: 0, to: 300, top: 0, bottom: 10, letters: 30), Spot(from: 0, to: 100, top: 20, bottom: 30, letters: 10)]
        #expect(Spot.said(spots, at: 0) == [0, 0] && Spot.said(spots, at: 0.375) == [0.5, 0] && Spot.said(spots, at: 0.875) == [1, 0.5] && Spot.said(spots, at: 2) == [1, 1])
    }
    @Test func fadesOutBehindTheWord() {
        #expect(ReadingLine.strength(from: 420, to: 500, head: 500) == (0, 1))
        #expect(ReadingLine.strength(from: 460, to: 480, head: 500) == (0.5, 0.75))
    }

    /// It slows down at the end of a sentence but never stops.
    @Test func glidesOverTheEnd() {
        for (seconds, pause) in [(4.0, 0.3), (4, 0.7), (0.8, 0.3)] {
            let places = stride(from: 0, through: seconds + pause, by: 0.02).map { ReadingLine.progress(at: $0, seconds: seconds, pause: pause) * seconds }, speeds = zip(places, places.dropFirst()).map { ($1 - $0) / 0.02 }
            #expect(abs(places.last! - seconds) < 0.03 && speeds.dropLast().allSatisfy { $0 > 0.05 && $0 < 1.05 }, "\(speeds.min()!)")
            #expect(zip(speeds, speeds.dropFirst()).allSatisfy { abs($1 - $0) < 0.12 }, "no jolt")
        }
        #expect(ReadingLine.progress(at: 2, seconds: 4, pause: 0.3) == 0.5, "until then it runs with the voice")
    }
    @Test func goesOnBetweenSentences() {
        func spot(_ from: CGFloat, _ to: CGFloat, _ top: CGFloat) -> Spot { Spot(from: from, to: to, top: top, bottom: top + 16, letters: 5) }
        let next = ReadingLine.joined([spot(212, 300, 51), spot(100, 180, 74)], after: spot(100, 200, 50))
        #expect(next.map(\.from) == [200, 100] && next[0].bottom == 66, "no gap in the line, but a new start in the next one")
        #expect(ReadingLine.joined([spot(260, 300, 50)], after: spot(100, 200, 50))[0].from == 260, "another column")
        #expect(ReadingLine.joined([spot(190, 100, 50)], after: spot(300, 200, 50))[0].from == 200, "to the left")
        #expect(ReadingLine.joined([spot(100, 200, 50)], after: nil)[0].from == 100)
    }

    /// A page with lines of made-up letters under a dark bar that stays in place.
    private func picture(at place: Int, page: UInt64 = 1) -> SmallPicture {
        var gray = [UInt8](repeating: 255, count: 60 * 400)
        for row in 0..<400 {
            let y = row + place
            if row < 25 { for c in 0..<60 { gray[row * 60 + c] = 40 }; continue }
            guard y % 30 < 12 else { continue }
            for c in 5..<55 { var h = (UInt64(y / 30) &* 7919 &+ UInt64(c) &* 104729 &+ UInt64(y % 30 / 4) &* 31 &+ page &* 999983) &* 0x9E3779B97F4A7C15; h ^= h >> 31; gray[row * 60 + c] = UInt8(120 + h % 130) }
        }
        return SmallPicture(columns: 60, rows: 400, gray: gray)
    }
    @Test func followsThePage() {
        var follower = PageFollower()
        for place in [500, 503, 540, 700, 890, 860, 600, 500] { follower.see(picture(at: place), in: 5..<55); #expect(follower.offset == place - 500 && !follower.isLost) }
    }
    /// The lines have the same distance everywhere, but the text is new.
    @Test func noticesAnotherPage() {
        var follower = PageFollower()
        follower.see(picture(at: 500), in: 5..<55)
        follower.see(picture(at: 500, page: 2), in: 5..<55); #expect(follower.isLost)
        follower.see(picture(at: 1500), in: 5..<55); #expect(follower.isLost)
        follower.see(picture(at: 510), in: 5..<55); #expect(!follower.isLost && follower.offset == 10)
    }
    @Test func findsTheTextAgainAfterAJump() {
        var follower = PageFollower()
        func line(_ y: CGFloat, _ text: String) -> ScreenLine { ScreenLine(text: text, box: CGRect(x: 0, y: y, width: 100, height: 12)) }
        follower.see(picture(at: 0), in: 5..<55)
        follower.remember([line(60, "The harbour is open"), line(90, "Every day until eight")], at: 1000)
        follower.see(picture(at: 0, page: 3), in: 5..<55)
        follower.find([line(20, "Something else"), line(50, "Not known yet")], in: picture(at: 0, page: 3)); #expect(follower.isLost)
        follower.find([line(160, "The harbour is open"), line(190, "Every day until eight")], in: picture(at: 0, page: 3))
        #expect(!follower.isLost && follower.offset == 900)
    }
    /// The person jumps far down, the page counts as new, and then they scroll back up bit by bit.
    @Test func comesBackAfterAJump() {
        var follower = PageFollower()
        func line(_ y: CGFloat, _ text: String) -> ScreenLine { ScreenLine(text: text, box: CGRect(x: 0, y: y, width: 100, height: 12)) }
        func old(_ y: CGFloat) -> [ScreenLine] { [line(y, "The harbour is open"), line(y + 30, "Every day until eight"), line(y + 60, "Bring warm clothes")] }
        let menu = [line(5, "News and events in town"), line(18, "Contact and opening hours")]
        follower.see(picture(at: 0), in: 5..<55); follower.remember(menu + old(60), at: 0)
        let far = picture(at: 0, page: 3)
        follower.see(far, in: 5..<55); follower.startAgain(far)
        let new = [line(60, "A new part of the page"), line(90, "With other sentences"), line(120, "And one more of them")]
        follower.comeBack(menu + new, in: far); #expect(follower.offset == 10_000, "only the menu is known")
        follower.remember(menu + new, at: 10_000)
        follower.comeBack(new + [old(160)[0]], in: far); #expect(follower.offset == 10_000, "too little")
        follower.remember(new + [old(160)[0]], at: 10_000)
        follower.comeBack(old(160), in: far); #expect(follower.offset == -100 && !follower.isLost)
    }
    @Test func aMenuIsNoWayBack() {
        var follower = PageFollower()
        func line(_ y: CGFloat, _ text: String) -> ScreenLine { ScreenLine(text: text, box: CGRect(x: 0, y: y, width: 100, height: 12)) }
        let menu = [line(5, "News and events in town"), line(18, "Contact and opening hours")]
        follower.see(picture(at: 0), in: 5..<55)
        follower.remember(menu, at: 0); follower.remember(menu, at: 300)
        follower.see(picture(at: 0, page: 3), in: 5..<55)
        follower.find(menu, in: picture(at: 0, page: 3)); #expect(follower.isLost)
        follower.startAgain(picture(at: 0, page: 3)); #expect(!follower.isLost && follower.offset == 10_000)
    }
    @Test func hidesUnderAMenu() {
        let old = picture(at: 0)
        #expect(picture(at: 20).shows(60..<72, 5..<55, of: old, movedBy: 20))
        #expect(!picture(at: 50).shows(60..<72, 5..<55, of: old, movedBy: 50), "the bar covers it")
        #expect(!picture(at: 80).shows(60..<72, 5..<55, of: old, movedBy: 80), "above the window")
    }
    private func row(_ y: CGFloat, _ text: String, width: CGFloat = 300, x: CGFloat = 0) -> ScreenLine { ScreenLine(text: text, box: CGRect(x: x, y: y, width: width, height: 12)) }
    /// Text that moved because something above it grew is no menu, and a menu that moves after all is text.
    @Test func onlyWhatStaysIsAMenu() {
        var follower = PageFollower()
        let far = picture(at: 0, page: 3)
        follower.see(picture(at: 0), in: 5..<55)
        follower.remember([row(60, "The harbour is open"), row(90, "Every day until eight")], at: 0)
        follower.remember([row(100, "The harbour is open"), row(130, "Every day until eight")], at: 0)
        follower.see(far, in: 5..<55)
        follower.find([row(50, "The harbour is open"), row(80, "Every day until eight")], in: far)
        #expect(!follower.isLost && follower.offset == 50)
    }
    @Test func noticesZooming() {
        var follower = PageFollower()
        follower.remember([row(60, "The harbour is open"), row(90, "Every day until eight")], at: 0)
        #expect(!follower.isZoomed([row(20, "The harbour is open", width: 303), row(50, "Every day until eight")]))
        #expect(follower.isZoomed([row(20, "The harbour is open", width: 330), row(53, "Every day until eight", width: 330)]))
    }
    private func spots(_ text: String) -> [Spot] { [Spot(from: 0, to: 300, top: 0, bottom: 12, letters: 40, text: TextFinder.letters(text).0)] }
    @Test func findsWordsInNewLines() {
        let finder = TextFinder([row(10, "Sessions and more", x: 600), row(40, "It was late. The harbour"), row(60, "opened again this ycar after"), row(80, "a long break. Then it rained.")])
        let found = finder.spots(for: spots("The harbour opened again this year after a long break."))
        #expect(found.map(\.top) == [40, 60, 80])
        #expect(found.first!.from > 100 && found.last!.to < 200, "only its own words")
        #expect(abs(found.reduce(0) { $0 + $1.letters } - 40) < 0.01, "it takes the same time")
        #expect(finder.spots(for: spots("Nothing of this can be seen here.")).isEmpty)
    }
    /// The rows of a table are often the same except for a number.
    @Test func keepsTheRowsOfATableApart() {
        let finder = TextFinder([row(10, "Sales in the town in 1781"), row(40, "Sales in the town in 1784"), row(70, "Yes"), row(100, "Yes")])
        #expect(finder.spots(for: spots("Sales in the town in 1784")).map(\.top) == [40])
        #expect(TextFinder([row(10, "Sales in the town in 1781")]).spots(for: spots("Sales in the town in 1794")).isEmpty)
        #expect(finder.spots(for: spots("Yes")).isEmpty, "it could be either")
    }
    /// After zooming the lines end at other words. Nothing is read twice and nothing is left out.
    @Test(arguments: [false, true]) func readsOnAfterZooming(isCut: Bool) {
        var path = ReadingPath([row(10, "The harbour opened again this year. Many"), row(26, "people came on the first day. The team"), row(42, "wants to add new rooms.")], at: CGPoint(x: 5, y: 12))!
        var read = path.take(height: 1000, final: false).map(\.text)
        var new = [row(10, "The harbour opened again this", width: 330), row(29, "year. Many people came on the", width: 330)]
        let below = [row(48, "first day. The team wants to add", width: 330), row(67, "new rooms. Then it was quiet for", width: 330), row(86, "a long time.", width: 120)]
        if !isCut { new += below }
        _ = path.see(new)
        read += path.take(height: 1000, final: false).map(\.text)
        if isCut { _ = path.see((new + below).map { ScreenLine(text: $0.text, box: $0.box.offsetBy(dx: 0, dy: -8)) }); read += path.take(height: 1000, final: false).map(\.text) }
        read += path.take(height: 1000, final: true).map(\.text)
        #expect(read.joined(separator: " ") == "The harbour opened again this year. Many people came on the first day. The team wants to add new rooms. Then it was quiet for a long time.")
    }
    @MainActor @Test func doesNotWaitForeverForAPicture() async throws {
        #expect(try await WindowCamera.answer(within: 5) { 7 }?.get() == 7)
        let started = Date()
        #expect(await WindowCamera.answer(within: 0.1) { try? await Task.sleep(for: .seconds(60)); return 7 }.map { _ in true } == nil)
        #expect(Date().timeIntervalSince(started) < 30, "GitHub's Macs can take seconds for this")
    }
}
