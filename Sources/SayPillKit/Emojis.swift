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

    /// What people send most, the first ones first. A hundred emojis are half of all that are sent, so these stand before the other 1800.
    /// From emojitracker.com (387 million emojis on many platforms, January 2027), with Unicode's count for messages on top. Without arrows, signs of advertisements, flags and what belongs to one season.
    static let popular = words("""
        😂 ❤️ 😭 🤣 👍 🙏 😘 🥰 😍 😊 ✨ 🔥 🫶 🥹 👀 💀
        ✅ 😅 🎉 😉 🤔 ⭐ 😁 🥺 😎 🤩 💪 🥳 🫡 ☺️ 🤍 💙
        ☀️ 🚀 ❌ 🫠 😔 👋 🎁 😏 🤭 💔 💚 💡 😈 🩷 👏 🙌
        🤝 🫂 🖤 💕 💖 👑 💜 🌹 ⚡ 😋 🫣 😄 😆 🥲 😱 🙄
        🤯 💯 ☕ 🙂 😳 🤗 🤫 😇 🎂 🎶 💰 🌸 😢 🤷 🙈 👌
        """).filter(canDraw)
    /// Those that aren't already in sight above them.
    static func popular(without seen: some Sequence<String>) -> [String] { let seen = Set(seen.map(base)); return popular.filter { !seen.contains(base($0)) } }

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
    /// On dark, macOS fills “face.smiling” and draws “face.smiling.inverse” as an outline. This window is always dark, the iPhone has the other one.
    static let groups: [EmojiGroup] = [
        ("smileys", "face.smiling", String(localized: "Smileys & people"), EmojiList.smileys), ("animals", "pawprint.fill", String(localized: "Animals & nature"), EmojiList.animals),
        ("food", "fork.knife", String(localized: "Food & drink"), EmojiList.food), ("activity", "sparkles", String(localized: "Activity"), stars + EmojiList.activity),
        ("travel", "airplane", String(localized: "Travel & places"), EmojiList.travel), ("objects", "lightbulb.fill", String(localized: "Objects"), EmojiList.objects),
        ("symbols", "heart.fill", String(localized: "Symbols"), EmojiList.symbols), ("flags", "flag.fill", String(localized: "Flags"), EmojiList.flags),
    ].map { group in EmojiGroup(id: group.0, symbol: group.1, title: group.2, all: unique(words(group.3)).filter { canDraw($0) && (group.0 == "activity" || !words(stars).contains($0)) }) }
    /// They come first where the sparkles are. Unicode has them with the weather.
    private static let stars = "✨ ⭐ 🌟 💫 🌠 "
    private static func unique(_ all: [String]) -> [String] { var seen: Set<String> = []; return all.filter { seen.insert($0).inserted } }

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
