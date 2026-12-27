import Foundation
import NaturalLanguage

/// "See you at 6.15" becomes "See you at 6:15". The speech models often write English times with a dot, and sometimes with a space: "at 6 15". The Mac app and the mobile app have the same file: changes belong in both.
/// Only where the words around make a time likely. In doubt the dot stays, because prices, versions, dates and measures have one too.
enum ClockTimes {
    static func apply(to text: String, locale: Locale = .current, keep: [String] = []) -> String {
        let all = time.matches(in: text, range: NSRange(text.startIndex..., in: text)).map { Range($0.range, in: text)! }
        guard !all.isEmpty, isEnglish(text), usesColon(locale) else { return text }
        let kept = keep.filter { !$0.isEmpty }.flatMap { ranges(of: $0, in: text) }, spots = all.map { Spot(text, $0) }
        var sure = spots.map(\.isTime)
        // "From 6.15 to 7.30 pm": what is true for one is true for the other.
        func isLinked(_ i: Int) -> Bool { spots.indices.contains(i) && spots.indices.contains(i + 1) && text.distance(from: all[i].upperBound, to: all[i + 1].lowerBound) < 10 && matches(link, text[all[i].upperBound..<all[i + 1].lowerBound]) }
        for i in spots.indices.dropFirst() where sure[i - 1] && isLinked(i - 1) && spots[i].goesOn && !spots[i].isMeasure { sure[i] = true }
        for i in spots.indices.dropLast().reversed() where sure[i + 1] && isLinked(i) && !spots[i].isMeasure { sure[i] = true }
        var out = text
        for i in spots.indices.reversed() where sure[i] && !kept.contains(where: { $0.overlaps(all[i]) }) {
            // "2-6.15" is something else, "6.15-7.30" is not.
            if text[..<all[i].lowerBound].last.map({ "-–".contains($0) }) == true, !isLinked(i - 1) { continue }
            if let next = text[all[i].upperBound...].first, "-–".contains(next), !isLinked(i) { continue }
            out.replaceSubrange(all[i], with: "\(spots[i].hour):\(spots[i].minutes)")
        }
        return out
    }

    /// 0.00 to 23.59 or 6 15, never a part of something longer like 24.12.2026, 1.10.2 or a phone number, and never with a currency or a unit right next to it.
    private static let time = regex("(?<![\\p{L}\\p{N}.,:/_@#$€£¥+])(?<![$€£¥]\\s)(?:[01]?\\d|2[0-3])(?:\\.|(?<!\\d \\d|\\d \\d\\d) (?=\\d\\d(?! \\d)))[0-5]\\d(?=\\s?[ap]\\.?m\\b|(?![\\p{L}\\p{N}_@/:%°$€£¥+]|[.,]\\d|\\s[%°$€£¥]))")
    private static let link = regex("^(?:\\s?[-–]\\s?|\\s(?:to|and|or|until|till)\\s)$")
    private static let halfDay = regex("^\\s?[ap]\\.?m\\b(?!\\s(?:I|not)\\b)"), partOfDay = regex("^\\s(?:o['’]clock|sharp|in the (?:morning|afternoon|evening)|at night)\\b")

    private struct Spot {
        let hour: String, minutes: String, hasSpace: Bool, before: [String], after: [String], rest: Substring

        /// The words of the same sentence, as far as they are near.
        init(_ text: String, _ range: Range<String.Index>) {
            let parts = text[range].split { !$0.isNumber }
            hour = String(parts[0]); minutes = String(parts[1]); hasSpace = text[range].contains(" "); rest = text[range.upperBound...].prefix(300)
            let left = text[..<range.lowerBound].suffix(300)
            before = words(left[(ends(left).last ?? left.startIndex)...]); after = words(rest[..<(ends(rest).first ?? rest.endIndex)])
        }

        var isTime: Bool {
            if matches(halfDay, rest) { return true }
            if isMeasure { return false }
            if matches(partOfDay, rest) { return true }
            guard goesOn else { return next.map(ClockTimes.events.contains) == true && before.last.map(ClockTimes.owners.contains) == true }
            var near = before
            if near.count > 1, let last = near.last, ["about", "around", "exactly", "roughly", "approximately", "like"].contains(last), near[near.count - 2] == "at" { near.removeLast() }
            guard let last = near.last else { return false }
            // "At 0.30" is hardly ever half past midnight.
            if ["at", "until", "till"].contains(last) { return hour != "0" || hasCue }
            // "By 2.15" and "from 2.15" can be anything, so something else has to tell of a time. "By 20 25" is a year.
            if hasSpace, Int(hour)! > 12 { return false }
            return ["by", "before", "after", "around", "about", "from", "since", "between"].contains(last) && Int(minutes)! % 5 == 0 && hasCue && !changes
        }

        private var next: String? { rest.first?.isWhitespace == true ? after.first : nil }
        /// What can follow a time: the end, a comma, "on Monday". But not "percent", "metres" or "each".
        var goesOn: Bool {
            guard let first = rest.first(where: { !$0.isWhitespace || $0.isNewline }), first.isLetter || first.isNumber else { return true }
            return next.map(ClockTimes.followers.contains) == true
        }
        /// Prices, rates and scores, and versions of software.
        var isMeasure: Bool {
            if (before + after).contains(where: ClockTimes.measures.contains) { return true }
            return before.suffix(5).contains(where: ClockTimes.numbered.contains) && !hasCue
        }
        private var hasCue: Bool { (before + after).contains(where: ClockTimes.cues.contains) }
        private var changes: Bool { (before + after).contains(where: ClockTimes.movements.contains) }
    }

    private static let days: Set = ["monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday", "mondays", "tuesdays", "wednesdays", "thursdays", "fridays", "saturdays", "sundays", "weekdays", "weekends", "tomorrow", "today", "tonight", "yesterday"]
    private static let events: Set = ["train", "bus", "tram", "flight", "plane", "ferry", "boat", "meeting", "appointment", "call", "show", "screening", "slot", "class", "departure"]
    private static let owners: Set = ["the", "a", "my", "our", "your", "his", "her", "their", "this", "that"]
    private static let followers: Set = days.union(["on", "in", "for", "to", "until", "till", "and", "or", "but", "so", "because", "if", "when", "while", "from", "at", "with", "without", "before", "after", "as", "then", "instead", "rather", "than", "by", "near", "outside",
                                                    "i", "you", "he", "she", "it", "we", "they", "the", "my", "your", "our", "this", "that", "next", "every", "is", "was", "work", "works", "would", "will", "should", "please", "sharp", "latest", "again", "already", "now", "daily", "local", "gmt", "utc", "cet", "est", "pst", "i'm", "i'll", "we'll", "we're", "it's", "that's"])
    private static let cues: Set = days.union(events).union(["morning", "afternoon", "evening", "night", "noon", "midnight", "weekend", "clock", "o'clock", "hour", "hours", "meet", "see", "lunch", "dinner", "breakfast", "brunch", "leave", "leaves", "leaving", "arrive", "arrives", "arriving", "arrived", "departs",
                                                             "start", "starts", "begin", "begins", "open", "opens", "close", "closes", "closed", "doors", "home", "back", "ready", "wake", "awake", "asleep", "bed", "lands", "boarding", "gate", "station", "airport", "school", "party", "movie", "free", "available", "busy", "shift", "finish", "finished", "done", "late", "pick", "here", "there", "meetings", "calls", "appointments"])
    private static let measures: Set = ["price", "prices", "priced", "cost", "costs", "value", "valued", "rate", "rates", "rated", "rating", "score", "scores", "scored", "average", "averaged", "averages", "averaging", "stock", "stocks", "shares", "traded", "trading", "trades", "sell", "sells", "selling", "sold", "worth", "percent", "percentage", "interest", "inflation",
                                        "ratio", "gpa", "grade", "grades", "odds", "index", "temperature", "expensive", "cheap", "cheaper", "speed", "ph", "voltage", "volts", "peaked", "threshold", "dollar", "euro", "pound", "yen", "franc", "bitcoin", "measured", "measures"]
    private static let numbered: Set = ["version", "versions", "macos", "ios", "ipados", "watchos", "android", "python", "xcode", "ubuntu", "firmware", "chapter", "section", "figure", "paragraph"]
    private static let movements: Set = ["grew", "grow", "grows", "rose", "rise", "rises", "fell", "falls", "increased", "increases", "decreased", "decreases", "dropped", "drops", "improved", "gained", "lost", "jumped", "went", "up", "down"]

    // MARK: Language and region

    /// Very short texts look Danish because of "at".
    private static func isEnglish(_ text: String) -> Bool {
        let recognizer = NLLanguageRecognizer(); recognizer.processString(text)
        return recognizer.dominantLanguage == .english || words(text.prefix(60)).count < 5 && (recognizer.languageHypotheses(withMaximum: 5)[.english] ?? 0) > 0.2
    }
    /// How someone who writes English in this region writes a time: 6.15 in Denmark, Finland and Indonesia, 6:15 nearly everywhere else.
    private static func usesColon(_ locale: Locale) -> Bool {
        var parts = Locale.Components(locale: locale); parts.languageComponents = .init(languageCode: .english, region: parts.languageComponents.region)
        let formatter = DateFormatter(); formatter.locale = Locale(components: parts); formatter.dateStyle = .none; formatter.timeStyle = .short
        return formatter.string(from: .now).contains(":")
    }

    // MARK: Reading

    private static func regex(_ pattern: String) -> NSRegularExpression { try! NSRegularExpression(pattern: pattern, options: .caseInsensitive) }
    private static func matches(_ regex: NSRegularExpression, _ text: Substring) -> Bool { let s = String(text); return regex.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil }
    /// Small letters, with "I’m" as "i'm".
    private static func words(_ text: Substring) -> [String] { text.split { !$0.isLetter && !$0.isNumber && !"'’".contains($0) }.map { $0.lowercased().replacingOccurrences(of: "’", with: "'") } }
    /// Where sentences end: after ". ", "? " or a new line, but not after the dot in 6.15.
    private static func ends(_ text: Substring) -> [String.Index] {
        text.indices.filter { i in
            if text[i].isNewline { return true }
            guard ".!?".contains(text[i]) else { return false }
            let next = text.index(after: i)
            return next == text.endIndex || text[next].isWhitespace
        }
    }
    private static func ranges(of part: String, in text: String) -> [Range<String.Index>] {
        var found: [Range<String.Index>] = [], from = text.startIndex
        while let range = text.range(of: part, options: .caseInsensitive, range: from..<text.endIndex) { found.append(range); from = range.upperBound }
        return found
    }
}
