import Foundation
import Testing
@testable import SayPillKit

struct SpokenEmojiTests {
    /// As the speech models write it.
    @Test(arguments: [
        ("Ich freue mich auf dich. Herz.", "Ich freue mich auf dich. ❤️"), ("Ich freue mich auf dich, Herz.", "Ich freue mich auf dich ❤️"), ("Haha, das ist ja lustig, lol.", "😂 Das ist ja lustig 🤣"), ("Bis morgen, ausgestreckte Zunge.", "Bis morgen 😛"),
        ("Bis morgen ausgestreckte Zunge.", "Bis morgen 😛"), ("Das hast du super gemacht. Sparkles, Stern, Doppelherz.", "Das hast du super gemacht. ✨⭐💕"), ("Das hast du super gemacht, Sparkles, Stern, Doppelherz.", "Das hast du super gemacht ✨⭐💕"),
        ("Schick mir ein Herz-Emoji und ein Daumen hoch-Emoji.", "Schick mir ein ❤️ und ein 👍."), ("Schick mir ein Herz-Emoji und ein Daumen hoch Emoji.", "Schick mir ein ❤️ und ein 👍."), ("Bis morgen, Herz-Emoji.", "Bis morgen ❤️"), ("Schade, trauriger Smiley.", "Schade 😢"), ("Emoji Rakete", "🚀"), ("Herz", "❤️"), ("Herz, Herz, Herz.", "❤️❤️❤️"),
        ("Smiley mit Sonnenbrille", "😎"), ("Super! Daumen hoch!", "Super! 👍"), ("Guten Morgen. Sonnen-Emoji. Wie geht es dir?", "Guten Morgen. ☀️ Wie geht es dir?"),
        ("See you tomorrow, Red Heart, Sparkles.", "See you tomorrow ❤️✨"), ("Haha, that is so funny, L-O-L.", "😂 That is so funny 🤣"), ("Great job, thumbs up.", "Great job 👍"), ("Send me a heart emoji and a fire emoji.", "Send me a ❤️ and a 🔥."), ("That is so funny lol", "That is so funny 🤣"), ("hahaha", "😂")])
    func inGermanAndEnglish(_ said: String, _ written: String) { #expect(SpokenEmoji.apply(to: said, languages: ["de"]) == written, "\(said)") }

    /// The same words in normal sentences. Nothing may happen to them.
    @Test(arguments: ["Mein Herz tut weh.", "Der Stern leuchtet hell.", "Ich habe Feuer gemacht.", "Kaffee.", "Bier!", "Was willst du trinken? Kaffee.", "Wir brauchen Eier, Milch, Feuer.", "Meine Zunge brennt, aber es geht.", "Sie hat Sonne im Herzen.", "Herz?", "Das sind coole Emojis.", "Die Rakete startet morgen, sagt er.", "Ich bin traurig.", "Hallo Rose, wie geht es dir?",
                      "Jaja, ich komme.", "My heart hurts.", "The star of the show.", "Fire the engines, please.", "He gave me a hug.", "I am happy.", "These are cool emojis.", "Which emoji is best?", "Start emoji support", "The house is on fire, call them.", "", "Hallo."])
    func normalSentences(_ said: String) { #expect(SpokenEmoji.apply(to: said, languages: ["de"]) == said, "\(said)") }

    /// Every name in every language, by itself and with the word "emoji".
    @Test func everyName() {
        let word = ["ja": "の絵文字", "ko": " 이모지", "zh": "表情", "ru": "-эмодзи", "uk": "-емодзі", "bg": " емоджи", "el": " emoji", "ar": " إيموجي"]
        for code in SpokenEmoji.names.keys.sorted() {
            #expect(Set(SpokenEmoji.entries(code).map(\.emoji)).isSubset(of: Set(SpokenEmoji.all)), "\(code)")
            for (emoji, name, isClear, _) in SpokenEmoji.entries(code) {
                #expect(SpokenEmoji.apply(to: name + (word[code] ?? " emoji"), languages: [code]) == emoji, "\(code): \(name) with the word")
                if isClear { let text = SpokenEmoji.apply(to: "Xyz \(name) xyz", languages: [code]); #expect(text.contains(emoji), "\(code): \(name) is clear") }
            }
        }
        #expect(Set(SpokenEmoji.names.keys) == Set(SpokenLanguage.allCases.map(\.rawValue)).subtracting(["auto"]) && SpokenEmoji.all.count == Set(SpokenEmoji.all).count)
    }
    @Test func heartsEverywhere() {
        for code in SpokenEmoji.names.keys.sorted() {
            let heart = SpokenEmoji.entries(code).first { $0.emoji == "❤️" }!.name, asian = ["ja", "zh"].contains(code)
            #expect(SpokenEmoji.apply(to: asian ? "又見。\(heart)。" : "Xyz abc, \(heart).", languages: [code]) == (asian ? "又見。❤️" : "Xyz abc ❤️"), "\(code)")
            #expect(SpokenEmoji.apply(to: "Abc \(heart) abc xyz.", languages: [code]) == "Abc \(heart) abc xyz." || asian, "\(code)")
        }
        #expect(SpokenEmoji.apply(to: "哈哈，太好笑了。", languages: ["zh"]) == "😂太好笑了。" && SpokenEmoji.apply(to: "ありがとう、ハート。", languages: ["ja"]) == "ありがとう❤️" && SpokenEmoji.apply(to: "ハートの絵文字を送って。", languages: ["ja"]) == "❤️を送って。")
        #expect(SpokenEmoji.apply(to: "Te quiero, emoji de corazón.", languages: ["es"]) == "Te quiero ❤️" && SpokenEmoji.apply(to: "Kocham cię, emoji serca.", languages: ["pl"]) == "Kocham cię ❤️" && SpokenEmoji.apply(to: "Un emoji triste.", languages: ["fr"]) == "Un 😢." && SpokenEmoji.apply(to: "À demain, émoji cœur.", languages: ["fr"]) == "À demain ❤️")
    }
    /// Arabic has its own comma and question mark.
    @Test(arguments: [("أراك غدًا، إيموجي قلب.", "أراك غدًا ❤️"), ("أراك غدًا، قلب.", "أراك غدًا ❤️"), ("أراك غدًا! إيموجي قلب.", "أراك غدًا! ❤️"), ("شكراً، قلب.", "شكراً ❤️"), ("شكراً، قلب، نار.", "شكراً ❤️🔥"), ("كيف حالك؟ قلب.", "كيف حالك؟ ❤️"), ("قلب، أراك غدًا.", "قلب، أراك غدًا."),
                      ("نحتاج بيض، حليب، نار.", "نحتاج بيض، حليب، نار."), ("قلبي يؤلمني، قلب مكسور جدًا.", "قلبي يؤلمني، قلب مكسور جدًا."), ("هل هذا قلب؟", "هل هذا قلب؟")])
    func inArabic(_ said: String, _ written: String) { #expect(SpokenEmoji.apply(to: said, languages: ["ar"]) == written, "\(said)") }
    /// What the speech model really writes when someone says "إيموجي قلب".
    @Test(arguments: [("أراك غدا إيموجي قلب", "أراك غدا ❤️"), ("أراك غدا، أي موجي قلب.", "أراك غدا ❤️"), ("أراك غدا. إي موجي قلب.", "أراك غدا. ❤️"), ("شكرا جزيلا ايموجي قلب", "شكرا جزيلا ❤️"), ("أراك غدا أي موج قلب", "أراك غدا ❤️"), ("كيف حالك؟ إيموج ابتسامة.", "كيف حالك؟ 😊"),
                      ("كيف حالك إيموجي ابتسامة؟", "كيف حالك 😊؟"), ("أرسل لي إيموجينار", "أرسل لي 🔥"), ("أحسنت، إيموجي ابهام الأعلى.", "أحسنت 👍"), ("أحسنت إيموجي إبهام لأعلى", "أحسنت 👍"),
                      ("البحر يموج نار", "البحر يموج نار"), ("هل ترى أي موجة في البحر؟", "هل ترى أي موجة في البحر؟"), ("أحب الإيموجيات", "أحب الإيموجيات"), ("أراك غدا قلب", "أراك غدا قلب")])
    func asHeardInArabic(_ said: String, _ written: String) { #expect(SpokenEmoji.apply(to: said, languages: ["ar"]) == written, "\(said)") }
    /// People say "smiley face" and expect one.
    @Test(arguments: ["Smiley face.": "😊", "Smiley Face": "😊", "Smiley.": "😊", "Hello, smiley.": "Hello 😊", "See you tomorrow smiley face.": "See you tomorrow 😊", "See you tomorrow, smiley face.": "See you tomorrow 😊", "Smiley emoji.": "😊", "Smiley face emoji.": "😊", "Sad smiley face.": "😢",
                      "Happy face.": "😀", "I missed it. Sad face.": "I missed it. 😢", "Winking face.": "😉", "Laughing face.": "😂", "Party emoji.": "🥳", "Cool emoji.": "😎", "Angry face.": "😡",
                      "Bis morgen, Smiley.": "Bis morgen 😊", "Trauriges Gesicht.": "😢", "Lachendes Gesicht.": "😂", "Bis morgen, zwinkerndes Gesicht.": "Bis morgen 😉", "Lachender Smiley.": "😂", "Party-Emoji.": "🥳"])
    func faces(_ said: String, _ written: String) { #expect(SpokenEmoji.apply(to: said, languages: ["de"]) == written) }
    @Test(arguments: ["She had a sad face.", "I like smileys.", "Ich mag den Smiley auf dem Bild.", "What a party.", "That's cool.", "Cool.", "Party.", "Er macht ein trauriges Gesicht.", "The party is at eight, and it's cool."])
    func facesInSentences(_ said: String) { #expect(SpokenEmoji.apply(to: said, languages: ["de"]) == said) }
    /// The page with all emojis promises only what works.
    @Test func thePageTellsTheTruth() {
        for code in SpokenEmoji.names.keys.sorted() {
            let guide = SpokenEmoji.guide(code)
            #expect(guide.short.count + guide.long.count == SpokenEmoji.all.count, "\(code)")
            for one in guide.short { for name in one.names { #expect(SpokenEmoji.apply(to: "Abc def. " + name + ".", languages: [code]) == "Abc def. " + one.emoji, "\(code) \(name)") } }
            for one in guide.long { for name in one.names {
                #expect([name + " emoji", "emoji " + name].contains { SpokenEmoji.apply(to: $0, languages: [code]) == one.emoji }, "\(code) \(name) emoji")
            } }
        }
        #expect(SpokenEmoji.guide("mk").short.first?.names.first == SpokenEmoji.guide("en").short.first?.names.first)
    }
    @Test func theirOwnWordsWin() { #expect(SpokenEmoji.apply(to: "Bis morgen, Stern.", languages: ["de"], keep: ["Stern"]) == "Bis morgen, Stern.") }
    @Test func isFast() {
        let long = String(repeating: "Ich komme morgen etwas später, weil mein Zug ausfällt. ", count: 200); _ = SpokenEmoji.apply(to: long, languages: ["de", "fr"])
        let start = Date(); for _ in 0..<5 { _ = SpokenEmoji.apply(to: long, languages: ["de", "fr"]) }
        #expect(Date().timeIntervalSince(start) < 2.5, "\(Date().timeIntervalSince(start) / 5) s for 1,800 words")
    }

    @Test(arguments: [("5 plus 3 ist 8, und 12 minus 4 ist auch 8.", "5 + 3 ist 8, und 12 - 4 ist auch 8."), ("Fünf plus drei gleich 8", "5 + 3 = 8"), ("two plus two", "2 + 2"), ("1 plus 2 plus 3", "1 + 2 + 3"), ("Es sind minus 5 Grad.", "Es sind -5 Grad."), ("It is minus 10 degrees.", "It is -10 degrees."), ("5 más 3", "5 + 3"), ("Ich lerne C plus plus.", "Ich lerne C++."), ("1.000 minus 2,5", "1.000 - 2,5")])
    func signs(_ said: String, _ written: String) { #expect(Signs.apply(to: said) == written) }
    @Test(arguments: ["Das ist ein Plus für uns.", "Plus, I think it is good.", "Son las 10 menos 5.", "Google Plus", "Der Umsatz ist minus 5 Prozent.", "Plus 3 Freunde", "Das kostet 49 plus Versand.", "Minus mal minus gibt plus."])
    func onlyNextToNumbers(_ said: String) { #expect(Signs.apply(to: said) == said) }

    /// What the settings tell people to say has to work, in every language.
    @Test func theSettingsTellTheTruth() throws {
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Languages")
        for one in try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) where one.pathExtension == "lproj" {
            let texts = NSDictionary(contentsOf: one.appendingPathComponent("Localizable.strings")) as! [String: String], code = one.deletingPathExtension().lastPathComponent
            let marks = try! NSRegularExpression(pattern: "[\\u201E\\u201C\\u201D\\u00AB\\u00BB\\u2018\\u300C][\\s\\u00A0]?([^\\u201E\\u201C\\u201D\\u00AB\\u00BB\\u2018\\u2019\\u300C\\u300D]+?)[\\s\\u00A0]?[\\u201C\\u201D\\u00AB\\u00BB\\u2019\\u300D]")
            func quoted(_ key: String) -> [String] { let t = texts[key]!; return marks.matches(in: t, range: NSRange(t.startIndex..., in: t)).map { String(t[Range($0.range(at: 1), in: t)!]) } }
            let first = quoted("Say “in Spanish” first"), hearts = quoted("Say “heart emoji”, or just “heart” at the end of a sentence.")
            #expect(first.count == 1 && ["es", "en"].contains(SpokenCommand.find(in: first[0] + ", abc def", available: Set(SpokenCommand.targets))?.target), "\(code): \(first)")
            #expect(hearts.count == 2 && hearts.allSatisfy { SpokenEmoji.apply(to: "Abc def. " + $0 + ".", languages: [code]) == "Abc def. ❤️" }, "\(code): \(hearts)")
        }
    }
}
