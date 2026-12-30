import Foundation
import NaturalLanguage

/// "My list is milk, eggs, bread", "bullet points: …" and "…, as a list": someone says once that it is a list, and the commas split it.
/// Commas alone never make a list. The Mac app and the mobile app have the same file: changes belong in both.
enum AnnouncedLists {
    static func find(in text: String, languages: [String] = SpokenLists.usual) -> SpokenLists.List? {
        guard text.count > 8 else { return nil }
        for (_, read) in SpokenLists.readers(languages) { if let list = read.first(text) { return list } }
        return nil
    }

    private static let sentenceEnd = Rewriting.regex("[.!?…؟।](?=\\s|$)|\\n"), comma = Rewriting.regex("[,;、،؛]\\s+")
    static let letter = "[\\p{L}\\p{M}\\p{N}'’-]"

    struct Reader {
        let words: ListWords, cue: NSRegularExpression, last: NSRegularExpression, end: NSRegularExpression, goesOn: Set<String>
        /// "Bullet points" is said in other languages too, so what is around it in English counts as well.
        init(_ w: ListWords, english: ListWords?) {
            words = w; end = SpokenLists.end(w)
            goesOn = w.goes.union(w.talks).union(english?.goes ?? []).union(english?.talks ?? [])
            cue = Rewriting.regex("(?<!\(letter))(?:(?<points>\(w.points))|(?<list>\(w.list)))(?!\(letter))")
            last = Rewriting.regex("(?<comma>[,،])?\\s+(?:\(w.asList))(?=\\s*(?:[.!,;:?،؛؟।]|$|\\n))")
        }
        private func has(_ words: Set<String>, _ word: String) -> Bool { let small = word.lowercased(); return words.contains(small.unicodeScalars.contains("\u{307}") ? small.replacingOccurrences(of: "\u{307}", with: "") : small) }

        func first(_ text: String) -> SpokenLists.List? {
            let source = text as NSString, whole = NSRange(location: 0, length: source.length)
            for match in cue.matches(in: text, range: whole) { if let list = announced(source, match) { return list } }
            for match in last.matches(in: text, range: whole) { if let list = afterwards(source, match) { return list } }
            return nil
        }

        // MARK: "My list is …"

        private func announced(_ text: NSString, _ match: NSTextCheckingResult) -> SpokenLists.List? {
            let isPoints = match.range(withName: "points").location != NSNotFound, from = clauseStart(text, match.range.location)
            var spoken = AnnouncedLists.words(text.substring(with: NSRange(location: from, length: match.range.location - from)))
            // "Shopping list" and "guest list" come as one, but "my list" does too.
            let name = AnnouncedLists.words(text.substring(with: match.range))
            if !isPoints, name.count > 1, has(words.around, name[0]) { spoken.append(name[0]) }
            guard spoken.count < 9, spoken.allSatisfy({ has(words.around, $0) }) else { return nil }
            let isOrder = spoken.contains { has(words.make, $0) }, isMine = !isOrder && spoken.contains { has(words.mine, $0) }

            // What comes between the word and the first item: "is", "for tomorrow", a mark, or nothing.
            var rest = text.substring(with: NSRange(location: match.range.upperBound, length: min(400, text.length - match.range.upperBound))), said = "", mark: Character?, saysIs = false
            if let range = rest.range(of: "^\\s+(?:(?:\(words.forWord))\\s*(?:\\s*\(letter)+){1,4}(?=[.:,،।])|(?:\(words.ofWord))(?:\\s+\(letter)+){1,4}(?=[.:]))", options: [.regularExpression, .caseInsensitive]) { said = String(rest[range]); rest = String(rest[range.upperBound...]) }
            if said.isEmpty, let range = rest.range(of: "^[,،]?\\s+(?:\(words.isWord))(?=[\\s:,،])", options: [.regularExpression, .caseInsensitive]) { said = String(rest[range]); rest = String(rest[range.upperBound...]); saysIs = true }
            var dash = 0
            // French has a space before its colon.
            if let range = rest.range(of: "^\\s+:", options: .regularExpression) { dash = rest[range].utf16.count; mark = ":"; rest.removeSubrange(range) } else if let range = rest.range(of: "^\\s+[–—-](?=\\s)", options: .regularExpression) { dash = rest[range].utf16.count; mark = ":"; rest.removeSubrange(range) } else if let c = rest.first, ".:,،।".contains(c) { mark = c == "،" ? "," : c; rest.removeFirst() }
            guard let first = rest.first, first.isWhitespace else { return nil }
            let start = match.range.upperBound + (said as NSString).length + (dash > 0 ? dash : mark == nil ? 0 : 1)
            rest = rest.trimmingCharacters(in: .whitespacesAndNewlines)
            // "My list, milk, …" is not enough. "Shopping list milk, …" is.
            if !isPoints, !saysIs, mark == nil || mark == ",", isMine, !words.omitsIs { return nil }
            let opening = AnnouncedLists.words(String(rest.prefix(80)))
            guard let one = opening.first else { return nil }
            if !(isPoints && mark != nil && mark != ","), mark != ":", has(mark == "." || mark == "।" ? words.talks : goesOn, one), !(saysIs && ["du", "des"].contains(one.lowercased())) { return nil }
            if saysIs || words.omitsIs && mark != ":", has(words.adjectives, one) || isAdjective(one, in: text.substring(with: match.range) + said + " " + rest.prefix(80)) { return nil }

            let isClear = isPoints || mark == ":" || spoken.isEmpty || isOrder
            guard let (items, after) = items(text.substring(from: start).trimmingCharacters(in: .whitespacesAndNewlines), least: isClear ? 2 : 3, maySplitSentences: isPoints || spoken.isEmpty) else { return nil }
            var before = text.substring(to: from), own = text.substring(with: NSRange(location: from, length: match.range.upperBound - from)) + said
            if isPoints {
                own = text.substring(with: NSRange(location: from, length: match.range.location - from)).trimmingCharacters(in: .whitespaces)
                own = own.replacingOccurrences(of: "(?:(?:^|\\s+)(?:\(words.articles)))+$", with: "", options: [.regularExpression, .caseInsensitive])
                if isOrder || !AnnouncedLists.words(own).contains(where: { has(words.keep, $0) }) { own = "" }
                own += said.isEmpty || saysIs ? "" : own.isEmpty ? said.trimmingCharacters(in: .whitespaces) : said
            } else if isOrder {
                let plain = text.substring(with: match.range).range(of: "^(?:\(letter)+\\s+)?(?:\(words.bare))$", options: [.regularExpression, .caseInsensitive]) != nil && (name.count == 1 || has(words.around, name[0]) || has(words.mine, name[name.count - 1]))
                own = plain ? said.trimmingCharacters(in: .whitespaces) : name.joined(separator: " ") + said
            }
            if own.isEmpty { before = before.replacingOccurrences(of: "(?:^|(?<=[.!?]\\s))\\s*(?:\(words.filler)),\\s*$", with: "", options: [.regularExpression, .caseInsensitive]) } else if before.trimmingCharacters(in: .whitespaces).isEmpty || ".!?؟।\n".contains(before.last { $0 != " " } ?? ".") { own = SpokenLists.capitalized(own, words.isTurkish) }
            return SpokenLists.List(before: SpokenLists.colon(before + own, always: !own.isEmpty, words), items: items, isNumbered: false, after: after)
        }
        private func clauseStart(_ text: NSString, _ end: Int) -> Int {
            var i = end
            while i > 0, !AnnouncedLists.isMark(text.character(at: i - 1)), end - i < 120 { i -= 1 }
            while i < end, text.character(at: i) == 32 { i += 1 }
            return i
        }
        /// Nil if the sentence is endless. Looks back letter by letter, so that very long texts stay quick.
        private func sentenceStart(_ text: NSString, _ end: Int) -> Int? {
            var i = end
            while i > 0 {
                guard end - i < 3_000 else { return nil }
                let c = text.character(at: i - 1)
                if c == 10 || i < end && AnnouncedLists.endsSentence(c) && AnnouncedLists.isSpace(text.character(at: i)) { return i }
                i -= 1
            }
            return 0
        }
        private func isAdjective(_ word: String, in sentence: String) -> Bool {
            guard words.knowsVerbs else { return false }
            let tagger = NLTagger(tagSchemes: [.lexicalClass]); tagger.string = sentence
            guard let range = sentence.range(of: word) else { return false }
            return tagger.tag(at: range.lowerBound, unit: .word, scheme: .lexicalClass).0 == .adjective && sentence[range.upperBound...].first.map { !$0.isWhitespace } ?? true
        }

        // MARK: "…, as a list."

        private func afterwards(_ text: NSString, _ match: NSTextCheckingResult) -> SpokenLists.List? {
            guard let start = sentenceStart(text, match.range.location) else { return nil }
            var said = text.substring(with: NSRange(location: start, length: match.range.location - start)).trimmingCharacters(in: .whitespacesAndNewlines), intro = ""
            if let range = said.range(of: "^(?:\(words.filler))[,،]\\s+", options: [.regularExpression, .caseInsensitive]) { said.removeSubrange(range) }
            // "For tomorrow, …", "We need …"
            if let range = said.range(of: "^(?:\(words.forWord))\\s*(?:\\s*\(letter)+){1,3}[,:،]\\s+", options: [.regularExpression, .caseInsensitive]) { intro = String(said[range]); said.removeSubrange(range) }
            else if let range = said.range(of: "^(?:\(words.need))[:,،]?\\s+", options: [.regularExpression, .caseInsensitive]) { intro = String(said[range]); said.removeSubrange(range) }
            // "I'll send you the names, dates and places as a list" talks about one.
            if intro.isEmpty, let one = AnnouncedLists.words(String(said.prefix(80))).first, has(words.talks, one) || has(words.ask, one) { return nil }
            guard let (items, rest) = items(said, least: 2, maySplitSentences: false), rest.isEmpty else { return nil }
            let hasComma = match.range(withName: "comma").location != NSNotFound
            if intro.isEmpty, !hasComma, verb(items[0]) ?? 0 > 0, !items.dropFirst().contains(where: { verb($0) != nil }) { return nil }
            var after = text.substring(from: match.range.upperBound)
            while let c = after.first, c.isWhitespace || ".,;:!،।".contains(c) { after.removeFirst() }
            return SpokenLists.List(before: SpokenLists.colon(text.substring(to: start) + (start > 0 && !intro.isEmpty ? " " : "") + SpokenLists.capitalized(intro, words.isTurkish), always: !intro.isEmpty, words), items: items, isNumbered: false, after: SpokenLists.capitalized(after, words.isTurkish))
        }
        /// Where the first verb is.
        private func verb(_ item: String) -> Int? {
            guard words.knowsVerbs else { return nil }
            let tagger = NLTagger(tagSchemes: [.lexicalClass]); tagger.string = item
            return tagger.tags(in: item.startIndex..<item.endIndex, unit: .word, scheme: .lexicalClass, options: [.omitPunctuation, .omitWhitespace]).firstIndex { $0.0 == .verb }
        }

        // MARK: Items

        /// The first sentence, split at its commas. Without commas, short sentences are items: "Bullet points. Call Anna. Write to Tom."
        private func items(_ text: String, least: Int, maySplitSentences: Bool) -> (items: [String], after: String)? {
            var text = text, after = ""
            let ended = SpokenLists.endOfList(in: text, self.end)
            if let ended { after = ended.after; text = ended.before }
            let source = text as NSString, end = sentenceEnd.firstMatch(in: text, range: NSRange(location: 0, length: source.length))?.range
            var sentence = end.map { source.substring(to: $0.upperBound) } ?? text, rest = end.map { source.substring(from: $0.upperBound) } ?? ""
            if ended != nil, !rest.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { sentence = text.replacingOccurrences(of: "[.]\\s+(?=\\S)", with: ", ", options: .regularExpression); rest = "" }
            var items = split(sentence)
            if items.count == 1, maySplitSentences {
                let sentences = SpokenLists.sentences(text)
                guard sentences.count > 2, sentences.allSatisfy({ AnnouncedLists.words($0).count < 9 && !$0.contains { ",،".contains($0) } }) else { return nil }
                items = sentences; rest = ""
            }
            guard items.count >= least, items.allSatisfy({ $0.contains { $0.isLetter || $0.isNumber } && $0.count < 200 }) else { return nil }
            if ended == nil { after = rest }
            if let last = items.last, let range = last.range(of: "\\s+(?:\(words.tail))[.।]?$", options: .regularExpression) { items[items.count - 1] = String(last[..<range.lowerBound]) }
            return (SpokenLists.clean(items, words.isTurkish), SpokenLists.capitalized(after.trimmingCharacters(in: .whitespacesAndNewlines), words.isTurkish))
        }
        private func split(_ sentence: String) -> [String] {
            let source = sentence as NSString
            var items: [String] = [], from = 0
            for match in comma.matches(in: sentence, range: NSRange(location: 0, length: source.length)) { items.append(source.substring(with: NSRange(location: from, length: match.range.location - from))); from = match.range.upperBound }
            items.append(source.substring(from: from))
            let gap = words.joinsAnd ? "\\s*" : "\\s+", and = "^(?:\(words.and))\(gap)", options: String.CompareOptions = [.regularExpression, .caseInsensitive]
            // "…, and bread" has its comma. "…, eggs and bread" needs a cut, "write to Tom and Lisa" doesn't.
            if items.count > 1, items[items.count - 1].range(of: and, options: options) == nil, let cut = items[items.count - 1].range(of: "\\s+(?:\(words.and))\(gap)(?=\\S)(?!.*\\s(?:\(words.and))\(gap)\\S)", options: options) {
                let final = items[items.count - 1], right = String(final[cut.upperBound...]), least = items.dropLast().map { AnnouncedLists.words($0).count }.min() ?? 1
                if AnnouncedLists.words(right).count > 1 || least < 2 { items[items.count - 1] = String(final[..<cut.lowerBound]); items.append(right) }
            } else if items.count == 1, !words.joinsAnd, let cut = items[0].range(of: "\\s+(?:\(words.and))\\s+", options: options) {
                items = [String(items[0][..<cut.lowerBound]), String(items[0][cut.upperBound...])]
            }
            return items.map { $0.replacingOccurrences(of: and, with: "", options: options).trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        }
    }
    /// Quick, because they look at every letter of texts that can be hours long.
    private static func isMark(_ c: unichar) -> Bool { switch c { case 10, 33, 44, 46, 58, 59, 63, 0x2026, 0x60C, 0x61B, 0x61F, 0x964: true; default: false } }
    private static func endsSentence(_ c: unichar) -> Bool { switch c { case 33, 46, 63, 0x2026, 0x61F, 0x964: true; default: false } }
    private static func isSpace(_ c: unichar) -> Bool { c == 32 || c == 10 || c == 0xA0 }
    private static func isInWord(_ c: Character) -> Bool {
        if let a = c.asciiValue { switch a { case 39, 48...57, 65...90, 97...122: return true; default: return false } }
        return c.isLetter || c.isNumber || c == "’"
    }
    fileprivate static func words(_ text: String) -> [String] { text.split { !isInWord($0) }.map { $0.utf8.contains(0xE2) ? $0.replacingOccurrences(of: "’", with: "'") : String($0) } }
}
