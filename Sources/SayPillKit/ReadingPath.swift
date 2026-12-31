import CoreGraphics
import Foundation
import NaturalLanguage

/// One line of text on the screen, in points from the top left corner of its window.
struct ScreenLine: Equatable, Sendable {
    var text: String, box: CGRect
    /// Where every letter begins, and where the last one ends. Empty if it isn't known.
    var edges: [CGFloat] = []

    /// The same, or an even share of the line for every letter.
    var letterEdges: [CGFloat] {
        if edges.count == text.count + 1 { return edges }
        let count = max(text.count, 1), left = Self.isFromRight(text)
        return (0...text.count).map { let part = CGFloat($0) / CGFloat(count); return left ? box.maxX - box.width * part : box.minX + box.width * part }
    }
    static func isFromRight(_ text: String) -> Bool { text.unicodeScalars.first { $0.properties.isAlphabetic }.map { (0x590...0x8FF).contains($0.value) || (0xFB1D...0xFEFC).contains($0.value) } ?? false }
}

/// Finds the text under the mouse and follows it down the page, also while the page scrolls. No system calls, so it can be tested.
struct ReadingPath {
    /// A sentence, or a heading or list entry. `endsParagraph` makes the pause after it longer.
    /// `top` is where it begins on the page.
    struct Piece: Equatable { var text: String, endsParagraph: Bool, top: CGFloat = 0, spots: [Spot] = [] }

    /// How far the page has scrolled since the start. A line keeps its place on the page: its place in the window plus this.
    private(set) var scrolled: CGFloat = 0
    /// The last line that was taken, with its place on the page.
    private(set) var last: ScreenLine?
    private var column: ClosedRange<CGFloat>
    private var screen: [ScreenLine]
    /// Lines that stay in place while the page scrolls, such as a menu at the top.
    private var fixed: Set<String> = []
    private var open = "", openTop: CGFloat = 0
    private let isWord: (String) -> Bool
    /// Every letter and digit that was taken but isn't in a passage yet, with its place on the page.
    private var letters: [Spot] = []
    /// The letters that were taken last, to find the place again when the page is wrapped anew. `skip` was taken already, but stands further down now.
    private var taken: [UInt32] = [], skip: [UInt32] = []

    init?(_ lines: [ScreenLine], at point: CGPoint, isWord: @escaping (String) -> Bool = { _ in false }) {
        let lines = Self.whole(lines)
        self.isWord = isWord; screen = lines
        func distance(_ b: CGRect) -> CGFloat { hypot(max(b.minX - point.x, 0, point.x - b.maxX), max(b.minY - point.y, 0, point.y - b.maxY)) }
        // The line under the mouse, or the next one below it, or whatever is close.
        let under = lines.filter { $0.box.insetBy(dx: -6, dy: -$0.box.height * 0.4).contains(point) }.min { distance($0.box) < distance($1.box) }
        let below = lines.filter { $0.box.minX - 30 <= point.x && point.x <= $0.box.maxX + 30 && $0.box.minY >= point.y }.min { $0.box.minY < $1.box.minY }
        guard let start = under ?? below ?? lines.min(by: { distance($0.box) < distance($1.box) }).flatMap({ distance($0.box) < 150 ? $0 : nil }) else { return nil }
        column = start.box.minX...start.box.maxX
        // The rest of its paragraph shows how wide the column is.
        var first = start, end = start
        while let next = Self.after(end, in: lines, column: column), !Self.isBreak(end, next, column: Self.join(column, next.box), wrapped: Self.isWrapped(end, next, in: lines)) { column = Self.join(column, next.box); end = next }
        var above: [ScreenLine] = []
        while let previous = Self.before(first, in: lines, column: column), !Self.isBreak(previous, first, column: Self.join(column, previous.box), wrapped: Self.isWrapped(previous, first, in: lines)) { column = Self.join(column, previous.box); first = previous; above.insert(previous, at: 0) }
        // Start with the whole sentence under the mouse. It may begin a line or two further up, or in the middle of this line.
        var lead = ""
        for line in above { lead = join(lead, line.text) }
        if !lead.isEmpty { open = Self.sentences(lead).last.map { Self.isFinished($0) ? "" : $0 } ?? "" }
        open = join(open, start.text)
        openTop = start.box.minY
        last = start
        for line in above + [start] { note(line) }
        letters = letters.suffix(Self.count(open))
        guard under != nil else { return }
        let part = min(max((point.x - start.box.minX) / max(start.box.width, 1), 0), 1)
        let mouse = open.count - start.text.count + Int(CGFloat(start.text.count) * part)
        open = Self.from(mouse, in: open)
        letters = letters.suffix(Self.count(open))
    }

    /// Where the last line is in the window now.
    var lowest: CGFloat { (last?.box.minY ?? 0) - scrolled }

    /// The next lines on this screen. While more is to come, the lowest lines wait: they may be cut off or belong to a bar at the bottom.
    /// `visible` also takes the lowest lines, but no sentence that may go on below the window.
    mutating func take(height: CGFloat, final: Bool, visible: Bool = false) -> [Piece] {
        var pieces: [Piece] = []
        let limit = final || visible ? height - 1 : height * 0.92
        let lines = screen.filter { !fixed.contains($0.text) && $0.box.maxY < limit }.map { ScreenLine(text: $0.text, box: $0.box.offsetBy(dx: 0, dy: scrolled), edges: $0.edges) }
        while let last, let next = Self.after(last, in: lines, column: column) {
            let beside = lines.contains { $0 != next && Self.isBeside($0.box, next.box) && Self.overlaps(column, $0.box) }
            // Two blocks side by side below a wide one: stay in the left one. Otherwise a narrow heading may be followed by wide text.
            let wider = beside ? next.box.minX...next.box.maxX : Self.join(column, next.box)
            if Self.isBreak(last, next, column: wider, wrapped: Self.isWrapped(last, next, in: lines)) { pieces += close() }
            column = wider
            let next = unread(next)
            if next.text.isEmpty { self.last = next; continue }
            if open.isEmpty { openTop = next.box.minY }
            open = join(open, next.text)
            note(next)
            self.last = next
            let parts = Self.sentences(open)
            for part in parts.dropLast() { pieces.append(Piece(text: part, endsParagraph: false, top: openTop, spots: spots(of: part))); openTop = next.box.minY }
            open = parts.last ?? ""
        }
        // A lot of space without text comes after it, for example a picture. So this paragraph is over, even without a full stop.
        let isOver = !open.isEmpty && (last.map { $0.box.maxY - scrolled < height * 0.7 } ?? false)
        if final || isOver || visible && !open.isEmpty && Self.isFinished(open) { pieces += close() }
        return pieces.map { Piece(text: String($0.text.drop { "•◦▪‣·*-–—>› ".contains($0) }), endsParagraph: $0.endsParagraph, top: $0.top, spots: $0.spots) }.filter { $0.text.contains { $0.isLetter || $0.isNumber } }
    }
    private mutating func close() -> [Piece] {
        let parts = Self.sentences(open)
        open = ""
        return parts.enumerated().map { Piece(text: $1, endsParagraph: $0 == parts.count - 1, top: openTop, spots: spots(of: $1)) }
    }
    /// What is new in this line, if some of it was taken before the page was wrapped anew.
    private mutating func unread(_ line: ScreenLine) -> ScreenLine {
        guard !skip.isEmpty else { return line }
        let (letters, places) = TextFinder.letters(line.text), length = min(letters.count, skip.count)
        guard length > 0, zip(letters, skip).filter({ $0 != $1 }).count * 6 <= length else { skip = []; return line }
        skip.removeFirst(length)
        guard length < letters.count else { return ScreenLine(text: "", box: line.box) }
        return ScreenLine(text: String(line.text.dropFirst(places[length])), box: line.box, edges: Array(line.letterEdges.dropFirst(places[length])))
    }
    /// The text has another size now, or its lines end at other words. Goes on behind the last letter that was taken.
    private mutating func resettle(_ lines: [ScreenLine]) -> Bool {
        let finder = TextFinder(lines), matches = finder.find(taken)
        guard let end = matches.last, matches.reduce(0, { $0 + $1.text.count }) >= min(20, taken.count) else { return false }
        let line = finder.lines[end.line]
        column = matches.suffix(6).reduce(line.box.minX...line.box.maxX) { Self.join($0, finder.lines[$1.line].box) }
        skip = Array(taken[end.text.upperBound...])
        last = ScreenLine(text: line.text, box: line.box.offsetBy(dx: 0, dy: scrolled), edges: line.edges)
        let rest = finder.rest(of: end)
        if !rest.text.isEmpty, skip.isEmpty {
            let new = ScreenLine(text: rest.text, box: last!.box, edges: Array(line.letterEdges.dropFirst(rest.from)))
            if open.isEmpty { openTop = new.box.minY }
            open = join(open, new.text); note(new)
        }
        return true
    }
    private static func count(_ text: String) -> Int { text.reduce(0) { $1.isLetter || $1.isNumber ? $0 + 1 : $0 } }
    private mutating func note(_ line: ScreenLine) {
        let edges = line.letterEdges, isWide = line.text.contains { ("\u{3040}"..."\u{9FFF}").contains($0) || ("\u{AC00}"..."\u{D7A3}").contains($0) }
        for (i, c) in line.text.enumerated() where c.isLetter || c.isNumber {
            letters.append(Spot(from: edges[i], to: edges[i + 1], top: line.box.minY, bottom: line.box.maxY, letters: c.isNumber ? isWide ? 2 : 4.5 : 1, text: [c.lowercased().unicodeScalars.first!.value]))  // numbers are said in words
        }
        taken = (taken + TextFinder.letters(line.text).0).suffix(1500)
    }
    /// Takes the letters of this passage and joins those that stand in the same line.
    private mutating func spots(of text: String) -> [Spot] {
        let mine = letters.prefix(Self.count(text))
        letters.removeFirst(mine.count)
        return mine.reduce(into: []) { all, next in
            if let last = all.last, last.top == next.top, last.bottom == next.bottom { all[all.count - 1].to = next.to; all[all.count - 1].letters += next.letters; all[all.count - 1].text += next.text } else { all.append(next) }
        }
    }

    /// Compares a new picture of the window with the last one. Returns how far the page moved, or nil if nothing on it looks familiar.
    mutating func see(_ lines: [ScreenLine]) -> CGFloat? {
        let lines = Self.whole(lines)
        defer { screen = lines }
        func once(_ all: [ScreenLine]) -> [String: ScreenLine] {
            Dictionary(grouping: all) { Self.key($0.text) }.compactMapValues { $0.count == 1 ? $0[0] : nil }.filter { $0.key.count > 3 }
        }
        let old = once(screen), new = once(lines)
        let sizes = new.compactMap { key, line in old[key].map { line.box.width / max($0.box.width, 1) } }.sorted()
        if sizes.isEmpty || abs(sizes[sizes.count / 2] - 1) > 0.03, resettle(lines) { return 0 }
        var moves: [(by: CGFloat, weight: Int, line: ScreenLine)] = []
        for (key, line) in new { if let was = old[key], abs(was.box.minX - line.box.minX) < 8 { moves.append((was.box.minY - line.box.minY, key.count, line)) } }
        func weight(_ d: CGFloat) -> Int { moves.reduce(0) { abs($1.by - d) < 4 ? $0 + $1.weight : $0 } }
        guard let best = moves.filter({ abs($0.by) >= 4 }).max(by: { weight($0.by) < weight($1.by) }), weight(best.by) >= 10 else { return moves.isEmpty ? nil : 0 }
        fixed.formUnion(moves.filter { abs($0.by) < 2 }.map(\.line.text))
        let near = moves.filter { abs($0.by - best.by) < 4 }.map(\.by), d = near.reduce(0, +) / CGFloat(near.count)
        scrolled += d
        return d
    }
    /// Everything on the screen is new, for example after a jump of more than one page.
    mutating func jump() { if let last { scrolled = last.box.maxY + 1 } }
    /// The page has moved by about that much, but the text doesn't show it.
    mutating func move(by points: CGFloat) { scrolled += points }
    /// These lines are in both pictures at the same place although the page has moved, so they belong to a menu.
    mutating func stay(_ old: [ScreenLine], _ new: [ScreenLine]) {
        let was = Dictionary(Self.whole(old).map { ($0.text, $0.box.minY) }, uniquingKeysWith: { a, _ in a })
        for line in Self.whole(new) { if let y = was[line.text], abs(y - line.box.minY) < 2 { fixed.insert(line.text) } }
    }

    enum Scroll: Equatable { case wait, by(CGFloat), askThePerson }
    /// Can the word that is heard be there, if its passage begins at `top`? Infinite means that it's out of sight, and then nobody knows.
    static func fits(_ word: CGFloat, top: CGFloat, spots: [Spot]) -> Bool {
        guard word.isFinite, let first = spots.map(\.top).min(), let last = spots.map(\.bottom).max() else { return true }
        return (top - 80...top + max(last - first, 0) + 80).contains(word)
    }
    /// The address bar of a browser and the menu of a page cover this part of the window at the top. Nobody can see a word there.
    static let covered: CGFloat = 0.2
    /// After a jump, the page follows, wherever it was: up to a place above the window. Nil if the word is in sight or further down, where the page goes anyway.
    /// The word comes near the middle, so that the next jump back is in sight as well.
    static func scrollBack(height: CGFloat, word: CGFloat) -> CGFloat? { word.isFinite && word < height * covered ? max(word - height * 0.42, -height * 0.5) : nil }
    /// Whether to scroll now, and how far. All places are in the window right now; at least half of the text from before always stays.
    /// - word: where the word is that is being said, or was said last. Infinite if it's out of sight.
    /// - speaking: false in the pause after a passage.
    /// - needsMore: there is nothing left to say after this passage; `left` is how many seconds it still takes.
    /// - person: seconds since the person scrolled, or nil if SayPill was the last one who did.
    static func scroll(height: CGFloat, word: CGFloat, speaking: Bool, needsMore: Bool, left: Double, person: Double?) -> Scroll {
        let isSeen = (0...height).contains(word), up = max(height * 0.15, min(word - height * 0.3, height * 0.5))
        // Whoever scrolls decides. SayPill only goes on when they have stopped for a while, and what is read is about to leave the window.
        if let person {
            if !isSeen { return speaking || !needsMore ? .wait : .askThePerson }
            guard person > 4 else { return .wait }
            return word > height * 0.9 || !speaking && needsMore ? .by(up) : .wait
        }
        if speaking {
            // In the middle or above, the page stays. Below, it goes on early enough that nobody has to wait for the next sentence.
            if word > height, word.isFinite { return .by(up) }  // it ran out at the bottom
            return isSeen && (word > height * 2 / 3 || needsMore && left < 2 && word > height / 2) ? .by(up) : .wait
        }
        return needsMore ? .by(height * 0.5) : .wait
    }

    // MARK: Lines

    /// The text recognition can split a line, for example at a link or at bold words. Puts the parts together again. Columns are further apart.
    static func whole(_ lines: [ScreenLine]) -> [ScreenLine] {
        var rows: [ScreenLine] = []
        for line in lines.sorted(by: { $0.box.minX < $1.box.minX }) {
            let left = rows.indices.filter { n in
                let a = rows[n].box, b = line.box, small = min(a.height, b.height), large = max(a.height, b.height)
                return isBeside(a, b) && large < small * 1.8 && b.minX - a.maxX > -small * 0.5 && b.minX - a.maxX < large * 0.9
            }.max { rows[$0].box.maxX < rows[$1].box.maxX }
            if let left { rows[left] = ScreenLine(text: rows[left].text + " " + line.text, box: rows[left].box.union(line.box), edges: rows[left].letterEdges + line.letterEdges) } else { rows.append(line) }
        }
        return rows.sorted { ($0.box.minY, $0.box.minX) < ($1.box.minY, $1.box.minX) }
    }
    /// The text from the start of the sentence at this position on.
    static func from(_ position: Int, in text: String) -> String {
        let place = text.index(text.startIndex, offsetBy: max(position, 0), limitedBy: text.endIndex) ?? text.endIndex
        let starts = ranges(text).map(\.lowerBound)
        return starts.last { $0 <= place }.map { String(text[$0...]) } ?? text
    }

    private static func join(_ a: ClosedRange<CGFloat>, _ b: CGRect) -> ClosedRange<CGFloat> { min(a.lowerBound, b.minX)...max(a.upperBound, b.maxX) }
    private static func overlaps(_ column: ClosedRange<CGFloat>, _ b: CGRect) -> Bool {
        min(column.upperBound, b.maxX) - max(column.lowerBound, b.minX) > 0.5 * min(b.width, column.upperBound - column.lowerBound)
    }
    private static func isBeside(_ a: CGRect, _ b: CGRect) -> Bool { min(a.maxY, b.maxY) - max(a.minY, b.minY) > 0.5 * min(a.height, b.height) }

    private static func after(_ line: ScreenLine, in lines: [ScreenLine], column: ClosedRange<CGFloat>) -> ScreenLine? {
        let below = lines.filter { $0.box.midY > line.box.maxY - 1 && $0.box.minY > line.box.minY + 2 && overlaps(column, $0.box) }
        guard let top = below.min(by: { $0.box.minY < $1.box.minY }) else { return nil }
        return below.filter { isBeside($0.box, top.box) }.min { $0.box.minX < $1.box.minX }
    }
    private static func before(_ line: ScreenLine, in lines: [ScreenLine], column: ClosedRange<CGFloat>) -> ScreenLine? {
        lines.filter { $0.box.midY < line.box.minY + 1 && overlaps(column, $0.box) }.max { $0.box.maxY < $1.box.maxY }
    }
    /// Does a new paragraph start here? By the space between the lines, the size of the text, or because the next word would still have fit on the line.
    static func isBreak(_ a: ScreenLine, _ b: ScreenLine, column: ClosedRange<CGFloat>, wrapped: Bool? = nil) -> Bool {
        if wrapped == true, !isFinished(a.text) { return false }
        if wrapped == false, b.text.first?.isLowercase != true { return true }
        let small = min(a.box.height, b.box.height), large = max(a.box.height, b.box.height)
        // Even in the same size, lines with only small letters are measured up to half as high as others.
        if large > small * 1.6 || b.box.minY - a.box.maxY > small * 1.6 { return true }
        if !isFinished(a.text), b.text.first?.isLowercase == true { return false }  // in the middle of a sentence
        if b.box.minY - a.box.maxY > small * (isFinished(a.text) ? 0.7 : 1.25) { return true }
        return fits(b, after: a, within: column.upperBound - small)
    }
    /// Would the first word of `b` still have fit at the end of `a`?
    private static func fits(_ b: ScreenLine, after a: ScreenLine, within edge: CGFloat) -> Bool {
        let word = b.text.prefix { !$0.isWhitespace }.count, width = b.box.width * CGFloat(word + 2) / CGFloat(max(b.text.count, 1))
        return a.box.maxX + width < edge
    }
    /// Are both lines from one block of running text? Then its lines are evenly spaced and at least two of them are full. What stands above or below may be wider, so only the block itself counts.
    /// False for a list, where most lines are short, and nil if it can't be told.
    private static func isWrapped(_ a: ScreenLine, _ b: ScreenLine, in lines: [ScreenLine]) -> Bool? {
        let gap = b.box.minY - a.box.maxY, height = min(a.box.height, b.box.height)
        func belongs(_ upper: ScreenLine, _ lower: ScreenLine) -> Bool {
            let small = min(upper.box.height, lower.box.height), large = max(upper.box.height, lower.box.height)
            return large < small * 1.6 && abs(lower.box.minY - upper.box.maxY - gap) < height * 0.5 && abs(lower.box.minX - upper.box.minX) < height * 2.5
        }
        guard belongs(a, b), gap < height * 2.5, !"•◦▪‣·*-–—".contains(b.text.first ?? " ") else { return nil }
        let column = join(a.box.minX...a.box.maxX, b.box)
        var block = [a, b]
        while block.count < 12, let next = after(block.last!, in: lines, column: column), belongs(block.last!, next) { block.append(next) }
        while block.count < 24, let previous = before(block[0], in: lines, column: column), belongs(previous, block[0]) { block.insert(previous, at: 0) }
        guard block.count > 2 else { return nil }
        let edge = block.map(\.box.maxX).max()! - height * 0.5
        let pairs = zip(block, block.dropFirst()), full = pairs.filter { !fits($1, after: $0, within: edge) }.count
        let short = pairs.filter { fits($1, after: $0, within: edge) && !isFinished($0.text) && $1.text.first?.isLowercase != true }.count
        if short > full { return false }
        return full > 1 && !fits(b, after: a, within: edge) ? true : nil
    }

    /// Joins two lines. A word that was split at the end of a line becomes whole again.
    private func join(_ a: String, _ b: String) -> String {
        if a.isEmpty { return b }
        guard a.hasSuffix("-"), let next = b.first, next.isLowercase else { return a + " " + b }
        let start = a.dropLast().reversed().prefix { $0.isLetter }.reversed(), rest = b.prefix { $0.isLetter }
        return isWord(String(start) + rest) ? a.dropLast() + b : a + b
    }
    static func sentences(_ text: String) -> [String] {
        ranges(text).map { text[$0].trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }
    /// The sentences of a text. Apple's own rules also stop after "24." in a date and after some abbreviations.
    private static func ranges(_ text: String) -> [Range<String.Index>] {
        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.string = text
        var all: [Range<String.Index>] = []
        for range in tokenizer.tokens(for: text.startIndex..<text.endIndex) {
            if let last = all.last, goesOn(text[last], text[range]) { all[all.count - 1] = last.lowerBound..<range.upperBound } else { all.append(range) }
        }
        return all
    }
    private static let abbreviations: Set<String> = ["ca", "nr", "bzw", "evtl", "ggf", "inkl", "zzgl", "abs", "art", "bd", "hr", "fr", "dr", "prof", "st", "str", "vgl", "geb", "mio", "mrd", "tel", "sog", "mind", "max", "min", "approx", "no", "vs", "mr", "mrs", "ms", "fig", "vol", "e.g", "i.e", "z.b", "d.h", "u.a"]
    private static let beforeOrdinals: Set<String> = ["am", "vom", "zum", "zur", "der", "die", "das", "den", "dem", "des", "im", "bis", "ab", "seit", "beim", "und"]
    private static let months = ["januar", "jänner", "februar", "märz", "april", "mai", "juni", "juli", "august", "september", "oktober", "november", "dezember"]
    private static func goesOn(_ a: Substring, _ b: Substring) -> Bool {
        let words = a.split(whereSeparator: \.isWhitespace)
        guard let last = words.last, last.hasSuffix("."), !last.hasSuffix(".."), let first = b.first(where: { !$0.isWhitespace }) else { return false }
        if first.isLowercase { return true }
        let word = last.dropLast().trimmingCharacters(in: CharacterSet(charactersIn: "(\"“„«")).lowercased()
        if word.count == 1, word.first!.isLetter { return words.count > 1 || a.count < 4 }  // initials, z. B.
        if word.count < 3, word.allSatisfy(\.isNumber) {
            let next = b.split(whereSeparator: { !$0.isLetter }).first?.lowercased() ?? ""
            return months.contains(next) || words.count > 1 && beforeOrdinals.contains(words[words.count - 2].lowercased()) || words.count == 1
        }
        return abbreviations.contains(word)
    }
    private static func isFinished(_ text: String) -> Bool { text.trimmingCharacters(in: CharacterSet(charactersIn: "\"”“’»«)] ")).last.map { ".!?…:。！？".contains($0) } ?? true }
    private static func key(_ text: String) -> String { text.lowercased().filter { $0.isLetter || $0.isNumber } }
}
