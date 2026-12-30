/// Keeps two dictations in a row from sticking together. Chinese and Japanese are written without spaces.
public enum Spacing {
    public static func needsSpace(after last: Character?, before next: Character?) -> Bool {
        guard let last, let next, !last.isWhitespace, !next.isNewline else { return false }
        return !"([{\"'“„‘‚/@#".contains(last) && !isUnspaced(last) && !isUnspaced(next) && !(isEmoji(last) && isEmoji(next))
    }
    /// Behind a dictation that goes in front of another word. Not before a comma or a full stop.
    public static func needsSpace(after last: Character?, beforeRest next: Character?) -> Bool {
        guard let next, next.isLetter || next.isNumber || "„(".contains(next) else { return false }
        return needsSpace(after: last, before: next)
    }
    public static func isEmoji(_ c: Character) -> Bool {
        guard let first = c.unicodeScalars.first?.properties else { return false }
        return first.isEmojiPresentation || first.isEmoji && c.unicodeScalars.count > 1
    }
    /// Many text fields change straight quotes, dashes and spaces by themselves.
    public static func isSame(_ a: String, _ b: String) -> Bool { plain(a) == plain(b) }
    private static func plain(_ text: String) -> String {
        String(text.map { c -> Character in
            switch c {
            case "‘", "’", "‚", "‹", "›": "'"
            case "“", "”", "„", "«", "»": "\""
            case "–", "—": "-"
            case "\u{a0}", "\u{202f}": " "
            default: c
            }
        })
    }
    private static func isUnspaced(_ c: Character) -> Bool {
        c.unicodeScalars.contains { (0x3000...0x30FF).contains($0.value) || (0x3400...0x9FFF).contains($0.value) || (0xFF00...0xFF65).contains($0.value) }
    }
}
