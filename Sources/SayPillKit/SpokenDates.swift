import Foundation

/// Dates the way people write them: "the 3rd of January", "March 21, 2027" in the US and "21 March 2027" in Germany or the UK, "am 3. Januar".
/// The month stays a word when it was said as one. Other languages than English and German keep what the speech model wrote, which is right nearly always.
/// The Mac app and the mobile app have the same file: changes belong in both.
enum SpokenDates {
    static func apply(to text: String, locale: Locale = .current, keep: [String] = []) -> String {
        guard text.range(of: hint, options: [.regularExpression, .caseInsensitive]) != nil else { return text }
        switch Rewriting.tongue(text) {
        case .english: return english(text, monthFirst: isMonthFirst(locale), keep)
        case .german: return german(text, keep)
        case nil: return text
        }
    }
    /// Most dictations have no date at all.
    private static let hint = "\\d|(?:first|second|third|th|te[nrms]?)\\b"

    /// How this region writes a day in English: "January 3" or "3 January".
    static func isMonthFirst(_ locale: Locale) -> Bool {
        var parts = Locale.Components(locale: locale)
        // English with a German region: people there write "3 January", whichever English was picked.
        parts.languageComponents = .init(languageCode: .english, region: locale.region ?? parts.languageComponents.region); parts.region = nil
        let format = DateFormatter.dateFormat(fromTemplate: "dMMMM", options: 0, locale: Locale(components: parts)) ?? "MMMM d"
        return format.first == "M"
    }

    // MARK: English

    private static let ones = ["first": 1, "second": 2, "third": 3, "fourth": 4, "fifth": 5, "sixth": 6, "seventh": 7, "eighth": 8, "ninth": 9]
    private static let ordinals: [String: Int] = {
        var all = ones.merging(["tenth": 10, "eleventh": 11, "twelfth": 12, "thirteenth": 13, "fourteenth": 14, "fifteenth": 15, "sixteenth": 16, "seventeenth": 17, "eighteenth": 18, "nineteenth": 19, "twentieth": 20, "thirtieth": 30]) { a, _ in a }
        for (word, n) in ones { all["twenty " + word] = 20 + n }
        all["thirty first"] = 31
        return all
    }()
    private static let ordinal = "(?:(?:twenty|thirty)[ -](?:first|second|third|fourth|fifth|sixth|seventh|eighth|ninth)|first|second|third|fourth|fifth|sixth|seventh|eighth|ninth|tenth|eleventh|twelfth|(?:thir|four|fif|six|seven|eigh|nine)teenth|twentieth|thirtieth)"
    private static let day = "(?:\\d{1,2}(?:st|nd|rd|th)?|\(ordinal))"
    /// With a capital: "may" and "march" are other words.
    private static let month = "(?-i:January|February|March|April|May|June|July|August|September|October|November|December)", year = "(?:1[5-9]|20|21)\\d\\d"
    private static let weekday = "(?-i:Monday|Tuesday|Wednesday|Thursday|Friday|Saturday|Sunday)"
    private static let start = "(?<![\\p{L}\\p{N}.,:/-])", end = "(?![\\p{L}\\p{N}_@/-]|[.,:]\\d)"

    private static let range = Rewriting.regex("\(start)(?<a>\(ordinal))(?<link> (?:to|and|or|until|till|through) (?:the )?)(?=\(day) of \(month)\\b)")
    private static let ofMonth = Rewriting.regex("\(start)(?<day>\(day))(?: day)? of (?<month>\(month))\\b")
    private static let monthDay = Rewriting.regex("\(start)(?<month>\(month)) (?<the>the )?(?<day>\(day))(?:,? (?:of )?(?<year>\(year)))?\(end)")
    private static let dayMonth = Rewriting.regex("\(start)(?<day>\(day)) (?<month>\(month))(?:,? (?:of )?(?<year>\(year)))?\(end)")
    private static let onWeekday = Rewriting.regex("\\b(?<weekday>\(weekday)),? the (?<day>\(ordinal))\(end)")
    private static let onThe = Rewriting.regex("\\b(?<on>on|by|until|till|from|since|is|the date to) the (?<day>\(ordinal))(?=$|[.!?,;:)\\n]| (?:to|until|till|through|and|or) the \(day)\\b)")
    private static let toThe = Rewriting.regex("\\b(?<a>the \\d{1,2}(?:st|nd|rd|th)) (?<link>to|until|till|through|and|or) the (?<day>\(ordinal))\(end)")
    private static let long = Rewriting.regex("\\b(?<of>the|his|her|my|your|our|their|its|a) (?<day>(?:twenty|thirty)[ -](?:first|second|third|fourth|fifth|sixth|seventh|eighth|ninth))\(end)")
    private static let slashes = Rewriting.regex("(?<![\\p{L}\\p{N}/])(?<a>\\d{1,2}) ?(?:slash|/) ?(?<b>\\d{1,2})(?: ?(?:slash|/) ?(?<c>\\d{4}|\\d{2}))?\(end)")
    private static let glued = Rewriting.regex("(?<![\\p{L}\\p{N}.,:/+-])(?<a>0[1-9])(?<b>[0-3]\\d),? (?<year>(?:19|20)\\d\\d)(?!\\p{N}|[.,]\\d)")

    private static func english(_ text: String, monthFirst: Bool, _ keep: [String]) -> String {
        func number(_ said: String) -> Int? {
            let s = said.lowercased().replacingOccurrences(of: "-", with: " ")
            return (ordinals[s] ?? Int(s.prefix { $0.isNumber })).flatMap { (1...31).contains($0) ? $0 : nil }
        }
        func th(_ n: Int) -> String { "\(n)" + ((11...13).contains(n) ? "th" : ["st", "nd", "rd"][safe: n % 10 - 1] ?? "th") }
        func isOrdinal(_ said: String) -> Bool { said.last?.isLetter == true }
        func write(_ day: Int, _ month: String, _ year: String) -> String { monthFirst ? "\(month) \(day)" + (year.isEmpty ? "" : ", " + year) : "\(day) \(month)" + (year.isEmpty ? "" : " " + year) }

        // "From the third to the fifth of June": the month is only said once.
        var out = Rewriting.apply(range, to: text, keep: keep) { f in number(f.part("a")).map { th($0) + f.part("link") } }
        out = Rewriting.apply(ofMonth, to: out, keep: keep) { f in number(f.part("day")).map { th($0) + " of " + f.part("month") } }
        out = Rewriting.apply(monthDay, to: out, keep: keep) { f in
            let said = f.part("day"), month = f.part("month"), year = f.part("year")
            guard let n = number(said) else { return nil }
            // "In May 25 users signed up": not a day. "May second that" isn't one either.
            guard !year.isEmpty || !f.part("the").isEmpty || goesOn(f) else { return nil }
            if f.last == "in", !isOrdinal(said), year.isEmpty { return nil }
            // "March 3 to 5" can't be turned around.
            if !monthFirst, year.isEmpty, f.after.range(of: "^ ?(?:to|and|or|until|through|-|–) ?(?:the )?\\d", options: .regularExpression) != nil { return "\(month) \(n)" }
            return write(n, month, year)
        }
        out = Rewriting.apply(dayMonth, to: out, keep: keep) { f in
            let said = f.part("day"), year = f.part("year")
            guard let n = number(said) else { return nil }
            let isDate = !year.isEmpty || isOrdinal(said) && said.first?.isNumber == true || beforeDay.contains(f.last) && goesOn(f)
            // "The second March release", "3 to 5 May".
            guard isDate else { return nil }
            if monthFirst, f.before.range(of: "\\d ?(?:to|and|or|until|through|-|–) $", options: .regularExpression) != nil { return "\(n) \(f.part("month"))" + (year.isEmpty ? "" : " " + year) }
            return write(n, f.part("month"), year)
        }
        out = Rewriting.apply(onWeekday, to: out, keep: keep) { f in number(f.part("day")).map { f.part("weekday") + (f.all.contains(",") ? "," : "") + " the " + th($0) } }
        out = Rewriting.apply(onThe, to: out, keep: keep) { f in
            // "The winner is the first."
            guard let n = number(f.part("day")), f.part("on").lowercased() != "is" || n > 20 else { return nil }
            return f.part("on") + " the " + th(n)
        }
        out = Rewriting.apply(toThe, to: out, keep: keep) { f in number(f.part("day")).map { f.part("a") + " " + f.part("link") + " the " + th($0) } }
        out = Rewriting.apply(long, to: out, keep: keep) { f in number(f.part("day")).map { f.part("of") + " " + th($0) } }
        out = Rewriting.apply(slashes, to: out, keep: keep) { f in f.all.lowercased().contains("slash") ? f.part("a") + "/" + f.part("b") + (f.part("c").isEmpty ? "" : "/" + f.part("c")) : nil }
        // "Oh three twelve nineteen ninety", which the models write as "0312 1990".
        return Rewriting.apply(glued, to: out, keep: keep) { f in
            Rewriting.words(f.before).contains { ["born", "birthday", "birth", "date", "dated", "on"].contains($0) } && Int(f.part("b"))! > 0 ? f.part("a") + "/" + f.part("b") + "/" + f.part("year") : nil
        }
    }
    private static func goesOn(_ f: Rewriting.Found) -> Bool { f.next.isEmpty && f.after.first != "'" || followers.contains(f.next) }
    private static let beforeDay: Set = ["on", "by", "until", "till", "since", "from", "before", "after", "to", "the", "is", "was", "born", "around", "about", "starting", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday", "next", "last", "this", ""]
    private static let followers: Set = ["at", "is", "was", "are", "were", "will", "would", "and", "or", "but", "for", "to", "until", "till", "through", "from", "in", "on", "with", "because", "if", "when", "as", "so", "that", "which", "i", "you", "we", "he", "she", "it", "they", "the", "my", "our", "your", "a", "an", "works", "work", "please", "this", "next", "last", "should", "could", "can", "has", "had", "then", "instead", "meeting", "deadline", "event", "around", "before", "after", "by", "already", "again", "i'm", "i'll", "we'll", "we're", "it's", "between", "sharp", "latest"]

    // MARK: German

    private static let erste = ["erst": 1, "zweit": 2, "dritt": 3, "viert": 4, "fünft": 5, "sechst": 6, "siebt": 7, "siebent": 7, "acht": 8, "neunt": 9, "zehnt": 10, "elft": 11, "zwölft": 12, "dreizehnt": 13, "vierzehnt": 14, "fünfzehnt": 15, "sechzehnt": 16, "siebzehnt": 17, "achtzehnt": 18, "neunzehnt": 19, "zwanzigst": 20,
                                "einundzwanzigst": 21, "zweiundzwanzigst": 22, "dreiundzwanzigst": 23, "vierundzwanzigst": 24, "fünfundzwanzigst": 25, "sechsundzwanzigst": 26, "siebenundzwanzigst": 27, "achtundzwanzigst": 28, "neunundzwanzigst": 29, "dreißigst": 30, "dreissigst": 30, "einunddreißigst": 31, "einunddreissigst": 31]
    private static let tag = "(?:(?:" + erste.keys.sorted { $0.count > $1.count }.joined(separator: "|") + ")e[nrms]?)", monat = "(?-i:Januar|Jänner|Februar|Feber|März|April|Mai|Juni|Juli|August|September|Oktober|November|Dezember)"
    private static let bis = Rewriting.regex("\(start)(?<a>\(tag))(?<link> (?:bis(?: zum)?|und|oder)(?: de[nmr])? )(?=(?:\(tag)|\\d{1,2}\\.) \(monat)\\b)")
    private static let tagMonat = Rewriting.regex("\(start)(?<day>\(tag)) (?<month>\(monat))\\b")
    /// "Am dritten ersten", and with a year after it "der dritte zwölfte 1990".
    private static let zahlen = Rewriting.regex("\\b(?<am>am|vom|zum|bis|ab|den|dem|der|seit) (?<a>\(tag)) (?<b>\(tag))(?: (?<year>(?:19|20)\\d\\d))?(?<rest>\\.?)(?=$|[\\s,;:!?)])")
    private static let wochentag = Rewriting.regex("\\b(?<weekday>(?-i:Montag|Dienstag|Mittwoch|Donnerstag|Freitag|Samstag|Sonnabend|Sonntag)),? (?<den>de[nmr]) (?<day>\(tag))(?<rest>\\.?)(?=$|[\\s,;:!?)])")
    private static let lang = Rewriting.regex("\\b(?<of>der|die|das|den|dem|am|zum|vom|bis|sein|seinen|seinem|ihr|ihren|ihrem|mein|meinen|meinem|dein|deinen|deinem|unser|unseren|unserem) (?<day>\\p{L}+(?:zehnt|zigst|ßigst|ssigst)e[nrms]?)(?<rest>\\.?)(?=$|[\\s,;:!?)])")
    /// "Er kommt am fünften." Only at the end, because "am fünften" can go on with anything.
    private static let ende = Rewriting.regex("\\b(?<am>am|zum|bis zum|vom) (?<day>\(tag))(?:\\.|(?=[,!?;)])|$)")
    private static let punkte = Rewriting.regex("(?<![\\p{L}\\p{N}.,])(?<a>\\d{1,2}) (?:punkt|dot) (?<b>\\d{1,2}) (?:punkt|dot) (?<year>(?:19|20)\\d\\d)\(end)"), uhr = Rewriting.regex("(?<![\\p{L}\\p{N}.,:/-])(?<h>[01]?\\d|2[0-3])\\.(?<m>[0-5]\\d)(?= Uhr\\b)")

    private static func german(_ text: String, _ keep: [String]) -> String {
        func number(_ said: String) -> Int? { let s = said.lowercased(); return erste[String(s.dropLast(s.hasSuffix("e") ? 1 : 2))] }
        // The dot after the day is the last one of a sentence too, so "den zwölften." becomes "den 12."
        var out = Rewriting.apply(bis, to: text, keep: keep) { f in number(f.part("a")).map { "\($0)." + f.part("link") } }
        out = Rewriting.apply(tagMonat, to: out, keep: keep) { f in number(f.part("day")).map { "\($0). " + f.part("month") } }
        out = Rewriting.apply(zahlen, to: out, keep: keep) { f in
            guard let a = number(f.part("a")), let b = number(f.part("b")), b <= 12 else { return nil }
            let year = f.part("year"), next = f.part("rest").isEmpty && f.after.first == " " ? f.after.dropFirst().first : nil
            // "Der erste zweite Platz" is none.
            guard !year.isEmpty || next?.isUppercase != true && f.part("am").lowercased() != "der" else { return nil }
            return f.part("am") + " \(a).\(b)." + (year.isEmpty ? "" : year + f.part("rest"))
        }
        out = Rewriting.apply(wochentag, to: out, keep: keep) { f in number(f.part("day")).map { f.part("weekday") + (f.all.contains(",") ? "," : "") + " " + f.part("den") + " \($0)." } }
        out = Rewriting.apply(lang, to: out, keep: keep) { f in number(f.part("day")).flatMap { $0 >= 13 ? f.part("of") + " \($0)." : nil } }
        out = Rewriting.apply(ende, to: out, keep: keep) { f in number(f.part("day")).flatMap { $0 > 2 ? f.part("am") + " \($0)." : nil } }
        out = Rewriting.apply(punkte, to: out, keep: keep) { f in f.part("a") + "." + f.part("b") + "." + f.part("year") }
        return Rewriting.apply(uhr, to: out, keep: keep) { f in f.part("h") + ":" + f.part("m") }
    }
}

private extension Array { subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil } }
