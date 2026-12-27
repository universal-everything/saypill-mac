import Foundation

/// The dictionary and the shortcuts, used for reading: names on the screen are recognized and spoken the way their owner wants them.
struct ReadingWords: Sendable {
    var dictionary: [String] = [], corrections: [Correction] = []

    /// Helps the text recognition with words it doesn't know.
    var known: [String] {
        (dictionary + corrections.map(\.write)).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty && $0.count < 40 }
    }

    /// Corrects what was recognized. A shortcut made of ordinary words, such as "my email", stays: on the screen it means just that.
    func corrected(_ text: String, judge: WordList.Judge) -> String {
        let misspelled = corrections.filter { $0.heard.split(whereSeparator: { !$0.isLetter }).contains { judge(String($0)) == .unknown } }
        let text = TextRules.apply(misspelled, to: text)
        return dictionary.isEmpty ? text : WordList.apply(dictionary, to: text, judge: judge)
    }

    /// "SayPill" becomes "Say Pill", because the voice would make one short word of it. Only for words from the dictionary.
    func spoken(_ text: String) -> String {
        known.reduce(text) { text, word in
            let parts = word.replacingOccurrences(of: "(?<=\\p{Ll}{2})(?=\\p{Lu}\\p{Ll})", with: " ", options: .regularExpression)
            guard parts != word else { return text }
            return text.replacingOccurrences(of: "(?<![\\p{L}\\p{N}])" + NSRegularExpression.escapedPattern(for: word) + "(?![\\p{L}\\p{N}])", with: NSRegularExpression.escapedTemplate(for: parts), options: .regularExpression)
        }
    }
}
