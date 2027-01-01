import AppKit
import ScreenCaptureKit
import Testing
@testable import SayPillKit

/// Screen Recording can be turned off while SayPill runs. macOS then says "The user declined TCCs for application, window, display capture".
@MainActor @Suite struct ScreenNotAllowedTests {
    private static let declined = NSError(domain: SCStreamErrorDomain, code: SCStreamError.userDeclined.rawValue, userInfo: [NSLocalizedDescriptionKey: "The user declined TCCs"])
    private struct Page: TextSource {
        let error: NSError
        func look() async throws -> (lines: [ScreenLine], height: CGFloat) { throw Permissions.screenProblem(error) }
        func scroll(by points: CGFloat, until stopped: () -> Bool) async -> Bool { false }
    }
    @Test func neverShowsWhatMacOSSays() async {
        for error in [Self.declined, NSError(domain: SCStreamErrorDomain, code: SCStreamError.internalError.rawValue, userInfo: [NSLocalizedDescriptionKey: "Raw"])] {
            let reader = ReadAloud(play: { _, _ in }); var refused = 0, problems: [String] = []
            reader.onNotAllowed = { refused += 1 }; reader.onProblem = { problems.append($0) }
            reader.start(Page(error: error), at: .zero, voice: .f1, speed: 1); await reader.finished()
            #expect(refused == (error == Self.declined ? 1 : 0) && problems == (error == Self.declined ? [] : [String(localized: "SayPill can’t see this window right now")]))
        }
        #expect(Permissions.screenProblem(CancellationError()) is CancellationError)
    }
    @Test func offersToAllowIt() {
        let name = "saypill-screen-\(UUID())", store = UserDefaults(suiteName: name)!, folder = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        defer { store.removePersistentDomain(forName: name); try? FileManager.default.removeItem(at: folder) }
        let c = DictationController(settings: Settings(store: store, folder: folder))
        c.screenAllowed = false; c.toggleReading(); #expect(c.phase == .screenNotAllowed)
        c.dismissNotice(); c.followReader(); c.reader.onNotAllowed(); #expect(c.phase == .screenNotAllowed, "also when it was turned off while SayPill runs")
    }

    private static let picture: CGImage = {
        let c = CGContext(data: nil, width: 400, height: 300, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.setFillColor(CGColor(gray: 1, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: 400, height: 300)); return c.makeImage()!
    }()
    /// macOS opens its question again for every picture that is taken after a no.
    @Test func macOSIsAskedOnlyOnce() async throws {
        let refusal = ScreenRefusal(); var tries = 0, answer: NSError? = Self.declined
        func camera() -> WindowCamera {
            WindowCamera(0, refusal: refusal) { _ in tries += 1; if let answer { throw Permissions.screenProblem(answer) }; return (Self.picture, CGSize(width: 400, height: 300)) }
        }
        let one = camera()
        for _ in 0..<5 { await #expect(throws: Permissions.ScreenNotAllowed.self) { _ = try await one.capture(sharp: false) } }
        await #expect(throws: Permissions.ScreenNotAllowed.self, "a dictation in a chat doesn't ask either") { _ = try await camera().capture(sharp: true) }
        #expect(tries == 1)
        // The person starts reading again, and has allowed it.
        refusal.forget(); answer = nil
        _ = try await one.capture(sharp: false); _ = try await one.capture(sharp: false); #expect(tries == 3)
        // Another problem is no refusal.
        answer = NSError(domain: SCStreamErrorDomain, code: SCStreamError.internalError.rawValue)
        for _ in 0..<2 { await #expect(throws: ModelDownloader.Failure.self) { _ = try await one.capture(sharp: false) } }
        #expect(tries == 5)
        let now = Date(); refusal.note(now: now); #expect(refusal.holds(now: now + 3599) && !refusal.holds(now: now + 3601))
    }
    /// Otherwise the text is in another place in single pictures than in the stream, for example in full screen.
    @Test func picturesShowTheWindowAlone() {
        let one = WindowCamera.setup(CGSize(width: 1352, height: 847), scale: 2), many = WindowCamera.setup(CGSize(width: 1352, height: 847))
        #expect(one.width == 2704 && one.height == 1694 && many.width == 1352 && many.height == 847)
        for setup in [one, many] {
            #expect(!setup.showsCursor && setup.ignoreShadowsSingleWindow)
            if #available(macOS 14.2, *) { #expect(!setup.includeChildWindows) }
        }
    }
    private final class Window: FollowedSource {
        let id: CGWindowID = 0; var refuses = false, tries = 0
        func capture(sharp: Bool) async throws -> (picture: CGImage, size: CGSize) { tries += 1; if refuses { throw Permissions.ScreenNotAllowed() }; return (ScreenNotAllowedTests.picture, CGSize(width: 400, height: 300)) }
        func lines(in picture: CGImage, size: CGSize) async throws -> [ScreenLine] { [ScreenLine(text: "The train leaves at six.", box: CGRect(x: 20, y: 100, width: 300, height: 20))] }
        func look() async throws -> (lines: [ScreenLine], height: CGFloat) { let (p, s) = try await capture(sharp: true); return (try await lines(in: p, size: s), s.height) }
        func scroll(by points: CGFloat, until stopped: () -> Bool) async -> Bool { false }
    }
    @Test func theLineStopsLookingAfterARefusal() async throws {
        let line = ReadingLine(), window = Window(); defer { line.stop() }
        line.start(window, reduceMotion: true); _ = try await line.look(window)
        line.read(line.placed([Spot(from: 20, to: 320, top: 100, bottom: 120, letters: 20)], scrolled: 0), seconds: 60, pause: 0)
        // GitHub's Macs are slow: as long as it takes, up to a minute.
        func wait(_ done: () -> Bool) async throws { let end = Date() + 60; while !done(), Date() < end { try await Task.sleep(for: .milliseconds(10)) } }
        try await wait { window.tries >= 4 }; #expect(window.tries >= 4, "it follows the page")
        window.refuses = true
        try await wait { line.panel == nil }; #expect(line.panel == nil)
        let tries = window.tries
        try await Task.sleep(for: .milliseconds(600)); #expect(window.tries == tries, "and never asks again by itself")
    }
}
