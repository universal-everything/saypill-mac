import Foundation

/// Writes emojis for their names. The names are also normal words, so where they stand decides:
/// "heart emoji" always counts. "Haha", "LOL" and "double heart" can't mean anything else, so they count too.
/// All others only count by themselves: "See you tomorrow. Heart." or "…, heart, sparkles". "My heart hurts" stays as it is.
enum SpokenEmoji {
    /// Everyday things that people also say as a whole answer ("Coffee."), and words that only describe a face. They need the word "emoji", except names with an equals sign.
    /// The iPhone app has the same rules and names: changes belong in both.
    static let needsWord: Set<String> = ["😂", "😀", "😊", "😎", "🤔", "😢", "😭", "😡", "😱", "😴", "🥳", "😇", "🤗", "☀️", "🌈", "🎂", "🎁", "⚠️", "💡", "👀", "🌹", "☕", "🍕", "🍺", "🐶", "🐱", "💩", "👻", "🙈",
                                         "🤖", "💻", "📱", "🧠", "📈", "📉", "🎯", "📌", "📅", "⏰", "📧", "🔗", "🔒", "⚡", "🐛", "🛠️", "🏆", "💰", "💸", "🚨", "🚩",
                                         "🥰", "😅", "😁", "🥺", "🥹", "😳", "🤩", "🙃", "😬", "🤯", "🫠", "🫡", "🤓", "🤡", "💀", "🤢", "🤮", "🥵", "🥶", "😈", "😏", "😋", "😩", "🤪", "🤭",
                                         "😒", "😌", "🫣", "🤬", "✌️", "🤙", "🤌", "💅", "🎈", "🥂", "🍷", "🍻", "🌸", "💐", "🎄", "🎵", "🎶", "🎧", "🎮", "📸", "🏠", "🚗", "✈️", "🌴", "🌍", "🌙", "❄️", "⚽", "👑", "💎", "💥", "👶", "🦄", "🦋"]
    /// "The emoji calendar" and "der Emoji-Link" are things with emojis. In languages that say it this way, these names only count before the word "emoji".
    static let onlyBefore: Set<String> = ["💻", "📱", "📅", "📧", "🔗", "🐛", "🎮", "🎵", "🎶", "📸", "🌍", "📌", "🛠️", "🎯"], nameFirst: Set<String> = ["en", "de", "nl", "da", "sv", "fi", "et", "hu", "ja", "zh", "ko", "nb", "tr", "hi"]
    /// The word itself. "Emojis" stays: "these are cool emojis" isn't about one of them.
    /// Speech models write the Arabic one in many ways: "إي موجي", "أي موج", "إيموجينار". "يموج" is a verb.
    /// German joins it to the name: "Herzemoji". And speech models spell it in many ways: "Emochi", "E-Moji", "Emotji", "Emoje".
    private static let itself = "(?:(?:[eé]-?mo(?:ji|j[eé]|[iy]e|uje|lje|ch[iy]|[dt]ji|[dt]sch[iy]|tchi|dzi)|e moji|imoji)(?:e|n|t|d|a|en|et|ul|le|si|sini|yi|ye)?(?![\\p{L}\\p{N}])|絵文字|이모지|이모티콘|表情(?:符号|符號)?)"
    private static let word = "\(itself)|(?:(?:smiley|smilie|emoticon|emotikon|emotikón|smajl|smaidiņ|smaili|hymiö|šypsen|buźk|faccin|эмодз[ие]|емоджи|емодзі|смайл|εμότζι|φατσούλ|емоџи|емотикон|смајли|emodži|smajli)(?!s(?!\\p{L}))\\p{L}{0,4}(?:[ -]faces?)?)(?![\\p{L}\\p{N}])|[إأا]ي ?موجي|[إأا]ي ?موج(?!\\p{L})|biểu tượng cảm xúc|[إأاآ]ی?موجی|شکلک|(?:[इईएऐ]मोजी|[इईएऐ]मोजि|स्माइली)(?![\\p{L}\\p{M}])|[อไ][ีิ]?โม[จซ][ิี]|อีโมติคอน"
    /// What speech models write when they don't recognize the word "emoji". Many of these mean something else, so they only count right after a name that starts a new part of the sentence, and only at its end: "See you tomorrow, wine glass MOG."
    private static let heard = ["en": "i?m[ol]g", "de": "[eé]-?mo(?:ll?i(?:e|er|ert|é)?|tie)", "nl": "emotie"]
    private static let links = "(?:mit|von|with|of|a|de|du|del|de la|la|el|le|un|una|une|con|di|do|da|com|met|van|z|ze|s|se|sa|с|со|з|із|på|med|av|af|cu|cu o|hình|ir|su|dengan|са|sa|با|از|με|της|του|مع)"
    /// Laughing is written in many ways.
    private static let laughing: [(String, String)] = [("😂", "ha(?:[ -]?ha)+h*|(?:ja){2,}ja|ха(?:[ -]?ха)+|χα(?:[ -]?χα)+|ها(?: ?ها)+|ه{3,}"), ("🤣", "lol|l-o-l|l\\.o\\.l\\.|rofl")]
    private static let laughsInAsia = "ฮ่า(?: ?ฮ่า)+|ฮ่า ?ๆ(?: ?ๆ)*|(?<![\\p{L}\\p{M}])हा(?:[ -]?हा)+(?![\\p{L}\\p{M}\\p{N}])|(?<![\\p{L}\\p{N}])wk(?:wk)+w?k?(?![\\p{L}\\p{N}])|ハハハ+|ははは+|하하+|ㅋㅋ+|哈哈+"

    /// `languages`: in which names are looked for. English is always one of them, because everybody says "sparkles". `keep`: words of the user's own dictionary.
    static func apply(to text: String, languages: [String], keep: [String] = []) -> String {
        let words = Words(text)
        let books = (languages.map(Translation.base) + ["en"]).reduce(into: [String]()) { if !$0.contains($1), names[$1] != nil { $0.append($1) } }.map { Found(book($0), in: words) }
        let kept = Set(keep.map { $0.lowercased() })
        var out = text
        func put(_ found: String, _ base: UInt32) -> String? {
            guard !kept.contains(found.lowercased()) else { return nil }
            for book in books { if let n = book.number(of: found) { return mark(n, base) } }
            return nil
        }
        // "Haha emoji": some names don't need the word, but many people say it all the same.
        func withoutExtra(_ text: String) -> String { replace(extra, in: text) { m, part in part(m, nil).map { String($0.unicodeScalars.first!) } } }
        out = replace(laugh, in: out) { m, part in part(m, "lol") != nil ? mark(all.firstIndex(of: "🤣")!, alone) : mark(all.firstIndex(of: "😂")!, alone) }
        out = withoutExtra(out)
        // In the middle of a sentence, and then those that can't be anything else.
        for book in books { guard let named = book.named else { continue }; out = replace(named, in: out, near: anyWord) { m, part in part(m, "name").flatMap { book.number(of: $0) }.map { mark($0, inline) } } }
        for book in books { guard let ending = book.ending else { continue }; out = replace(ending, in: out, near: Self.ending(book.code)) { m, part in part(m, "name").flatMap { book.number(of: $0) }.map { mark($0, inline) } } }
        for book in books { guard let clear = book.clear else { continue }; out = replace(clear, in: out) { m, part in part(m, "name").flatMap { put($0, alone) } } }
        out = withoutExtra(out)
        // By themselves, up to the end of the sentence.
        let item = "(?:" + (["[\u{E000}-\u{E1FF}]"] + books.compactMap(\.single)).joined(separator: "|") + ")"
        // Thai has no comma, a space is the pause.
        if let run = regex("(?<=^|[.!?…:;。।！？؟؛\\n]\\s{0,3}|\\p{Thai}\\s{1,3}|(?<comma>[,，、،])\\s{0,3})\(item)(?:(?:\\s*[,，、،.。।]\\s*|\\s+)\(item))*(?=\\s*(?:[.!…。।！\\n]|$))"), let one = regex(item) {
            out = replace(run, in: out) { m, part in
                guard let range = Range(m.range, in: out), !isList(out[..<range.lowerBound]) else { return nil }
                // "Hati-hati" means "take care", and "hati" is the heart.
                if out[range].lowercased().contains("hati hati") { return nil }
                var failed = false
                let new = replace(one, in: String(out[range])) { m, part in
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
        let parts = before.split(whereSeparator: { ".!?…。।！？؟\n".contains($0) }).last?.split(whereSeparator: { ",，、،".contains($0) }).filter { $0.contains { !$0.isWhitespace } } ?? []
        return parts.count > 1 && parts.last!.split(separator: " ").count < 2 && !parts.last!.unicodeScalars.contains { 0xE000...0xE1FF ~= $0.value }
    }
    /// Nobody writes a comma before an emoji or a full stop after it.
    private static func tidy(_ text: String) -> String {
        let M = "[\u{E000}-\u{E0FF}]", A = "[\u{E100}-\u{E1FF}]"
        var out = replace(regex("(?<=^|[.!?…。।！？؟,，、،\u{E000}-\u{E0FF}]\\s{0,3})\(A)(?=\\s*(?:[.,，、،。।!！]|$))", cached: true)!, in: text) { m, part in part(m, nil).map { String(UnicodeScalar($0.unicodeScalars.first!.value - 0x100)!) } }
        for (pattern, new) in [("(\(M))(?:\\s*[,，、،.。।]\\s*|\\s+)(?=\(M))", "$1"), ("(?<=[\\p{L}\\p{N}]\\p{M}{0,3})\\s*[,，、،]\\s*(\(M))", " $1"), ("[,，、،]\\s*(\(M))", "$1"), ("(^|[.!?…。।！？؟]\\s*)(\(M)+)[!！]", "$1$2"), ("(\(M))\\s*[,，、،.。।]+", "$1")] {
            let r = regex(pattern, cached: true)!
            out = r.stringByReplacingMatches(in: out, range: NSRange(out.startIndex..., in: out), withTemplate: new)
        }
        out = replace(regex("(?<=[\\p{Han}\\p{Hiragana}\\p{Katakana}]) (?=\(M))", cached: true)!, in: out) { _, _ in "" }
        return replace(regex("(^|[.!?…]\\s*)(\(M)+\\s*)(?<letter>\\p{Ll})", cached: true)!, in: out) { m, part in part(m, nil).map { $0.dropLast() + $0.suffix(1).uppercased() } }.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: Names

    /// Every emoji once. A mark is its number in here.
    static let all: [String] = names["en"]!.components(separatedBy: ";").map { String($0.trimmingCharacters(in: .whitespacesAndNewlines).prefix { $0 != " " }) }
    static func entries(_ code: String) -> [(emoji: String, name: String, isClear: Bool, isAlone: Bool, isMisheard: Bool)] {
        names[code]!.components(separatedBy: ";").flatMap { entry -> [(String, String, Bool, Bool, Bool)] in
            let entry = entry.trimmingCharacters(in: .whitespacesAndNewlines), emoji = String(entry.prefix { $0 != " " })
            return entry.dropFirst(emoji.count).split(separator: ",").map { let name = $0.trimmingCharacters(in: .whitespaces); return (emoji, "+=~".contains(name.prefix(1)) ? String(name.dropFirst()) : name, name.hasPrefix("+"), name.hasPrefix("="), name.hasPrefix("~")) }
        }
    }
    /// The words of a text, to find out quickly which of the many names can be in it at all.
    private struct Words {
        let all: String, sorted: [String]
        init(_ text: String) { all = SpokenEmoji.folded(text); sorted = Set(all.split { !$0.isLetter && !$0.isNumber }.map(String.init)).sorted() }
        func hasWord(startingWith start: String) -> Bool {
            var low = 0, high = sorted.count
            while low < high { let middle = (low + high) / 2; if sorted[middle] < start { low = middle + 1 } else { high = middle } }
            return low < sorted.count && sorted[low].hasPrefix(start)
        }
    }
    private static func folded(_ text: String) -> String {
        [("ё", "е"), ("œ", "oe"), ("أ", "ا"), ("إ", "ا"), ("آ", "ا"), ("ς", "σ"), ("i\u{307}", "i"), ("ı", "i"), ("\u{200C}", " ")].reduce(withoutDots(text.lowercased())) { $0.replacingOccurrences(of: $1.0, with: $1.1) }
    }
    /// Hindi is written with and without the dot below ("फ़ोन", "फोन"), and with ँ or ं. A letter with its dot can also be one character.
    private static func withoutDots(_ text: String) -> String {
        guard text.unicodeScalars.contains(where: { 0x900...0x97F ~= $0.value }) else { return text }
        return text.unicodeScalars.reduce(into: "") { out, c in
            if c == "\u{93C}" { return }
            out.unicodeScalars.append(c == "\u{901}" ? "\u{902}" : dotted[c] ?? c)
        }
    }
    private static let dotted: [Unicode.Scalar: Unicode.Scalar] = ["\u{958}": "\u{915}", "\u{959}": "\u{916}", "\u{95A}": "\u{917}", "\u{95B}": "\u{91C}", "\u{95C}": "\u{921}", "\u{95D}": "\u{922}", "\u{95E}": "\u{92B}"]
    /// The names of one language. No patterns are kept: for all names they would take many megabytes, and the keyboard has little memory.
    private final class Book: @unchecked Sendable {
        struct Name { let text: String, number: Int, isClear: Bool, isSingle: Bool, isSecond: Bool, start: String }
        let code: String, list: [Name], exact: [String: Int]
        /// Next to the word "emoji", names have the endings of the language: "trauriger Smiley", "emoji serca".
        let cut: Int, tail: Int
        var isAsian: Bool { ["ja", "zh", "ko", "th"].contains(code) }
        init(_ code: String) {
            let (cut, tail) = switch code { case "de", "da", "sv", "nb": (0, 2); case "nl": (0, 1); case "fr", "es", "it", "pt": (1, 1); case "en", "vi", "ar", "ja", "zh", "ko", "tr", "hi", "id", "fa", "th": (0, 0); default: (1, 3) }
            let numbers = Dictionary(uniqueKeysWithValues: SpokenEmoji.all.enumerated().map { ($1, $0) })
            (self.code, self.cut, self.tail) = (code, cut, tail)
            list = SpokenEmoji.entries(code).sorted { $0.name.count > $1.name.count }.map { one in
                let words = SpokenEmoji.folded(one.name).split { !$0.isLetter && !$0.isNumber }
                return Name(text: one.name, number: numbers[one.emoji]!, isClear: one.isClear, isSingle: one.isClear || one.isAlone || !one.isMisheard && !SpokenEmoji.needsWord.contains(one.emoji),
                            isSecond: !SpokenEmoji.nameFirst.contains(code) || !SpokenEmoji.onlyBefore.contains(one.emoji), start: String(words.count > 1 ? words[0] : words[0].dropLast(cut)))
            }
            exact = Dictionary(list.map { (SpokenEmoji.plain($0.text), $0.number) }, uniquingKeysWith: { a, _ in a })
        }
        func pattern(_ name: String) -> String {
            // "Wineglass", "Blueheart": speech models join words.
            let name = NSRegularExpression.escapedPattern(for: name).replacingOccurrences(of: " ", with: isAsian ? "\\s*" : "[\\s-]*").replacingOccurrences(of: "’", with: "[’'ʼ]").replacingOccurrences(of: "œ", with: "(?:œ|oe)").replacingOccurrences(of: "ё", with: "[её]")
            if code == "hi" {
                return SpokenEmoji.withoutDots(name).unicodeScalars.reduce(into: "") { out, c in
                    if c == "\u{902}" { out += "[\u{901}\u{902}]" } else if let one = SpokenEmoji.dotted.first(where: { $0.value == c })?.key { out += "(?:\(c)\u{93C}?|\(one))" } else { out.unicodeScalars.append(c) }
                }
            }
            // Persian half spaces are often written as spaces, or left out.
            if code == "fa" { return name.replacingOccurrences(of: "\u{200C}", with: "[\\s\u{200C}]?").replacingOccurrences(of: "[\\s-]*", with: "[\\s\u{200C}-]*") }
            if code == "tr" { return name.replacingOccurrences(of: "[ıiIİ]", with: "[ıiIİ]", options: .regularExpression) }
            // Speech models leave out or swap the small marks on an alef, and mix up "لأعلى" and "الأعلى".
            return code != "ar" ? name : name.replacingOccurrences(of: "[اأإآ]", with: "[اأإآ]", options: .regularExpression).replacingOccurrences(of: "ل[اأإآ]على", with: "(?:ل|ال|لل)[اأإآ]على")
        }
        func bent(_ name: String) -> String {
            guard tail > 0, name.split(separator: " ").last!.count > 3 else { return pattern(name) }
            return pattern(String(name.dropLast(cut))) + "\\p{L}{0,\(tail)}"
        }
    }
    /// The names that can be in a text, and the patterns that find them.
    private struct Found {
        /// With the word "emoji", clear by themselves, and the pattern of those that have to stand alone. Nil: none of them is in the text.
        let named: NSRegularExpression?, ending: NSRegularExpression?, clear: NSRegularExpression?, single: String?
        var code: String { book.code }
        private let book: Book, list: [Book.Name]
        init(_ book: Book, in words: Words) {
            let asian = book.isAsian, code = book.code, whole = !asian && code != "ar"
            // Languages without spaces, and Arabic with its article in front of the word.
            let list = book.list.filter { whole ? words.hasWord(startingWith: $0.start) : words.all.contains($0.start) }
            (self.book, self.list) = (book, list)
            let before = asian ? "" : code == "hi" ? "(?<![\\p{L}\\p{M}\\p{N}])" : "(?<![\\p{L}\\p{N}])" + (code == "ar" ? "(?:ال)?" : ""), after = asian ? "" : code == "hi" ? "(?![\\p{L}\\p{M}\\p{N}])" : "(?![\\p{L}\\p{N}])"
            func any(_ names: [Book.Name], _ pattern: (String) -> String) -> String? { names.isEmpty ? nil : names.map { pattern($0.text) }.joined(separator: "|") }
            let link = asian ? "\\s*(?:の|的|한|하는|-)?\\s*" : code == "hi" ? "[\\s-]*(?:(?:वाला|वाली|वाले|का|की|के)\\s+)?" : "[\\s-]*", word = "(?:\(SpokenEmoji.word))"
            let first = any(list, book.bent).map { "(?:(?<name>\($0))\(link)\(word)" } ?? "(?:(?<name>(?!))"
            let second = any(list.filter(\.isSecond), book.bent).map { "|\(word)\(asian ? "\\s*" : "[\\s-]\(code == "ar" ? "*" : "+")(?:\(SpokenEmoji.links)\\s+){0,2}(?:d’|d')?")(?<second>\($0))\(code == "th" ? SpokenEmoji.thaiEdge : after))" } ?? "|(?<second>(?!)))"
            named = list.isEmpty ? nil : SpokenEmoji.regex(before + first + second)!
            // Thai has no spaces, but iOS knows its words: "ไฟ" (fire) isn't in "ไฟฉาย" (torch).
            let start = code == "th" ? SpokenEmoji.thaiEdge : before, end = code == "th" ? SpokenEmoji.thaiEdge : after
            ending = asian ? nil : any(list, book.bent).map { SpokenEmoji.regex("(?<=^|[.,!?…:;]\\s{0,3})(?<name>\($0)),?[\\s-]*(?:\(word)\(SpokenEmoji.heard[code].map { "|(?:\($0))" } ?? ""))(?=\\s*(?:[.,!?…]|$))")! }
            clear = any(list.filter(\.isClear), book.pattern).map { SpokenEmoji.regex("\(start)(?<name>\($0))\(end)")! }
            single = any(list.filter(\.isSingle), book.pattern).map { "\(start)(?:\($0))\(end)" }
        }
        func number(of found: String) -> Int? {
            if let n = book.exact[SpokenEmoji.plain(found)] { return n }
            let all = NSRange(found.startIndex..., in: found)
            return list.first { SpokenEmoji.regex("^\(book.bent($0.text))$")!.firstMatch(in: found, range: all) != nil }?.number
        }
    }
    private static func plain(_ name: String) -> String {
        name.lowercased().replacingOccurrences(of: "[\\s-]+", with: " ", options: .regularExpression).replacingOccurrences(of: "[’ʼ]", with: "'", options: .regularExpression).replacingOccurrences(of: "ё", with: "е").replacingOccurrences(of: "œ", with: "oe")
    }
    private static let laugh = regex("(?<![\\p{L}\\p{N}])(?:(?:\(laughing[0].1))|(?<lol>\(laughing[1].1)))(?:(?![\\p{L}\\p{N}])|(?=\(itself)))|(?:\(laughsInAsia))")!
    private static let thaiEdge = "(?w:\\b)"
    private static let extra = regex("[\u{E000}-\u{E0FF}](?:[\\s-]*(?:の|的)?|\\s*[,，、،]\\s*(?=\(itself)\\s*(?:[.!?…。।！？]|$)))\(itself)")!
    private static let anyWord = regex(word)!
    /// The word "emoji" at the end of a part of the sentence, also as `heard`.
    private static func ending(_ code: String) -> NSRegularExpression { regex("(?:\(word)\(heard[code].map { "|(?:\($0))(?![\\p{L}\\p{N}])" } ?? ""))(?=\\s*(?:[.,!?…]|$))", cached: true)! }
    private static let lock = NSLock()
    nonisolated(unsafe) private static var books: [String: Book] = [:], patterns: [String: NSRegularExpression] = [:]
    private static func book(_ code: String) -> Book { lock.withLock { if let known = books[code] { return known }; let new = Book(code); books[code] = new; return new } }
    private static func regex(_ pattern: String, cached: Bool = false) -> NSRegularExpression? {
        func make() -> NSRegularExpression? { try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) }
        guard cached else { return make() }
        return lock.withLock { if let known = patterns[pattern] { return known }; let new = make(); patterns[pattern] = new; return new }
    }

    /// `new` gets the match and a way to read its parts, nil for all of it. Nil leaves the match as it is.
    /// `near`: looks only around the places where this is found. The names are a long list, and dictations can be hours long.
    private static func replace(_ regex: NSRegularExpression, in text: String, near: NSRegularExpression? = nil, _ new: (NSTextCheckingResult, (NSTextCheckingResult, String?) -> String?) -> String?) -> String {
        var out = text
        func part(_ m: NSTextCheckingResult, _ name: String?) -> String? {
            var range = name.map { m.range(withName: $0) } ?? m.range
            if name == "name", range.location == NSNotFound, regex.pattern.contains("?<second>") { range = m.range(withName: "second") }
            return Range(range, in: text).map { String(text[$0]) }
        }
        let whole = NSRange(text.startIndex..., in: text)
        var places = [whole]
        if let near {
            places = near.matches(in: text, range: whole).reduce(into: []) { all, m in
                let from = max(0, m.range.location - 80), to = min(whole.length, m.range.upperBound + 80)
                if let last = all.last, last.upperBound >= from { all[all.count - 1] = NSRange(location: last.location, length: to - last.location) } else { all.append(NSRange(location: from, length: to - from)) }
            }
        }
        // The edges of such a place are not the edges of the text.
        for m in places.flatMap({ regex.matches(in: text, options: [.withTransparentBounds, .withoutAnchoringBounds], range: $0) }).reversed() { if let word = new(m, part), let range = Range(m.range, in: text) { out.replaceSubrange(range, with: word) } }
        return out
    }
}
