import Foundation

/// "5 plus 3" becomes "5 + 3", and "minus 5 degrees" becomes "-5 degrees". Only next to numbers, because everywhere else plus and minus are words.
enum Signs {
    private static let plus = "plus|plusz|pluss|plius|más|più|mais|плюс|συν|زائد|プラス|더하기|cộng|加"
    private static let minus = "minus|mínusz|mínus|miinus|mīnuss|minusas|moins|menos|meno|минус|мінус|μείον|ناقص|マイナス|빼기|trừ|减|減"
    private static let degrees = "°|grad|degrees?|degrés?|grados?|gradi|grado|graus?|graden|stopni|stupň\\p{L}*|stupnj\\p{L}*|stopinj\\p{L}*|градус\\p{L}*|βαθμο\\p{L}*|astetta|kraadi|fok|laipsni\\p{L}*|grād\\p{L}*|grader|grade|度|도|độ"
    /// The speech models leave small numbers as words.
    private static let words: [String: Int] = [Numbers.digits, Numbers.teens, Numbers.ziffern, Numbers.zehner].reduce(into: [:]) { $0.merge($1) { a, _ in a } }
    private static let small = "(?:" + words.keys.sorted { $0.count > $1.count }.joined(separator: "|") + ")"

    static func apply(to text: String) -> String {
        var out = text
        func replace(_ pattern: String, _ new: String) { out = out.replacingOccurrences(of: pattern, with: new, options: [.regularExpression, .caseInsensitive]) }
        let edge = "(?<![\\p{L}\\p{N}])", end = "(?![\\p{L}\\p{N}])", number = "(?:\\d[\\d.,]*|\(small)\(end))"
        guard out.range(of: "\(plus)|\(minus)", options: [.regularExpression, .caseInsensitive]) != nil else { return text }
        replace("\(edge)C plus plus\(end)", "C++")
        // Spanish and Portuguese tell the time like this: "las 10 menos 5".
        for (word, sign) in [(plus, "+"), (minus, "-")] {
            while let found = out.range(of: "\(edge)(?<!(?:las|la|às|as|à|le) )\(number)\\s*(?:\(word))\\s*(?=\(number))", options: [.regularExpression, .caseInsensitive]) {
                let left = out[found].prefix { !$0.isWhitespace }.replacingOccurrences(of: "(?:\(word))$", with: "", options: [.regularExpression, .caseInsensitive]), rest = String(out[found.upperBound...])
                let right = rest.range(of: "^\(number)", options: [.regularExpression, .caseInsensitive])!
                out.replaceSubrange(found.lowerBound..., with: digits(left) + " \(sign) " + digits(String(rest[right])) + rest[right.upperBound...])
            }
        }
        replace("([+-] \\d[\\d.,]*) (?:ist gleich|gleich|equals|is equal to) (?=\\d)", "$1 = ")
        replace("\(edge)(?:\(minus))\\s*(?=\\d[\\d.,]*\\s*(?:\(degrees)))", "-")
        return out
    }
    private static func digits(_ word: String) -> String { words[word.lowercased()].map(String.init) ?? word }
}
