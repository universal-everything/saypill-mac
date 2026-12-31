import Foundation
import Testing
@testable import SayPillKit

/// Languages/<language>.lproj. Languages/check.sh compares them with the texts in the code.
@Suite struct LanguageTests {
    static let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Languages")
    static let all = ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).filter { $0.hasSuffix(".lproj") }.map { String($0.dropLast(6)) }.sorted()
    static func texts(_ language: String, _ table: String = "Localizable") -> [String: String] {
        (NSDictionary(contentsOf: folder.appendingPathComponent("\(language).lproj/\(table).strings")) as? [String: String]) ?? [:]
    }
    private func parts(_ text: String, _ pattern: String) -> [String] {
        let found = try! NSRegularExpression(pattern: pattern).matches(in: text, range: NSRange(text.startIndex..., in: text)).map { String(text[Range($0.range, in: text)!]) }
        return found.map { $0.replacingOccurrences(of: #"\d\$"#, with: "", options: .regularExpression) }.sorted()
    }

    @Test func everyLanguageOfTheModelsIsThere() {
        #expect(Self.all.count == 40)
        for language in SpokenLanguage.allCases where language != .auto { #expect(Self.all.contains { $0.hasPrefix(language.rawValue) }, "\(language)") }
    }
    /// Serbian has two alphabets, and SayPill comes in both. The words are the same: "на овом Mac-у", "na ovom Macu".
    @Test func bothSerbianAlphabetsSayTheSame() {
        let latin = Dictionary(uniqueKeysWithValues: zip("абвгдђежзијклмнопрстћуфхцчш", "abvgdđežzijklmnoprstćufhcčš").map { ($0, String($1)) }).merging(["љ": "lj", "њ": "nj", "џ": "dž"]) { a, _ in a }
        func written(_ text: String) -> String {
            text.replacingOccurrences(of: "(?<=\\p{Latin})-(?=\\p{Cyrillic})", with: "", options: .regularExpression).map { c in latin[c] ?? latin[Character(c.lowercased())]?.capitalized ?? String(c) }.joined()
        }
        for table in ["Localizable", "InfoPlist"] {
            let texts = Self.texts("sr", table), other = Self.texts("sr-Latn", table)
            #expect(texts.count == other.count)
            for (key, text) in texts { #expect(written(text) == other[key], "\(key)") }
        }
    }
    @Test func theModelsKnowTheLanguageOrSaySo() {
        for model in SpeechModel.all { #expect([14, 25].contains(model.languages.count)) }
        func first(_ own: String..., installed: [String] = []) -> String { SpeechModel.first(for: own, installed: installed).id }
        #expect(first("de-DE") == "nano" && first("ja") == "nano" && first("tr-TR") == "tinyasr-tr-az" && first() == "nano" && first("fil-PH") == "nano")
        #expect(first("ru-RU") == "parakeet-ultra-coreml" && first("en-US", "hu-HU") == "parakeet-ultra-coreml", "one model for everything someone speaks")
        #expect(first("ja-JP", "hu-HU") == "nano" && first("hu-HU", "ja-JP") == "parakeet-ultra-coreml" && first("tr-TR", "fi-FI") == "parakeet-ultra-coreml", "no big model knows both, so the first one counts")
        #expect(first("ru-RU", installed: ["nano"]) == "nano" && first("en-US", installed: ["parakeet-ultra-coreml"]) == "parakeet-ultra-coreml", "nobody loses the model they have")
        #expect(SpeechModel.allLanguages.count == 37)
        let nano = SpeechModel.all[0], parakeet = SpeechModel.all[1]
        #expect(String(localized: nano.about(in: "bg")).contains("14 other") && String(localized: parakeet.about(in: "ja")).contains("25 other"))
        #expect(String(localized: nano.about(in: "zh-Hans")) == String(localized: nano.note) && String(localized: parakeet.about(in: "bg")) == String(localized: parakeet.note))
    }
    @Test(arguments: all) func saysEverything(language: String) {
        let english = Self.texts("en"), here = Self.texts(language)
        #expect(english.count > 200 && Set(here.keys) == Set(english.keys))
        #expect(Self.texts(language, "InfoPlist")["NSMicrophoneUsageDescription"]?.contains("SayPill") == true)
        for (key, text) in here {
            #expect(!text.isEmpty && english[key] == key)
            #expect(parts(text, "%(\\d\\$)?(lld|@)") == parts(key, "%(\\d\\$)?(lld|@)"), "\(key)")
            #expect(parts(text, "`[^`]*`").count == parts(key, "`[^`]*`").count && parts(text, "\\*\\*").count == parts(key, "\\*\\*").count, "\(key)")
            for fixed in ["`Esc`", "`⌘V`", "`+`", "`−`", "`Fn 🌐︎`"] where key.contains(fixed) { #expect(text.contains(fixed), "\(key)") }
            if key.contains("`Allow…`") { #expect(text.contains("`\(here["Allow…"]!)`"), "the button's own name: \(key)") }
            #expect(!text.contains("`") || (try? AttributedString(markdown: text)) != nil)
        }
    }
}

/// The language SayPill is shown in, chosen in the settings.
@Suite struct AppLanguageTests {
    @Test func followsTheMacUntilAnotherIsChosen() throws {
        let domain = "saypill-test-\(UUID().uuidString)", store = try #require(UserDefaults(suiteName: domain))
        defer { store.removePersistentDomain(forName: domain) }
        let language = AppLanguage(store: store, domain: domain, all: LanguageTests.all), mac = language.next
        #expect(language.chosen == nil && mac != nil)
        language.choose("pt-BR")
        #expect(language.chosen == "pt-BR" && language.next == "pt-BR")
        store.set(["zh-Hant-TW", "en-US"], forKey: AppLanguage.key)  // as macOS writes it under Language & Region
        #expect(language.chosen == "zh-Hant")
        language.choose("ar")
        #expect(AppLanguage.direction.allSatisfy(store.bool))
        language.choose("de")
        #expect(!AppLanguage.direction.contains(where: store.bool), "German on an Arabic Mac")
        language.choose(nil)
        #expect(AppLanguage.direction.allSatisfy { store.persistentDomain(forName: domain)?[$0] == nil })
        #expect(language.chosen == nil && language.next == mac)
    }
    @Test func everyLanguageHasItsOwnName() {
        let names = AppLanguage(all: LanguageTests.all).names
        #expect(names.count == 40 && Set(names.map(\.name)).count == 40)
        for (id, name) in ["de": "Deutsch", "fr": "Français", "ja": "日本語", "ru": "Русский", "en": "English"] { #expect(names.first { $0.id == id }?.name == name) }
        #expect(names.allSatisfy { $0.name != $0.id }, "\(names)")
    }
}
