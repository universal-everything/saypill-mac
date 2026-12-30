import Foundation
import Testing
@testable import SayPillKit

/// The setup teaches one sentence in every language. What the film shows must be what SayPill really writes.
@Suite struct ListFilmTests {
    static let folder = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appending(path: "Languages")
    static let languages = ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).filter { $0.hasSuffix(".lproj") }.map { String($0.dropLast(6)) }.sorted()
    private func texts(_ language: String) throws -> [String: String] {
        try #require(NSDictionary(contentsOf: Self.folder.appending(path: "\(language).lproj/Localizable.strings")) as? [String: String])
    }

    @Test func everyLanguageIsHere() { #expect(Self.languages.count == 40) }
    @Test(arguments: languages) func theFilmShowsWhatSayPillWrites(_ language: String) async throws {
        let texts = try texts(language), said = try #require(texts["My list is milk, cheese and bread."]), written = try #require(texts["My list is:\n• Milk\n• Cheese\n• Bread"])
        let made = await TextLayout.format(said, for: .text, languages: [String(language.prefix(2))])
        #expect(made == written)
        #expect(TextLayout.hasList(written) && !TextLayout.hasList(said))
    }
    @MainActor @Test func listsAreTickedOff() { #expect(Clip.dictation.contains(.lists) && Clip.lists.style == .lists) }
}
