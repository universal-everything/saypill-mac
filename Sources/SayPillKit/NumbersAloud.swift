import Foundation

/// Writes numbers, prices, dates and units out in words before a voice reads them. The voices get digits wrong: "21,500" became "twenty-one five hundred", and "31.12.2026" was hard to understand.
/// The text on the screen stays as it is. Number words, long dates, currencies and units come from macOS, so their grammar is right in every language.
struct NumbersAloud {
    private let language: String, words: Words, locale: Locale, mac: Format
    /// What the other numbers in the text show, where one alone can mean two things: "1.299" is a thousand in Berlin and a little more than one in Boston.
    private var decimal: Character?, monthFirst: Bool?

    /// How the Mac is set to write numbers and dates. Apps show many numbers this way, whatever the language of the text.
    struct Format: Sendable {
        var group: Character = ",", decimal: Character = ".", monthFirst = true, native: String?
        init(_ locale: Locale) {
            // English is used on Macs everywhere, so there it says nothing about English texts.
            let own = locale.language.languageCode?.identifier
            native = own == "es" || ["CH", "LI"].contains(locale.region?.identifier) && ["de", "it", "fr"].contains(own) ? own : nil
            group = locale.groupingSeparator?.first ?? ","; decimal = locale.decimalSeparator?.first ?? "."
            let order = DateFormatter.dateFormat(fromTemplate: "yMd", options: 0, locale: Locale(identifier: "en_" + (locale.region?.identifier ?? "US"))) ?? "M/d"
            monthFirst = (order.firstIndex(of: "M") ?? order.startIndex) < (order.firstIndex(of: "d") ?? order.endIndex)
        }
    }

    static func written(_ text: String, language: String, mac: Locale = .current) -> String {
        guard text.contains(where: { $0.isNumber }), let words = Words.all[language] else { return text }
        var writer = NumbersAloud(language: language, words: words, locale: Locale(identifier: language + "@numbers=latn"), mac: Format(mac))
        let text = plain(text)
        writer.learn(text)
        return writer.write(text)
    }
    /// How this language is usually written, or how the user's country writes it: "1,299.50" in Mexico and "1.299,50" in Spain.
    private var own: (group: Character, decimal: Character) { mac.native == language ? (mac.group, mac.decimal) : (words.group, words.decimal) }
    /// Numbers that can only be read one way tell how the writer of this text writes all of them.
    private mutating func learn(_ text: String) {
        let source = text as NSString, all = NSRange(location: 0, length: source.length)
        for m in Self.telling.matches(in: text, range: all) {
            let number = source.substring(with: m.range), signs = number.filter { ".,".contains($0) }
            if Set(signs).count == 2 { decimal = signs.last } else if signs.count > 1 { decimal = signs.first == "." ? "," : "." } else if number.split(whereSeparator: { ".,".contains($0) }).last?.count != 3, decimal == nil { decimal = signs.first }
        }
        // "$1,299" can only be a thousand.
        if decimal == nil, let m = Self.priceTelling.firstMatch(in: text, range: all) { decimal = source.substring(with: m.range).contains(",") ? "." : "," }
        for m in Self.numericDate.matches(in: text, range: all) {
            guard let a = Int(source.substring(with: m.range(withName: "a"))), let b = Int(source.substring(with: m.range(withName: "b"))), (a > 12) != (b > 12) else { continue }
            monthFirst = b > 12
        }
    }
    private static let priceTelling = regex("[€$£]\\s?[1-9]\\d{0,2}[.,]\\d{3}(?!\\d|[.,]\\d)|(?<![\\d.,])[1-9]\\d{0,2}[.,]\\d{3}\\s?[€$£]")
    private static let telling = regex("(?<![\\p{L}\\p{N}.,:/-])\\d+(?:[.,]\\d+)+(?![\\p{N}:/-]|[.,]\\d)")

    // MARK: Finding

    private struct Found {
        let text: NSString, match: NSTextCheckingResult
        subscript(_ name: String) -> String { let r = match.range(withName: name); return r.location == NSNotFound ? "" : text.substring(with: r) }
        var before: String { text.substring(with: NSRange(location: max(0, match.range.location - 24), length: min(24, match.range.location))) }
        var after: String { text.substring(with: NSRange(location: match.range.upperBound, length: min(24, text.length - match.range.upperBound))) }
        var last: String { before.split { !$0.isLetter }.last.map { $0.lowercased() } ?? "" }
    }
    private typealias Rule = (pattern: NSRegularExpression, write: (Found) -> String?)

    /// Digits and signs of other scripts, spaces that keep a number together, and marks for the direction of writing.
    private static func plain(_ text: String) -> String {
        text.replacingOccurrences(of: "[\u{202F}\u{2009}\u{2007}]", with: "\u{A0}", options: .regularExpression).replacingOccurrences(of: "[\u{200E}\u{200F}\u{61C}]", with: "", options: .regularExpression)
            .replacingOccurrences(of: "٫", with: ".").replacingOccurrences(of: "٬", with: ",").applyingLatinDigits()
    }
    private func write(_ text: String) -> String {
        let source = text as NSString, all = NSRange(location: 0, length: source.length)
        var changes: [(range: NSRange, new: String)] = [], taken = Self.address.matches(in: text, range: all).map(\.range)
        for rule in rules {
            for match in rule.pattern.matches(in: text, range: all) where !taken.contains(where: { NSIntersectionRange($0, match.range).length > 0 }) {
                guard let new = rule.write(Found(text: source, match: match)) else { continue }
                taken.append(match.range); changes.append((match.range, new))
            }
        }
        let out = NSMutableString(string: text)
        for change in changes.sorted(by: { $0.range.location > $1.range.location }) {
            var new = change.new
            // Words need a space where digits needed none: "5kg", "€5and".
            if !isAsian {
                if change.range.location > 0, let before = Unicode.Scalar(source.character(at: change.range.location - 1)), CharacterSet.letters.contains(before) { new = " " + new }
                if change.range.upperBound < source.length, let after = Unicode.Scalar(source.character(at: change.range.upperBound)), CharacterSet.letters.contains(after) { new += " " }
            }
            out.replaceCharacters(in: change.range, with: new)
        }
        return out as String
    }
    private static let never = regex("(?!)")
    /// Web and email addresses stay.
    private static let address = regex("(?:https?://|www\\.)\\S+|\\S+@\\S+|\\b[\\p{L}\\d-]+(?:\\.[\\p{L}\\d-]+)*\\.(?:com|org|net|de|io|app|dev|eu|co|ai)\\b(?:/\\S*)?|#[\\p{L}_]\\S*")
    private static func regex(_ pattern: String) -> NSRegularExpression { try! NSRegularExpression(pattern: pattern, options: .caseInsensitive) }
    private var isAsian: Bool { ["ja", "zh", "ko"].contains(language) }

    /// "1,299.99", "1.299,99", "21 500", "1'000". A space only where the language writes it, or if it is one that doesn't break.
    private static let plainNumber = "\\d{1,2}(?:,\\d{2})+,\\d{3}|\\d{1,3}(?:[.,'’\u{A0}]\\d{3})+(?:[.,]\\d+)?|\\d+(?:[.,]\\d+)?", spacedNumber = "\\d{1,3}(?: \\d{3})+(?:,\\d+)?|" + plainNumber
    private static let spaced: Set = ["fr", "pl", "cs", "sk", "ru", "uk", "bg", "hu", "fi", "sv", "et", "lv", "lt", "nb"]
    /// Not in the middle of a word, a number, a code or a path.
    private static let start = "(?<![\\p{L}\\p{N}_#/:.,’'-])", end = "(?![\\p{L}\\p{N}_]|[.,:/’'-]\\p{N})"
    /// In Japanese, Chinese and Korean, letters and digits touch.
    private static let asianStart = "(?<![A-Za-z\\p{N}_#/:.,’'-])", asianEnd = "(?![A-Za-z\\p{N}_]|[.,:/’'-]\\p{N})"
    private static let signs = "US\\$|A\\$|C\\$|R\\$|[$€£¥₹₽₴₩₺₫₪]|EUR\\b|USD\\b|GBP\\b|CHF\\b|JPY\\b", signsAfter = "[$€£¥₹₽₴₩₺₫₪]|(?:EUR|USD|GBP|CHF|JPY|PLN|CZK|HUF|zł|Kč|Ft|kr|лв|руб|грн)(?!\\p{L})(?:\\.(?=\\s(?-i:\\p{Ll})))?"
    private static let scale = "(?:\\s?(?<scale>tsd|tys|tis|тыс|тис|mio|mill?|mln|млн|milj|mn|εκ|mrd|mld|mlrd|mljrd|млрд|mia|md|bn|δισ|(?:mil )?mil(?:l|h|j|i)\\p{L}+|bil(?:l|h)\\p{L}+|trilli\\p{L}+|милли\\p{L}+|мільй\\p{L}+|мільяр\\p{L}+|εκατομ\\p{L}+|δισεκ\\p{L}+)(?!\\p{L})\\.?|(?<short>k|m|b|t)(?![\\p{L}\\p{N}])|\\s(?<short2>m|k)(?=\\s?[€$£]))?"

    private static let units = "km/h|km²|km2|m²|m2|m³|m3|cm|mm|km|kg|mg|g|t|ml|l|°\\s?C|°\\s?F|℃|℉|°|KB|MB|GB|TB|kWh|MWh|kW|MW|W|V|Hz|kHz|MHz|GHz|mph|m|min|h|s|ms|ft|lbs?|oz"
    private struct Patterns { let price, priceAfter, percent, range, unit, short, count: NSRegularExpression }
    private static let patterns = [0, 1, 2].map { kind in
        let number = kind == 1 ? spacedNumber : plainNumber, start = kind == 2 ? asianStart : start, end = kind == 2 ? asianEnd : end
        return Patterns(
            price: regex("(?<![\\p{L}\\p{N}])(?<minus>[-−])?(?<sign>\(signs)|Rp\\.?)\\s?(?<number>\(number))\(scale)\(end)"),
            priceAfter: regex("\(start)(?<minus>[-−])?(?<number>\(number))\(scale)\\s?(?<sign>\(signsAfter))"),
            percent: regex("\(start)(?<minus>[-−+])?(?<number>\(number))\\s?[%％٪]"),
            range: regex("\(start)(?<sign>\(signs))?\\s?(?<from>\\d{1,4}(?:[.,]\\d{1,2})?)\\s?(?<dash>[–—-])\\s?(?<to>\\d{1,4}(?:[.,]\\d{1,2})?)(?![\\p{N}_]|[.,:/’'–—-]\\p{N})(?:\\s?(?<tail>[%％€$£]|(?:\(units))(?![\\p{L}\\p{N}²³/°])))?"),
            unit: regex("\(start)(?<minus>[-−])?(?<number>\(number))\\s?(?<unit>\(units))(?![\\p{L}\\p{N}²³/°])"),
            short: regex("\(start)(?<number>\(number))(?:\\s?(?<scale>tsd|tys|tis|тыс|тис|mio|mill?|mln|млн|milj|mn|εκ|mrd|mld|mlrd|mljrd|млрд|mia|md|bn|δισ)(?!\\p{L})\\.?|(?<short>[kmb])(?![\\p{L}\\p{N}]))"),
            count: regex("\(start)(?<minus>(?<=^|[\\s(])[-−])?(?<number>\(number))\(end)"))
    }

    private var rules: [Rule] {
        let p = Self.patterns[isAsian ? 2 : Self.spaced.contains(language) || [" ", "\u{A0}", "\u{202F}"].contains(mac.group) ? 1 : 0]
        return [
            (Self.version, { version($0["all"]) }), (Self.iso, { date($0["d"], $0["m"], $0["y"], $0) }), (language == "ko" ? Self.koreanDate : Self.never, { date($0["d"], $0["m"], $0["y"], $0) }), (Self.numericDate, numericDate), (Self.longDates.pattern(language), dayAndMonth), (language == "en" ? Self.monthAndDay : Self.never, dayAndMonth),
            (Self.phone, phone), (Self.time, time), (Self.decade, decade), (language == "tr" ? Self.percentFirst : Self.never, { f in number(f["number"]).flatMap { percent($0) } }), (p.range, range), (p.price, price), (p.priceAfter, price), (p.percent, { f in number(f["number"]).flatMap { percent($0) }.map { sign(f["minus"]) + $0 } }),
            (p.unit, { f in number(f["number"]).flatMap { unit($0, f["unit"]) }.map { sign(f["minus"]) + $0 } }), (p.short, { f in scaled(f, money: false).map { sayBig($0) } }),
            (Self.ordinal, ordinal), (Self.yearAlone, yearAlone), (p.count, count),
        ]
    }
    private func joined(_ a: String, _ b: String) -> String { ["ja", "zh"].contains(language) ? a + b : a + " " + b }

    private func percent(_ n: Number) -> String? {
        switch language {
        case "zh": return "百分之" + say(n)
        case "tr": return "yüzde " + say(n)
        default: return words.percent(n).map { joined(counted(n), $0) }
        }
    }

    // MARK: Numbers

    struct Number { let value: Decimal, digits: String, fraction: String, isGrouped: Bool
        var isWhole: Bool { fraction.isEmpty || fraction.allSatisfy { $0 == "0" } }
        var double: Double { NSDecimalNumber(decimal: value).doubleValue } }

    /// Nil if it can't be told what the number is. Then the voice gets it as it stands: better clumsy than a wrong amount.
    func number(_ text: String, isPrice: Bool = false) -> Number? {
        let bare = text.filter { !" \u{A0}'’".contains($0) }, points = bare.filter { ".,".contains($0) }
        var decimal: Character?
        if Set(points).count == 2 { decimal = points.last } else if points.count == 1, let point = points.first {
            let tailText = String(bare.split(separator: point).last ?? ""), tail = tailText.count, head = bare.prefix { $0 != point }
            if tail != 3 || head == "0" || head.count > 3 { decimal = point } else if let known = self.decimal { decimal = known == point ? point : nil } else if !isPrice, point != own.group {
                // "1.299" in an English text: 1.3, unless the Mac writes thousands this way. Then nobody knows.
                if point == mac.group { return nil }
                if point == own.decimal {
                    if tailText.hasSuffix("00") { return nil }  // "3,500" is rarely three and a half
                    decimal = point
                }
            }
        }
        let parts = decimal.map { bare.split(separator: $0, maxSplits: 1, omittingEmptySubsequences: false).map(String.init) } ?? [bare]
        let whole = parts[0].filter(\.isNumber), fraction = parts.count > 1 ? parts[1].filter(\.isNumber) : ""
        guard !whole.isEmpty, whole.count <= 15, let value = Decimal(string: whole + (fraction.isEmpty ? "" : "." + fraction), locale: Locale(identifier: "en_US_POSIX")) else { return nil }
        return Number(value: value, digits: whole, fraction: fraction, isGrouped: text.count > whole.count + (fraction.isEmpty ? 0 : fraction.count + 1))
    }
    private func say(_ n: Number) -> String { say(n.value) }
    /// Before a word: "ein Euro" and not "eins Euro". The voice reads small numbers well itself, and in many languages they would need another form.
    private func counted(_ n: Number) -> String { n.isWhole ? counted(n.value) : say(n.value) }
    private func counted(_ n: Decimal) -> String {
        if n > 0, n <= (keepsYears ? 1_999 : 12), !needsWords { return "\(n)" }
        let all = say(n)
        guard ["es", "it"].contains(language), all.hasSuffix("uno") else { return all }
        return all.hasSuffix("veintiuno") ? all.dropLast(3) + "ún" : String(all.dropLast())
    }
    /// These voices don't know digits at all, or say them in English.
    private var needsWords: Bool { ["ar", "hi"].contains(language) }
    func say(_ value: Decimal) -> String {
        let all = Self.spelled(value, language)
        switch language {
        case "lt": return value == Decimal(Int(truncating: value as NSDecimalNumber)) ? all : "\(value)".split(separator: ".").map { part in part.first == "0" && part.count > 1 ? digits(String(part)) : Self.spelled(Decimal(string: String(part)) ?? 0, language) }.joined(separator: " kablelis ")
        case "ja": return all.replacingOccurrences(of: "・", with: "点").replacingOccurrences(of: "〇", with: "ゼロ")
        case "ar": return all.replacingOccurrences(of: "(ثلاث|أربع|خمس|ست|سبع|ثماني|تسع)ة مائة", with: "$1مائة", options: .regularExpression)
        default: return all
        }
    }
    func say(_ value: Int) -> String { say(Decimal(value)) }
    private static let spellers = Spellers()
    private static func spelled(_ value: Decimal, _ language: String) -> String { spellers.string(value, language).replacingOccurrences(of: "\u{AD}", with: "").replacingOccurrences(of: "\u{200B}", with: "") }
    private final class Spellers: @unchecked Sendable {
        private let lock = NSLock(); private var all: [String: NumberFormatter] = [:]
        func string(_ value: Decimal, _ language: String) -> String {
            lock.withLock {
                let f = all[language] ?? { let f = NumberFormatter(); f.locale = Locale(identifier: language == "zh" ? "zh-Hans" : language); f.numberStyle = .spellOut; all[language] = f; return f }()
                return f.string(from: value as NSDecimalNumber) ?? "\(value)"
            }
        }
    }
    private func sign(_ s: String) -> String { s.isEmpty ? "" : s == "+" ? words.plus + " " : words.minus + (isAsian ? "" : " ") }

    private func count(_ f: Found) -> String? {
        guard let n = number(f["number"]) else { return nil }
        // Codes with a zero in front, and very long numbers without any grouping, digit by digit.
        if n.digits.count > 1, n.digits.first == "0" || n.digits.count > 9 && !n.isGrouped { return n.fraction.isEmpty ? digits(n.digits) : nil }
        // Below a thousand, the voices are right. They also know best whether "3." is the third.
        guard n.isGrouped || !n.fraction.isEmpty || n.value >= 1_000 || !f["minus"].isEmpty || needsWords else { return nil }
        var all = say(n)
        // "Quinientas entradas", "duzentas pessoas".
        if ["es", "pt"].contains(language), let next = f.after.split(whereSeparator: { !$0.isLetter }).first, f.after.first == " ", next.hasSuffix("as"), next.count > 3 {
            all = all.replacingOccurrences(of: language == "es" ? "(cient|quinient|setecient|novecient)os" : "(z?ent)os\\b", with: "$1as", options: .regularExpression)
        }
        return sign(f["minus"]) + all
    }
    private func digits(_ s: String) -> String { s.map { language == "en" && $0 == "0" ? "oh" : say($0.wholeNumberValue ?? 0) }.joined(separator: isAsian ? "" : " ") }

    /// "In 1999", with a full stop where the language has one there: "1999. gadā".
    private static let yearAlone = regex("(?<![\\p{L}\\p{N}_#/:.,’'-]|[-−])(?<y>1[1-9]\\d\\d|20\\d\\d)(?<dot>\\.(?=\\s(?-i:\\p{Ll})))?(?=(?<next>\\s?[\\p{L}]+)?)(?![\\p{N}_]|[.,:/’'-]\\p{N})")
    private func yearAlone(_ f: Found) -> String? {
        guard let y = Int(f["y"]) else { return nil }
        let next = f["next"].trimmingCharacters(in: .whitespaces).lowercased()
        // "1984s" or "2000er" aren't years, and in Japanese the word touches.
        if !isAsian, f["dot"].isEmpty, let after = f.after.first, after.isLetter { return nil }
        if Words.needsEnding(language) { return Words.year(y, language, before: f.last, after: next, isDate: false, say: say) ?? say(y) }
        if isAsian, !next.hasPrefix("年"), !next.hasPrefix("년") { return say(y) }
        return year(y)
    }
    private static let percentFirst = regex("(?<![\\p{L}\\p{N}])%\\s?(?<number>\(plainNumber))\(end)")
    private static let decade = regex("(?<![\\p{L}\\p{N}.,/-])(?<y>(?:1[1-9]|20)?[1-9]0)(?<s>[’']?s|er)(?!\\p{L})")
    private func decade(_ f: Found) -> String? {
        guard let y = Int(f["y"]), language == "en" && f["s"].last == "s" || language == "de" && f["s"] == "er" else { return nil }
        let all = y > 100 ? year(y) : say(y)
        return language == "en" ? all.dropLast() + "ies" : all + "er"
    }
    /// The voice says these better itself in Swedish (measured December 2026).
    private var keepsYears: Bool { language == "sv" }
    func year(_ y: Int) -> String {
        if keepsYears { return "\(y)" }
        let high = y / 100, low = y % 100
        switch language {
        case "en":
            if y >= 2000, y < 2010 { return say(y) }
            return say(high) + (low == 0 ? " hundred" : low < 10 ? " oh " + say(low) : " " + say(low))
        case "de", "nl", "sv", "da", "nb":
            guard y < 2000, high > 10 else { return say(y) }
            let hundred = ["de": "hundert", "nl": "honderd", "sv": "hundra", "da": "hundrede", "nb": "hundre"][language]!, and = language == "da" || language == "nb" ? " og " : ""
            let apart = language == "da" || language == "nb" ? " " : ""
            return say(high) + apart + hundred + (low == 0 ? "" : and + say(low))
        case "zh": return digits(String(y))
        default: return say(y)
        }
    }

    // MARK: Prices, units and ranges

    /// "2.3B", "2,3 Mio." and "100K" as whole numbers.
    private func scaled(_ f: Found, money: Bool) -> Decimal? {
        guard let n = number(f["number"], isPrice: money && f["scale"].isEmpty && f["short"].isEmpty) else { return nil }
        let long = f["scale"].lowercased(), short = f["short"] + f["short2"]
        if long.isEmpty, short.isEmpty { return n.value }
        let size: Decimal
        if !short.isEmpty {
            let next = f.after.first, isAmount = money || !n.fraction.isEmpty || n.value >= 10
            // "5m" is five meters, "4K" a screen, "5B" an apartment.
            switch short { case "K", "k": guard isAmount || next == " ", money || ![2, 4, 8].contains(n.value) && !["run", "race", "lauf"].contains(where: f.after.lowercased().dropFirst().hasPrefix) else { return nil }; size = 1_000
            case "M": guard isAmount else { return nil }; size = 1_000_000
            case "m" where money: size = 1_000_000
            case "B", "b": guard money || !n.fraction.isEmpty && short == "B" else { return nil }; size = 1_000_000_000
            case "T" where money: size = 1_000_000_000_000
            default: return nil }
        } else if ["tsd", "tys", "tis", "тыс", "тис"].contains(long) { size = 1_000 } else if long == "mil" || long == "mill" {
            guard ["cs", "sk", "ro", "hr", "de", "es", "nb", "da"].contains(language), language != "es" || long == "mill" else { return nil }; size = 1_000_000
        } else if long.hasPrefix("trilli") || long.hasPrefix("billion") && language == "de" { size = 1_000_000_000_000
        } else if long.hasPrefix("mil mil") || long.hasPrefix("bil") || ["mrd", "mld", "mlrd", "mljrd", "млрд", "mia", "md", "bn"].contains(long) || ["iard", "jard", "ярд", "δισ"].contains(where: long.contains) { size = 1_000_000_000 } else { size = 1_000_000 }
        return n.value * size
    }
    /// "Two point three billion", as people say it, instead of "two billion three hundred million".
    private func sayBig(_ value: Decimal) -> String {
        guard let names = ["en": ["thousand", "million", "billion", "trillion"], "de": ["tausend", "Millionen", "Milliarden", "Billionen"]][language], value >= 1_000_000 else { return say(value) }
        let place = value >= 1_000_000_000_000 ? 3 : value >= 1_000_000_000 ? 2 : 1, part = value / pow(1_000, place + 1)
        guard part != 1 || language != "de" else { return "eine " + names[place].dropLast(place == 2 ? 1 : 2) }
        return say(part) + " " + names[place]
    }

    private func price(_ f: Found) -> String? {
        guard let n = number(f["number"], isPrice: true), f["sign"] != "ft", let code = words.code(of: f["sign"], language), let value = scaled(f, money: true) else { return nil }
        let isScaled = !f["scale"].isEmpty || !f["short"].isEmpty || !f["short2"].isEmpty
        var whole = Decimal(), part = value; NSDecimalRound(&whole, &part, 0, .down)
        let rest = value - whole, cents = NSDecimalNumber(decimal: rest * 100).intValue
        if isAsian, cents > 0, !isScaled { return joined(say(value), currency(code, value)) }  // "45.5 euros"
        guard isScaled || n.fraction.isEmpty || n.fraction.count == 2 || n.isWhole else { return sign(f["minus"]) + joined(say(value), currency(code, value)) }
        if whole == 0, cents > 0 {
            let cent = ["en": code == "GBP" ? "pence" : cents == 1 ? "cent" : "cents", "de": code == "GBP" ? "Pence" : "Cent"][language]
            return sign(f["minus"]) + (cent.map { counted(Decimal(cents)) + " " + $0 } ?? joined(say(value), currency(code, value)))
        }
        let name = currency(code, whole), one = language == "de" ? "ein" : counted(whole), amount = isScaled ? sayBig(value) : whole == 1 && cents > 0 && language == "de" ? one : cents > 0 && whole <= 12 && language == "en" ? say(whole) : counted(whole)
        // "Dos millones de euros", "deux millions d’euros".
        let link = whole >= 1_000_000 ? words.link(after: amount, before: name) : " "
        let all = sign(f["minus"]) + (["ja", "zh"].contains(language) ? amount + name : amount + link + name)
        guard cents > 0, !isScaled else { return all }
        if language == "en" { return all + " and " + say(cents) + (["EUR", "USD"].contains(code) ? cents == 1 ? " cent" : " cents" : code == "GBP" ? " pence" : "") }
        return all + (["ja", "zh"].contains(language) ? "" : words.cents) + say(cents)
    }
    /// The name of a currency in the right form for this amount, without the country: "dollars", not "US dollars".
    private func currency(_ code: String, _ amount: Decimal) -> String {
        if let own = Words.ownNames[language + code] { return own }
        let full = amount.formatted(.currency(code: code).presentation(.fullName).precision(.fractionLength(amount < 1 ? 2 : 0)).locale(locale))
        let name = full.filter { !$0.isNumber && !".,₺".contains($0) }.replacingOccurrences(of: "\u{A0}", with: " ").trimmingCharacters(in: .whitespaces), stems = Words.currencies[code] ?? []
        for piece in name.split(whereSeparator: { " -".contains($0) }).map(String.init) where stems.contains(where: { piece.lowercased().hasPrefix($0) }) {
            return (name.hasPrefix("de ") ? "de " : "") + (language == "pt" ? piece.lowercased() : piece)
        }
        return language == "pt" ? name.lowercased() : name
    }

    private func unit(_ n: Number, _ sign: String) -> String? {
        // One letter behind a long number is something else.
        guard let unit = Words.unit(sign), sign.count > 1 || sign == "°" || n.digits.count < 6 else { return nil }
        let m = MeasurementFormatter(); m.locale = locale; m.unitStyle = .long; m.unitOptions = .providedUnit
        m.numberFormatter.locale = locale; m.numberFormatter.maximumFractionDigits = 0; m.numberFormatter.usesGroupingSeparator = false
        if !n.isWhole { m.numberFormatter.minimumFractionDigits = 1; m.numberFormatter.maximumFractionDigits = 1 }
        let all = m.string(from: Measurement(value: n.double, unit: unit)).replacingOccurrences(of: "\u{A0}", with: " ")
        guard let digits = all.range(of: "\\d+(?:[.,]\\d+)?", options: .regularExpression) else { return nil }
        return all.replacingCharacters(in: digits, with: counted(n))
    }

    private func range(_ f: Found) -> String? {
        guard let a = number(f["from"]), let b = number(f["to"]) else { return nil }
        if f["dash"] == "-", a.digits.count == 3, b.digits.count == 4, a.fraction.isEmpty, b.fraction.isEmpty { return digits(a.digits) + ", " + digits(b.digits) }  // 555-0132
        guard let to = words.to, a.digits.first != "0" || a.digits == "0", b.digits.first != "0" || b.digits == "0", a.value < b.value || f["dash"] != "-" else { return nil }
        func one(_ n: Number) -> String { n.fraction.isEmpty && n.digits.count == 4 && 1100...2099 ~= Int(n.digits)! && f["tail"].isEmpty && f["sign"].isEmpty ? year(Int(n.digits)!) : counted(n) }
        let tail = f["tail"].isEmpty ? f["sign"] : f["tail"], end: String?
        if tail.isEmpty { end = one(b) } else if "%％".contains(tail) { end = percent(b) } else if let code = words.code(of: tail, language) { end = joined(one(b), currency(code, b.value)) } else { end = unit(b, tail) }
        return end.map { one(a) + (isAsian ? to : " " + to + " ") + $0 }
    }

    // MARK: Dates and times

    private static let version = regex("(?<![\\p{L}\\p{N}./-])v?(?<all>\\d{1,3}(?:\\.\\d{1,3}){2,3})(?![\\d.]*\\d)")
    private func version(_ s: String) -> String? {
        let parts = s.split(separator: ".").compactMap { Int($0) }
        let pieces: [Substring] = s.split(separator: ".")
        if pieces.dropFirst().allSatisfy({ $0.count == 3 }) { return nil }  // 2.500.000
        if parts.count == 3, 1...31 ~= parts[0], 1...12 ~= parts[1], parts[2] > 9, language != "en" { return nil }  // a short date
        return words.point.map { parts.map(say).joined(separator: isAsian ? $0 : " " + $0 + " ") }
    }
    private static let iso = regex("(?<![\\p{L}\\p{N}./-])(?<y>(?:19|20)\\d\\d)[-/.](?<m>\\d{1,2})[-/.](?<d>\\d{1,2})(?![\\p{N}/-])")
    private static let numericDate = regex("(?<![\\p{L}\\p{N}./-])(?<a>\\d{1,2})(?<s>[./-])[ \u{A0}]?(?<b>\\d{1,2})\\k<s>[ \u{A0}]?(?<y>(?:19|20)?\\d\\d)(?![\\p{N}/-]|\\.\\d)(?:\\s?[гр]\\.|\\sr\\.)?")
    private func numericDate(_ f: Found) -> String? {
        guard let a = Int(f["a"]), let b = Int(f["b"]) else { return nil }
        if f["y"].count == 2, f["s"] == "-" || f["s"] == "." && language == "en" { return nil }
        let isMonthFirst = language == "en" && f["s"] == "/" ? (a > 12 ? false : b > 12 ? true : monthFirst ?? mac.monthFirst) : b > 12 && a <= 12 && f["s"] == "/"
        return isMonthFirst ? date(f["b"], f["a"], f["y"], f) : date(f["a"], f["b"], f["y"], f)
    }
    private func date(_ day: String, _ month: String, _ year: String, _ f: Found) -> String? {
        guard let d = Int(day), let m = Int(month), var y = Int(year), 1...31 ~= d, 1...12 ~= m else { return nil }
        if y < 100 { y += y < 60 ? 2000 : 1900 }
        var c = DateComponents(); c.year = y; c.month = m; c.day = d; c.hour = 12
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = .gmt
        guard let date = calendar.date(from: c), calendar.component(.day, from: date) == d else { return nil }
        let long = DateFormatter(); long.locale = locale; long.calendar = calendar; long.timeZone = .gmt; long.dateStyle = .long
        return finished(long.string(from: date).replacingOccurrences(of: "\u{A0}", with: " "), day: d, year: y, f)
    }
    private static let koreanDate = regex("(?<!\\d)(?<y>(?:19|20)\\d\\d)\\.\\s?(?<m>\\d{1,2})\\.\\s?(?<d>\\d{1,2})(?:\\.|(?!\\d))")
    /// A long date as macOS writes it, with its day and year in words.
    private func finished(_ long: String, day: Int, year: Int, _ f: Found) -> String {
        var out = long.replacingOccurrences(of: "\\s", with: " ", options: .regularExpression).replacingOccurrences(of: " г.", with: language == "bg" ? " година" : " года").replacingOccurrences(of: " р.", with: " року").replacingOccurrences(of: " m.", with: " metų").replacingOccurrences(of: " d.", with: " dieną")
        if language == "sl" { for (is_, was) in zip(Self.slovenian, ["januar", "februar", "marec", "april", "maj", "junij", "julij", "avgust", "september", "oktober", "november", "december"]) { out = out.replacingOccurrences(of: " " + was + " ", with: " " + is_ + " ") } }
        if let said = yearInDate(year) { out = out.replacingOccurrences(of: "\(year)\\.?", with: said, options: .regularExpression) }
        if let said = self.day(day, f) { out = out.replacingOccurrences(of: "(?<!\\d)\(day)\\.?(?!\\d)", with: said, options: .regularExpression) }
        if language == "vi", f.last == "ngày", out.hasPrefix("ngày ") { out = String(out.dropFirst(5)) }
        return out + (language == "pl" && !f.after.hasPrefix(" r") ? " roku" : "")
    }
    private static let slovenian = ["januarja", "februarja", "marca", "aprila", "maja", "junija", "julija", "avgusta", "septembra", "oktobra", "novembra", "decembra"]
    private func yearInDate(_ y: Int) -> String? {
        if ["ja", "zh", "ko"].contains(language) { return nil }
        return Words.needsEnding(language) ? Words.year(y, language, before: "", after: "", isDate: true, say: say) ?? say(y) : year(y)
    }
    /// Nil where the voice reads the day better by itself, as in Japanese.
    private func day(_ d: Int, _ f: Found) -> String? {
        switch language {
        case "en": return Self.english(d)
        case "de":
            var before = f.before.split { !$0.isLetter }.map { $0.lowercased() }
            if let last = before.last, last.hasSuffix("tag") && last.count > 5 || last == "mittwoch" || last == "sonnabend" { before.removeLast() }  // "am Montag, 3. März"
            let last = before.last ?? ""
            return Self.german(d) + (["der", "die", "das"].contains(last) ? "e" : ["am", "vom", "zum", "den", "dem", "bis", "seit", "ab", "beim", "des"].contains(last) ? "en" : "er")
        case "fr": return d == 1 ? "premier" : say(d)
        case "it": return d == 1 ? "primo" : say(d)
        case "el":
            let all = d == 1 ? "πρώτη" : say(d)
            return [("ένα", "μία"), ("τρία", "τρεις"), ("τέσσερα", "τέσσερις"), ("δεκατρία", "δεκατρείς")].first { all.hasSuffix($0.0) }.map { all.dropLast($0.0.count) + $0.1 } ?? all
        case "es", "pt", "nl", "ro", "vi", "id", "hi", "tr", "ar": return say(d)
        default: return Words.day(d, language)
        }
    }
    static func german(_ d: Int) -> String {
        [1: "erst", 3: "dritt", 7: "siebt", 8: "acht"][d] ?? spelled(Decimal(d), "de") + (d < 20 ? "t" : "st")
    }
    static func english(_ n: Int) -> String {
        let whole = spelled(Decimal(n), "en"), cut = whole.lastIndex { $0 == "-" || $0 == " " }.map { whole.index(after: $0) } ?? whole.startIndex, last = String(whole[cut...])
        let new = ["one": "first", "two": "second", "three": "third", "five": "fifth", "eight": "eighth", "nine": "ninth", "twelve": "twelfth"][last] ?? (last.hasSuffix("y") ? last.dropLast() + "ieth" : last + "th")
        return whole[..<cut] + new
    }
    /// "3 March 2027", "3. März", "3 de marzo de 2027". Only where the day needs to change.
    private static let months = ["en": "January|February|March|April|May|June|July|August|September|October|November|December|Jan\\.?|Feb\\.?|Mar\\.?|Apr\\.?|Jun\\.?|Jul\\.?|Aug\\.?|Sept?\\.?|Oct\\.?|Nov\\.?|Dec\\.?", "de": "Januar|Jänner|Februar|März|April|Mai|Juni|Juli|August|September|Oktober|November|Dezember"]
    /// "31 grudnia 2026", "3 de marzo de 2027": with the names of the months from macOS.
    private final class LongDates: @unchecked Sendable {
        private let lock = NSLock(); private var all: [String: NSRegularExpression] = [:]
        func pattern(_ language: String) -> NSRegularExpression {
            lock.withLock {
                if let known = all[language] { return known }
                var names = NumbersAloud.months[language] ?? ""
                if names.isEmpty {
                    let f = DateFormatter(); f.locale = Locale(identifier: language)
                    // "31. decembrī": on the 31st, in Latvian.
                    let latvian = ["janvārī", "februārī", "martā", "aprīlī", "maijā", "jūnijā", "jūlijā", "augustā", "septembrī", "oktobrī", "novembrī", "decembrī"]
                    names = Set(f.monthSymbols + f.standaloneMonthSymbols + (language == "sl" ? NumbersAloud.slovenian : language == "lv" ? latvian : [])).filter { !$0.contains(where: \.isNumber) }.sorted { $0.count > $1.count }.map(NSRegularExpression.escapedPattern).joined(separator: "|")
                }
                let new = names.isEmpty ? regex("(?!)") : regex("(?<![\\p{L}\\p{N}.,/-])(?:(?<first>(?:1[1-9]|20)\\d\\d)(?:\\.|\\sm\\.)?\\s(?<month2>\(names))\\s(?<d2>\\d{1,2})(?!\\d)(?:\\.|\\sd\\.)?|(?<d>\\d{1,2})(?:\\.|st|nd|rd|th|er|º)?\\s(?<of>of\\s|de\\s)?(?<month>\(names))(?!\\p{L})(?:,?\\s(?<of2>de\\s|del\\s)?(?<y>(?:1[1-9]|20)\\d\\d)(?!\\d|[.,-]\\d)(?<short>\\s[rгр]\\.|\\.(?=\\s(?-i:\\p{Ll})))?)?)")
                all[language] = new; return new
            }
        }
    }
    private static let longDates = LongDates()
    private static let monthAndDay = regex("(?<!\\p{L})(?<month>\(months["en"]!))\\s(?<d>\\d{1,2})(?:st|nd|rd|th)?(?![\\p{N}:]|[.,/-]\\d)(?:,?\\s(?<y>1[1-9]\\d\\d|20\\d\\d)(?!\\d|[.,-]\\d))?")
    private func dayAndMonth(_ f: Found) -> String? {
        if let y = Int(f["first"]), let d = Int(f["d2"]), 1...31 ~= d, let said = day(d, f), let year = yearInDate(y) {  // Hungarian and Lithuanian
            return year + (language == "lt" ? " metų " : " ") + f["month2"] + " " + said + (language == "lt" ? " dieną" : "")
        }
        guard let d = Int(f["d"]), 1...31 ~= d, var said = day(d, f) else { return nil }
        if language == "lv", let last = f["month"].last, "īā".contains(last), said.hasSuffix("ais") { said = said.dropLast(3) + "ajā" }
        var month = f["month"], year = Int(f["y"]).flatMap { yearInDate($0) }.map { " " + f["of2"] + $0 } ?? ""
        guard language == "en" else {
            let end = f["short"].isEmpty ? language == "pl" && !year.isEmpty && !f.after.hasPrefix(" r") ? " roku" : "" : [" r.": " roku", " г.": language == "bg" ? " година" : " года", " р.": " року"][f["short"].lowercased()] ?? ""
            return said + " " + f["of"] + month + year + end
        }
        // "May 5" is a date, "may 5 people come" isn't.
        guard month.first?.isUppercase == true else { return nil }
        let full = Self.months["en"]!.split(separator: "|").first { $0.lowercased().hasPrefix(month.lowercased().prefix(3)) }
        month = full.map(String.init) ?? month
        if !year.isEmpty { year = "," + year }
        let isDayFirst = f.match.range(withName: "d").location < f.match.range(withName: "month").location
        return isDayFirst ? (f.last == "the" ? "" : "the ") + said + " of " + month + year : month + " " + said + year
    }
    private static let ordinal = regex("(?<![\\p{L}\\p{N}.,/-])(?<n>\\d{1,3})(?<end>st|nd|rd|th|er|re|ère)(?!\\p{L})")
    private func ordinal(_ f: Found) -> String? {
        guard let n = Int(f["n"]), n > 0 else { return nil }
        if language == "en", f["end"].count == 2, f["end"].last != "r", f["end"].last != "e" { return Self.english(n) }
        return language == "fr" && n == 1 ? f["end"] == "er" ? "premier" : ["re", "ère"].contains(f["end"]) ? "première" : nil : nil
    }

    private static let time = regex("(?<![A-Za-zÀ-ӿ\\p{N}:.,/-])(?<h>[01]?\\d|2[0-4])(?<s>[.:]|\\s?h\\s?)(?<m>[0-5]\\d)(?![\\p{N}:])(?!\\.\\d)(?:\\s?(?<dash>[–—-])\\s?(?<h2>[01]?\\d|2[0-4])\\k<s>(?<m2>[0-5]\\d)(?![\\p{N}:]))?(?:\\s?(?<half>[ap]\\.?m\\b\\.?))?(?<uhr>\\s?(?:Uhr|uur|h)\\b)?")
    private func time(_ f: Found) -> String? {
        guard let h = Int(f["h"]), let m = Int(f["m"]) else { return nil }
        // "14.30 Uhr" is a time, "14.30" may be anything.
        if f["s"] == ".", f["uhr"].isEmpty, !["kl", "klo", "klokken", "klockan", "kello"].contains(f.last) { return nil }
        if f["s"].contains("h"), !["fr", "es", "pt", "it", "ro"].contains(language) { return nil }
        guard !f["h2"].isEmpty, let to = words.to, let h2 = Int(f["h2"]), let m2 = Int(f["m2"]) else { return f["h2"].isEmpty ? time(h, m, f) : nil }
        return time(h, m, nil).flatMap { a in time(h2, m2, f).map { a + (isAsian ? to : " " + to + " ") + $0 } }
    }
    private func time(_ h: Int, _ m: Int, _ f: Found?) -> String? {
        let half = (f?["half"].lowercased()).map { $0.isEmpty ? "" : $0.contains("p") ? " p.m." : " a.m." } ?? ""
        switch language {
        case "en": return say(h) + (m == 0 ? half.isEmpty ? h > 12 ? " hundred" : " o’clock" : "" : m < 10 ? " oh " + say(m) : " " + say(m)) + half
        case "de": return (h == 1 ? "ein" : say(h)) + " Uhr" + (m == 0 ? "" : " " + say(m))
        case "nl": return say(h) + " uur" + (m == 0 ? "" : " " + say(m))
        case "fr": return (h == 1 ? "une" : h == 21 ? "vingt et une" : say(h)) + (h < 2 ? " heure" : " heures") + (m == 0 ? "" : " " + say(m))
        case "es": return (h == 1 ? "una" : h == 21 ? "veintiuna" : say(h)) + (m == 0 ? " en punto" : " y " + say(m))
        case "ja": return "\(say(h))時" + (m == 0 ? "" : "\(say(m))分")
        case "zh": return (h == 2 ? "两" : say(h)) + "点" + (m == 0 ? "" : (m < 10 ? "零" : "") + "\(say(m))分")
        case "ko": return (1...12 ~= h ? ["한", "두", "세", "네", "다섯", "여섯", "일곱", "여덟", "아홉", "열", "열한", "열두"][h - 1] : say(h)) + "시" + (m == 0 ? "" : " \(say(m))분")
        default: return say(h) + (m == 0 ? "" : m < 10 ? " " + say(0) + " " + say(m) : " " + say(m))
        }
    }

    /// Digit by digit, with a breath between the groups.
    private static let phone = regex("(?<![\\p{L}\\p{N}.,/-])(?:(?<plus>\\+)\\s?\\d[\\d \u{A0}()./-]{6,}\\d|\\(\\d{2,5}\\)[ \u{A0}]?\\d[\\d \u{A0}-]{3,}\\d|0\\d{1,5}[ \u{A0}/-]\\d[\\d \u{A0}/-]{3,}\\d|\\d{3}-\\d{3}-\\d{4})(?![\\p{L}\\p{N}])")
    private func phone(_ f: Found) -> String? {
        let all = f.text.substring(with: f.match.range), groups = all.split { !$0.isNumber }.map(String.init)
        guard 6...15 ~= all.filter(\.isNumber).count else { return nil }
        return (f["plus"].isEmpty ? "" : words.plus + " ") + groups.map(digits).joined(separator: isAsian ? "、" : ", ")
    }
}

extension String {
    /// Arabic and Persian digits as 0 to 9.
    fileprivate func applyingLatinDigits() -> String {
        guard unicodeScalars.contains(where: { 0x660...0x669 ~= $0.value || 0x6F0...0x6F9 ~= $0.value || 0x966...0x96F ~= $0.value || 0xFF10...0xFF19 ~= $0.value }) else { return self }
        return String(String.UnicodeScalarView(unicodeScalars.map { s in
            for zero in [0x660, 0x6F0, 0x966, 0xFF10] as [UInt32] where zero...(zero + 9) ~= s.value { return Unicode.Scalar(s.value - zero + 0x30)! }
            return s.value == 0x66B ? "." : s.value == 0x66C ? "," : s
        }))
    }
}
