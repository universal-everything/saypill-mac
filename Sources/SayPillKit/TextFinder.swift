import CoreGraphics

/// Finds text again that was seen before, after its lines were wrapped anew or got another size. Only letters and digits count, and a few may be read wrongly.
struct TextFinder {
    struct Match: Equatable { var line: Int, text: Range<Int>, from: Int, wrong = 0 }
    let lines: [ScreenLine]
    private let letters: [[UInt32]], places: [[Int]]

    init(_ lines: [ScreenLine]) {
        let lines = ReadingPath.whole(lines), all = lines.map { Self.letters($0.text) }
        self.lines = lines; letters = all.map(\.0); places = all.map(\.1)
    }
    static func letters(_ text: String) -> ([UInt32], [Int]) {
        var letters: [UInt32] = [], places: [Int] = []
        for (i, c) in text.enumerated() where c.isLetter || c.isNumber { letters.append(c.lowercased().unicodeScalars.first!.value); places.append(i) }
        return (letters, places)
    }
    /// Where the parts of this text stand now, in its order. The rows of a table often differ only in their numbers, so another digit counts more than another letter.
    func find(_ text: [UInt32]) -> [Match] {
        func isDigit(_ c: UInt32) -> Bool { (48...57).contains(c) }
        var found: [Match] = [], short: [Match] = []
        for (n, line) in letters.enumerated() where !line.isEmpty && !text.isEmpty {
            var best: Match?
            for shift in (1 - line.count)..<text.count {  // where in the text the line begins
                let a = max(shift, 0), b = min(shift + line.count, text.count), length = b - a
                guard length > (best?.text.count ?? 0), length >= 8 || length == line.count || length == text.count else { continue }
                var wrong = 0
                for i in a..<b where text[i] != line[i - shift] { wrong += isDigit(text[i]) && isDigit(line[i - shift]) ? 4 : 1; if wrong * 8 > length { break } }
                if wrong * 8 <= length { best = Match(line: n, text: a..<b, from: a - shift, wrong: wrong) }
            }
            if let best { if best.text.count < 8 { short.append(best) } else { found.append(best) } }
        }
        var all: [Match] = []
        for match in found.sorted(by: { ($1.text.count, $0.wrong) < ($0.text.count, $1.wrong) }) where !all.contains(where: { $0.text.overlaps(match.text) }) { all.append(match) }
        // Little words can stand anywhere.
        for match in short where !all.contains(where: { $0.text.overlaps(match.text) }) && short.filter({ $0.text.overlaps(match.text) }).count == 1 { all.append(match) }
        return all.sorted { $0.text.lowerBound < $1.text.lowerBound }
    }
    /// The same letters at their new places. Empty if most of them can't be seen.
    func spots(for old: [Spot], exactly: Bool = false) -> [Spot] {
        let text = old.flatMap(\.text), matches = find(text)
        // The text itself may be covered, and the same words can stand somewhere else.
        if exactly, text.count < 16 || matches.contains(where: { $0.wrong * 25 > $0.text.count }) { return [] }
        guard matches.reduce(0, { $0 + $1.text.count }) * 2 >= text.count, !text.isEmpty else { return [] }
        let time = old.flatMap { spot in spot.text.map { _ in spot.letters / Double(spot.text.count) } }
        var said = 0
        return matches.enumerated().map { n, match in
            let line = lines[match.line], edges = line.letterEdges, places = places[match.line], last = match.from + match.text.count - 1
            let end = n == matches.count - 1 ? text.count : match.text.upperBound  // what wasn't found takes its time too
            defer { said = end }
            return Spot(from: edges[places[match.from]], to: edges[places[last] + 1], top: line.box.minY, bottom: line.box.maxY, letters: time[said..<end].reduce(0, +), text: Array(text[said..<end]))
        }
    }
    /// The text of a line that comes after this many of its letters.
    func rest(of match: Match) -> (from: Int, text: String) {
        let next = match.from + match.text.count, places = places[match.line], text = lines[match.line].text
        guard next < places.count else { return (text.count, "") }
        return (places[next], String(text.dropFirst(places[next])))
    }
}
