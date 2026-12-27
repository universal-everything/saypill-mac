import Foundation
import NaturalLanguage

/// What `Amounts`, `SpokenDates` and `SpokenEmail` share. The Mac app and the mobile app have the same four files: changes belong in both.
enum Rewriting {
    static func regex(_ pattern: String) -> NSRegularExpression { try! NSRegularExpression(pattern: pattern, options: .caseInsensitive) }

    /// One place a pattern was found, with the text around it.
    struct Found {
        let text: NSString, match: NSTextCheckingResult
        func part(_ name: String) -> String { let r = match.range(withName: name); return r.location == NSNotFound ? "" : text.substring(with: r) }
        var all: String { text.substring(with: match.range) }
        /// Up to 200 letters of the same sentence.
        var before: String {
            let start = max(0, match.range.location - 200), near = text.substring(with: NSRange(location: start, length: match.range.location - start))
            return Rewriting.sentenceEnd.matches(in: near, range: NSRange(location: 0, length: (near as NSString).length)).last.map { (near as NSString).substring(from: $0.range.upperBound) } ?? near
        }
        var after: String {
            let from = match.range.upperBound, near = text.substring(with: NSRange(location: from, length: min(200, text.length - from)))
            return Rewriting.sentenceEnd.firstMatch(in: near, range: NSRange(location: 0, length: (near as NSString).length)).map { (near as NSString).substring(to: $0.range.lowerBound) } ?? near
        }
        /// The word right before, in small letters. Empty at the start of a sentence.
        var last: String { Rewriting.words(before).last ?? "" }
        /// The word right after a space. Empty at the end, and before a comma.
        var next: String { after.first == " " ? Rewriting.words(after).first ?? "" : "" }
    }
    private static let sentenceEnd = regex("[.!?…؟]+[\"”“»)]*(?=\\s|$)|\\n")
    static func words(_ text: String) -> [String] { text.split { !$0.isLetter && !$0.isNumber && !"'’-".contains($0) }.map { $0.lowercased() } }

    /// Replaces what the pattern finds. Nil leaves it as it is, and so does one of the user's own words in it.
    static func apply(_ regex: NSRegularExpression, to text: String, keep: [String] = [], _ write: (Found) -> String?) -> String {
        let source = text as NSString, found = regex.matches(in: text, range: NSRange(location: 0, length: source.length))
        guard !found.isEmpty else { return text }
        let kept = ranges(of: keep, in: source)
        var out = "", end = 0
        for match in found where !kept.contains(where: { NSIntersectionRange($0, match.range).length > 0 }) {
            guard let new = write(Found(text: source, match: match)) else { continue }
            out += source.substring(with: NSRange(location: end, length: match.range.location - end)) + new; end = match.range.upperBound
        }
        return end == 0 ? text : out + source.substring(from: end)
    }
    private static func ranges(of terms: [String], in text: NSString) -> [NSRange] {
        terms.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.flatMap { term in
            var found: [NSRange] = [], from = 0
            while from < text.length {
                let r = text.range(of: term, options: .caseInsensitive, range: NSRange(location: from, length: text.length - from))
                guard r.location != NSNotFound else { break }
                found.append(r); from = r.upperBound
            }
            return found
        }
    }

    enum Tongue { case english, german }
    /// English, German, or something else. A few words are often taken for another language, so only a clear answer counts against these two.
    static func tongue(_ text: String) -> Tongue? {
        let recognizer = NLLanguageRecognizer(); recognizer.processString(String(text.prefix(2_000)))
        switch recognizer.dominantLanguage { case .english: return .english; case .german: return .german; case nil: return nil; default: break }
        let likely = recognizer.languageHypotheses(withMaximum: 6), best = likely.values.max() ?? 0, english = likely[.english] ?? 0, german = likely[.german] ?? 0
        guard words(String(text.prefix(200))).count < 8, best < 0.75 || max(english, german) > 0.15 else { return nil }
        recognizer.reset(); recognizer.languageConstraints = [.english, .german]; recognizer.processString(text)
        return recognizer.dominantLanguage == .german ? .german : .english
    }
}
