import Foundation
import NaturalLanguage

/// Some people speak two languages that no single speech model knows, such as Japanese and Swedish. Then both listen, and what they hear decides who writes.
/// Measured in December 2026 with 64 recordings in 17 languages: all went to the right one, for 0.2 seconds more.
struct TwoEars: Equatable, Sendable {
    /// The person's languages that only the first model knows. The second one knows all their others.
    let only: Set<String>, others: [String]
    static let first = SpeechModel.with(id: "nano"), second = SpeechModel.with(id: "parakeet-ultra-coreml")
    /// The beginning is enough to tell.
    static let seconds = 6

    /// Nil if one model is enough, or if one of the two isn't there yet.
    init?(_ spoken: [SpokenLanguage], isHere: (SpeechModel) -> Bool = \.isInstalled) {
        guard !SpeechModel.all.contains(where: { spoken.allSatisfy($0.languages.contains) }), isHere(Self.first), isHere(Self.second) else { return nil }
        only = Set(spoken.filter { !Self.second.languages.contains($0) }.map(\.rawValue))
        others = spoken.filter { Self.second.languages.contains($0) }.map(\.rawValue)
    }
    /// The language for the first model, if there is only one.
    var language: SpokenLanguage { only.count == 1 ? SpokenLanguage(rawValue: only.first!) ?? .auto : .auto }

    /// `start`: what the first model heard at the beginning. `whole`: what the second one wrote.
    func isFirst(_ start: String, _ whole: String) -> Bool {
        guard writesItsLanguage(start) else { return false }
        // The first model hears Chinese in clear Hungarian. But then the second one has written a perfect Hungarian sentence.
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(whole)
        let sure = recognizer.languageHypotheses(withMaximum: 40)
        let own = others + (others.contains("et") ? ["fi"] : [])  // Apple takes Estonian for Finnish
        return own.map { sure[NLLanguage($0)] ?? 0 }.max() ?? 0 < 0.9985
    }
    /// Other letters are certain. Vietnamese is written in Latin ones, but its accents are its own.
    private func writesItsLanguage(_ text: String) -> Bool {
        let letters = text.unicodeScalars.filter(\.properties.isAlphabetic)
        guard !letters.isEmpty else { return false }
        func share(_ ranges: ClosedRange<UInt32>...) -> Double { Double(letters.filter { l in ranges.contains { $0 ~= l.value } }.count) / Double(letters.count) }
        if only.contains("ar"), share(0x600...0x6FF) > 0.5 { return true }
        if only.contains("ko"), share(0xAC00...0xD7AF, 0x1100...0x11FF) > 0.5 { return true }
        if !only.isDisjoint(with: ["ja", "zh"]), share(0x3040...0x30FF, 0x4E00...0x9FFF) > 0.5 { return true }
        return only.contains("vi") && share(0x1EA0...0x1EF9, 0x1A0...0x1B0, 0x110...0x111) > 0.08
    }
}
