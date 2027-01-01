import Foundation
import NaturalLanguage
import os

/// A word is too short to tell its language, and "Haus" becomes "House". But whoever corrects one goes on in the language of the sentence around it, or in the one they spoke a moment ago.
/// Only a guess: the speech model listens in the other languages, too, and another one wins if it fits clearly better.
/// Measured in January 2027 with 600 German and English words: 531 right instead of 506, and 508 after a change of language. Other languages gain as well, Korean most. The other app has the same file.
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
        /// Something was said or written before. If not, the user's languages are all equally likely, and only other ones have to fit clearly better.
        public let isSure: Bool
        private let found: OSAllocatedUnfairLock<String?>
        public init(_ language: String, others: [String], isSure: Bool = true) { self.language = language; self.isSure = isSure; self.others = others.filter { $0 != language }; found = .init(initialState: nil) }
        /// What it was after all. Nil until a speech model has compared, or if it was none of them.
        public var said: String? { get { found.withLock { $0 } } set { found.withLock { $0 = newValue } } }
    }

    // MARK: One dictation

    private let state: OSAllocatedUnfairLock<(now: String?, isSure: Bool)>
    public init(_ language: String? = nil) { state = .init(initialState: (language, language != nil)) }
    public var now: String? { state.withLock { $0.now } }
    /// For the next dictation. A word without anything before it could be any language: "Okay" must not turn the next "Haus" into "House".
    public var lasting: String? { state.withLock { $0.isSure ? $0.now : nil } }
    /// The text around the cursor and the last dictation are only known a moment later.
    public func begin(with language: String?) { if let language { state.withLock { if !$0.isSure { $0 = (language, true) } } } }
    /// Nil if the sound is long enough. If nothing is known, it's probably one of `spoken`.
    public func guess(samples: Int, spoken: [String]) -> Guess? {
        let sure = lasting
        guard samples < Self.short, let first = sure ?? spoken.first else { return nil }
        return Guess(first, others: spoken, isSure: sure != nil)
    }
    /// The next piece is probably in the same language.
    public func heard(_ text: String, _ guess: Guess?, spoken: [String]) {
        if let clear = Self.language(of: text, among: spoken) { state.withLock { $0 = (clear, true) } }
        else if let guess, let said = guess.said { state.withLock { if guess.isSure || !$0.isSure { $0 = (said, guess.isSure) } } }
    }

    // MARK: Texts

    /// Nil if it isn't clear, or none of `spoken`. Two words can be anything.
    public static func language(of text: String, among spoken: [String]) -> String? {
        let end = text.suffix(200), isLatin = !end.unicodeScalars.contains { $0.value > 0x24F && $0.properties.isAlphabetic && !(0x1E00...0x1EFF).contains($0.value) }
        guard end.filter(\.isLetter).count >= (isLatin ? 10 : 5), !isLatin || end.split(whereSeparator: \.isWhitespace).filter({ $0.contains(where: \.isLetter) }).count >= 3 else { return nil }
        let recognizer = NLLanguageRecognizer(); recognizer.processString(String(end))
        var sure: [String: Double] = [:]
        // Nobody dictates Kazakh here, but Apple finds it in Russian and Serbian.
        let found = recognizer.languageHypotheses(withMaximum: 100).filter { $0.key != .kazakh }, whole = found.values.reduce(0, +)
        for (language, share) in found { let code = String(language.rawValue.prefix { $0 != "-" }); sure[["no": "nb", "ms": "id"][code] ?? code, default: 0] += share / whole }
        // Apple doesn't know these, and is sure that they are one of their neighbors. Whoever speaks both has to be asked by the sound.
        let spoken = Set(spoken), unknown = spoken.filter { neighbors[$0] != nil }, known = spoken.filter { neighbors[$0] == nil }.map { ($0, sure[$0] ?? 0) }, all = known.reduce(0) { $0 + $1.1 }
        if all < 0.2, let one = unknown.first, unknown.count == 1, let nearest = sure.max(by: { $0.value < $1.value })?.key, neighbors[one]!.contains(nearest) { return one }
        guard all > 0.2, let best = known.max(by: { $0.1 < $1.1 }), best.1 > 0.8 * all, !unknown.contains(where: { neighbors[$0]!.contains(best.0) }) else { return nil }
        return best.0
    }
    /// For what happens to a finished text, such as the emojis. A clear text tells its language by itself, otherwise it is `found`: what the speech model heard.
    public static func language(of text: String, found: String?, among spoken: [String]) -> String? { language(of: text, among: spoken) ?? found }
    /// What Apple takes them for.
    static let neighbors = ["et": ["fi", "id"], "lt": ["pl", "hr", "sk"], "lv": ["cs", "pt", "sk", "hr"], "sl": ["hr", "sk"], "sr": ["bg", "hr", "uk", "ru"], "mt": ["id", "it", "ca"], "fa": ["ur", "ar"]]
    /// The sentence the cursor is in counts most: people can write in two languages.
    public static func language(before: String?, selected: String? = nil, after: String?, among spoken: [String]) -> String? {
        let before = String((before ?? "").suffix(200)), selected = String((selected ?? "").suffix(200)), after = String((after ?? "").prefix(100))
        func ends(_ c: Character) -> Bool { ".!?…。！？।؟\n".contains(c) }
        let sentence = String(before.reversed().prefix { !ends($0) }.reversed()) + selected + after.prefix { !ends($0) }
        return language(of: sentence, among: spoken) ?? language(of: before + selected + after, among: spoken)
    }
}
