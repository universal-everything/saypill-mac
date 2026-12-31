import SwiftUI

/// Every emoji you can say, with its names in the language of the app. They come from the list SayPill listens for, so they always work.
struct EmojisView: View {
    @ObservedObject var settings: Settings
    private let guide = SpokenEmoji.guide(Bundle.main.preferredLocalizations.first ?? "en")
    private let comma = ["ja": "、", "zh": "、", "ar": "، ", "fa": "، "][Translation.base(Bundle.main.preferredLocalizations.first ?? "en")] ?? ", "
    var body: some View {
        Form {
            Section {
                Toggle(isOn: $settings.writesEmojis) {
                    Text("Emojis by voice")
                    Text("Say “heart emoji” and SayPill writes ❤️. At the end of a sentence, just “heart” is enough.")
                }
            }
            Section {
                EmojiKeyRow(trigger: settings.trigger)
                KeyRow(keys: "Tap `⇥ Tab`, `←` or `→`", does: "Chooses one")
                if settings.trigger.opensWithTab {
                    KeyRow(keys: "Let go of `\(settings.trigger.label)`", does: "Writes it")
                    KeyRow(keys: "Press `↩ Return`", does: "Writes it right away if you have let go already. If you wait, it’s written by itself")
                } else { KeyRow(keys: "Press `↩ Return`", does: "Writes it") }
                KeyRow(keys: "Press `Esc`", does: "Closes the bar. Typing does too")
                if settings.trigger.opensWithTab { KeyRow(keys: "Tap `\(settings.trigger.label)` three times", does: "Opens the bar too") }
            } header: { Text("Emojis by keyboard") } footer: {
                Text("You can also click them. All others are behind the three dots. While you dictate, the keyboard button below the pill opens the bar.").multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading).font(.callout).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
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
                    Text(verbatim: (comma == "، " ? "\u{200F}" : "") + one.names.joined(separator: comma)).fixedSize(horizontal: false, vertical: true)
                }.accessibilityElement(children: .combine)
            }
        }.padding(.vertical, 4).opacity(settings.writesEmojis ? 1 : 0.4)
    }
}

/// How to open the bar with emojis.
struct EmojiKeyRow: View {
    let trigger: TriggerKey
    var body: some View {
        if trigger.opensWithTab { KeyRow(keys: "Hold `\(trigger.label)`, tap `⇥ Tab`", does: "Shows the emojis you used last") } else { KeyRow(keys: "Tap `\(trigger.label)` three times", does: "Shows the emojis you used last") }
    }
}

extension SpokenEmoji {
    private static let laughs = ["es": "jajaja", "el": "χαχα", "ru": "хаха", "uk": "хаха", "bg": "хаха", "ar": "هاها", "ja": "ははは", "zh": "哈哈", "ko": "ㅋㅋㅋ", "th": "ฮ่าฮ่าฮ่า", "hi": "हाहा", "id": "wkwk", "fa": "هاها", "sr": "хаха"]
    struct Entry { let emoji: String, names: [String] }
    /// `short`: their name is enough. `long`: they need the word "emoji", because their names are ordinary answers. The two shortest names each.
    static func guide(_ language: String) -> (short: [Entry], long: [Entry]) {
        let code = names[Translation.base(language)] == nil ? "en" : Translation.base(language), known = Dictionary(grouping: entries(code), by: \.emoji), english = Dictionary(grouping: entries("en"), by: \.emoji)
        // Serbian names come in both alphabets.
        let latin = Locale.Language(identifier: language).script == .latin && code == "sr"
        func isWritten(_ name: String) -> Bool { code != "sr" || name.unicodeScalars.contains { 0x400...0x4FF ~= $0.value } != latin }
        var short: [Entry] = [], long: [Entry] = []
        for emoji in all {
            guard let names = (known[emoji] ?? english[emoji])?.filter({ !$0.isMisheard && isWritten($0.name) }) else { continue }
            func shown(_ list: [String]) -> [String] { list.sorted { $0.count < $1.count }.prefix(2).enumerated().map { $0 == 0 ? $1.prefix(1).uppercased(with: code == "tr" ? Locale(identifier: "tr") : nil) + $1.dropFirst() : $1 } }
            let laugh = emoji == "😂" ? (latin ? nil : laughs[code]) ?? "haha" : emoji == "🤣" ? "LOL" : nil
            let alone = [laugh].compactMap { $0 } + names.filter { $0.isClear || $0.isAlone || !needsWord.contains(emoji) }.map(\.name)
            if alone.isEmpty { long.append(Entry(emoji: emoji, names: shown(names.map(\.name)))) } else { short.append(Entry(emoji: emoji, names: shown(alone))) }
        }
        return (short, long)
    }
}
