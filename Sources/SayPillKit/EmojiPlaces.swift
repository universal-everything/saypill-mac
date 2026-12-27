import Foundation
import InputLink

/// Emojis that were clicked while someone talked. They belong where the person was in the sentence at that moment.
/// Not every speech model says when it heard which word. So SayPill listens once more to the sound before the click, and to the sound after it, and looks where these words meet in the whole text.
/// Measured with `saypill-dev places`: in 97 of 100 moments it is the right word or the one next to it.
enum EmojiPlaces {
    struct Word { let text: String, range: Range<String.Index> }
    /// Chinese and Japanese have no spaces, so there every character counts.
    static func words(_ text: String) -> [Word] {
        var out: [Word] = [], start: String.Index?, i = text.startIndex
        func end(_ at: String.Index) { if let from = start { out.append(Word(text: text[from..<at].lowercased(), range: from..<at)); start = nil } }
        while i < text.endIndex {
            let c = text[i], next = text.index(after: i)
            if hasNoSpaces(c) { end(i); out.append(Word(text: String(c), range: i..<next)) }
            else if c.isLetter || c.isNumber || start != nil && "'’".contains(c) && next < text.endIndex && text[next].isLetter { if start == nil { start = i } }
            else { end(i) }
            i = next
        }
        end(text.endIndex)
        return out
    }
    static func hasNoSpaces(_ c: Character) -> Bool { c.isLetter && c.unicodeScalars.contains { 0x3040...0x30FF ~= $0.value || 0x3400...0x9FFF ~= $0.value } }

    // MARK: In the sound

    /// Where to cut the sound for a click: at the quietest moment around it. People click a little after the word they mean.
    static func cut(_ audio: [Float], near click: Int) -> Int {
        let rate = Segmenter.rate, window = rate / 25, step = rate / 100
        let first = max(0, click - rate * 25 / 100), last = min(audio.count, click + rate * 12 / 100) - window
        guard last > first else { return min(max(click, 0), audio.count) }
        var best = click, least = Float.infinity
        for start in stride(from: first, through: last, by: step) {
            let energy = audio[start..<start + window].reduce(Float(1e-7)) { $0 + $1 * $1 }
            // Close to the click is better, if both are about as quiet.
            let away = Float(abs(start + window / 2 - (click - rate * 5 / 100))) / Float(rate), cost = log10(energy) + away * 5
            if cost < least { least = cost; best = start + window / 2 }
        }
        return best
    }

    /// How much of the talking came before the cut, 0 to 1. Pauses don't count.
    static func share(_ audio: [Float], before cut: Int) -> Double {
        let step = Segmenter.rate / 10, energies = stride(from: 0, to: audio.count, by: step).map { audio[$0..<min($0 + step, audio.count)].reduce(Float(0)) { $0 + $1 * $1 } }
        let least = (energies.max() ?? 0) * 0.004, loud = energies.map { $0 > least }, all = loud.count { $0 }
        return all == 0 ? 0 : Double(loud.prefix(cut / step).count { $0 }) / Double(all)
    }

    // MARK: In the words

    /// How different two words are. The one next to a click may be cut in two.
    private static func distance(_ a: String, _ b: String, isLast: Bool) -> Double {
        if a == b { return 0 }
        if isLast, b.hasPrefix(a) || a.hasPrefix(b) || b.hasSuffix(a) || a.hasSuffix(b) { return 0.3 }
        return a.first == b.first ? 0.8 : 1
    }
    /// How many words of `all` were said at the click. `after`: nil if nobody listened to it. `share`: how much of the talking came before it.
    /// A few words alone can be heard as something else, even in another language. So a place far from where it should be has to fit better.
    static func count(before: [String], after: [String]?, of all: [String], share: Double? = nil) -> Int {
        // Half a second is often too short to recognize anything. Then only what comes after it tells.
        let isDeaf = before.isEmpty && after?.isEmpty == false && (share ?? 0) > 0
        var row = isDeaf ? Array(repeating: 0, count: all.count + 1) : costs(before, all, isFree: false, isCut: true)
        if let after { for (i, cost) in costs(after.reversed(), all.reversed(), isFree: false, isCut: true).reversed().enumerated() { row[i] += cost } }
        if let share { for i in row.indices { row[i] += 0.35 * max(0, abs(Double(i) - share * Double(all.count)) - 2) } }
        // If two places are as good, the one with as many words.
        return row.indices.min { row[$0] + 0.001 * Double(abs($0 - before.count)) < row[$1] + 0.001 * Double(abs($1 - before.count)) }!
    }
    /// The least it costs to get from `a` to the first words of `all`, for each number of them. `isFree`: it can begin anywhere.
    private static func costs(_ a: [String], _ all: [String], isFree: Bool, isCut: Bool = false) -> [Double] {
        var row = (0...all.count).map { isFree ? 0 : Double($0) }
        for (i, word) in a.enumerated() {
            var diagonal = row[0]; row[0] += 1
            for j in 1..<(all.count + 1) {
                let new = min(diagonal + distance(word, all[j - 1], isLast: isCut && i == a.count - 1), row[j] + 1, row[j - 1] + 1)
                diagonal = row[j]; row[j] = new
            }
        }
        return row
    }
    /// The same place after the text was corrected: "twenty five euros" may be "25 euros" now.
    static func moved(_ place: Int, from old: [String], to new: [String]) -> Int {
        guard old != new else { return place }
        if place >= old.count { return new.count }
        if place <= 0 { return 0 }
        let near = 12, slack = 40 + abs(old.count - new.count), guess = place * new.count / max(old.count, 1)
        let low = max(0, guess - slack), high = min(new.count, guess + slack), part = Array(new[low..<high])
        let before = costs(Array(old[max(0, place - near)..<place]), part, isFree: true)
        let after = Array(costs(Array(old[place..<min(old.count, place + near)].reversed()), part.reversed(), isFree: true).reversed())
        return low + before.indices.min { before[$0] + after[$0] + 0.001 * Double(abs(low + $0 - guess)) < before[$1] + after[$1] + 0.001 * Double(abs(low + $1 - guess)) }!
    }

    // MARK: Into the text

    /// `place`: the number of words before it. Next to the end of a sentence, the end is meant: nobody hits it exactly.
    static func put(_ emojis: [(emoji: String, place: Int)], into text: String) -> String {
        guard !emojis.isEmpty else { return text }
        let words = words(text)
        guard !words.isEmpty else { return text + emojis.map(\.emoji).joined() }
        var groups: [Int: String] = [:]
        for one in emojis { groups[settled(one.place, words, text), default: ""] += one.emoji }
        var out = "", from = text.startIndex
        for (place, emoji) in groups.sorted(by: { $0.key < $1.key }) {
            guard place > 0 else { out = emoji + " "; continue }
            let end = words[place - 1].range.upperBound, rest = text[end...], marks = rest.prefix { ".!?…。！？؟\"”“’')»」』".contains($0) }
            let gap = hasNoSpaces(text[text.index(before: end)]) ? "" : " ", after = text.index(end, offsetBy: marks.count)
            // The emoji takes the place of the full stop: "See you soon 🎉". Other marks say something.
            let isStop = (marks == "." || marks == "。") && !Fit.needsStop(String(text[..<end].suffix(30)) + marks)
            out += text[from..<end] + (isStop ? "" : marks) + gap + emoji
            if !gap.isEmpty, after < text.endIndex, text[after].isLetter || text[after].isNumber { out += " " }
            from = after
        }
        out += text[from...]
        return out
    }
    private static func settled(_ place: Int, _ words: [Word], _ text: String) -> Int {
        var place = min(max(place, 0), words.count)
        guard place > 0 else { return 0 }
        // Never inside of "daniel@example.com", "2,300,000", "6:15" or "well-known".
        while place < words.count, isJoined(text[words[place - 1].range.upperBound..<words[place].range.lowerBound]) { place += 1 }
        func isEnd(_ n: Int) -> Bool {
            guard n < words.count else { return true }
            let between = text[words[n - 1].range.upperBound..<words[n].range.lowerBound]
            return between.contains { "!?…。！？؟\n".contains($0) } || between.contains(".") && between.contains(where: \.isWhitespace) && !Fit.needsStop(String(text[..<words[n - 1].range.upperBound].suffix(30)) + ".")
        }
        let reach = hasNoSpaces(text[words[place - 1].range.lowerBound]) ? 3 : 1
        // People react a little late, so the end that has just been is more likely than the next one.
        for step in 0...reach { for n in [place - step, place + step] where n > 0 && n <= words.count && isEnd(n) { return n } }
        return place
    }
    private static func isJoined(_ between: Substring) -> Bool { !between.isEmpty && between.allSatisfy { "@.,:/_+&'’-‑".contains($0) } }
    /// A translator can leave out an emoji. Nobody should lose what they clicked, so it goes to the end.
    static func keep(_ emojis: [String], in text: String) -> String {
        var there = Dictionary(grouping: text, by: { String($0) }).mapValues(\.count), missing = ""
        for emoji in emojis { if let n = there[emoji], n > 0 { there[emoji] = n - 1 } else { missing += emoji } }
        guard !missing.isEmpty else { return text }
        return put([(missing, .max)], into: text)
    }
}
