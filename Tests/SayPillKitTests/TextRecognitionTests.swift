import Foundation
import Testing
@testable import SayPillKit

/// macOS can empty the cache with the prepared text recognition while SayPill runs.
@MainActor struct TextRecognitionTests {
    private struct Broken: Error {}

    @Test func repairsOnlyWhenTryingAgainIsNotEnough() async throws {
        var tries = 0, repairs = 0
        func attempt(worksFrom n: Int) async throws -> Int { tries += 1; if tries < n { throw Broken() }; return tries }
        #expect(try await TextRecognition.withRepair(wait: .zero, repair: { repairs += 1; return true }) { try await attempt(worksFrom: 1) } == 1 && repairs == 0)
        tries = 0
        #expect(try await TextRecognition.withRepair(wait: .zero, repair: { repairs += 1; return true }) { try await attempt(worksFrom: 2) } == 2 && repairs == 0, "macOS was only still preparing it")
        tries = 0
        #expect(try await TextRecognition.withRepair(wait: .zero, repair: { repairs += 1; return true }) { try await attempt(worksFrom: 3) } == 3 && repairs == 1)
    }
    @Test func neverShowsWhatMacOSSays() async {
        for repaired in [true, false] {
            var tries = 0
            await #expect { try await TextRecognition.withRepair(wait: .zero, repair: { repaired }) { () -> Int in tries += 1; throw NSError(domain: "TextRecognition.CRImageReaderError", code: 1) } } throws: { $0 is ModelDownloader.Failure }
            #expect(tries == (repaired ? 3 : 2))
        }
    }
    @Test func stopsWhenThePersonStops() async {
        var repairs = 0
        await #expect(throws: CancellationError.self) { try await TextRecognition.withRepair(wait: .zero, repair: { repairs += 1; return true }) { () -> Int in throw CancellationError() } }
        #expect(repairs == 0)
    }
    @Test func waitsForTheHelperButNotForever() async {
        let shell = URL(fileURLWithPath: "/bin/sh")
        #expect(await TextRecognition.run(shell, ["-c", "exit 0"], seconds: 10))
        #expect(await !TextRecognition.run(shell, ["-c", "exit 1"], seconds: 10))
        #expect(await !TextRecognition.run(URL(fileURLWithPath: "/nothing/here"), [], seconds: 10))
        let start = Date()
        #expect(await !TextRecognition.run(URL(fileURLWithPath: "/bin/sleep"), ["30"], seconds: 0.3))
        #expect(Date().timeIntervalSince(start) < 10)
    }
    @Test func aNormalStartIsNoRepair() { TextRecognition.prepareIfAsked(["SayPill"]); TextRecognition.prepareIfAsked(["SayPill", "-NSDocumentRevisionsDebugMode"]) }
}
