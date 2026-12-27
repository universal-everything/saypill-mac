import Foundation

/// The words around the cursor, so that a dictation fits into the sentence. Only a few, and nobody keeps them.
public struct Around: Codable, Equatable, Sendable {
    public var before: String, selected: String, after: String
    public init(before: String, selected: String = "", after: String = "") { self.before = Self.clean(before); self.selected = Self.clean(selected); self.after = Self.clean(after) }
    static let mostBefore = 200, mostAfter = 100

    /// `length`: of the whole text, if the app tells. `read`: a part of it, nil if the app doesn't give it.
    /// Nil if the app doesn't tell what is before the cursor. Then nothing is known about the sentence.
    public static func read(selection: NSRange, length: Int?, read: (NSRange) -> String?) -> Around? {
        guard selection.location != NSNotFound, selection.location >= 0, selection.length >= 0 else { return nil }
        let start = max(0, selection.location - mostBefore), end = NSMaxRange(selection)
        var before = ""
        if selection.location > 0 {
            guard let text = read(NSRange(location: start, length: selection.location - start)), !text.isEmpty else { return nil }
            before = text
        }
        // Of a long selection, the end is enough: it tells whether there was a full stop.
        let part = min(selection.length, mostBefore), selected = part > 0 ? read(NSRange(location: end - part, length: part)) ?? "" : ""
        // Some apps give nothing at all if the range goes beyond the end, and don't tell where that is.
        var after = "", most = length.map { $0 >= end ? min(mostAfter, $0 - end) : mostAfter } ?? mostAfter
        while most > 0 {
            if let text = read(NSRange(location: end, length: most)) { after = (text as NSString).length > most ? (text as NSString).substring(to: most) : text; break }
            most /= 2
        }
        return Around(before: before, selected: selected, after: after)
    }
    /// Web editors put invisible characters next to the cursor.
    private static func clean(_ text: String) -> String { String(String.UnicodeScalarView(text.unicodeScalars.filter { ![0x200B, 0x2060, 0xFEFF].contains($0.value) })) }
}
