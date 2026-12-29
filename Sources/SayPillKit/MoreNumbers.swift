import Foundation
import NaturalLanguage

/// Number words become digits in Lithuanian, Norwegian and Persian, where TinyASR often writes them out: "trettiseks" is 36.
/// Only from ten, and never "hundreds of people" or "tusen takk". The iPhone app has the same file, so changes belong in both.
enum MoreNumbers {
    enum Part: Equatable {
        case unit(Int), teen(Int), ten(Int), hundreds(Int), hundred, thousand, and
        /// The end of a year in Lithuanian: "in the two thousand tenth years".
        case last(Int)
        /// Also another word, or "hundreds" and "thousands". By itself, it stays.
        case plural(Int)
    }

    /// `spoken`: the languages of the person, such as "nb". Danish looks the same as Norwegian to Apple.
    static func apply(to text: String, keep: [String] = [], locale: Locale = .current, spoken: [String] = ["lt", "nb", "fa"]) -> String {
        guard let language = language(of: text, spoken) else { return text }
        let all = pattern.matches(in: text, range: NSRange(text.startIndex..., in: text)).map { Range($0.range, in: text)! }
        let kept = keep.filter { !$0.isEmpty }.flatMap { text.ranges(of: $0, options: .caseInsensitive) }
        var out = text, end = all.count
        // From the end, so that the places before it stay right.
        while end > 0 {
            var found = false
            for start in max(0, end - 12)..<end where !found {
                let range = all[start].lowerBound..<all[end - 1].upperBound
                guard zip(all[start..<end], all[start..<end].dropFirst()).allSatisfy({ text[$0.upperBound..<$1.lowerBound].allSatisfy { " \u{a0}-\u{ad}".contains($0) } }), !kept.contains(where: { $0.overlaps(range) }) else { continue }
                let words = all[start..<end].map { text[$0].lowercased().replacingOccurrences(of: "\u{ad}", with: "") }, next = end < all.count ? text[all[end]].lowercased() : ""
                guard let value = value(words, language, next) else { continue }
                out.replaceSubrange(range, with: written(value, text, locale)); end = start; found = true
            }
            if !found { end -= 1 }
        }
        return out
    }
    private static let pattern = try! NSRegularExpression(pattern: "[\\p{L}\\p{N}\\p{M}\\u00AD]+")

    /// Apple's recognition doesn't know Lithuanian. But its words for ten and more are its own.
    private static func language(of text: String, _ spoken: [String]) -> String? {
        let small = text.lowercased()
        if spoken.contains("lt"), small.range(of: "dešimt?|(?:uo|y|io)lik|šimt|tūkstan", options: .regularExpression) != nil { return "lt" }
        if spoken.contains("fa"), small.contains(where: { "پچژگکی".contains($0) }) { return "fa" }  // letters that Arabic doesn't have
        return spoken.contains("nb") && NLLanguageRecognizer.dominantLanguage(for: text) == .norwegian ? "nb" : nil
    }
    private static func written(_ value: Int, _ text: String, _ locale: Locale) -> String {
        let number = value < 10_000 ? String(value) : value.formatted(.number.locale(Locale(components: { var c = Locale.Components(locale: locale); c.numberingSystem = Locale.NumberingSystem("latn"); return c }())))
        // With the digits the rest of the text has.
        guard text.unicodeScalars.contains(where: { 0x6F0...0x6F9 ~= $0.value }) else { return number }
        return String(String.UnicodeScalarView(number.unicodeScalars.map { 0x30...0x39 ~= $0.value ? Unicode.Scalar($0.value - 0x30 + 0x6F0)! : $0 }))
    }

    /// Nil unless all words together are one number from ten.
    static func value(_ words: [String], _ language: String, _ next: String = "") -> Int? {
        var parts: [Part] = []
        for word in words { guard let some = Self.parts(of: word, language) else { return nil }; parts += some }
        guard parts.first != .and, parts.last != .and, !(parts.count == 1 && isAlone(parts[0])) else { return nil }
        var isYear = false
        if case .last(let n)? = parts.last {  // "2010 metų", but not "the tenth"
            guard next.hasPrefix("met") else { return nil }
            parts[parts.count - 1] = n < 10 ? .unit(n) : n < 20 ? .teen(n) : .ten(n); isYear = true
        }
        // Years in pairs: "nitten åttifire"
        if language == "nb", case .teen(let first)? = parts.first, first > 10, parts.count > 1, let rest = sum(Array(parts.dropFirst())), 10..<100 ~= rest, parts[1] != .and { return first * 100 + rest }
        if language == "nb", parts.first == .ten(20), parts.count > 1, case let rest = Array(parts.dropFirst()), let value = sum(rest), 10..<100 ~= value, rest[0] != .and { return 2000 + value }
        guard let value = sum(parts), value >= 10 || isYear else { return nil }
        return value
    }
    private static func isAlone(_ part: Part) -> Bool { switch part { case .hundred, .thousand, .plural, .hundreds, .last: true; default: false } }
    private static func sum(_ parts: [Part]) -> Int? {
        var total = 0, now = 0, free = 1_000, wasAnd = false
        for part in parts {
            defer { wasAnd = part == .and }
            switch part {
            case .and: guard !wasAnd else { return nil }
            case .unit(let n): guard free > 1 else { return nil }; now += n; free = 1
            case .teen(let n): guard free > 10 else { return nil }; now += n; free = 1
            case .ten(let n), .last(let n): guard free > 10 else { return nil }; now += n; free = 10
            case .hundreds(let n): guard free > 100 else { return nil }; now += n; free = 100
            case .hundred, .plural(100):
                guard now < 20, free > 100 || free == 1, total == 0 || now < 10, !wasAnd || now == 0 else { return nil }
                if part != .hundred, now == 0 { return nil }  // "hundreds"
                now = max(now, 1) * 100; free = 100
            case .plural(10): guard free > 10 else { return nil }; now += 10; free = 1
            case .thousand, .plural:
                guard total == 0, !wasAnd else { return nil }
                if part != .thousand, now == 0 { return nil }
                total = max(now, 1) * 1_000; now = 0; free = 1_000
            }
        }
        return total + now
    }

    // MARK: Words

    private static func parts(of word: String, _ language: String) -> [Part]? {
        if language != "nb" { return (language == "lt" ? lithuanian(word) : persian[word]).map { [$0] } }
        // Written together: "trettiseks", "firehundre", "femogtyve"
        var rest = word[...], all: [Part] = []
        while !rest.isEmpty {
            guard let (name, part) = norwegian.filter({ rest.hasPrefix($0.key) }).max(by: { $0.key.count < $1.key.count }) else { return nil }
            all.append(part); rest = rest.dropFirst(name.count)
        }
        // "fem-og-tyve"
        if all.count == 3, case .unit(let one) = all[0], all[1] == .and, case .ten(let ten) = all[2] { return [.ten(ten), .unit(one)] }
        return all
    }
    private static let norwegian: [String: Part] = ["en": .unit(1), "én": .unit(1), "ett": .unit(1), "to": .unit(2), "tre": .unit(3), "fire": .unit(4), "fem": .unit(5), "seks": .unit(6), "sju": .unit(7), "syv": .unit(7), "åtte": .unit(8), "ni": .unit(9),
        "ti": .teen(10), "elleve": .teen(11), "tolv": .teen(12), "tretten": .teen(13), "fjorten": .teen(14), "femten": .teen(15), "seksten": .teen(16), "sytten": .teen(17), "atten": .teen(18), "nitten": .teen(19),
        "tjue": .ten(20), "tyve": .ten(20), "tretti": .ten(30), "tredve": .ten(30), "førti": .ten(40), "femti": .ten(50), "seksti": .ten(60), "sytti": .ten(70), "åtti": .ten(80), "nitti": .ten(90), "hundre": .hundred, "tusen": .thousand, "og": .and]
    private static let persian: [String: Part] = ["یک": .unit(1), "دو": .unit(2), "سه": .unit(3), "چهار": .unit(4), "پنج": .unit(5), "شش": .unit(6), "هفت": .unit(7), "هشت": .unit(8), "نه": .unit(9),
        "ده": .plural(10), "یازده": .teen(11), "دوازده": .teen(12), "سیزده": .teen(13), "چهارده": .teen(14), "پانزده": .teen(15), "شانزده": .teen(16), "هفده": .teen(17), "هجده": .teen(18), "هیجده": .teen(18), "نوزده": .teen(19),
        "بیست": .ten(20), "سی": .ten(30), "چهل": .ten(40), "پنجاه": .ten(50), "شصت": .ten(60), "هفتاد": .ten(70), "هشتاد": .ten(80), "نود": .ten(90),
        "صد": .hundreds(100), "یکصد": .hundreds(100), "دویست": .hundreds(200), "سیصد": .hundreds(300), "چهارصد": .hundreds(400), "پانصد": .hundreds(500), "ششصد": .hundreds(600), "هفتصد": .hundreds(700), "هشتصد": .hundreds(800), "نهصد": .hundreds(900), "هزار": .thousand, "و": .and]

    private static func lithuanian(_ word: String) -> Part? {
        if let unit = units[word] { return .unit(unit) }
        for (stem, n) in teens where word.hasPrefix(stem) { let end = word.dropFirst(stem.count); if ["a", "os", "ą", "ai"].contains(end) { return .teen(n) }; if isYearEnd(end.dropFirst()), end.first == "t" { return .last(n) } }
        for (stem, n) in tens where word.hasPrefix(stem) {  // "šešiasdešim" is how many people say it
            let end = word.dropFirst(stem.count)
            if end.isEmpty || end == "t" { return n == 10 ? (end == "t" ? .teen(10) : nil) : .ten(n) }
            if end.first == "t", isYearEnd(end.dropFirst()) { return .last(n) }
        }
        for (stem, n) in lastUnits where word.hasPrefix(stem) && isYearEnd(word.dropFirst(stem.count)) { return .last(n) }
        switch word {
        case "šimtas", "šimtą", "šimto", "šimtu", "šimtui": return .hundred
        case "šimtai", "šimtus", "šimtų", "šimtais", "šimtams": return .plural(100)
        case "tūkstantis", "tūkstantį", "tūkstančio", "tūkstančiu", "tūkstančiui": return .thousand
        case "tūkstančiai", "tūkstančius", "tūkstančių", "tūkstančiais", "tūkstančiams": return .plural(1_000)
        default: return nil
        }
    }
    private static func isYearEnd(_ end: Substring) -> Bool { ["ais", "ų", "i", "ieji", "aisiais", "ųjų", "iais", "ių"].contains(end) }
    private static let units: [String: Int] = {
        var all = ["du": 2, "dvi": 2, "dviejų": 2, "dviem": 2, "trys": 3, "tris": 3, "trijų": 3, "trims": 3, "trimis": 3]
        for end in ["as", "a", "ą", "o", "os", "am", "ai", "u"] { all["vien" + end] = 1 }
        for (stem, n) in ["ketur": 4, "penk": 5, "šeš": 6, "septyn": 7, "aštuon": 8, "devyn": 9] { for end in ["i", "is", "ios", "ias", "ių", "iems", "ioms", "iais", "iomis"] { all[stem + end] = n } }
        return all
    }()
    private static let teens = ["vienuolik": 11, "dvylik": 12, "trylik": 13, "keturiolik": 14, "penkiolik": 15, "šešiolik": 16, "septyniolik": 17, "aštuoniolik": 18, "devyniolik": 19]
    private static let tens = ["dešim": 10, "dvidešim": 20, "trisdešim": 30, "keturiasdešim": 40, "penkiasdešim": 50, "šešiasdešim": 60, "septyniasdešim": 70, "aštuoniasdešim": 80, "devyniasdešim": 90]
    private static let lastUnits = ["pirm": 1, "antr": 2, "treč": 3, "ketvirt": 4, "penkt": 5, "šešt": 6, "septint": 7, "aštunt": 8, "devint": 9]
}
