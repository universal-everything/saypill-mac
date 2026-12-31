import AppKit
import NaturalLanguage

/// Your own names and words. No speech model can take a word list, but its mistakes sound right ("Luxo" for LUKSO). Nano can listen again, see `SecondListen`; this works for all of them.
/// The iPhone app has the same file. Here, `WordList` comes after it, for web addresses and what Read Screen reads.
/// So this looks for words that sound like one of yours. Ordinary words stay as they are, however similar they sound.
enum OwnWords {
    /// How different the sound may be, from 0 to 1. Words no dictionary knows are most likely misheard; a known name ("Caitlin") has to fit closely.
    static let unknown = 0.27, name = 0.09, longName = 0.14

    static func apply(_ terms: [String], to text: String, knows: ((String) -> Bool)? = nil) -> String {
        let sites = terms.filter { $0.range(of: site, options: .regularExpression) != nil }, text = sites.reduce(text) { writeSite($1, in: $0, knows: knows) }, terms = terms.filter { !sites.contains($0) }.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.compactMap { t -> Term? in
            let parts = words(t); return parts.isEmpty ? nil : Term(text: t, letters: parts.map { plain(t[$0]) }.joined(), sound: parts.flatMap { sound(t[$0]) }, count: parts.count)
        }
        let all = words(text)
        guard !terms.isEmpty, !all.isEmpty else { return text }
        let knows = knows ?? Speller.knows(in: text), same = Dictionary(terms.map { ($0.letters, $0) }) { a, _ in a }, most = terms.map(\.count).max()! + 2
        // Each word is looked at once. Nearly all are ordinary, and those are never compared by sound.
        var seen: [Substring: Word] = [:]
        let heardWords = all.map { r -> Word in
            let w = text[r]
            if let old = seen[w] { return old }
            let lower = knows(w.lowercased()), capital = w.first!.isUppercase
            let new = Word(letters: plain(w), sound: sound(w), kind: !lower && !knows(String(w)) ? .unknown : !lower && capital ? .name : .ordinary, capital: capital)
            seen[w] = new
            return new
        }
        let addresses = addresses(text)
        var names: [Range<String.Index>]?  // looked up only when needed
        var found: [(range: Range<String.Index>, term: Term, difference: Double, words: Int)] = []
        for i in all.indices {
            for n in 1...max(most, 1) where i + n <= all.count {
                // Only words with nothing but a space or hyphen between them.
                if n > 1, !text[all[i + n - 2].upperBound..<all[i + n - 1].lowerBound].allSatisfy({ $0 == " " || $0 == "-" }) { break }
                let part = heardWords[i..<i + n], range = all[i].lowerBound..<all[i + n - 1].upperBound, letters = part.map(\.letters).joined()
                if addresses.contains(where: { $0.overlaps(range) }) { break }
                if let term = same[letters] {
                    // "mark this" stays, even with Mark in the list.
                    let heard = String(text[range]), onlyCapital = n == 1 && heard != term.text && heard.first!.isLowercase && term.text == heard.prefix(1).uppercased() + heard.dropFirst()
                    if !onlyCapital || !knows(heard) { found.append((range, term, 0, n)) }
                    continue
                }
                let hasUnknown = part.contains { $0.kind == .unknown }, hasName = part.contains { $0.kind == .name }
                guard hasUnknown || hasName || part.first!.capital else { continue }
                let code = part.flatMap(\.sound)
                for term in terms where n <= term.count + 2 && term.sound.count >= 4 && abs(code.count - term.sound.count) <= 3 {
                    let longest = Double(max(code.count, term.sound.count)), limit = hasUnknown ? unknown : longest > 5 ? longName : name
                    guard let distance = distance(code, term.sound, atMost: limit * longest) else { continue }
                    var allowed = hasUnknown || hasName
                    // At the start of a sentence, only iOS can tell whether "Mark" is a person.
                    if !allowed {
                        if names == nil { names = people(text) }
                        allowed = names!.contains { $0.overlaps(range) }
                    }
                    // "Look So" in the middle of a sentence was meant as a name.
                    if !allowed, n > 1, i > 0, !startsSentence(all[i].lowerBound, text) { allowed = part.allSatisfy(\.capital) }
                    if n == 1, !hasUnknown, letters == term.letters + "e" || letters + "e" == term.letters { allowed = false }  // "Marke" isn't Mark
                    // A longer match has to be clearly better than its own misheard part.
                    if allowed { found.append((range, term, distance / longest + 0.02 * Double(abs(n - term.count)), n)) }
                }
            }
        }
        var taken: [(range: Range<String.Index>, term: Term)] = []
        for f in found.sorted(by: { ($0.difference, -$0.words) < ($1.difference, -$1.words) }) where !taken.contains(where: { $0.range.overlaps(f.range) }) { taken.append((f.range, f.term)) }
        return taken.sorted { $0.range.lowerBound > $1.range.lowerBound }.reduce(into: text) { $0.replaceSubrange($1.range, with: $1.term.text) }
    }

    // MARK: Listening again

    /// A place that sounds a bit like one of your words. Only the sound itself can tell, see `SecondListen`.
    struct Maybe {
        let range: Range<String.Index>, term: String, difference: Double
        /// How unlikely it may be there. Ordinary words need more proof: "The cat and the hamlet" was at 6.9 for Kat, and nearly every real Kat below 5.
        let limit: Float
        /// Written small, your word is one from the dictionary, such as "bill".
        let isOrdinary: Bool
    }
    static func maybes(_ terms: [String], in text: String, keep: [String] = [], knows: ((String) -> Bool)? = nil) -> [Maybe] {
        let terms = terms.filter { $0.range(of: site, options: .regularExpression) == nil }.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.compactMap { t -> Term? in
            let parts = words(t); return parts.isEmpty ? nil : Term(text: t, letters: parts.map { plain(t[$0]) }.joined(), sound: parts.flatMap { sound(t[$0]) }, count: parts.count)
        }.filter { $0.sound.count > 1 }
        let all = words(text)
        guard !terms.isEmpty, !all.isEmpty else { return [] }
        let knows = knows ?? Speller.knows(in: text), most = terms.map(\.count).max()! + 2, own = Set(terms.map(\.letters)), fixed = addresses(text) + places(of: keep, in: text)
        let heard = all.map { r in let w = text[r]; return (letters: plain(w), sound: sound(w), word: w) }
        var kinds: [Substring: Word.Kind] = [:], out: [Maybe] = []
        func kind(_ w: Substring) -> Word.Kind { if let old = kinds[w] { return old }; let new: Word.Kind = knows(w.lowercased()) ? .ordinary : knows(String(w)) ? .name : .unknown; kinds[w] = new; return new }
        for i in all.indices {
            for n in 1...most where i + n <= all.count {
                if n > 1, !text[all[i + n - 2].upperBound..<all[i + n - 1].lowerBound].allSatisfy({ " -,".contains($0) }) { break }
                let part = heard[i..<i + n], range = all[i].lowerBound..<all[i + n - 1].upperBound
                // One of your words is there already.
                if own.contains(part.last!.letters) || own.contains(part.map(\.letters).joined()) || fixed.contains(where: { $0.overlaps(range) }) { break }
                let code = part.flatMap(\.sound)
                for term in terms where n <= term.count + 2 {
                    let longest = Double(max(code.count, term.sound.count))
                    guard let distance = distance(code, term.sound, atMost: longest / 2) else { continue }
                    let difference = distance / longest, kinds = part.map { kind($0.word) }, limit: Float
                    if kinds.contains(.unknown) { limit = 10 } else if kinds.contains(.name) { limit = difference <= 0.4 ? 8 : 0 } else { limit = difference <= 0.1 && n == 1 ? 5.5 : difference <= 0.1 || n > 1 && difference <= 0.35 ? 8 : 0 }
                    if limit > 0 { out.append(Maybe(range: range, term: term.text, difference: difference, limit: limit, isOrdinary: knows(term.text.lowercased()))) }
                }
            }
        }
        return out
    }

    // MARK: Web addresses

    private static let site = "^\\s*[\\p{L}\\p{N}-]+(?:\\.\\p{L}{2,})+\\s*$"
    /// "SayPill.com" for "saypil.com", "Say Pill.com" and "say pill dot com". The ending has to be there, so SayPill by itself stays.
    private static func writeSite(_ term: String, in text: String, knows: ((String) -> Bool)?) -> String {
        let term = term.trimmingCharacters(in: .whitespaces), name = term.prefix { $0 != "." }, code = sound(name), letters = plain(name)
        let ending = term.dropFirst(name.count + 1).split(separator: ".").map { NSRegularExpression.escapedPattern(for: String($0)) }.joined(separator: dot)
        let pattern = try! NSRegularExpression(pattern: "(?<![\\p{L}\\p{N}@./-])(?:[\\p{L}\\p{N}]+[ -]){0,2}[\\p{L}\\p{N}]+(?<end>\(dot)\(ending))(?![\\p{L}\\p{N}]|\\.\\p{L})", options: .caseInsensitive)
        // The language of a few words is often mistaken, for Icelandic for example. Then only the user's own languages and English count.
        func isWord(_ word: String) -> Bool { knows?(word) ?? (Speller.knows(in: "")(word) || words(text).count > 4 && Speller.knows(in: text)(word)) }
        var out = text
        for m in pattern.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
            guard let all = Range(m.range, in: text), let end = Range(m.range(withName: "end"), in: text) else { continue }
            let parts = words(String(text[all.lowerBound..<end.lowerBound])).count, starts = words(text).filter { $0.lowerBound >= all.lowerBound && $0.upperBound <= end.lowerBound }.map(\.lowerBound)
            guard parts == starts.count else { continue }
            let best = starts.compactMap { start -> (start: String.Index, difference: Double)? in
                let heard = words(String(text[start..<end.lowerBound])), said = String(text[start..<end.lowerBound])
                if heard.map({ plain(said[$0]) }).joined() == letters { return (start, 0) }
                let one = heard.flatMap { sound(said[$0]) }, longest = Double(max(one.count, code.count))
                guard code.count >= 4, let d = distance(one, code, atMost: (heard.count == 1 ? unknown : wordsDifference) * longest) else { return nil }
                // "supply.com"
                if heard.count == 1, d > 0, isWord(said.lowercased()) { return nil }
                return (start, d / longest)
            }.min { $0.difference < $1.difference }
            if let best { out.replaceSubrange(best.start..<end.upperBound, with: term) }
        }
        // "Say pill com": without the dot, only the same letters count. "Herr Seipel kommt" is something else.
        let spelled = name.map { NSRegularExpression.escapedPattern(for: String($0)) }.joined(separator: "[ -]?")
        out = out.replacingOccurrences(of: "(?<![\\p{L}\\p{N}@./-])\(spelled)\\s\(ending)(?![\\p{L}\\p{N}]|\\.\\p{L})", with: NSRegularExpression.escapedTemplate(for: term), options: [.regularExpression, .caseInsensitive])
        return out
    }
    /// "See pillow.com" has to stay, so several words have to sound the same. One that no dictionary knows may be a bit off.
    private static let wordsDifference = 0.03
    /// As it is said in the languages SayPill knows, or already written.
    private static let dot = "(?:\\s?\\.\\s?|\\s(?:dot|punkt|punct|point|punto|ponto|punt|piste|bod|bodka|pika|točka|точка|крапка|kropka|taškas|punkts|pont|τελεία|نقطة|chấm|ドット|点|點|닷|점)\\s)"

    private struct Term { let text: String, letters: String, sound: [UInt8], count: Int }
    private struct Word { enum Kind { case ordinary, name, unknown }; let letters: String, sound: [UInt8], kind: Kind, capital: Bool }

    /// Letters and digits. "SayPill's" counts as SayPill, so the ending survives.
    private static func words(_ text: String) -> [Range<String.Index>] {
        text.split { !$0.isLetter && !$0.isNumber }.map { $0.startIndex..<$0.endIndex }
    }
    /// Web and email addresses.
    private static func addresses(_ text: String) -> [Range<String.Index>] {
        text.split(whereSeparator: \.isWhitespace).filter { $0.range(of: "@|/|\\p{L}\\.\\p{L}", options: .regularExpression) != nil }.map { $0.startIndex..<$0.endIndex }
    }
    private static func places(of phrases: [String], in text: String) -> [Range<String.Index>] {
        phrases.flatMap { phrase -> [Range<String.Index>] in
            let parts = phrase.split(whereSeparator: \.isWhitespace).map { NSRegularExpression.escapedPattern(for: String($0)) }
            guard !parts.isEmpty, let pattern = try? NSRegularExpression(pattern: "(?<![\\p{L}\\p{N}])" + parts.joined(separator: "\\s+") + "(?![\\p{L}\\p{N}])", options: .caseInsensitive) else { return [] }
            return pattern.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { Range($0.range, in: text) }
        }
    }
    private static func people(_ text: String) -> [Range<String.Index>] {
        let tagger = NLTagger(tagSchemes: [.nameType]); tagger.string = text
        return tagger.tags(in: text.startIndex..<text.endIndex, unit: .word, scheme: .nameType, options: [.omitWhitespace, .omitPunctuation]).filter { [.personalName, .placeName, .organizationName].contains($0.0) }.map(\.1)
    }
    private static func startsSentence(_ i: String.Index, _ text: String) -> Bool { text[..<i].last { !$0.isWhitespace && !"\"“„'(".contains($0) }.map { ".!?:".contains($0) } ?? true }
    private static func plain(_ s: Substring) -> String { s.lowercased().replacingOccurrences(of: "ß", with: "ss").folding(options: .diacriticInsensitive, locale: nil) }

    // MARK: Sound

    /// A rough spelling of the sound that works for English and German. A = "ei" as in say, O = "au", S = "sh" and "ch".
    static func sound(_ word: Substring) -> [UInt8] {
        var s = word.lowercased()
        for (a, b) in [("ä", "e"), ("ö", "o"), ("ü", "u"), ("ß", "s")] { s = s.replacingOccurrences(of: a, with: b) }
        s = s.folding(options: .diacriticInsensitive, locale: nil)
        if s.hasPrefix("kn") { s.removeFirst() }
        if s.hasPrefix("y") { s = "j" + s.dropFirst() }
        if s.count > 3, s.hasSuffix("e") { s.removeLast() }
        for (a, b) in [("tsch", "S"), ("sch", "S"), ("tch", "S"), ("sh", "S"), ("ch", "S"), ("ph", "f"), ("ck", "k"), ("qu", "kw"), ("x", "ks"), ("th", "t"), ("dt", "t"), ("gh", ""), ("wh", "w"),
                       ("ce", "se"), ("ci", "si"), ("cy", "si"), ("c", "k"), ("tz", "z"), ("ts", "z"), ("eigh", "A"), ("ai", "A"), ("ay", "A"), ("ei", "A"), ("ey", "A"),
                       ("au", "O"), ("ow", "O"), ("ee", "i"), ("ea", "i"), ("ie", "i"), ("oo", "u"), ("ou", "u"), ("y", "i")] { s = s.replacingOccurrences(of: a, with: b) }
        return s.utf8.reduce(into: []) { if $0.last != $1 { $0.append($1) } }
    }
    /// What it costs to hear one sound as another, or to lose it.
    private static let swaps: [Double] = {
        let vowels = "aeiouAO".utf8, similar = ["bp", "dt", "gk", "sz", "fv", "vw", "mn", "zS", "sS", "jS", "ji", "gj", "kS"]
        var table = [Double](repeating: 1, count: 65_536)
        for a in vowels { for b in vowels { table[Int(a) << 8 | Int(b)] = 0.3 } }
        for pair in similar { let p = Array(pair.utf8); table[Int(p[0]) << 8 | Int(p[1])] = 0.4; table[Int(p[1]) << 8 | Int(p[0])] = 0.4 }
        for a in 0..<256 { table[a << 8 | a] = 0 }
        return table
    }()
    private static let drops: [Double] = (0..<256).map { "aeiouAOh".utf8.contains(UInt8($0)) ? 0.45 : UInt8($0) == UInt8(ascii: "r") ? 0.6 : 1 }

    /// Nil as soon as it's clear that they are further apart than `limit`.
    private static func distance(_ a: [UInt8], _ b: [UInt8], atMost limit: Double) -> Double? {
        guard let first = a.first else { return nil }
        let start = swaps[Int(first) << 8 | Int(b[0])] >= 1 ? 0.6 : 0  // people rarely mishear how a word begins
        guard start <= limit else { return nil }
        var row = [start]; for c in b { row.append(row.last! + drops[Int(c)]) }
        for x in a {
            var next = [row[0] + drops[Int(x)]], least = next[0]
            next.reserveCapacity(row.count)
            for j in b.indices {
                let v = min(row[j] + swaps[Int(x) << 8 | Int(b[j])], row[j + 1] + drops[Int(x)], next[j] + drops[Int(b[j])])
                next.append(v); least = min(least, v)
            }
            if least > limit { return nil }
            row = next
        }
        return row.last! <= limit ? row.last! : nil
    }
}

/// Which words are ordinary, from the spelling dictionaries of macOS. Main thread only.
enum Speller {
    static func knows(in text: String) -> (String) -> Bool {
        let main = NLLanguageRecognizer.dominantLanguage(for: text)?.rawValue
        let wanted = Set([main, "en"].compactMap { $0 } + Locale.preferredLanguages.map { String($0.prefix(2)) })
        let checker = NSSpellChecker.shared, installed = checker.availableLanguages
        let languages = wanted.compactMap { l in installed.first { $0 == l } ?? installed.first { $0.hasPrefix(l + "_") || $0.hasPrefix(l + "-") } }
        // Without a dictionary for this language, only names can be told apart.
        if let main, !installed.contains(where: { $0.prefix(2) == main.prefix(2) }) { return { $0.first?.isLowercase == true } }
        var seen: [String: Bool] = [:]
        return { word in
            if let known = seen[word] { return known }
            let w = word.count > 1 && word == word.uppercased() ? word.capitalized : word  // checkers skip words in capitals
            let known = languages.contains { checker.checkSpelling(of: w, startingAt: 0, language: $0, wrap: false, inSpellDocumentWithTag: 0, wordCount: nil).location == NSNotFound }
            seen[word] = known
            return known
        }
    }
}
