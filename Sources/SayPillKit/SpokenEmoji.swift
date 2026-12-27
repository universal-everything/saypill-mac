import Foundation

/// Writes emojis for their names. The names are also normal words, so where they stand decides:
/// "heart emoji" always counts. "Haha", "LOL" and "double heart" can't mean anything else, so they count too.
/// All others only count by themselves: "See you tomorrow. Heart." or "…, heart, sparkles". "My heart hurts" stays as it is.
enum SpokenEmoji {
    /// Everyday things that people also say as a whole answer ("Coffee."), and words that only describe a face. They need the word "emoji", except names with an equals sign.
    /// The iPhone app has the same rules and names: changes belong in both.
    static let needsWord: Set<String> = ["😂", "😀", "😊", "😎", "🤔", "😢", "😭", "😡", "😱", "😴", "🥳", "😇", "🤗", "☀️", "🌈", "🎂", "🎁", "⚠️", "💡", "👀", "🌹", "☕", "🍕", "🍺", "🐶", "🐱", "💩", "👻", "🙈"]
    /// The word itself. "Emojis" stays: "these are cool emojis" isn't about one of them.
    /// Speech models write the Arabic one in many ways: "إي موجي", "أي موج", "إيموجينار". "يموج" is a verb.
    private static let word = "(?:[eé]moji(?:n|t|d|a|en|et|ul|le)?|(?:smiley|smilie|emoticon|emotikon|emotikón|smajl|smaidiņ|smaili|hymiö|šypsen|buźk|faccin|эмодзи|емоджи|емодзі|смайл|εμότζι|φατσούλ)(?!s(?!\\p{L}))\\p{L}{0,4}(?:[ -]faces?)?)(?![\\p{L}\\p{N}])|[إأا]ي ?موجي|[إأا]ي ?موج(?!\\p{L})|絵文字|이모지|이모티콘|表情(?:符号|符號)?|biểu tượng cảm xúc"
    private static let links = "(?:mit|von|with|of|a|de|du|del|de la|la|el|le|un|una|une|con|di|do|da|com|met|van|z|ze|s|se|sa|с|со|з|із|på|med|av|af|cu|cu o|hình|ir|su|με|της|του|مع)"
    /// Laughing is written in many ways.
    private static let laughing: [(String, String)] = [("😂", "ha(?:[ -]?ha)+h*|(?:ja){2,}ja|ха(?:[ -]?ха)+|χα(?:[ -]?χα)+|ها(?: ?ها)+|ه{3,}"), ("🤣", "lol|l-o-l|l\\.o\\.l\\.|rofl")]
    private static let laughsInAsia = "ハハハ+|ははは+|하하+|ㅋㅋ+|哈哈+"

    /// `languages`: in which names are looked for. English is always one of them, because everybody says "sparkles". `keep`: words of the user's own dictionary.
    static func apply(to text: String, languages: [String], keep: [String] = []) -> String {
        let books = (languages.map(Translation.base) + ["en"]).reduce(into: [String]()) { if !$0.contains($1), names[$1] != nil { $0.append($1) } }.map(book)
        let kept = Set(keep.map { $0.lowercased() })
        var out = text
        func put(_ found: String, _ base: UInt32) -> String? {
            guard !kept.contains(found.lowercased()) else { return nil }
            for book in books { if let n = book.number(of: found) { return mark(n, base) } }
            return nil
        }
        // In the middle of a sentence, and then those that can't be anything else.
        for book in books { out = replace(book.named, in: out) { m, part in part(m, "name").flatMap { book.number(of: $0) }.map { mark($0, inline) } } }
        for book in books { out = replace(book.clear, in: out) { m, part in part(m, "name").flatMap { put($0, alone) } } }
        out = replace(laugh, in: out) { m, part in part(m, "lol") != nil ? mark(all.firstIndex(of: "🤣")!, alone) : mark(all.firstIndex(of: "😂")!, alone) }
        // By themselves, up to the end of the sentence.
        let item = "(?:[\u{E000}-\u{E1FF}]|" + books.map(\.single).joined(separator: "|") + ")"
        if let run = regex("(?<=^|[.!?…:;。！？؟؛\\n]\\s{0,3}|(?<comma>[,，、،])\\s{0,3})\(item)(?:(?:\\s*[,，、،.。]\\s*|\\s+)\(item))*(?=\\s*(?:[.!…。！\\n]|$))", cached: true) {
            out = replace(run, in: out) { m, part in
                guard let range = Range(m.range, in: out), !isList(out[..<range.lowerBound]) else { return nil }
                var failed = false
                let new = replace(regex(item, cached: true)!, in: String(out[range])) { m, part in
                    guard let found = part(m, nil) else { return nil }
                    if found.unicodeScalars.first.map({ 0xE000...0xE1FF ~= $0.value }) == true { return found }
                    let new = put(found, alone); if new == nil { failed = true }; return new
                }
                return failed ? nil : new
            }
        }
        guard out.unicodeScalars.contains(where: { 0xE000...0xE1FF ~= $0.value }) else { return text }
        return write(tidy(out))
    }

    // MARK: Text with marks in place of the emojis

    private static let alone: UInt32 = 0xE000, inline: UInt32 = 0xE100
    private static func mark(_ n: Int, _ base: UInt32) -> String { String(UnicodeScalar(base + UInt32(n))!) }
    private static func write(_ text: String) -> String {
        text.unicodeScalars.reduce(into: "") { out, c in if 0xE000...0xE1FF ~= c.value { out += all[Int(c.value & 0xFF)] } else { out.unicodeScalars.append(c) } }
    }
    /// "Eggs, milk, fire." is a shopping list.
    private static func isList(_ before: Substring) -> Bool {
        guard let last = before.last(where: { !$0.isWhitespace }), ",，、،".contains(last) else { return false }
        let parts = before.split(whereSeparator: { ".!?…。！？؟\n".contains($0) }).last?.split(whereSeparator: { ",，、،".contains($0) }).filter { $0.contains { !$0.isWhitespace } } ?? []
        return parts.count > 1 && parts.last!.split(separator: " ").count < 2 && !parts.last!.unicodeScalars.contains { 0xE000...0xE1FF ~= $0.value }
    }
    /// Nobody writes a comma before an emoji or a full stop after it.
    private static func tidy(_ text: String) -> String {
        let M = "[\u{E000}-\u{E0FF}]", A = "[\u{E100}-\u{E1FF}]"
        var out = replace(regex("(?<=^|[.!?…。！？؟,，、،]\\s{0,3})\(A)(?=\\s*(?:[.,，、،。!！]|$))", cached: true)!, in: text) { m, part in part(m, nil).map { String(UnicodeScalar($0.unicodeScalars.first!.value - 0x100)!) } }
        for (pattern, new) in [("(\(M))(?:\\s*[,，、،.。]\\s*|\\s+)(?=\(M))", "$1"), ("(?<=[\\p{L}\\p{N}]\\p{M}{0,3})\\s*[,，、،]\\s*(\(M))", " $1"), ("[,，、،]\\s*(\(M))", "$1"), ("(^|[.!?…。！？؟]\\s*)(\(M)+)[!！]", "$1$2"), ("(\(M))\\s*[,，、،.。]+", "$1")] {
            let r = regex(pattern, cached: true)!
            out = r.stringByReplacingMatches(in: out, range: NSRange(out.startIndex..., in: out), withTemplate: new)
        }
        out = replace(regex("(?<=[\\p{Han}\\p{Hiragana}\\p{Katakana}]) (?=\(M))", cached: true)!, in: out) { _, _ in "" }
        return replace(regex("(^|[.!?…]\\s*)(\(M)+\\s*)(?<letter>\\p{Ll})", cached: true)!, in: out) { m, part in part(m, nil).map { $0.dropLast() + $0.suffix(1).uppercased() } }.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: Names

    /// Every emoji once. A mark is its number in here.
    static let all: [String] = names["en"]!.components(separatedBy: ";").map { String($0.trimmingCharacters(in: .whitespacesAndNewlines).prefix { $0 != " " }) }
    static func entries(_ code: String) -> [(emoji: String, name: String, isClear: Bool, isAlone: Bool)] {
        names[code]!.components(separatedBy: ";").flatMap { entry -> [(String, String, Bool, Bool)] in
            let entry = entry.trimmingCharacters(in: .whitespacesAndNewlines), emoji = String(entry.prefix { $0 != " " })
            return entry.dropFirst(emoji.count).split(separator: ",").map { let name = $0.trimmingCharacters(in: .whitespaces); return (emoji, "+=".contains(name.prefix(1)) ? String(name.dropFirst()) : name, name.hasPrefix("+"), name.hasPrefix("=")) }
        }
    }
    private final class Book: @unchecked Sendable {
        /// With the word "emoji", clear by themselves, and the pattern of those that have to stand alone.
        let named: NSRegularExpression, clear: NSRegularExpression, single: String
        private let exact: [String: Int], stems: [(NSRegularExpression, Int)]
        init(_ code: String) {
            let asian = ["ja", "zh", "ko"].contains(code), list = SpokenEmoji.entries(code).sorted { $0.name.count > $1.name.count }
            let before = asian ? "" : "(?<![\\p{L}\\p{N}])" + (code == "ar" ? "(?:ال)?" : ""), after = asian ? "" : "(?![\\p{L}\\p{N}])"
            func pattern(_ name: String) -> String {
                let name = NSRegularExpression.escapedPattern(for: name).replacingOccurrences(of: " ", with: asian ? "\\s*" : "[\\s-]+").replacingOccurrences(of: "’", with: "[’'ʼ]").replacingOccurrences(of: "œ", with: "(?:œ|oe)").replacingOccurrences(of: "ё", with: "[её]")
                // Speech models leave out or swap the small marks on an alef, and mix up "لأعلى" and "الأعلى".
                return code != "ar" ? name : name.replacingOccurrences(of: "[اأإآ]", with: "[اأإآ]", options: .regularExpression).replacingOccurrences(of: "ل[اأإآ]على", with: "(?:ل|ال|لل)[اأإآ]على")
            }
            // Next to the word "emoji", names have the endings of the language: "trauriger Smiley", "emoji serca".
            let (cut, tail) = switch code { case "de", "da", "sv": (0, 2); case "nl": (0, 1); case "fr", "es", "it", "pt": (1, 1); case "en", "vi", "ar", "ja", "zh", "ko": (0, 0); default: (1, 3) }
            func bent(_ name: String) -> String {
                guard tail > 0, name.split(separator: " ").last!.count > 3 else { return pattern(name) }
                return pattern(String(name.dropLast(cut))) + "\\p{L}{0,\(tail)}"
            }
            let any = "(?<name>" + list.map { bent($0.name) }.joined(separator: "|") + ")"
            let link = asian ? "\\s*(?:の|的|한|하는|-)?\\s*" : "[\\s-]+"
            named = SpokenEmoji.regex("\(before)(?:\(any)\(link)(?:\(SpokenEmoji.word))|(?:\(SpokenEmoji.word))\(asian ? "\\s*" : "[\\s-]\(code == "ar" ? "*" : "+")(?:\(SpokenEmoji.links)\\s+){0,2}(?:d’|d')?")\(any.replacingOccurrences(of: "?<name>", with: "?<second>"))\(after))")!
            clear = SpokenEmoji.regex("\(before)(?<name>\(list.filter(\.isClear).map { pattern($0.name) }.joined(separator: "|")))\(after)")!
            single = "\(before)(?:" + list.filter { $0.isClear || $0.isAlone || !SpokenEmoji.needsWord.contains($0.emoji) }.map { pattern($0.name) }.joined(separator: "|") + ")\(after)"
            exact = Dictionary(list.map { (Self.plain($0.name), SpokenEmoji.all.firstIndex(of: $0.emoji)!) }, uniquingKeysWith: { a, _ in a })
            stems = list.map { (SpokenEmoji.regex("^\(bent($0.name))$")!, SpokenEmoji.all.firstIndex(of: $0.emoji)!) }
        }
        private static func plain(_ name: String) -> String {
            name.lowercased().replacingOccurrences(of: "[\\s-]+", with: " ", options: .regularExpression).replacingOccurrences(of: "[’ʼ]", with: "'", options: .regularExpression).replacingOccurrences(of: "ё", with: "е").replacingOccurrences(of: "œ", with: "oe")
        }
        func number(of found: String) -> Int? {
            if let n = exact[Self.plain(found)] { return n }
            let all = NSRange(found.startIndex..., in: found)
            return stems.first { $0.0.firstMatch(in: found, range: all) != nil }?.1
        }
    }
    private static let laugh = regex("(?<![\\p{L}\\p{N}])(?:(?:\(laughing[0].1))|(?<lol>\(laughing[1].1)))(?![\\p{L}\\p{N}])|(?:\(laughsInAsia))")!
    private static let lock = NSLock()
    nonisolated(unsafe) private static var books: [String: Book] = [:], patterns: [String: NSRegularExpression] = [:]
    private static func book(_ code: String) -> Book { lock.withLock { if let known = books[code] { return known }; let new = Book(code); books[code] = new; return new } }
    fileprivate static func regex(_ pattern: String, cached: Bool = false) -> NSRegularExpression? {
        func make() -> NSRegularExpression? { try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) }
        guard cached else { return make() }
        return lock.withLock { if let known = patterns[pattern] { return known }; let new = make(); patterns[pattern] = new; return new }
    }

    /// `new` gets the match and a way to read its parts, nil for all of it. Nil leaves the match as it is.
    private static func replace(_ regex: NSRegularExpression, in text: String, _ new: (NSTextCheckingResult, (NSTextCheckingResult, String?) -> String?) -> String?) -> String {
        var out = text
        func part(_ m: NSTextCheckingResult, _ name: String?) -> String? {
            var range = name.map { m.range(withName: $0) } ?? m.range
            if name == "name", range.location == NSNotFound, regex.pattern.contains("?<second>") { range = m.range(withName: "second") }
            return Range(range, in: text).map { String(text[$0]) }
        }
        for m in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() { if let word = new(m, part), let range = Range(m.range, in: text) { out.replaceSubrange(range, with: word) } }
        return out
    }
}
