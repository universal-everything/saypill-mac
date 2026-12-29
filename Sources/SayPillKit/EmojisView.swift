import SwiftUI

/// Every emoji you can say, with its names in the language of the app. They come from the list SayPill listens for, so they always work.
struct EmojisView: View {
    @ObservedObject var settings: Settings
    private let guide = SpokenEmoji.guide(Bundle.main.preferredLocalizations.first ?? "en")
    private let comma = ["ja": "、", "zh": "、", "ar": "، "][Translation.base(Bundle.main.preferredLocalizations.first ?? "en")] ?? ", "
    var body: some View {
        Form {
            Section {
                Toggle(isOn: $settings.writesEmojis) {
                    Text("Emojis by voice")
                    Text("Say “heart emoji” and SayPill writes ❤️. At the end of a sentence, just “heart” is enough.")
                }
            }
            Section("The name is enough") { list(guide.short) }
            Section { list(guide.long) } header: { Text("Say “emoji” as well") } footer: {
                Text("English names always work too.").font(.callout).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
            }
        }.formStyle(.grouped)
    }
    private func list(_ entries: [SpokenEmoji.Entry]) -> some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 16, alignment: .topLeading), GridItem(.flexible(), alignment: .topLeading)], alignment: .leading, spacing: 10) {
            ForEach(entries, id: \.emoji) { one in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(verbatim: one.emoji).font(.system(size: 20)).frame(width: 28).accessibilityHidden(true)
                    Text(verbatim: one.names.joined(separator: comma)).fixedSize(horizontal: false, vertical: true)
                }.accessibilityElement(children: .combine)
            }
        }.padding(.vertical, 4).opacity(settings.writesEmojis ? 1 : 0.4)
    }
}

extension SpokenEmoji {
    private static let laughs = ["es": "jajaja", "el": "χαχα", "ru": "хаха", "uk": "хаха", "bg": "хаха", "ar": "هاها", "ja": "ははは", "zh": "哈哈", "ko": "ㅋㅋㅋ"]
    struct Entry { let emoji: String, names: [String] }
    /// `short`: their name is enough. `long`: they need the word "emoji", because their names are ordinary answers. The two shortest names each.
    static func guide(_ language: String) -> (short: [Entry], long: [Entry]) {
        let code = names[Translation.base(language)] == nil ? "en" : Translation.base(language), known = Dictionary(grouping: entries(code), by: \.emoji), english = Dictionary(grouping: entries("en"), by: \.emoji)
        var short: [Entry] = [], long: [Entry] = []
        for emoji in all {
            guard let names = (known[emoji] ?? english[emoji])?.filter({ !$0.isMisheard }) else { continue }
            func shown(_ list: [String]) -> [String] { list.sorted { $0.count < $1.count }.prefix(2).enumerated().map { $0 == 0 ? $1.prefix(1).uppercased() + $1.dropFirst() : $1 } }
            let laugh = emoji == "😂" ? laughs[code] ?? "haha" : emoji == "🤣" ? "LOL" : nil
            let alone = [laugh].compactMap { $0 } + names.filter { $0.isClear || $0.isAlone || !needsWord.contains(emoji) }.map(\.name)
            if alone.isEmpty { long.append(Entry(emoji: emoji, names: shown(names.map(\.name)))) } else { short.append(Entry(emoji: emoji, names: shown(alone))) }
        }
        return (short, long)
    }
}
