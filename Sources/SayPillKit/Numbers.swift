import Foundation
import NaturalLanguage

/// The speech models write most numbers as digits, but not all: codes, phone numbers and short dictations often stay words.
/// This finishes the job for English and German. One to nine stay words in a sentence ("two dogs") unless a unit follows ("2 minutes").
enum Numbers {
    /// With a locale, all numbers also get the format of that region.
    static func apply(to text: String, keep: [String] = [], locale: Locale? = nil) -> String {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        let language = recognizer.dominantLanguage, words = tokens(text)
        // In a few words the language is a guess. In a longer text it is not, and "six" or "acht" are words elsewhere too.
        if words.count > 6, let language, language != .english, language != .german { return text }
        var reader = Reader(words: words, german: language == .german)
        let kept = keep.filter { !$0.isEmpty }.flatMap { text.ranges(of: $0, options: .caseInsensitive) }
        var out = text
        for change in reader.changes().sorted(by: { $0.range.lowerBound > $1.range.lowerBound }) {
            let range = words[change.range.lowerBound].range.lowerBound..<words[change.range.upperBound].range.upperBound
            if !kept.contains(where: { $0.overlaps(range) }) { out.replaceSubrange(range, with: change.text) }
        }
        guard let locale else { return out }
        // Before the region's format, which would make "until 9,30" of a time.
        out = ClockTimes.apply(to: out, locale: locale, keep: keep)
        // Other languages keep the format the speech model chose.
        guard let language = language == .english || language == .german ? language : words.count > 6 ? nil : guess(text) else { return out }
        return RegionNumbers.apply(to: out, from: language == .german ? .german : .english, locale: locale, skip: keep.filter { !$0.isEmpty }.flatMap { out.ranges(of: $0, options: .caseInsensitive) })
    }
    /// All steps for numbers and dates, in the order they need.
    /// `alone`: a number by itself gets short as well. Not in a field of a form, where people need every digit.
    static func written(_ text: String, keep: [String] = [], locale: Locale = .current, short: Bool = true, alone: @autoclosure () -> Bool = false, spoken: [String] = []) -> String {
        var out = Signs.apply(to: apply(to: MoreNumbers.apply(to: text, keep: keep, locale: locale, spoken: spoken), keep: keep, locale: locale))
        if short, let group = locale.groupingSeparator, let decimal = locale.decimalSeparator {
            out = Amounts.apply(to: out, group: group, decimal: decimal, keep: keep)
            if spoken.isEmpty || spoken.contains("en"), Amounts.isEnglishNumber(text), !keep.contains(where: { !$0.isEmpty && text.localizedCaseInsensitiveContains($0) }), alone() { out = Amounts.shortAlone(out, group: group, decimal: decimal) }
        }
        return SpokenDates.apply(to: out, locale: locale, keep: keep)
    }
    private static func guess(_ text: String) -> NLLanguage? {
        let recognizer = NLLanguageRecognizer()
        recognizer.languageConstraints = [.english, .german]
        recognizer.processString(text)
        return recognizer.dominantLanguage
    }

    struct Token { let word: String, range: Range<String.Index>, gap: String }
    struct Change { var range: ClosedRange<Int>, text: String }

    private static let pattern = try! NSRegularExpression(pattern: "[\\p{L}\\p{N}']+")
    private static func tokens(_ text: String) -> [Token] {
        var end = text.startIndex
        return pattern.matches(in: text, range: NSRange(text.startIndex..., in: text)).map { match in
            let range = Range(match.range, in: text)!
            defer { end = range.upperBound }
            return Token(word: text[range].lowercased(), range: range, gap: String(text[end..<range.lowerBound]))
        }
    }

    // MARK: Words

    static let digits = ["zero": 0, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9]
    static let teens = ["ten": 10, "eleven": 11, "twelve": 12, "thirteen": 13, "fourteen": 14, "fifteen": 15, "sixteen": 16, "seventeen": 17, "eighteen": 18, "nineteen": 19]
    static let tens = ["twenty": 20, "thirty": 30, "forty": 40, "fifty": 50, "sixty": 60, "seventy": 70, "eighty": 80, "ninety": 90]
    static let scales = ["thousand": 1_000, "million": 1_000_000, "billion": 1_000_000_000]
    static let ordinals: Set = ["first", "second", "third", "fourth", "fifth", "sixth", "seventh", "eighth", "ninth", "hundredth", "thousandth"]
    static let ziffern = ["null": 0, "eins": 1, "zwei": 2, "zwo": 2, "drei": 3, "vier": 4, "fünf": 5, "sechs": 6, "sieben": 7, "acht": 8, "neun": 9]
    static let zehner = ["zehn": 10, "elf": 11, "zwölf": 12, "dreizehn": 13, "vierzehn": 14, "fünfzehn": 15, "sechzehn": 16, "siebzehn": 17, "achtzehn": 18, "neunzehn": 19,
                         "zwanzig": 20, "dreißig": 30, "dreissig": 30, "vierzig": 40, "fünfzig": 50, "sechzig": 60, "siebzig": 70, "achtzig": 80, "neunzig": 90]
    static let percent: Set = ["percent", "prozent"]
    static let units: Set = ["dollars", "euro", "euros", "cent", "cents", "pounds", "francs", "franken", "million", "billion", "millionen", "milliarden",
                             "seconds", "minutes", "hours", "days", "weeks", "months", "years", "sekunden", "minuten", "stunden", "tage", "tagen", "wochen", "monate", "monaten", "jahre", "jahren", "uhr", "am", "pm",
                             "kilo", "kilos", "kilometer", "kilometers", "kilometres", "km", "miles", "meter", "meters", "metres", "cm", "mm", "kg", "grad", "degrees", "gigabyte", "gigabytes", "gb", "megabyte", "megabytes", "mb"]
    static let money: Set = ["dollar", "dollars", "euro", "euros", "pound", "pounds", "pfund", "franken", "francs", "bucks"]
    static let links: Set = ["or", "to", "oder", "bis"]
    static let beforeTime: Set = ["at", "around", "until", "till", "by", "from"]

    /// "zweihundertfünfzig", which German writes as one word.
    static func german(_ word: String) -> Int? {
        if let n = ziffern[word] ?? zehner[word] { return n }
        for (name, size) in [("tausend", 1000), ("hundert", 100)] {
            guard let split = word.range(of: name) else { continue }
            let before = String(word[..<split.lowerBound]), rest = String(word[split.upperBound...]), after = rest.hasPrefix("und") ? String(rest.dropFirst(3)) : rest
            guard let a = before.isEmpty || before == "ein" ? 1 : german(before), a < 1000, let b = after.isEmpty ? 0 : german(after), b < size else { return nil }
            return a * size + b
        }
        guard let und = word.range(of: "und"), let one = word[..<und.lowerBound] == "ein" ? 1 : ziffern[String(word[..<und.lowerBound])], one > 0,
              let ten = zehner[String(word[und.upperBound...])], ten >= 20 else { return nil }
        return ten + one
    }

    // MARK: Reading

    private struct Item { let value: Int, range: ClosedRange<Int>; var times = 1; var isDigit: Bool { value < 10 } }

    private struct Reader {
        let words: [Token], german: Bool

        /// Only a space or a hyphen before this word.
        private func joined(_ i: Int) -> Bool { i < words.count && (words[i].gap == " " || words[i].gap == "-") }
        private func word(_ i: Int) -> String { words.indices.contains(i) ? words[i].word : "" }

        mutating func changes() -> [Change] {
            var out: [Change] = [], small: [Item] = [], i = 0
            while i < words.count {
                guard let first = item(at: i) else { i += 1; continue }
                var run = [first]
                while let next = nextItem(after: run.last!) { run.append(next) }
                i = run.last!.range.upperBound + 1
                read(run, &out, &small)
                // What follows "point" belongs to the number already: never read "zero point seven" in "two point zero point seven" again.
                if let end = out.last?.range.upperBound, end >= i { i = end + 1 }
            }
            // "one, two, three": a list of numbers.
            var list: [Item] = []
            func close() { if list.count >= 3 { out += list.map { Change(range: $0.range, text: "\($0.value)") } }; list = [] }
            for item in small {
                if let last = list.last, !(item.range.lowerBound == last.range.upperBound + 1 && words[item.range.lowerBound].gap == ", ") { close() }
                list.append(item)
            }
            close()
            // "five to ten minutes": both the same way.
            for item in small.reversed() where !out.contains(where: { $0.range.overlaps(item.range) }) {
                let link = item.range.upperBound + 1
                if joined(link), links.contains(word(link)), joined(link + 1), out.contains(where: { $0.range.lowerBound == link + 1 }) { out.append(Change(range: item.range, text: "\(item.value)")) }
            }
            return out
        }

        private func read(_ run: [Item], _ out: inout [Change], _ small: inout [Item]) {
            let end = run.last!.range.upperBound, before = word(run[0].range.lowerBound - 1), after = joined(end + 1) ? word(end + 1) : ""
            if ordinals.contains(after) { return }  // "twenty first"
            func add(_ text: String, _ items: ArraySlice<Item>) { out.append(Change(range: items.first!.range.lowerBound...items.last!.range.upperBound, text: text)) }

            if run.count == 1 {
                let n = run[0]
                if n.times > 1 { return }
                if ["point", "komma", "comma", "punkt"].contains(after), before != "at", var tail = fraction(from: end + 2) {
                    // "Two point zero point seven" is a version.
                    while after == "point" || after == "punkt", joined(tail.end + 1), word(tail.end + 1) == after, let more = fraction(from: tail.end + 2) { tail = (tail.digits + "." + more.digits, more.end) }
                    out.append(Change(range: n.range.lowerBound...tail.end, text: "\(n.value)\(after == "komma" ? "," : ".")\(tail.digits)"))
                    return
                }
                // "one or two hundred" means 100 or 200.
                if n.value >= 100, links.contains(before), let other = item(at: n.range.lowerBound - 2), other.isDigit, let lead = digits[word(n.range.lowerBound)], lead > 0 { return }
                let exact = n.value != 1 || !["seconds", "minutes", "hours", "days", "weeks", "months", "years"].contains(after)
                if percent.contains(after) { out.append(Change(range: n.range.lowerBound...(end + 1), text: "\(n.value)%")) }
                else if !n.isDigit { add(plain(n.value, german: digits[word(n.range.lowerBound)] == nil && Numbers.german(word(n.range.lowerBound)) != nil), run[...]) }
                else if units.contains(after), exact, n.value > 0 || after == "grad" || after == "degrees" { add("\(n.value)", run[...]) }
                else { small.append(n) }
                return
            }
            // The longest start that makes sense, then the rest.
            for count in stride(from: run.count, through: 2, by: -1) {
                guard let text = together(run[..<count], before: before, after: count == run.count ? after : "") else { continue }
                add(text, run[..<count])
                if before == "plus", text.count >= 8, joined(run[0].range.lowerBound) { out[out.count - 1] = Change(range: (run[0].range.lowerBound - 1)...run[count - 1].range.upperBound, text: "+" + text) }
                if count < run.count { read(Array(run[count...]), &out, &small) }
                return
            }
        }

        /// Numbers said right after each other: codes, phone numbers, years and times.
        private func together(_ run: ArraySlice<Item>, before: String, after: String) -> String? {
            let v = run.map(\.value), all = run.map { String(repeating: "\($0.value)", count: $0.times) }.joined()
            if v == [24, 7] { return "24/7" }
            if v == [50, 50] { return "50/50" }
            if units.contains(after), !["am", "pm"].contains(after) || v.count > 2 { return nil }  // "ten twenty minutes"
            if v.count == 2, (1...12).contains(v[0]), (10...59).contains(v[1]), beforeTime.contains(before) || ["am", "pm"].contains(after) { return "\(v[0]):\(v[1])" }
            if v.allSatisfy({ $0 < 10 }) { return v.count >= 3 ? all : nil }
            if v.allSatisfy({ (10...99).contains($0) }) { return (13...21).contains(v[0]) || v.contains { $0 % 10 != 0 } ? all : nil }
            if v.count == 2, (1...9).contains(v[0]), (10...99).contains(v[1]) { return all }  // "flight one seventy six"
            if v.count == 3, (10...21).contains(v[0]), v[1] == 0, v[2] < 10 { return all }  // "nineteen oh five"
            return v.filter { $0 < 10 }.count >= 3 && v.allSatisfy { $0 < 100 } ? all : nil
        }

        private func fraction(from start: Int) -> (digits: String, end: Int)? {
            // "One point five million": the million belongs to the whole number.
            guard joined(start), let first = english(at: start, scaled: false).map({ Item(value: $0.0, range: start...$0.1) }) ?? item(at: start), first.value < 100 else { return nil }
            var digits = "\(first.value)", last = first
            while first.isDigit, let next = nextItem(after: last), next.isDigit { digits += "\(next.value)"; last = next }
            return (digits, last.range.upperBound)
        }

        private func plain(_ n: Int, german: Bool) -> String {
            guard n >= 10_000 else { return "\(n)" }
            var s = Array("\(n)"), i = s.count - 3
            while i > 0 { s.insert(german ? "." : ",", at: i); i -= 3 }
            return String(s)
        }

        private func nextItem(after item: Item) -> Item? {
            let i = item.range.upperBound + 1
            guard joined(i) else { return nil }
            // "oh" is a zero only between numbers.
            if word(i) == "oh", joined(i + 1), let next = self.item(at: i + 1), next.isDigit { return Item(value: 0, range: i...i) }
            return self.item(at: i)
        }

        private func item(at i: Int) -> Item? {
            guard words.indices.contains(i) else { return nil }
            if let (value, end) = english(at: i) { return Item(value: value, range: i...end) }
            let w = words[i].word
            if let times = ["double": 2, "triple": 3][w], joined(i + 1), let digit = digits[word(i + 1)] { return Item(value: digit, range: i...(i + 1), times: times) }
            if !german, w == "elf" || w == "null" { return nil }  // words in English too
            // "Hundert Euro", but "hundert" and "tausend Dank" stay.
            if w == "hundert" || w == "tausend" { guard joined(i + 1), Numbers.money.contains(word(i + 1)) || percent.contains(word(i + 1)), !["paar", "einige", "mehrere", "viele"].contains(word(i - 1)) else { return nil } }
            guard let value = Numbers.german(w) else { return nil }
            return Item(value: value, range: i...i)
        }

        /// "Hundred two" and "a hundred thousand" are 102 and 100,000. "A hundred" by itself stays, and so does "a couple hundred".
        private func isOneHundred(_ i: Int) -> Bool {
            guard joined(i + 1) || word(i) == "hundred" else { return false }
            let at = word(i) == "a" ? i + 1 : i, before = joined(i) ? word(i - 1) : ""
            guard word(at) == "hundred", !["few", "couple", "several", "many", "half", "some", "a"].contains(before), Int(before) == nil else { return false }
            guard joined(at + 1) else { return false }
            let next = word(at + 1)
            return scales[next] != nil || next == "k" || Numbers.money.contains(next) || percent.contains(next) || (next == "and" ? joined(at + 2) : true) && isBelow100(next == "and" ? at + 2 : at + 1)
        }
        private func isBelow100(_ i: Int) -> Bool { (tens[word(i)] ?? teens[word(i)] ?? digits[word(i)] ?? 0) > 0 }

        /// `scaled`: with "thousand" and "million".
        private func english(at i: Int, scaled: Bool = true) -> (Int, Int)? {
            let isRange = joined(i) && word(i - 1) == "between"
            func below100(_ i: Int) -> (Int, Int)? {
                if let n = tens[word(i)] { if joined(i + 1), let one = digits[word(i + 1)], one > 0 { return (n + one, i + 1) }; return (n, i) }
                return (teens[word(i)] ?? digits[word(i)]).map { ($0, i) }
            }
            /// What follows "hundred" or "thousand", with or without "and".
            func rest(_ i: Int, _ read: (Int) -> (Int, Int)?) -> (Int, Int)? {
                guard joined(i) else { return nil }
                let start = word(i) == "and" && joined(i + 1) ? i + 1 : i
                guard let found = read(start), found.0 > 0 else { return nil }
                let next = joined(found.1 + 1) ? word(found.1 + 1) : ""
                // "Two hundred and three hundred", "between two hundred and three thousand". But "two hundred and fifty thousand" is one number.
                return start > i && (next == "hundred" || scales[next] != nil && (isRange || scales[word(i - 1)] != nil)) ? nil : found
            }
            func below1000(_ i: Int) -> (Int, Int)? {
                // Without "one", the word before "hundred" is "a" or not part of the number.
                let start = isOneHundred(i) ? (1, word(i) == "a" ? i : i - 1) : below100(i)
                guard let (n, end) = start else { return nil }
                guard n > 0, end < i || joined(end + 1), word(end + 1) == "hundred" else { return (n, end) }
                if let (more, last) = rest(end + 2, below100) { return (n * 100 + more, last) }
                return (n * 100, end + 1)
            }
            // "A thousand five hundred", but not "a thousand".
            let thousand = word(i) == "a" && joined(i + 1) && word(i + 1) == "thousand" && !(joined(i) && ["half", "many"].contains(word(i - 1))) && (joined(i + 2) && Numbers.money.contains(word(i + 2)) || rest(i + 2, below1000).map { $0.0 >= 100 } == true)
            guard var (total, end) = thousand ? (1, i) : below1000(i) else { return nil }
            var limit = Int.max, sum = 0
            while scaled, total > 0, joined(end + 1), let scale = scales[word(end + 1)], scale < limit {
                sum += total * scale; end += 1; limit = scale; total = 0
                if let (more, last) = rest(end + 1, below1000), more < scale { total = more; end = last }
            }
            return (sum + total, end)
        }
    }
}

extension String {
    func ranges(of part: String, options: CompareOptions) -> [Range<Index>] {
        var found: [Range<Index>] = [], from = startIndex
        while let range = range(of: part, options: options, range: from..<endIndex) { found.append(range); from = range.upperBound }
        return found
    }
}
