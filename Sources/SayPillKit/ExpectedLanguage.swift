import Foundation
import NaturalLanguage
import os

/// A word is too short to tell its language, and "Haus" becomes "House". But whoever corrects one goes on in the language of the sentence around it, or in the one they spoke a moment ago.
/// Only a guess: the speech model listens in the other languages, too, and another one wins if it fits clearly better.
/// Measured in January 2027 with 600 German and English words: 533 right instead of 514, and 515 right after a change of language. The other app has the same file.
public final class ExpectedLanguage: Sendable {
    /// So long after a dictation, its language still counts.
    public static let seconds = 20.0
    /// Samples. Longer sounds tell their language by themselves.
    public static let short = 4 * 16_000

    /// What was spoken last. `place`: the app it was for, if that is known.
    public struct Last: Codable, Equatable, Sendable {
        public var language: String, at: Date, place: String?
        public init(_ language: String, at: Date = Date(), place: String? = nil) { self.language = language; self.at = at; self.place = place }
        public func language(now: Date = Date(), in place: String? = nil) -> String? { (0...ExpectedLanguage.seconds).contains(now.timeIntervalSince(at)) && place == self.place ? language : nil }
    }

    /// For one short sound. `others`: what the user also speaks.
    public final class Guess: Sendable {
        public let language: String, others: [String]
        private let found: OSAllocatedUnfairLock<String?>
        public init(_ language: String, others: [String]) { self.language = language; self.others = others.filter { $0 != language }; found = .init(initialState: nil) }
        /// What it was after all. Nil until a speech model has compared, or if it was none of them.
        public var said: String? { get { found.withLock { $0 } } set { found.withLock { $0 = newValue } } }
    }

    // MARK: One dictation

    private let state: OSAllocatedUnfairLock<String?>
    public init(_ language: String? = nil) { state = .init(initialState: language) }
    public var now: String? { state.withLock { $0 } }
    /// The text around the cursor and the last dictation are only known a moment later.
    public func begin(with language: String?) { state.withLock { $0 = $0 ?? language } }
    /// Nil if the sound is long enough, or nothing is known.
    public func guess(samples: Int, spoken: [String]) -> Guess? {
        guard samples < Self.short, let now else { return nil }
        return Guess(now, others: spoken)
    }
    /// The next piece is probably in the same language.
    public func heard(_ text: String, _ guess: Guess?) {
        guard let new = Self.language(of: text) ?? guess?.said else { return }
        state.withLock { $0 = new }
    }

    // MARK: Texts

    /// Nil if it isn't clear. Two words can be anything.
    public static func language(of text: String) -> String? {
        let end = text.suffix(200), isLatin = !end.unicodeScalars.contains { $0.value > 0x24F && $0.properties.isAlphabetic && !(0x1E00...0x1EFF).contains($0.value) }
        guard end.filter(\.isLetter).count >= (isLatin ? 10 : 5), !isLatin || end.split(whereSeparator: \.isWhitespace).filter({ $0.contains(where: \.isLetter) }).count >= 3 else { return nil }
        let recognizer = NLLanguageRecognizer(); recognizer.processString(String(end))
        guard let (language, sure) = recognizer.languageHypotheses(withMaximum: 1).first, sure > 0.8 else { return nil }
        let code = String(language.rawValue.prefix { $0 != "-" })
        return code == "no" ? "nb" : code
    }
    /// The sentence the cursor is in counts most: people can write in two languages.
    public static func language(before: String?, selected: String? = nil, after: String?) -> String? {
        let before = String((before ?? "").suffix(200)), selected = String((selected ?? "").suffix(200)), after = String((after ?? "").prefix(100))
        func ends(_ c: Character) -> Bool { ".!?…。！？।؟\n".contains(c) }
        let sentence = String(before.reversed().prefix { !ends($0) }.reversed()) + selected + after.prefix { !ends($0) }
        return language(of: sentence) ?? language(of: before + selected + after)
    }
}
