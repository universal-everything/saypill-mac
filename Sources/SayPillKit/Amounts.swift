import Foundation

/// Round numbers the way people write them: "200K" for 200,000 and "2.3 million" for 2,300,000. Exact numbers stay exact.
/// Comes after the numbers have the format of the region. The Mac app and the mobile app have the same file: changes belong in both.
/// German has no short form for thousands that fits everywhere, so there "200.000 Euro" stays, and only millions get their word.
enum Amounts {
    static func apply(to text: String, group: String, decimal: String, keep: [String] = []) -> String {
        guard text.range(of: "\\d|million|milliard|billion|thousand|tausend|trillion", options: [.regularExpression, .caseInsensitive]) != nil, let tongue = Rewriting.tongue(text) else { return text }
        let halves = tongue == .english ? englishHalves(text, group, decimal, keep) : germanHalves(text, group, decimal, keep)
        return round(joined(halves, group, keep), tongue, group, decimal, keep)
    }

    /// "Zwei Millionen 300.000" and "2 million 300,000" are one number.
    private static func joined(_ text: String, _ group: String, _ keep: [String]) -> String {
        let g = NSRegularExpression.escapedPattern(for: group), parts = Rewriting.regex("(?<![\\p{L}\\p{N}.,-])(?<count>[a-zäöüß]+|\\d{1,3}) (?:million|millionen) (?:and |und )?(?<rest>\\d{1,3}\(g)\\d{3})(?![\\p{L}\\p{N}%]|[.,]\\d|\(g)\\d)")
        return Rewriting.apply(parts, to: text, keep: keep) { found in
            let said = found.part("count").lowercased(), rest = found.part("rest")
            guard let n = said == "a" ? 1 : small[said] ?? german[said] ?? Int(said) else { return nil }
            return "\(n)\(group)" + String(repeating: "0", count: 7 - rest.count) + rest
        }
    }

    // MARK: Round numbers

    private static func round(_ text: String, _ tongue: Rewriting.Tongue, _ group: String, _ decimal: String, _ keep: [String]) -> String {
        let g = NSRegularExpression.escapedPattern(for: group), number = Rewriting.regex("(?<![\\p{L}\\p{N}_@#/:.,’'+-])(?<sign>[$€£¥]\\s?)?(?<whole>\\d{1,3}(?:\(g)\\d{3})+)(?![\\p{L}\\p{N}_@/:’'-]|[.,]\\d|\(g)\\d|\\s?[%°‰])")
        func value(_ s: String) -> Int? { Int(s.filter(\.isNumber)) }
        /// One exact number in the sentence, and all of them stay exact: "it grew from 200,000 to 215,350".
        func isExact(_ around: String) -> Bool {
            number.matches(in: around, range: NSRange(around.startIndex..., in: around)).contains { m in
                Range(m.range(withName: "whole"), in: around).flatMap { value(String(around[$0])) }.map { $0 >= 10_000 && short($0, .english, decimal) == nil } ?? false
            }
        }
        var out = Rewriting.apply(number, to: text, keep: keep) { found in
            guard let n = value(found.part("whole")), let new = short(n, tongue, decimal) else { return nil }
            let before = Rewriting.words(found.before).suffix(4), next = found.next
            if before.contains(where: exact.contains) || before.contains(where: { $0.count > 6 && $0.hasSuffix("nummer") }) || units.contains(next) || scales.contains(next) { return nil }
            // "One in 10,000", "3 out of 10,000".
            if before.suffix(2) == ["out", "of"] || before.last == "in" && before.dropLast().last.map({ $0 == "one" || Int($0) != nil }) == true { return nil }
            if isExact(found.before) || isExact(found.after) { return nil }
            return found.part("sign") + new
        }
        guard tongue == .english else { return out }
        // "200 thousand", and "100k" or "100 K" as the models write it. 300 K can also be a temperature.
        out = Rewriting.apply(thousands, to: out, keep: keep) { found in
            let count = found.part("count")
            if found.part("word").lowercased() == "k" { return found.part("gap").isEmpty || Set(Rewriting.words(found.before) + Rewriting.words(found.after)).isDisjoint(with: ["kelvin", "temperature", "temperatures", "degrees"]) ? count + "K" : nil }
            return (Int(count) ?? 0) >= 10 && !Rewriting.words(found.before).suffix(4).contains(where: exact.contains) ? count + "K" : nil
        }
        return out
    }
    private static let thousands = Rewriting.regex("(?<![\\p{L}\\p{N}_@#/:.,-])(?<count>\\d{1,3}(?:[.,]\\d)?)(?:\\sthousand|(?<gap>\\s)?(?<word>k))(?![\\p{L}\\p{N}_@/:-]|\\.\\p{L})")

    /// Nil when the short form would lose something, or isn't shorter.
    private static func short(_ n: Int, _ tongue: Rewriting.Tongue, _ decimal: String) -> String? {
        for (size, one, many, english) in [(1_000_000_000_000, "Billion", "Billionen", "trillion"), (1_000_000_000, "Milliarde", "Milliarden", "billion"), (1_000_000, "Million", "Millionen", "million")] where n >= size {
            guard n % (size / 100) == 0 else { return nil }  // "2.35 million", but 2,356,000 stays
            var rest = String(n % size / (size / 100)); if rest.count == 1 { rest = "0" + rest }
            while rest.hasSuffix("0") { rest.removeLast() }
            return "\(n / size)" + (rest.isEmpty ? "" : decimal + rest) + " " + (tongue == .english ? english : n == size ? one : many)
        }
        return tongue == .english && n >= 10_000 && n % 1_000 == 0 ? "\(n / 1_000)K" : nil
    }

    /// Nothing but a number, and an English one: in words, or with the commas the speech model writes for English. German has dots there.
    static func isEnglishNumber(_ text: String) -> Bool {
        let whole = text.trimmingCharacters(in: CharacterSet(charactersIn: " .!?\n"))
        if whole.range(of: "^[$€£]?\\d{1,3}(?:,\\d{3})+(?: (?:dollars|euros?|pounds))?$", options: .regularExpression) != nil { return true }
        let words = Rewriting.words(whole.replacingOccurrences(of: "-", with: " ")), known = Set(Numbers.digits.keys).union(Numbers.teens.keys).union(Numbers.tens.keys).union(["a", "hundred", "thousand", "million", "billion", "and", "dollars", "euros", "euro", "pounds"])
        return words.count > 1 && words.allSatisfy(known.contains)
    }
    /// "120K" for "120,000" by itself.
    static func shortAlone(_ text: String, group: String, decimal: String) -> String {
        let pattern = Rewriting.regex("^\\s*(?:[$€£])?(?<whole>\\d{1,3}(?:[.,\\s’'\\u00A0\\u202F]\\d{3})+)(?!\\d)")
        guard let m = pattern.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)), let range = Range(m.range(withName: "whole"), in: text), let n = Int(text[range].filter(\.isNumber)), let new = short(n, .english, decimal) else { return text }
        return text.replacingCharacters(in: range, with: new)
    }

    /// Said on purpose, or not an amount at all.
    private static let exact: Set = ["exactly", "exact", "precisely", "genau", "exakt", "number", "nummer", "code", "pin", "zip", "postcode", "plz", "id", "ticket", "invoice", "order", "account", "phone", "port", "rechnung", "bestellung", "konto"]
    private static let scales: Set = ["million", "millions", "billion", "billions", "trillion", "millionen", "milliarde", "milliarden", "billionen", "thousand", "tausend"]
    /// "10,000 km" and "10,000 years" read better in full.
    private static let units: Set = ["km", "kilometer", "kilometers", "kilometre", "kilometres", "m", "meter", "meters", "metre", "metres", "cm", "mm", "mile", "miles", "feet", "foot", "ft", "inches", "yards", "acres", "hectares", "kg", "kilo", "kilos", "g", "gram", "grams", "tons", "tonnes", "pounds", "lbs", "liters", "litres", "gallons",
                                     "watt", "watts", "kilowatts", "volts", "mah", "rpm", "hertz", "hz", "degrees", "calories", "lumens", "second", "seconds", "minute", "minutes", "hour", "hours", "day", "days", "week", "weeks", "month", "months", "year", "years", "square", "cubic", "light", "bc", "ad", "percent"]

    // MARK: Halves

    private static let small = ["one": 1, "a": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10, "eleven": 11, "twelve": 12, "fifteen": 15, "twenty": 20]
    private static let count = "(?<count>one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve|fifteen|twenty|\\d{1,3})"
    private static let half = Rewriting.regex("(?<![\\p{L}\\p{N}.,-])\(count) and a half (?<scale>thousand|million|billion|trillion)\\b"), after = Rewriting.regex("(?<![\\p{L}\\p{N}.,-])(?:\(count)|a) (?<scale>million|billion|trillion) and a half\\b")
    /// "Between two and 3 million": both the same way.
    private static let both = Rewriting.regex("(?<![\\p{L}\\p{N}.,-])\(count)(?<link> (?:and|to|or) )(?=\\d{1,3}(?:[.,]\\d{1,2})? (?:million|billion|trillion)\\b)"), both2 = Rewriting.regex("(?<![\\p{L}\\p{N}.,-])(?<count>eine?r?|zwei|drei|vier|fünf|sechs|sieben|acht|neun|zehn)(?<link> (?:und|bis|oder) )(?=\\d{1,3}(?:[.,]\\d{1,2})? (?:Millionen|Milliarden)\\b)")

    private static func englishHalves(_ text: String, _ group: String, _ decimal: String, _ keep: [String]) -> String {
        func write(_ found: Rewriting.Found) -> String? {
            let said = found.part("count").lowercased(), scale = found.part("scale")
            guard let n = said.isEmpty ? 1 : small[said] ?? Int(said) else { return nil }
            return scale.lowercased() == "thousand" ? "\(n)\(group)500" : "\(n)\(decimal)5 \(scale)"
        }
        let halves = Rewriting.apply(after, to: Rewriting.apply(half, to: text, keep: keep, write), keep: keep, write)
        return Rewriting.apply(both, to: halves, keep: keep) { found in
            // "One of the two and 3 million others" is not a range.
            guard let n = small[found.part("count").lowercased()], found.part("link") != " and " || found.last == "between" else { return nil }
            return "\(n)" + found.part("link")
        }
    }

    private static let german = ["ein": 1, "eine": 1, "zwei": 2, "drei": 3, "vier": 4, "fünf": 5, "sechs": 6, "sieben": 7, "acht": 8, "neun": 9, "zehn": 10, "elf": 11, "zwölf": 12]
    private static let halb = Rewriting.regex("(?<![\\p{L}\\p{N}-])(?:(?<count>ein|zwei|drei|vier|fünf|sechs|sieben|acht|neun|zehn|elf|zwölf)einhalb|anderthalb)\\s?(?<scale>tausend|Millionen|Milliarden|Billionen)\\b")
    private static func germanHalves(_ text: String, _ group: String, _ decimal: String, _ keep: [String]) -> String {
        let halves = Rewriting.apply(halb, to: text, keep: keep) { found in
            let n = german[found.part("count").lowercased()] ?? 1, scale = found.part("scale")
            return scale.lowercased() == "tausend" ? "\(n)\(group)500" : "\(n)\(decimal)5 \(scale)"
        }
        return Rewriting.apply(both2, to: halves, keep: keep) { found in
            guard let n = german[found.part("count").lowercased()], found.part("link") != " und " || found.last == "zwischen" else { return nil }
            return "\(n)" + found.part("link")
        }
    }
}
