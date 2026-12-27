import CoreText
import SwiftUI

struct EmojiGroup: Identifiable {
    let id: String, symbol: String, title: String, all: [String]
}

/// All emojis, and the ones you used last. The iPhone keyboard has the same list and rules, so changes belong in both.
@MainActor final class Emojis: ObservableObject {
    /// The ones used last, as they're shown. They only change places while nobody looks, or a second tap would hit another one.
    @Published private(set) var shown: [String] = []
    /// The skin tone chosen last for an emoji, 1 to 5.
    @Published private(set) var tones: [String: Int]
    private(set) var recent: [String]
    private let store: UserDefaults
    static let limit = 40
    /// Until there are enough of your own.
    static let usual = ["😂", "❤️", "👍", "🙏", "😊", "🎉", "😍", "🔥", "😅", "🤔", "👏", "🥳", "😘", "😭", "✅", "🙈", "😉", "👌", "💪", "☀️", "🚀", "☕", "🌹", "😎", "🤩", "🙌", "💡", "👀"]

    init(store: UserDefaults = .standard) {
        self.store = store
        recent = store.stringArray(forKey: "recentEmojis") ?? []
        tones = store.dictionary(forKey: "emojiTones") as? [String: Int] ?? [:]
        settle()
    }
    func use(_ emoji: String) {
        recent = [emoji] + recent.filter { $0 != emoji }.prefix(Self.limit - 1)
        store.set(recent, forKey: "recentEmojis")
    }
    func settle() {
        let new = recent + Self.usual.filter { u in !recent.contains { Self.base($0) == Self.base(u) } }
        if new != shown { shown = new }
    }

    // MARK: Skin tones

    static let tones = ["🏻", "🏼", "🏽", "🏾", "🏿"]
    private static let zwj: Unicode.Scalar = "\u{200D}", look: Unicode.Scalar = "\u{FE0F}", hands: Unicode.Scalar = "🤝"
    private static func bare(_ emoji: String) -> String {
        String(String.UnicodeScalarView(emoji.unicodeScalars.filter { $0 != look && !$0.properties.isEmojiModifier }))
    }
    private static let toned = Dictionary(words(EmojiList.toned).map { (bare($0), $0) }, uniquingKeysWith: { a, _ in a })
    /// Without its skin tone. The same for all others.
    static func base(_ emoji: String) -> String { toned[bare(emoji)] ?? emoji }
    /// The yellow one and the five tones. Empty for all that have none.
    static func choices(_ emoji: String) -> [String] {
        guard let base = toned[bare(emoji)] else { return [] }
        return (0...5).map { tint(base, $0) }
    }
    private static func tint(_ base: String, _ tone: Int) -> String {
        guard tones.indices.contains(tone - 1), let colour = tones[tone - 1].unicodeScalars.first else { return base }
        let isJoined = base.unicodeScalars.contains(zwj)
        var out = String.UnicodeScalarView(), justTinted = false
        for s in base.unicodeScalars {
            if justTinted, s == look { justTinted = false; continue }  // the tone takes its place
            out.append(s); justTinted = s.properties.isEmojiModifierBase && !(isJoined && s == hands)
            if justTinted { out.append(colour) }
        }
        return String(out)
    }
    /// With the skin tone you chose for it last.
    func inYourTone(_ base: String) -> String { tones[base].map { Self.tint(base, $0) } ?? base }
    func choose(_ tone: Int, for emoji: String) {
        tones[Self.base(emoji)] = tone == 0 ? nil : tone
        store.set(tones, forKey: "emojiTones")
    }

    // MARK: The list

    private static func words(_ text: String) -> [String] { text.split(whereSeparator: \.isWhitespace).map(String.init) }
    /// What this Mac can draw. Older systems don't know the newest ones.
    static let groups: [EmojiGroup] = [
        ("smileys", "face.smiling", String(localized: "Smileys & people"), EmojiList.smileys), ("animals", "pawprint", String(localized: "Animals & nature"), EmojiList.animals),
        ("food", "fork.knife", String(localized: "Food & drink"), EmojiList.food), ("activity", "soccerball", String(localized: "Activity"), EmojiList.activity),
        ("travel", "car", String(localized: "Travel & places"), EmojiList.travel), ("objects", "lightbulb", String(localized: "Objects"), EmojiList.objects),
        ("symbols", "heart", String(localized: "Symbols"), EmojiList.symbols), ("flags", "flag", String(localized: "Flags"), EmojiList.flags),
    ].map { EmojiGroup(id: $0.0, symbol: $0.1, title: $0.2, all: words($0.3).filter(canDraw)) }

    private static let font = CTFontCreateWithName("AppleColorEmoji" as CFString, 12, nil)
    /// One single picture. An unknown one is a box, or falls apart into several.
    static func canDraw(_ emoji: String) -> Bool {
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: emoji, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font]))
        guard let runs = CTLineGetGlyphRuns(line) as? [CTRun], runs.count == 1, CTRunGetGlyphCount(runs[0]) == 1 else { return false }
        var glyph = CGGlyph(); CTRunGetGlyphs(runs[0], CFRange(location: 0, length: 1), &glyph)
        let used = (CTRunGetAttributes(runs[0]) as NSDictionary)[kCTFontAttributeName as String] as! CTFont
        return glyph != 0 && (CTFontCopyPostScriptName(used) as String).contains("AppleColorEmoji")
    }
}
