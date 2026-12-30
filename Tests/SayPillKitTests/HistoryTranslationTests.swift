import Foundation
import Testing
@testable import SayPillKit

/// Dictations that are translated later, in the history.
@Suite @MainActor struct HistoryTranslationTests {
    /// Knows German, English, Spanish and Hungarian. A missing language can arrive.
    private actor Fake: Translator {
        var states: [String: LanguageState] = [:], fails = false, waits = false, seen: [String] = []
        func set(_ language: String, _ state: LanguageState?) { states[language] = state }
        func set(fails: Bool = false, waits: Bool = false) { self.fails = fails; self.waits = waits }
        func targets() async -> Set<String> { ["de", "en", "es", "hu"] }
        func needsBig() async -> Set<String> { Set(states.filter { $0.value == .big }.keys) }
        func state(from: String, to: String) async -> LanguageState { states[to] ?? states[from] ?? .ready }
        func translate(_ text: String, from: String, to: String) async throws -> String {
            seen.append("\(from) \(to)")
            if waits { try await Task.sleep(for: .seconds(30)) }
            if fails { throw CocoaError(.featureUnsupported) }
            return "\(to): \(text)"
        }
    }
    private struct Desk {
        let settings: Settings, controller: DictationController, fake = Fake(), store: UserDefaults, folder: URL, name = "saypill-tests-later-\(UUID())"
        @MainActor init(_ entries: [HistoryEntry]) async {
            store = UserDefaults(suiteName: name)!; folder = FileManager.default.temporaryDirectory.appendingPathComponent(name)
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            settings = Settings(store: store, folder: folder); controller = DictationController(settings: settings)
            controller.languages = Languages(translator: fake); settings.history = entries
            await controller.languages.refresh(target: nil)
        }
        @MainActor var first: HistoryEntry { settings.history[0] }
        @MainActor func step() -> HistoryTranslation.Step? { controller.later.wishes[first.id]?.step }
        @MainActor func wait(_ done: () async -> Bool) async { for _ in 0..<400 { if await done() { return }; try? await Task.sleep(for: .milliseconds(10)) } }
        func end() { store.removePersistentDomain(forName: name); try? FileManager.default.removeItem(at: folder) }
    }
    private static let train = "Der Zug morgen fährt um sechs nach Budapest."
    private static func entry(_ text: String = train, original: String? = nil, language: String? = nil, later: HistoryEntry.Later? = nil) -> HistoryEntry { HistoryEntry(date: .now, text: text, original: original, language: language, later: later) }

    @Test func translatesAndKeepsWhatWasWritten() async {
        let d = await Desk([Self.entry()]); defer { d.end() }
        d.controller.later.translate(d.first, into: "hu"); #expect(d.step() == .working)
        await d.wait { d.first.later != nil }
        #expect(d.first.text == Self.train && d.first.original == nil, "what was inserted stays")
        #expect(d.first.versions == [.init(language: nil, text: Self.train), .init(language: "hu", text: "hu: " + Self.train)])
        #expect(d.step() == nil && d.settings.recentLanguages.first == "hu")
        // Another language takes its place, and it's made from the user's own words.
        d.controller.later.translate(d.first, into: "es"); await d.wait { d.first.later?.language == "es" }
        #expect(d.first.later?.text == "es: " + Self.train && d.settings.recentLanguages.prefix(2) == ["es", "hu"]); #expect(await d.fake.seen == ["de hu", "de es"])
        // It's still there after a restart.
        #expect(Settings(store: d.store, folder: d.folder).history.first?.later == d.first.later)
    }
    @Test func aTranslatedDictationStartsFromTheOwnWords() async {
        let d = await Desk([Self.entry("A vonat hatkor indul.", original: Self.train, language: "hu")]); defer { d.end() }
        d.controller.later.translate(d.first, into: "en"); await d.wait { d.first.later != nil }
        #expect(d.first.versions.map(\.language) == [nil, "hu", "en"] && d.first.versions.map(\.text) == [Self.train, "A vonat hatkor indul.", "en: " + Self.train])
        #expect(await d.fake.seen == ["de en"])
    }
    @Test func theLastLanguagesComeFirst() async {
        let d = await Desk([Self.entry(), Self.entry("A vonat hatkor indul.", original: Self.train, language: "hu")]); defer { d.end() }
        d.settings.recentLanguages = ["es", "de", "hu"]
        let all = d.controller.later.choices(for: d.first)
        #expect(all.first.prefix(2) == ["es", "hu"] && Set(all.first + all.others) == ["es", "hu", "en"] && all.first.count + all.others.count == 3, "each one once, and not the language of the text: \(all)")
        let again = d.controller.later.choices(for: d.settings.history[1]); #expect(!(again.first + again.others).contains("hu"), "it's there already")
        await d.fake.set("hu", .big); await d.controller.languages.refresh(target: nil)
        let big = d.controller.later.choices(for: d.first); #expect(big.big == ["hu"] && !big.first.contains("hu") && !big.others.contains("hu"))
    }
    @Test func asManyLanguagesAsSomeoneLikes() {
        let mine = ["it", "nl", "pl", "sv", "fi", "da"], known = ["da", "de", "en", "es", "fi", "fr", "it", "nl", "pl", "sv", "tr"]
        let all = HistoryTranslation.Choices(recent: ["tr"], usual: mine + ["de"], mine: mine, writable: known, needsBig: ["fi"], without: ["de"])
        #expect(all.first == ["tr", "it", "nl", "pl", "sv", "da"] && all.others == ["en", "es", "fr"] && all.big == ["fi"])
        // The pill: three in the row, the rest of the own ones first in its menu.
        let row = Output(recent: ["tr"], usual: mine, available: Set(known).subtracting(["fi"])); #expect(row.choices == [nil, "tr", "it", "nl"])
        let menu = DictationController.parts(known, mine: mine, needsBig: ["fi"])
        #expect(menu.mine == ["da", "it", "nl", "pl", "sv"] && menu.others == ["de", "en", "es", "fr", "tr"] && menu.big == ["fi"])
        let none = DictationController.parts(known, mine: [], needsBig: []); #expect(none.mine.isEmpty && none.others == known && none.big.isEmpty)
    }
    @Test func waitsForWhatIsMissing() async {
        let d = await Desk([Self.entry()]); defer { d.end() }
        await d.fake.set("es", .missing); d.controller.later.translate(d.first, into: "es"); await d.wait { d.step() != .working }
        #expect(d.step() == .missing(LanguagePair(from: "de", to: "es")) && d.first.later == nil)
        await d.fake.set("es", nil); d.controller.later.again(d.first.id); await d.wait { d.first.later != nil }; #expect(d.first.later?.language == "es")
        await d.fake.set("hu", .big); d.controller.later.translate(d.first, into: "hu"); await d.wait { d.step() != .working }
        #expect(d.step() == .big("hu") && d.first.later?.language == "es", "the old one stays until then")
        await d.fake.set("hu", nil); await d.controller.bigArrived(); await d.wait { d.first.later?.language == "hu" }; #expect(d.first.later?.language == "hu" && d.step() == nil)
    }
    @Test func problemsAndStoppingChangeNothing() async {
        let d = await Desk([Self.entry()]); defer { d.end() }
        await d.fake.set(fails: true); d.controller.later.translate(d.first, into: "es"); await d.wait { d.step() == .failed }; #expect(d.step() == .failed && d.first.later == nil)
        await d.fake.set(waits: true); d.controller.later.again(d.first.id); await d.wait { await d.fake.seen.count == 2 }
        d.controller.later.stop(d.first.id); try? await Task.sleep(for: .milliseconds(100)); #expect(d.step() == nil && d.first.later == nil)
        // Deleted while it was on its way.
        await d.fake.set(); let gone = d.first; d.controller.later.translate(gone, into: "es"); d.settings.history = []
        await d.wait { d.controller.later.wishes[gone.id] == nil }; #expect(d.settings.history.isEmpty && d.controller.later.wishes[gone.id] == nil)
    }
    @Test func showsWhatSomeoneSearchesFor() {
        let versions = Self.entry("A vonat hatkor indul.", original: Self.train, language: "hu", later: .init(language: "en", text: "The train leaves at six.")).versions
        func shown(_ search: String) -> String? { HistoryRow.usual(versions, HistorySearch(search)).language ?? "own" }
        #expect(shown("") == "en" && shown("train") == "en" && shown("zug") == "own" && shown("vonat") == "hu" && shown("nothing") == "en")
        #expect(HistorySearch("train").finds(Self.entry(later: .init(language: "en", text: "The train leaves."))))
    }
    /// Saved by SayPill 2.1.2 and earlier.
    @Test func readsOldEntries() throws {
        let old = #"[{"id":"6F1B9C1E-3B1C-4B52-9B3E-0B6C1F0A7D11","date":780000000,"text":"The train to Budapest leaves tomorrow morning at six.","original":"Der Zug fährt morgen früh um sechs nach Budapest."}]"#
        let entry = try #require(try JSONDecoder().decode([HistoryEntry].self, from: Data(old.utf8)).first)
        #expect(entry.language == nil && entry.later == nil && entry.versions.map(\.language) == [nil, "en"])
    }
}
