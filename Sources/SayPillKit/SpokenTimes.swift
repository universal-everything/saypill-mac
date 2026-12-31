import Foundation

/// "Halb vier" is 3:30, but Apple and the bigger model both translate it as half past four, and the same goes for Dutch, Swedish, Hungarian, Russian and many more. An appointment would be an hour late.
/// Both get numbers right, so times become numbers before a text is translated. The person's own words stay as they are.
enum SpokenTimes {
    static func digits(_ text: String, language: String) -> String {
        guard let rules = compiled[Translation.base(language)] else { return text }
        return rules.reduce(text) { text, rule in
            var out = "", rest = text.startIndex
            for match in rule.regex.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                guard let all = Range(match.range, in: text), let word = Range(match.range(withName: "n"), in: text), let hour = rule.hours[text[word].lowercased()] ?? Int(text[word]), 1...24 ~= hour else { continue }
                guard !rule.isLoose || isTime(text, all, words: String(text[all].lowercased()), language) else { continue }
                let minutes = ((hour * 60 + rule.minutes) + 24 * 60) % (24 * 60), before = rule.hasBefore ? Range(match.range(withName: "before"), in: text).map { String(text[$0]) } ?? "" : ""
                // Half before one is 12:30, not 0:30.
                let shown = hour <= 12 && minutes < 60 ? minutes + 12 * 60 : minutes
                out += text[rest..<all.lowerBound] + before + "\(shown / 60):" + String(format: "%02d", shown % 60) + rule.after
                rest = all.upperBound
            }
            return out + text[rest...]
        }
    }

    /// "Fél egy" is 12:30, but "fél egy kutyától" is someone afraid of a dog. Such words only count with a word around them that belongs to a time, or if nothing follows.
    private static func isTime(_ text: String, _ range: Range<String.Index>, words: String, _ language: String) -> Bool {
        guard let near = near[Translation.base(language)] else { return true }
        if let only = near.only, !only.contains(where: { words.hasSuffix(" " + $0) }) { return true }
        let next = text[range.upperBound...].drop { $0 == " " }
        guard let first = next.first, first.isLetter || first.isNumber else { return true }
        if near.next.contains(String(next.prefix { $0.isLetter }).lowercased()) { return true }
        let last = text[..<range.lowerBound].split { !$0.isLetter && $0 != "’" && $0 != "'" }.last.map { $0.lowercased() } ?? ""
        return near.last.contains(last)
    }
    /// `only`: the hours that are also a word such as "a". Nil: all of them.
    private struct Near { let last: Set<String>, next: Set<String>, only: [String]? }
    private static let near: [String: Near] = {
        func words(_ s: String) -> Set<String> { Set(s.split(separator: " ").map(String.init)) }
        return [
            "de": Near(last: [], next: [], only: ["ein"]),
            "nl": Near(last: words("om rond tegen tot vanaf naar van na sinds"), next: words("uur of en vanmiddag vannacht morgen"), only: ["een"]),
            "sv": Near(last: words("klockan kl vid till från runt omkring före efter"), next: words("och eller i på idag imorgon"), only: ["ett"]),
            "da": Near(last: words("klokken kl ved til fra omkring før efter"), next: words("og eller i på"), only: ["et"]),
            "nb": Near(last: words("klokken klokka kl ved til fra rundt før etter"), next: words("og eller i på"), only: ["en", "ett"]),
            "hu": Near(last: words("ma holnap este reggel délután délelőtt éjjel hétfőn kedden szerdán csütörtökön pénteken szombaton vasárnap"), next: words("óra órakor után előtt körül van és vagy tájban felé"), only: ["egy", "két", "kettő", "három", "négy", "öt", "hat", "hét", "nyolc", "kilenc", "tíz", "tizenegy", "tizenkettő"]),
            "cs": Near(last: words("v ve o do od po před kolem okolo na"), next: words("ráno večer odpoledne v na a nebo"), only: nil),
            "sk": Near(last: words("o do od po pred okolo na"), next: words("ráno večer popoludní v na a alebo"), only: nil),
            "pl": Near(last: words("o do od przed około jest"), next: words("rano wieczorem po w na u i lub jutro dziś"), only: nil),
            "ru": Near(last: words("в около до к после с уже сейчас"), next: words("ночи дня утра вечера в на у и или"), only: nil),
            "lt": Near(last: words("apie iki nuo po prieš"), next: words("vakaro ryto vakare ryte prie ir ar"), only: nil),
            "en": Near(last: words("at by until till around about before after since is was it's it’s"), next: words("in on at and or so then today tonight tomorrow"), only: nil),
        ]
    }()

    /// `isLoose`: the words can mean something else too. Marked with ~ below.
    private struct Rule { let regex: NSRegularExpression, hours: [String: Int], minutes: Int, after: String, hasBefore: Bool, isLoose: Bool }
    /// The words for 1 to 12. Several forms are separated by |.
    private static func rules(_ words: String, _ patterns: [(String, Int)], after: String = "") -> [Rule] {
        var hours: [String: Int] = [:]
        for (n, forms) in words.split(separator: " ").enumerated() { for form in forms.split(separator: "|") { hours[form.replacingOccurrences(of: "_", with: " ")] = n + 1 } }
        // The longest first, so that "elf" doesn't end at "e".
        let all = hours.keys.sorted { ($0.count, $0) > ($1.count, $1) }.map(NSRegularExpression.escapedPattern).joined(separator: "|")
        return patterns.map { pattern, minutes in
            let source = "(?<![\\p{L}\\p{N}])" + pattern.replacingOccurrences(of: "~", with: "").replacingOccurrences(of: "#", with: "(?<n>\(all)|\\d{1,2})(?![:.,]?\\d)") + "(?![\\p{L}\\p{N}])"
            return Rule(regex: try! NSRegularExpression(pattern: source, options: .caseInsensitive), hours: hours, minutes: minutes, after: after, hasBefore: pattern.contains("<before>"), isLoose: pattern.hasPrefix("~"))
        }
    }
    private static let compiled: [String: [Rule]] = [
        // What comes first counts first: "fünf vor halb vier" before "halb vier".
        "de": rules("eins|ein zwei drei vier fünf sechs sieben acht neun zehn elf zwölf", [
            ("~fünf vor halb #(?: Uhr)?(?! (?:Monat|Woche|Tag|Jahr|Stunde|Minute|Sekunde))", -35), ("~fünf nach halb #(?: Uhr)?(?! (?:Monat|Woche|Tag|Jahr|Stunde|Minute|Sekunde))", -25), ("~zehn vor halb #(?: Uhr)?(?! (?:Monat|Woche|Tag|Jahr|Stunde|Minute|Sekunde))", -40), ("~zehn nach halb #(?: Uhr)?(?! (?:Monat|Woche|Tag|Jahr|Stunde|Minute|Sekunde))", -20), ("~halb #(?: Uhr)?(?! (?:Monat|Woche|Tag|Jahr|Stunde|Minute|Sekunde))", -30),
            ("~Viertel nach #(?: Uhr)?(?! (?:Monat|Woche|Tag|Jahr|Stunde|Minute|Sekunde))", 15), ("~Viertel vor #(?: Uhr)?(?! (?:Monat|Woche|Tag|Jahr|Stunde|Minute|Sekunde))", -15), ("~drei ?viertel #(?: Uhr)?(?! (?:Monat|Woche|Tag|Jahr|Stunde|Minute|Sekunde))", -15), ("~(?<before>(?:um|gegen|ab|bis|seit|nach|vor|kurz) )viertel #(?: Uhr)?(?! (?:Monat|Woche|Tag|Jahr|Stunde|Minute|Sekunde))", -45)], after: " Uhr"),
        "nl": rules("een|één twee drie vier vijf zes zeven acht negen tien elf twaalf", [
            ("~vijf voor half #(?: uur)?", -35), ("~vijf over half #(?: uur)?", -25), ("~tien voor half #(?: uur)?", -40), ("~tien over half #(?: uur)?", -20), ("~half #(?: uur)?", -30), ("~kwart over #(?: uur)?", 15), ("~kwart voor #(?: uur)?", -15)], after: " uur"),
        "sv": rules("ett två tre fyra fem sex sju åtta nio tio elva tolv", [("~fem i halv #", -35), ("~fem över halv #", -25), ("~halv #", -30), ("~kvart över #", 15), ("~kvart i #", -15)]),
        "da": rules("et|ét to tre fire fem seks syv otte ni ti elleve tolv", [("~fem minutter i halv #", -35), ("~fem minutter over halv #", -25), ("~halv #", -30), ("~kvart over #", 15), ("~(?:et )?kvarter i #", -15), ("~kvart i #", -15)]),
        "nb": rules("ett|en to tre fire fem seks sju|syv åtte ni ti elleve tolv", [("~fem på halv #", -35), ("~fem over halv #", -25), ("~halv #", -30), ("~kvart over #", 15), ("~kvart på #", -15)]),
        "fi": rules("yksi|yhdeltä kaksi|kahdelta kolme|kolmelta neljä|neljältä viisi|viideltä kuusi|kuudelta seitsemän|seitsemältä kahdeksan|kahdeksalta yhdeksän|yhdeksältä kymmenen|kymmeneltä yksitoista|yhdeltätoista kaksitoista|kahdeltatoista", [
            ("puoli #", -30)]),
        "hu": rules("egy|egykor kettő|kettőkor|két három|háromkor négy|négykor öt|ötkor hat|hatkor hét|hétkor nyolc|nyolckor kilenc|kilenckor tíz|tízkor tizenegy|tizenegykor tizenkettő|tizenkettőkor", [("~fél #(?: óra| órakor)?", -30), ("háromnegyed #(?: óra| órakor)?", -15), ("~negyed #(?: óra| órakor)?", -45)]),
        "cs": rules("jedné druhé třetí čtvrté páté šesté sedmé osmé deváté desáté jedenácté dvanácté", [("~půl #", -30)]),
        "sk": rules("jednej druhej tretej štvrtej piatej šiestej siedmej ôsmej deviatej desiatej jedenástej dvanástej", [("~pol #", -30)]),
        "pl": rules("pierwszej drugiej trzeciej czwartej piątej szóstej siódmej ósmej dziewiątej dziesiątej jedenastej dwunastej", [("wpół do #", -30), ("~kwadrans po #", 15)]),
        "ru": rules("первого второго третьего четвёртого|четвертого пятого шестого седьмого восьмого девятого десятого одиннадцатого двенадцатого", [("~половин[аеу] #", -30), ("~пол-?#", -30), ("~четверть #", -45)]),
        "uk": rules("першу другу третю четверту п’яту|п'яту шосту сьому восьму дев’яту|дев'яту десяту одинадцяту дванадцяту", [("пів на #", -30), ("чверть на #", -45)]),
        "hr": rules("jedan dva tri četiri pet šest sedam osam devet deset jedanaest dvanaest", [("pola #", -30)]),
        "sl": rules("enih dveh treh štirih petih šestih sedmih osmih devetih desetih enajstih dvanajstih", [("pol #", -30)]),
        "et": rules("üks kaks kolm neli viis kuus seitse kaheksa üheksa kümme üksteist kaksteist", [("pool #", -30)]),
        "lt": rules("pirmos|vienos dviejų|antros trijų|trečios keturių penkių šešių septynių aštuonių devynių dešimties|dešimt vienuolikos dvylikos", [("~pus[ęė] #", -30)]),
        "lv": rules("vienos divos trijos četros piecos sešos septiņos astoņos deviņos desmitos vienpadsmitos divpadsmitos", [("pus#", -30)]),
        "id": rules("satu dua tiga empat lima enam tujuh delapan sembilan sepuluh sebelas dua_belas", [("setengah #", -30), ("(?<before>(?:jam|pukul) )# (?:lewat|lebih) seperempat", 15), ("(?<before>(?:jam|pukul) )# kurang seperempat", -15)]),
        "hi": rules("एक|डेढ़|डेढ़ दो|ढाई तीन चार पाँच|पांच छह|छः|छे|छ सात आठ नौ दस ग्यारह बारह", [("(?:साढ़े|साढ़े) # बजे", 30), ("सवा # बजे", 15), ("पौने # बजे", -15), ("(?<n>डेढ़|डेढ़|ढाई) बजे", 30)], after: " बजे"),
        // Here the hour is right, but both write nonsense such as "three and a half". The word before it tells a time from "three and a half hours".
        "en": rules("one two three four five six seven eight nine ten eleven twelve", [("half past #", 30), ("(?:a )?quarter past #", 15), ("~(?:a )?quarter to #", -15)]),
        "es": rules("una dos tres cuatro cinco seis siete ocho nueve diez once doce", [("(?<before>las? )# y media", 30), ("(?<before>las? )# y cuarto", 15), ("(?<before>las? )# menos cuarto", -15)]),
        "fr": rules("une deux trois quatre cinq six sept huit neuf dix onze douze", [("(?<before>(?:à|vers|dès|avant|après) )# heures? et demie(?! d(?:e |[’\']))", 30), ("(?<before>(?:à|vers|dès|avant|après) )# heures? et quart(?! d(?:e |[’\']))", 15), ("(?<before>(?:à|vers|dès|avant|après) )# heures? moins le quart(?! d(?:e |[’\']))", -15)]),
        "it": rules("una due tre quattro cinque sei sette otto nove dieci undici dodici", [("(?<before>(?:alle |le |all[’']|l[’']))# e mezz[ao]", 30), ("(?<before>(?:alle |le |all[’']|l[’']))# e un quarto", 15), ("(?<before>(?:alle |le |all[’']|l[’']))# meno un quarto", -15)]),
        "pt": rules("uma duas três quatro cinco seis sete oito nove dez onze doze", [("(?<before>[àa]s? )# e meia", 30), ("(?<before>[àa]s? )# e um quarto", 15)]),
        "ro": rules("unu două trei patru cinci șase șapte opt nouă zece unsprezece doisprezece|douăsprezece", [("(?<before>(?:la ora|ora|la) )# și jumătate", 30), ("(?<before>(?:la ora|ora|la) )# și un sfert", 15), ("(?<before>(?:la ora|ora|la) )# fără un sfert", -15)]),
        "el": rules("μία|μια δύο|δυο τρεις τέσσερις πέντε έξι επτά|εφτά οκτώ|οχτώ εννέα|εννιά δέκα έντεκα δώδεκα", [("(?<before>(?:στις|στη|στην|τις) )# και μισή", 30), ("(?<before>(?:στις|στη|στην|τις) )# και τέταρτο", 15), ("(?<before>(?:στις|στη|στην|τις) )# παρά τέταρτο", -15)]),
    ]
}
