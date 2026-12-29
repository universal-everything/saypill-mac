import SwiftUI

/// Finds dictations that contain all the words, in any order, in capital or small letters, with or without accents. Also in what was said before a translation, and in one that was made later.
struct HistorySearch {
    let words: [String]
    init(_ text: String) { words = text.split(whereSeparator: \.isWhitespace).map(String.init) }
    var isEmpty: Bool { words.isEmpty }

    private static let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]
    private func has(_ word: String, _ text: String?) -> Bool { text?.range(of: word, options: Self.options) != nil }
    func finds(_ entry: HistoryEntry) -> Bool { words.allSatisfy { has($0, entry.text) || has($0, entry.original) || has($0, entry.later?.text) } }
    /// How many of the words are in this text.
    func count(in text: String) -> Int { words.filter { has($0, text) }.count }
    /// The found words get a yellow background.
    func marked(_ text: String) -> AttributedString {
        var all = AttributedString(text)
        for word in words {
            var from = text.startIndex
            while let one = text.range(of: word, options: Self.options, range: from..<text.endIndex), !one.isEmpty {
                if let place = Range(one, in: all) { all[place].backgroundColor = .yellow.opacity(0.4) }
                from = one.upperBound
            }
        }
        return all
    }
}

struct SearchField: View {
    @Binding var text: String
    let prompt: LocalizedStringResource
    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
            TextField(text: $text, prompt: Text(prompt)) { Text(prompt) }.labelsHidden().textFieldStyle(.plain).onExitCommand { text = "" }
            if !text.isEmpty { Button { text = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }.buttonStyle(.plain).accessibilityLabel("Clear") }
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.primary.opacity(0.06)))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(.primary.opacity(0.12)))
    }
}
