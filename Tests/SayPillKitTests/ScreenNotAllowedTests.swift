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
}
