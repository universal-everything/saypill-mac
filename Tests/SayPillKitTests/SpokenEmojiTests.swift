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
    /// Two words don't tell their language, but the speech model knew it.
    @MainActor @Test func inTheLanguageThatWasHeard() {
        let c = DictationController(settings: Settings(store: UserDefaults(suiteName: "saypill-heard-\(UUID())")!, folder: FileManager.default.temporaryDirectory.appendingPathComponent("saypill-heard-\(UUID())")))
        for code in SpokenEmoji.names.keys.sorted() {
            c.settings.spoken = [.en, SpokenLanguage(rawValue: code)!]; let names = SpokenEmoji.entries(code)
            for (emoji, name) in [(names[0].emoji, names[0].name), ("❤️", names.first { $0.emoji == "❤️" }!.name)] { let text = c.withEmojis("\(name) emoji.", .auto, found: code); #expect(text == emoji, "\(code): \(name) → \(text)") }
        }
        c.settings.spoken = [.en, .de, .tr]; #expect(c.withEmojis("See you tomorrow, heart emoji.", .auto, found: "tr") == "See you tomorrow ❤️", "a clear text wins")
        #expect(c.withEmojis("Öfkeli emoji.", .auto, found: nil) == "😡", "nobody knew, but it is one of their languages")
    }
    @Test(arguments: SpokenEmoji.names.keys.sorted()) func everyName(_ code: String) {
        let word = ["ja": "の絵文字", "ko": " 이모지", "zh": "表情", "ru": "-эмодзи", "uk": "-емодзі", "bg": " емоджи", "el": " emoji", "ar": " إيموجي"]
        #expect(Set(SpokenEmoji.entries(code).map(\.emoji)).isSubset(of: Set(SpokenEmoji.all)), "\(code)")
        for (emoji, name, isClear, _, _) in SpokenEmoji.entries(code) {
            #expect(SpokenEmoji.apply(to: name + (word[code] ?? " emoji"), languages: [code]) == emoji, "\(code): \(name) with the word")
            if isClear { let text = SpokenEmoji.apply(to: "Xyz \(name) xyz", languages: [code]); #expect(text.contains(emoji), "\(code): \(name) is clear") }
        }
    }
    @Test func theLists() {
        #expect(SpokenEmoji.all.count == 156 && SpokenEmoji.needsWord.isSubset(of: Set(SpokenEmoji.all)) && SpokenEmoji.onlyBefore.isSubset(of: SpokenEmoji.needsWord))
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
    /// As TinyASR writes them, and the same words in normal sentences.
    @Test(arguments: [("tr", "Yarın görüşürüz, kalkemojisi.", "Yarın görüşürüz ❤️"), ("tr", "Yarın görüşürüz, kırmızı kalp.", "Yarın görüşürüz ❤️"), ("tr", "Harika oldu, alkış.", "Harika oldu 👏"), ("tr", "KIRMIZI KALP emojisi", "❤️"), ("tr", "Kalbim ağrıyor, kalk artık.", "Kalbim ağrıyor, kalk artık."),
                      ("hi", "कल मिलते हैं. दिल इमोजी.", "कल मिलते हैं. ❤️"), ("hi", "कल मिलते हैं। लाल दिल।", "कल मिलते हैं। ❤️"), ("hi", "बहुत बढ़िया दिलवाला इमोजी", "बहुत बढ़िया ❤️"), ("hi", "मुझे दिल का इमोजी भेजो.", "मुझे ❤️ भेजो."), ("hi", "\u{92B}\u{93C}ोन इमोजी", "📱"), ("hi", "\u{95E}ोन इमोजी", "📱"), ("hi", "फोन इमोजी", "📱"), ("hi", "मेरा दिल दुखता है.", "मेरा दिल दुखता है."), ("hi", "हाँ हाँ, हाहाकार मच गया.", "हाँ हाँ, हाहाकार मच गया."), ("hi", "हाहाहा, यह मज़ेदार है.", "😂 यह मज़ेदार है."),
                      ("id", "Sampai jumpa besok, emoji hati.", "Sampai jumpa besok ❤️"), ("id", "Bagus sekali, tepuk tangan.", "Bagus sekali 👏"), ("id", "Lucu sekali, wkwkwk.", "Lucu sekali 😂"), ("id", "Hati hati.", "Hati hati."), ("id", "Sampai besok, hati-hati.", "Sampai besok, hati-hati."), ("id", "Saya sakit hati.", "Saya sakit hati."), ("id", "Hati-hati di jalan.", "Hati-hati di jalan."), ("id", "Hati saya sakit.", "Hati saya sakit."),
                      ("nb", "Vi ses i morgen, hjerte-emoji.", "Vi ses i morgen ❤️"), ("nb", "Vi ses i morgen, rødt hjerte.", "Vi ses i morgen ❤️"), ("nb", "Hjertet mitt gjør vondt.", "Hjertet mitt gjør vondt."),
                      ("fa", "فردا می‌بینمت، ایموجی قلب.", "فردا می‌بینمت ❤️"), ("fa", "فردا می‌بینمت، قلب قرمز.", "فردا می‌بینمت ❤️"), ("fa", "ایموجی رنگین کمان", "🌈"), ("fa", "ایموجی رنگین\u{200C}کمان", "🌈"), ("fa", "قلبم درد می‌کند.", "قلبم درد می‌کند."),
                      ("sr", "Видимо се сутра, емоџи срце.", "Видимо се сутра ❤️"), ("sr", "Vidimo se sutra, crveno srce.", "Vidimo se sutra ❤️"), ("sr", "Srce me boli. Моје емоције су јаке.", "Srce me boli. Моје емоције су јаке."),
                      ("th", "แล้วเจอกันพรุ่งนี้ อีโมจิหัวใจ", "แล้วเจอกันพรุ่งนี้ ❤️"), ("th", "แล้วเจอกันพรุ่งนี้ หัวใจสีแดง", "แล้วเจอกันพรุ่งนี้ ❤️"), ("th", "เยี่ยมมาก ยกนิ้วโป้ง", "เยี่ยมมาก 👍"), ("th", "ตลกมาก ฮ่า ฮ่า ฮ่า", "ตลกมาก 😂"), ("th", "ฉันซื้อไฟฉายกับรถไฟของเล่น", "ฉันซื้อไฟฉายกับรถไฟของเล่น"), ("th", "ฉันซื้อ ไฟฉาย", "ฉันซื้อ ไฟฉาย"), ("th", "หัวใจของฉันเจ็บ", "หัวใจของฉันเจ็บ"), ("th", "อีโมจิหมาป่า", "อีโมจิหมาป่า")])
    func inTheLanguagesOfTinyASR(_ code: String, _ said: String, _ written: String) { let new = SpokenEmoji.apply(to: said, languages: [code]); #expect(new == written, "\(code): \(new)") }
    /// The page shows Serbian names in the alphabet of the device, and Turkish has its own capital İ.
    @Test func thePageInTheRightLetters() {
        func names(_ code: String) -> [String] { let g = SpokenEmoji.guide(code); return (g.short + g.long).flatMap(\.names) }
        func isCyrillic(_ s: String) -> Bool { s.unicodeScalars.contains { 0x400...0x4FF ~= $0.value } }
        #expect(names("sr").filter { !isCyrillic($0) } == ["LOL"] && !names("sr-Latn").contains(where: isCyrillic) && names("tr").allSatisfy { !$0.hasPrefix("I") || $0.hasPrefix("Iş") || $0.hasPrefix("Is") })
    }
    /// People say "smiley face" and expect one.
    @Test(arguments: ["Smiley face.": "😊", "Smiley Face": "😊", "Smiley.": "😊", "Hello, smiley.": "Hello 😊", "See you tomorrow smiley face.": "See you tomorrow 😊", "See you tomorrow, smiley face.": "See you tomorrow 😊", "Smiley emoji.": "😊", "Smiley face emoji.": "😊", "Sad smiley face.": "😢",
                      "Happy face.": "😀", "I missed it. Sad face.": "I missed it. 😢", "Winking face.": "😉", "Laughing face.": "😂", "Party emoji.": "🥳", "Cool emoji.": "😎", "Angry face.": "😡",
                      "Bis morgen, Smiley.": "Bis morgen 😊", "Trauriges Gesicht.": "😢", "Lachendes Gesicht.": "😂", "Bis morgen, zwinkerndes Gesicht.": "Bis morgen 😉", "Lachender Smiley.": "😂", "Party-Emoji.": "🥳"])
    func faces(_ said: String, _ written: String) { #expect(SpokenEmoji.apply(to: said, languages: ["de"]) == written) }
    @Test(arguments: ["She had a sad face.", "I like smileys.", "Ich mag den Smiley auf dem Bild.", "What a party.", "That's cool.", "Cool.", "Party.", "Er macht ein trauriges Gesicht.", "The party is at eight, and it's cool."])
    func facesInSentences(_ said: String) { #expect(SpokenEmoji.apply(to: said, languages: ["de"]) == said) }
    /// The robot, the wine glass and the others that came later.
    @Test(arguments: ["Robot emoji.": "🤖", "I love my new robot emoji.": "I love my new 🤖.", "See you tonight, wine glass.": "See you tonight 🍷", "See you tonight. Wine glass emoji.": "See you tonight. 🍷", "Wine emoji.": "🍷", "Cheers emoji.": "🥂", "Thank you, blue heart.": "Thank you 💙", "Thank you, blue heart emoji.": "Thank you 💙", "Send me a white heart emoji.": "Send me a 🤍.",
                      "Thank you, heart hands.": "Thank you 🫶", "Wow, exploding head.": "Wow 🤯", "Merry Christmas, Christmas tree emoji.": "Merry Christmas 🎄", "Check your email emoji.": "Check your 📧.", "Heart on fire.": "❤️‍🔥", "Good job, robot emoji, rocket emoji.": "Good job 🤖🚀", "Skull emoji": "💀", "Melting face.": "🫠",
                      "Bis heute Abend, Weinglas.": "Bis heute Abend 🍷", "Bis heute Abend, Weinglas-Emoji.": "Bis heute Abend 🍷", "Roboter-Emoji.": "🤖", "Emoji Roboter": "🤖", "Danke, blaues Herz.": "Danke 💙", "Danke, Herzhände.": "Danke 🫶", "Verliebter Smiley.": "🥰", "Sekt-Emoji.": "🥂", "Schick mir ein Weihnachtsbaum-Emoji.": "Schick mir ein 🎄."])
    func theNewOnes(_ said: String, _ written: String) { #expect(SpokenEmoji.apply(to: said, languages: ["de"]) == written, "\(said)") }
    /// Everyday words, and things that are called after emojis.
    @Test(arguments: ["My robot cleans the house.", "Robot.", "Wine.", "Red wine.", "A glass of wine, please.", "What do you want to drink? Wine.", "Cheers.", "Call me.", "Peace.", "Money.", "Baby.", "I am in love.", "It is hot.", "Send me the emoji link.", "There is an emoji bug.", "Open the emoji calendar.", "She gave a nervous laugh and left.", "He has a blue heart on his shirt.", "We need tools, wine, money.",
                      "Roboter.", "Wein.", "Prost!", "Schick mir den Emoji-Link.", "Der Emoji-Kalender ist schön.", "Mein Kopf explodiert gleich.", "Ruf mich an.", "Ich brauche ein Weinglas für heute Abend.", "Das Haus hat ein rotes Dach.", "Mir ist kalt.", "Das Baby schläft, und das Handy ist aus."])
    func theNewOnesInSentences(_ said: String) { #expect(SpokenEmoji.apply(to: said, languages: ["de"]) == said, "\(said)") }
    /// Speech models join words, and often write something else for the word "emoji".
    @Test(arguments: ["See you tomorrow, wineglass emoji.": "See you tomorrow 🍷", "See you tomorrow, Blueheart emoji.": "See you tomorrow 💙", "See you tomorrow, Music Notes MOG.": "See you tomorrow 🎶", "See you tomorrow, NerdMOG.": "See you tomorrow 🤓", "See you tomorrow. Cheers, emoji.": "See you tomorrow. 🥂", "See you tomorrow, hard hands emoji.": "See you tomorrow 🫶",
                      "Bis morgen, Raupe Emoje.": "Bis morgen 🐛", "Bis morgen, Totenkopf-Emolier.": "Bis morgen 💀", "Bis morgen, blaues Herz Emollier.": "Bis morgen 💙", "Bis morgen, Finger nach rechts, Emoji.": "Bis morgen 👉",
                      "Hard hands.": "Hard hands.", "The MOG team is here.": "The MOG team is here.", "I like the sun, emoji are fun.": "I like the sun, emoji are fun.", "She works for robot MOG.": "She works for robot MOG."])
    func asHeard(_ said: String, _ written: String) { #expect(SpokenEmoji.apply(to: said, languages: ["de"]) == written, "\(said)") }
    /// The page with all emojis promises only what works.
    @Test(arguments: SpokenEmoji.names.keys.sorted()) func thePageTellsTheTruth(_ code: String) {
        do {
            let guide = SpokenEmoji.guide(code)
            #expect(guide.short.count + guide.long.count == SpokenEmoji.all.count, "\(code)")
            for one in guide.short { for name in one.names { #expect(SpokenEmoji.apply(to: "Abc def. " + name + ".", languages: [code]) == "Abc def. " + one.emoji, "\(code) \(name)") } }
            for one in guide.long { for name in one.names {
                #expect([name + " emoji", "emoji " + name].contains { SpokenEmoji.apply(to: $0, languages: [code]) == one.emoji }, "\(code) \(name) emoji")
            } }
        }
        #expect(SpokenEmoji.guide("mk").short.first?.names.first == SpokenEmoji.guide("en").short.first?.names.first)
    }
    /// German joins the word to the name, speech models misspell it, and people also say it after names that don't need it.
    @Test(arguments: [("de", "Bis morgen, Herzemoji.", "Bis morgen ❤️"), ("de", "Ich liebe dich Herzemoji bis später", "Ich liebe dich ❤️ bis später"), ("de", "Ich schicke dir ein Herzemoje.", "Ich schicke dir ein ❤️."), ("de", "Guten Morgen Sonnenemochi", "Guten Morgen ☀️"),
                      ("de", "Danke dir, Kuss Emotji.", "Danke dir 😘"), ("de", "Oh nein, lach Emoji.", "Oh nein 😂"), ("de", "Heulemoji", "😭"), ("de", "Haha Emoji.", "😂"), ("de", "Haha, Emoji.", "😂"), ("de", "Haha Emoji Herz Emoji.", "😂❤️"), ("de", "LOL-Emoji", "🤣"),
                      ("en", "See you, heartemoji.", "See you ❤️"), ("en", "haha emoji", "😂"), ("en", "lolemoji", "🤣"), ("ja", "ははは絵文字。", "😂"), ("ko", "ㅋㅋㅋ이모지。", "😂"), ("zh", "哈哈表情。", "😂"),
                      ("de", "Haha, Emoji finde ich gut.", "😂 Emoji finde ich gut."), ("de", "Mein Lieblingsemoji ist neu.", "Mein Lieblingsemoji ist neu."), ("de", "Ich esse Mochi.", "Ich esse Mochi."), ("de", "Das Erz ist schwer.", "Das Erz ist schwer."), ("de", "Ich muss lachen.", "Ich muss lachen."), ("de", "Herz Emojis", "Herz Emojis")])
    func theWordAfterAnyName(_ code: String, _ said: String, _ written: String) { #expect(SpokenEmoji.apply(to: said, languages: [code]) == written) }
    /// Every name of every language, with the word after it, apart and joined. All in one text: one by one takes half a minute.
    @Test(arguments: SpokenEmoji.names.keys.sorted()) func everyNameTakesTheWord(_ code: String) {
        let words = ["ja": ["絵文字"], "zh": ["表情"], "ko": ["이모지"]][code] ?? [" Emoji", "emoji", "-Emoji"], names = SpokenEmoji.entries(code).filter { !$0.isMisheard }
        for word in words {
            let said = names.map { "Xyz \($0.name)\(word) xyz." }, written = SpokenEmoji.apply(to: said.joined(separator: "\n"), languages: [code]).components(separatedBy: "\n")
            #expect(written.count == names.count)
            for (one, line) in zip(names, written) { #expect(line == "Xyz \(one.emoji) xyz.", "\(code): \(one.name)\(word)") }
        }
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
            let first = quoted("Say “in Spanish” first"), hearts = quoted("Say “heart emoji” and SayPill writes ❤️. At the end of a sentence, just “heart” is enough.")
            #expect(first.count == 1 && ["es", "en"].contains(SpokenCommand.find(in: first[0] + ", abc def", available: Set(SpokenCommand.targets))?.target), "\(code): \(first)")
            #expect(hearts.count == 2 && hearts.allSatisfy { SpokenEmoji.apply(to: "Abc def. " + $0 + ".", languages: [code]) == "Abc def. ❤️" }, "\(code): \(hearts)")
        }
    }
}
