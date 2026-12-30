import Foundation
import NaturalLanguage

/// "First, call Anna. Second, book the hotel. Third, …" and "bullet point milk, bullet point eggs" become lists.
/// Only for someone who clearly counts or says "bullet point": a list nobody wanted is worse than a missing one.
/// The Mac app and the mobile app have the same file: changes belong in both.
enum SpokenLists {
    struct List: Equatable {
        /// What was said before and after it. Empty if there was nothing.
        var before: String, items: [String], isNumbered: Bool, after: String
        var text: String { items.enumerated().map { (isNumbered ? "\($0 + 1). " : bullet) + $1 }.joined(separator: "\n") }
    }
    static let bullet = "• "

    /// The user's languages; the one of the text comes first. English is always one of them.
    static let usual = ["en", "de"]
    static let codes = Set(ListWords.texts.keys).union(UnspacedLists.codes)

    /// Nil if this is not a list.
    static func find(in text: String, languages: [String] = usual) -> List? {
        guard text.count > 4 else { return nil }
        for code in known(languages) where UnspacedLists.codes.contains(code) { if let list = UnspacedLists.find(in: text, language: code) { return list } }
        let readers = readers(languages)
        for (read, _) in readers { if let list = read.bullets(text, languages) ?? read.numbered(text) { return list } }
        return readers.first.flatMap { digits(text, $0.0, languages) } ?? AnnouncedLists.find(in: text, languages: languages)
    }
    private static let lock = NSLock()
    nonisolated(unsafe) private static var books: [String: (Reader, AnnouncedLists.Reader)] = [:]
    static func readers(_ languages: [String]) -> [(Reader, AnnouncedLists.Reader)] {
        lock.withLock {
            known(languages).compactMap { code in
                if let book = books[code] { return book }
                guard let words = ListWords(code) else { return nil }
                let english = code == "en" ? ListWords("de") : ListWords("en")
                books[code] = (Reader(words, english), AnnouncedLists.Reader(words, english: english)); return books[code]
            }
        }
    }
    private static func known(_ languages: [String]) -> [String] {
        (languages + ["en"]).reduce(into: []) { let code = $1.prefix { $0 != "-" && $0 != "_" }.lowercased(), one = code == "no" ? "nb" : code; if !$0.contains(one) { $0.append(one) } }
    }
    /// Several items, or a bullet. Not "1. Mai".
    static func begins(_ text: String) -> Bool { text.hasPrefix(bullet) || text.hasPrefix("1. ") && text.contains("\n2. ") }
    /// A line that is an item already: its number or bullet, and the rest.
    static func split(_ line: String) -> (mark: String, rest: String) {
        guard let range = line.range(of: "^(?:• |\\d{1,2}\\. )(?=\\S)", options: .regularExpression) else { return ("", line) }
        return (String(line[range]), String(line[range.upperBound...]))
    }

    // MARK: Finding

    /// Where something new starts: at the beginning, or after a mark. "Firstly, … and secondly, …" too.
    private static let start = "(?:^|(?<=[.,:;!?…،؛؟।]\\s)|(?<=[.,:;!?…،؛؟।])(?=\\s)|(?<=\\n))\\s*"
    private static let digit = Rewriting.regex(start + "(\\d{1,2})\\.\\s+(?=\\S)(?!\\d)")

    struct Mark { var range: NSRange, number = 0 }

    struct Reader {
        let words: ListWords, about: String, bullet: NSRegularExpression, number: NSRegularExpression, ordinal: NSRegularExpression, end: NSRegularExpression
        /// "Bullet point" is said in other languages too, so what is around it in English counts as well.
        init(_ w: ListWords, _ english: ListWords?) {
            words = w; about = w.about + (english.map { "|" + $0.about } ?? "")
            let gap = w.joinsAnd ? "\\s*" : "\\s+"
            bullet = Rewriting.regex("(?<![\\p{L}\\p{M}\\p{N}-])(?:(?:\(w.and)|then|dann)\(gap))?(?:\(w.each))(?![\\p{L}\\p{M}\\p{N}])(?!\\s+(?:\\d+\\s+)?(?:\(w.after + (english.map { "|" + $0.after } ?? "")))(?![\\p{L}\\p{M}]))(?!\\s+\\d+\\s*(?:[.,:;!?]|$))[.,:;،]?(?:\\s+|$)")
            let count = (1...10).map { "(?<n\($0)>\(w.numbers[$0 - 1])|\($0))" }.joined(separator: "|")
            number = Rewriting.regex("(?<![\\p{L}\\p{M}\\p{N}-])(?:(?:\(w.and))\(gap))?(?:\(w.number))\\s+(?:\(count))(?![\\p{L}\\p{M}\\p{N}])[.,:;،]?(?:\\s+|$)")
            let order = (1...10).map { "(?<n\($0)>\(w.ordinals[$0 - 1]))" }.joined(separator: "|")
            // Where it starts is checked afterwards: looking back at every letter takes long.
            ordinal = Rewriting.regex("(?<!\\S)(?:(?:\(w.and))\(gap))?(?:\(order)|(?<last>\(w.last)))(?![\\p{L}\\p{M}\\p{N}-])(?!\\s+(?:\(w.noItem))(?![\\p{L}\\p{M}]))[,:،]?\\s+(?=\\S)")
            end = SpokenLists.end(w)
        }

        /// One bullet point is enough at the very beginning: someone adds to their list.
        func bullets(_ text: String, _ languages: [String]) -> List? {
            let marks = bullet.matches(in: text, range: whole(text)).filter { !isTalkedAbout($0.range, text) }.map { Mark(range: $0.range) }
            guard marks.count > 1 || marks.first?.range.location == 0 else { return nil }
            // "Bullet point milk, eggs, bread": said once, so the commas split it.
            if marks.count == 1, let list = AnnouncedLists.find(in: text, languages: languages) { return list }
            return list(text, marks, isNumbered: false)
        }
        func numbered(_ text: String) -> List? {
            // "We need number one milk": the first one can come right after a word, the others need a mark.
            let numbers = number.matches(in: text, range: whole(text)).filter { !isTalkedAbout($0.range, text) }.map { Mark(range: $0.range, number: count($0)) }
            if let marks = inOrder(numbers), marks.count > 1, marks.dropFirst().allSatisfy({ isStart($0.range, text) }), let list = list(text, marks, isNumbered: true), !list.items.contains(where: isNoItem) { return list }
            let ordinals = ordinal.matches(in: text, range: whole(text)).filter { isStart($0.range, text) || before($0.range, text).reversed().prefix { $0.isWhitespace }.contains { $0.isNewline } }.map { Mark(range: $0.range, number: count($0)) }
            guard let marks = inOrder(ordinals), marks.count > 2, let list = list(text, marks, isNumbered: true), list.items.allSatisfy({ sentences($0).count < 3 }) else { return nil }
            return list
        }

        private func count(_ match: NSTextCheckingResult) -> Int { (1...10).first { match.range(withName: "n\($0)").location != NSNotFound } ?? 0 }
        /// One, two, three. "Finally" is the last one if at least two came before.
        private func inOrder(_ marks: [Mark]) -> [Mark]? {
            var out: [Mark] = []
            for mark in marks {
                if mark.number == out.count + 1 { out.append(mark) } else if mark.number == 0 { if out.count > 1 { out.append(mark); break } } else if mark.number > out.count + 1 { return nil }
            }
            return out
        }
        /// Only what is right before it: copying everything for every match takes long in very long texts.
        private func before(_ range: NSRange, _ text: String) -> String { let from = max(0, range.location - 100); return (text as NSString).substring(with: NSRange(location: from, length: range.location - from)) }
        private func isTalkedAbout(_ range: NSRange, _ text: String) -> Bool {
            let before = before(range, text)
            guard let last = before.last(where: { !$0.isWhitespace }), last.isLetter || last.isNumber else { return false }
            let word = before.split { !$0.isLetter && !$0.isNumber && $0 != "'" && $0 != "’" }.last ?? ""
            return word.contains(where: \.isNumber) || word.range(of: "^(?:\(about))$", options: [.regularExpression, .caseInsensitive]) != nil
        }
        private func isStart(_ range: NSRange, _ text: String) -> Bool {
            before(range, text).last { !$0.isWhitespace }.map { ".,:;!?…،؛؟।".contains($0) } ?? true
        }
        func isNoItem(_ item: String) -> Bool { item.range(of: "^(?:\(words.noItem))(?![\\p{L}])", options: [.regularExpression, .caseInsensitive]) != nil }

        func list(_ text: String, _ marks: [Mark], isNumbered: Bool) -> List? {
            let text = text as NSString
            var stop = text.length, after = ""
            let last = marks[marks.count - 1].range.upperBound
            let ended = end.firstMatch(in: text as String, range: NSRange(location: last, length: text.length - last))
            if let ended { stop = ended.range.location; after = text.substring(from: ended.range.upperBound) }
            var items = marks.indices.map { i in
                let from = marks[i].range.upperBound, to = i + 1 < marks.count ? marks[i + 1].range.location : stop
                return text.substring(with: NSRange(location: from, length: max(0, to - from))).trimmingCharacters(in: .whitespacesAndNewlines)
            }
            // "…, third, send the invoice. See you tomorrow." If every item is one sentence, so is the last one.
            if ended == nil, items.count > 1, items.dropLast().allSatisfy({ SpokenLists.sentences($0).count < 2 }), let end = SpokenLists.sentences(items[items.count - 1]).first, end.count < items[items.count - 1].count {
                after = String(items[items.count - 1].dropFirst(end.count)); items[items.count - 1] = end
            }
            if !isNumbered { items.removeAll { !hasWords($0) } }
            guard !items.isEmpty, items.allSatisfy(hasWords) else { return nil }
            return List(before: intro(text.substring(to: marks[0].range.location)), items: SpokenLists.clean(items, words.isTurkish), isNumbered: isNumbered, after: SpokenLists.capitalized(after.trimmingCharacters(in: .whitespacesAndNewlines), words.isTurkish))
        }
        private func hasWords(_ item: String) -> Bool { item.contains { $0.isLetter || $0.isNumber || $0.isEmoji } }

        /// "We need" and "For tomorrow." get a colon, "It was raining." keeps its full stop.
        private func intro(_ text: String) -> String {
            let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let last = text.last else { return "" }
            if last.isLetter || last.isNumber { return text + words.colon }
            if ",;،؛".contains(last) { return text.dropLast() + words.colon }
            guard ".।".contains(last), let sentence = SpokenLists.sentences(text).last else { return text }
            let count = Rewriting.words(sentence).count
            guard count < 4 && !Rewriting.isWhole(sentence) || count < 13 && sentence.range(of: "(?<!\\p{L})(?:\(words.announces))(?!\\p{L})", options: [.regularExpression, .caseInsensitive]) != nil else { return text }
            return text.dropLast() + words.colon
        }
    }

    /// "1. Call Anna. 2. Book the hotel." Speech models write it like this if someone says "one, …, two, …".
    private static func digits(_ text: String, _ read: Reader, _ languages: [String]) -> List? {
        let marks = digit.matches(in: text, range: whole(text)), source = text as NSString
        guard marks.count > 1, marks.count < 31, marks.enumerated().allSatisfy({ Int(source.substring(with: $1.range(at: 1))) == $0 + 1 }),
              let list = read.list(text, marks.enumerated().map { Mark(range: $1.range, number: $0 + 1) }, isNumbered: true), !list.items.contains(where: read.isNoItem) else { return nil }
        // "1. Mai, 2. Juni" are dates.
        let months = Set(known(languages).flatMap { code -> [String] in
            let format = DateFormatter(); format.locale = Locale(identifier: code)
            return (format.monthSymbols + format.standaloneMonthSymbols + ["jänner", "may"]).map { $0.lowercased() }
        })
        return list.items.contains { months.contains($0.prefix { $0.isLetter }.lowercased()) } ? nil : list
    }

    /// "End of list": what is before and after it.
    static func endOfList(in text: String, _ end: NSRegularExpression) -> (before: String, after: String)? {
        end.firstMatch(in: text, range: whole(text)).map { ((text as NSString).substring(to: $0.range.location), (text as NSString).substring(from: $0.range.upperBound)) }
    }
    static func end(_ words: ListWords) -> NSRegularExpression { Rewriting.regex(start + "(?:\(words.ends)|end\\s+(?:of\\s+)?(?:the\\s+)?list)(?![\\p{L}\\p{M}])\\s*(?:[.,!?;:،؛؟।]+\\s*|$)") }
    static func colon(_ text: String, always: Bool, _ words: ListWords) -> String {
        var text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard always, let last = text.last, !":?!؟".contains(last) else { return text }
        while let last = text.last, ",;.،؛।".contains(last) { text.removeLast() }
        return text + words.colon
    }

    // MARK: Writing

    private static func whole(_ text: String) -> NSRange { NSRange(location: 0, length: (text as NSString).length) }
    static func sentences(_ text: String) -> [String] {
        let tokenizer = NLTokenizer(unit: .sentence); tokenizer.string = text
        return tokenizer.tokens(for: text.startIndex..<text.endIndex).map { text[$0].trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }
    /// Short items get no full stop. If one of them has several sentences, all keep theirs.
    static func clean(_ items: [String], _ isTurkish: Bool) -> [String] {
        let isLong = items.contains { sentences($0).count > 1 }
        return items.map { item in
            var item = item
            while let last = item.last, ",;:،؛।".contains(last) || last.isWhitespace { item.removeLast() }
            if !isLong, item.last == ".", !item.hasSuffix(".."), !keepsStop(item) { item.removeLast() }
            if isLong, let last = item.last, last.isLetter || last.isNumber { item += "." }
            return capitalized(item, isTurkish)
        }
    }
    private static func keepsStop(_ item: String) -> Bool {
        let word = item.split(whereSeparator: \.isWhitespace).last.map { $0.dropLast().lowercased() } ?? ""
        return word.contains(".") && word.split(separator: ".").allSatisfy { $0.count < 3 } || ["etc", "usw", "inc", "ca", "nr", "bzw"].contains(word)
    }
    /// "iPhone", "daniel@example.com" and "saypill.com" stay as they are.
    static func capitalized(_ text: String, _ isTurkish: Bool) -> String {
        let word = text.prefix { !$0.isWhitespace }, inside = word.dropFirst().dropLast()
        guard let first = text.first, first.isLowercase, !inside.contains(where: { $0.isUppercase || ".@/".contains($0) }) else { return text }
        return (isTurkish && first == "i" ? "İ" : first.uppercased()) + text.dropFirst()
    }
}
private extension Character { var isEmoji: Bool { unicodeScalars.contains { $0.properties.isEmojiPresentation || $0.value == 0xFE0F } } }
private extension Rewriting {
    /// Has a verb: "It rained."
    static func isWhole(_ sentence: String) -> Bool {
        let tagger = NLTagger(tagSchemes: [.lexicalClass]); tagger.string = sentence
        return tagger.tags(in: sentence.startIndex..<sentence.endIndex, unit: .word, scheme: .lexicalClass, options: [.omitPunctuation, .omitWhitespace]).contains { $0.0 == .verb }
    }
}
