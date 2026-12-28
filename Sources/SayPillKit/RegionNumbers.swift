import Foundation

/// Writes numbers the way the Mac's region does: 1.500,75 in Germany, 1,500.75 in the US, 1'500.75 in Switzerland.
/// The speech models follow the spoken language instead, so an English email from Germany would mix both.
/// "2.1" is an amount in "2.1 percent" and a version in "please test 2.1". In doubt the dot stays: "2,1" is wrong for a version, but "2.1" is never wrong in English.
enum RegionNumbers {
    /// How the numbers in a text are written before the change.
    enum Source { case english, german
        var group: String { self == .english ? "," : "." }
        var decimal: String { self == .english ? "." : "," }
    }

    static func apply(to text: String, from source: Source, locale: Locale, skip: [Range<String.Index>] = []) -> String {
        guard let decimal = locale.decimalSeparator else { return text }
        let g = NSRegularExpression.escapedPattern(for: source.group), d = NSRegularExpression.escapedPattern(for: source.decimal)
        // 1: whole part, with or without groups. 2: what follows the decimal sign. Never a part of something longer, like 1.2.3 or 24.12.2026.
        let pattern = try! NSRegularExpression(pattern: "(?<![\\p{L}\\p{N}.,:/_@-])(\\d{1,3}(?:\(g)\\d{3})+|\\d+)(?:\(d)(\\d+))?(?![\\p{L}\\p{N}_@/:]|[.,:-]\\d)")
        var out = text
        let matches = pattern.matches(in: text, range: NSRange(text.startIndex..., in: text)), measured = measured(matches.map { Range($0.range, in: text)! }, in: text)
        for (i, match) in matches.enumerated().reversed() {
            let range = Range(match.range, in: text)!, whole = String(text[Range(match.range(at: 1), in: text)!]), tail = Range(match.range(at: 2), in: text).map { String(text[$0]) }
            if skip.contains(where: { $0.overlaps(range) }) { continue }
            let grouped = whole.contains(source.group), digits = whole.replacingOccurrences(of: source.group, with: "")
            if grouped, whole.components(separatedBy: source.group).count == 4, tail == nil, whole.components(separatedBy: source.group).allSatisfy({ Int($0)! < 256 }) { continue }  // an address like 192.168.100.200
            let amount = isAmount(text, range)
            // The models write an English version with a dot, a German one too: only English has to tell them from amounts.
            if let tail, !amount {
                if isName(text[..<range.lowerBound]) || isVersion(text[range.upperBound...]) { continue }
                let isLong = grouped || tail.count > 2 || digits.count > 3 && !(1900...2100).contains(Int(digits) ?? 0)
                if source == .english, !measured[i], !isLong { continue }
            }
            var new = whole
            // Without groups it may be a year, a postcode or a code. Only an amount gets them.
            if grouped || (amount && digits.count >= 4 && !digits.hasPrefix("0")) { new = format(digits, locale) ?? whole }
            if let tail { new += decimal + tail }
            if new != text[range] { out.replaceSubrange(range, with: new) }
        }
        return out
    }

    /// Money or a measure, but not a time: "in 2000 years" is fine as it is.
    private static func isAmount(_ text: String, _ range: Range<String.Index>) -> Bool {
        let before = text[..<range.lowerBound].last, after = text[range.upperBound...]
        if let before, "$€£¥".contains(before) { return true }
        if let next = after.first(where: { $0 != " " && $0 != "\u{a0}" }), "$€£¥%".contains(next) { return true }
        let word = after.drop { $0 == " " || $0 == "\u{a0}" }.prefix { $0.isLetter }.lowercased()
        return after.first?.isWhitespace == true && amounts.contains(word)
    }
    private static let amounts: Set = ["dollar", "dollars", "euro", "euros", "cent", "cents", "pounds", "francs", "franken", "percent", "prozent", "million", "billion", "millionen", "milliarden", "milliarde",
                                       "kilo", "kilos", "kilometer", "kilometers", "kilometres", "km", "miles", "meilen", "meter", "meters", "metres", "cm", "mm", "kg", "grad", "degrees", "gigabyte", "gigabytes", "gb", "megabyte", "megabytes", "mb"]

    // MARK: Amounts and versions

    /// Which numbers count or measure something: "2.5 hours", "an average of 4.5", "0.6". In "between 2.1 and 2.5 percent" it is both.
    private static func measured(_ ranges: [Range<String.Index>], in text: String) -> [Bool] {
        var sure = ranges.map { range in
            if isAmount(text, range) || text[range].hasPrefix("0") { return true }
            let before = text[..<range.lowerBound].suffix(80), after = text[range.upperBound...].prefix(30)
            return found(countedAfter, after) || found(measureBefore, before) || found(sumBefore, before)
        }
        func isLinked(_ i: Int) -> Bool { found(link, text[ranges[i].upperBound..<ranges[i + 1].lowerBound]) }
        for i in ranges.indices.dropFirst() where sure[i - 1] && !text[ranges[i - 1]].hasPrefix("0") && isLinked(i - 1) { sure[i] = true }
        for i in ranges.indices.dropLast().reversed() where sure[i + 1] && isLinked(i) { sure[i] = true }
        return sure
    }
    private static func isVersion(_ after: Substring) -> Bool { found(versionAfter, after.prefix(30)) }

    private static func regex(_ pattern: String) -> NSRegularExpression { try! NSRegularExpression(pattern: pattern, options: .caseInsensitive) }
    private static func found(_ regex: NSRegularExpression, _ text: Substring) -> Bool { let s = String(text); return regex.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil }
    private static let countedAfter = regex("^(?:[ \\u00A0-](?:seconds?|minutes?|hours?|days?|weeks?|months?|years?|inch(?:es)?|foot|feet|yards?|miles?|met(?:er|re)s?|kilomet(?:er|re)s?|lit(?:er|re)s?|gallons?|grams?|ounces?|tons?|tonnes?|kilos?|watts?|volts?|amps?|gigabytes?|megabytes?|terabytes?|tb|kw|kwh|ghz|mhz|stars?|points?|thousand|trillion|times|plus|minus|divided|multiplied)\\b| ?[+×÷=*°])")
    /// "The average was 4.5", "it rose by 2.1". Only small words may stand between.
    private static let measureBefore = regex("\\b(?:average|averaged|averages|averaging|mean|median|rate|rates|rating|ratings|rated|score|scores|scored|price|prices|priced|cost|costs|worth|value|ratio|factor|index|gpa|grade|temperature|speed|weight|weighs|weighed|height|length|width|distance|measures|measured|rose|risen|fell|fallen|grew|grown|increased|decreased|multiplied|divided|equals|pi)(?: (?:is|was|are|were|be|of|at|by|to|from|about|around|roughly|nearly|almost|only|just|now|currently|between|under|over|than|more|less|a|an|the))* $")
    private static let sumBefore = regex("\\d (?:plus|minus|times|divided by|multiplied by|[+×÷=*]) $")
    private static let link = regex("^(?: ?[-–] ?|,? (?:to|and|or) |, )$"), versionAfter = regex("^ (?:release|update|version|build|beta|alpha|rc|upgrade|patch)s?\\b")

    /// "macOS 27.3", "version 0.2" and "at 10.30" are not decimals.
    private static func isName(_ before: Substring) -> Bool {
        guard before.last?.isWhitespace == true else { return false }
        var words = before.suffix(120).split(whereSeparator: \.isWhitespace)
        // "versions 1.5, 1.6 and 2.0": the word before the whole list counts.
        while let last = words.last, words.count > 1, last.first?.isNumber == true && last.contains(".") || (["and", "or", "to", "und", "oder", "bis"].contains(last) && words[words.count - 2].first?.isNumber == true) { words.removeLast() }
        guard let last = words.last else { return false }
        if last.hasPrefix("-") { return true }  // an option in Terminal
        let word = last.trimmingCharacters(in: .punctuationCharacters)
        if names.contains(word.lowercased()) { return true }
        // A capital letter inside a sentence is a name in English. In German every noun has one, but names of software rarely stand alone there either.
        let starts = words.count == 1 || words[words.count - 2].last.map { ".!?:".contains($0) } == true
        return word.dropFirst().contains(where: \.isUppercase) || (!starts && word.first?.isUppercase == true)
    }
    private static let names: Set = ["version", "versions", "versionen", "v", "release", "update", "chapter", "section", "figure", "step", "kapitel", "abschnitt", "abbildung", "schritt", "at", "um"]

    private static func format(_ digits: String, _ locale: Locale) -> String? {
        guard let n = Int(digits) else { return nil }
        let f = NumberFormatter(); f.locale = locale; f.numberStyle = .decimal
        guard let s = f.string(from: n as NSNumber), s.allSatisfy({ !$0.isNumber || $0.isASCII }) else { return nil }
        return s
    }
}
