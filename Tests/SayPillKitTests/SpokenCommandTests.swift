import Foundation
import Testing
@testable import SayPillKit

struct SpokenCommandTests {
    static let all = Set(SpokenCommand.targets)
    private func find(_ text: String, isBeginning: Bool = false) -> SpokenCommand? { SpokenCommand.find(in: text, available: Self.all, isBeginning: isBeginning) }

    /// As the speech models write it.
    @Test(arguments: [
        ("In Englisch, ich komme morgen etwas später.", "en", "Ich komme morgen etwas später."), ("In Englisch ich komme morgen etwas später.", "en", "Ich komme morgen etwas später."),
        ("Übersetze ins Spanische. Wir treffen uns um acht.", "es", "Wir treffen uns um acht."), ("Übersetze in Deutsch wir treffen uns um acht.", "de", "Wir treffen uns um acht."),
        ("Auf Französisch? Kannst du mir bitte die Rechnung schicken?", "fr", "Kannst du mir bitte die Rechnung schicken?"), ("In Spanisch kannst du mir helfen?", "es", "Kannst du mir helfen?"),
        ("Bitte übersetze das ins Italienische: Wir sind gleich da.", "it", "Wir sind gleich da."), ("Ins Englische übersetzen. Danke für alles.", "en", "Danke für alles."), ("Übersetze in die englische Sprache: Guten Morgen", "en", "Guten Morgen"),
        ("In Spanish, I will be a bit late tomorrow.", "es", "I will be a bit late tomorrow."), ("In German I will be a bit late tomorrow.", "de", "I will be a bit late tomorrow."), ("in Italian. Can you help me?", "it", "Can you help me?"),
        ("Translate this into German can you send me the invoice please?", "de", "Can you send me the invoice please?"), ("Please translate to Japanese: see you soon", "ja", "See you soon")])
    func atTheStart(_ text: String, _ target: String, _ rest: String) { let c = find(text); #expect(c?.target == target && c?.rest == rest, "\(text)") }

    /// People also just talk about languages, or give orders to someone else. Their words must stay as they are.
    @Test(arguments: ["In Englisch bin ich schlecht.", "In Englisch heißt das anders.", "Auf Deutsch, sagt man das anders.", "In Deutschland ist es kalt.", "In Spanien, da ist es warm.", "Übersetze das ins Englische.", "Übersetze das bitte ins Englische. Danke!",
                      "Übersetze ins Englische und schick es Marie.", "Kannst du das ins Englische übersetzen?", "Ich lerne auf Spanisch, weil es Spaß macht.", "In German we say Schmetterling.", "In German, we say Schmetterling.", "In Spanish the word is mariposa.",
                      "Translate this to French.", "Translate this to French. Thanks!", "Translate to French and send it to Anna.", "In English", "Deutsch, Mathe und Bio.", "In Italy, it is warm.", "In Englisch.", "Haha", ""])
    func onlyTalkingAboutIt(_ text: String) { #expect(find(text) == nil, "\(text)") }

    /// "Übersetzt", "means" or "is called" can also belong to what someone wants to say.
    @Test(arguments: ["In Spanisch. Der Brief wird morgen übersetzt, dann schicke ich ihn dir.", "In Spanisch, unser neues Buch wird gerade übersetzt.", "In Spanisch: Das heißt, wir kommen morgen etwas später.", "Auf Englisch: Mein Bruder heißt Peter und wohnt in Berlin.", "In Englisch, ich wollte dir nur sagen, was das für mich bedeutet.", "Auf Englisch, ich gebe dir mein Wort, dass wir morgen kommen.", "In Spanish: That means we will be late tomorrow.", "In Spanish, I wanted to tell you how much this means to me.", "In German, I will send you the translation tomorrow.", "In German. My brother is called Peter.", "In French, can you send me the translation by Friday?", "En inglés, quería decirte lo que significa para mí.", "En anglais, je voulais te dire ce que ça signifie pour moi.", "In inglese, volevo dirti quanto significa per me.", "Em inglês, queria te dizer o que isso significa para mim.", "In het Engels, ik wilde je zeggen wat dit voor mij betekent.", "På engelska, jag ville säga hur mycket det betyder för mig.", "По-английски, я хотел сказать, что это значит для меня.", "英語で。明日は少し遅れるという連絡がありました。", "用英语：我想告诉你这是什么意思。"])
    func wordsAboutLanguagesInTheText(_ text: String) { #expect(find(text) != nil, "\(text)") }
    @Test(arguments: ["In Spanisch heißt das anders, glaube ich.", "In Spanisch, heißt das anders.", "In Spanisch, Schmetterling heißt mariposa.", "In Spanish, this is called mariposa.", "In Italian, the expression means something else.", "In German, verbs come at the end.", "In German, translated literally, it is a butterfly.", "En anglais, on dit butterfly.", "En inglés, se dice butterfly.", "In Englisch, das Wort gibt es nicht.", "英語で、これはbutterflyと言います。"])
    func stillOnlyTalkingAboutIt(_ text: String) { #expect(find(text) == nil, "\(text)") }

    /// A pause counts like a comma.
    @Test func wordsAboutLanguagesAfterAPause() {
        #expect(SpokenCommand.find(in: "In Spanisch der Brief wird morgen übersetzt.", available: Self.all, alone: "es") != nil)
        #expect(SpokenCommand.find(in: "In Spanisch heißt das anders, glaube ich.", available: Self.all, alone: "es") == nil)
    }

    /// Speech models often write what follows the order as a quotation, and sometimes only half of it.
    @Test(arguments: [
        ("In Englisch: „Also ich komme morgen, okay?“", "Also ich komme morgen, okay?"), ("In Englisch: „Also ich komme morgen, okay?", "Also ich komme morgen, okay?"), ("In Englisch: Also ich komme morgen, okay?“", "Also ich komme morgen, okay?"),
        ("In Englisch, \"ich komme morgen.\"", "Ich komme morgen."), ("In Englisch: „Ich komme morgen“.", "Ich komme morgen."), ("In Englisch: „Ich komme morgen.“.", "Ich komme morgen."), ("In Englisch „Ich komme morgen.“", "Ich komme morgen."),
        ("In Englisch „Ich komme morgen", "Ich komme morgen"), ("In Englisch: »Ich komme morgen.«", "Ich komme morgen."), ("In Englisch: ‚Ich komme morgen.‘", "Ich komme morgen."), ("In Englisch: 'Ich komme morgen.'", "Ich komme morgen."),
        ("„In Englisch: Ich komme morgen.“", "Ich komme morgen."), ("„In Englisch“: „Ich komme morgen.“", "Ich komme morgen."), ("\"In Englisch,\" ich komme morgen.", "Ich komme morgen."),
        ("In Englisch: „Ich komme morgen.“ Und ich bringe Brot mit.", "Ich komme morgen. Und ich bringe Brot mit."), ("In Englisch: „Ich komme morgen. Und du?“", "Ich komme morgen. Und du?"),
        ("Übersetze ins Englische: „Ich komme morgen.“", "Ich komme morgen."), ("En anglais : « Tu viens demain ? »", "Tu viens demain ?"), ("En inglés: “¿Vienes mañana?”", "¿Vienes mañana?"), ("英語で、「明日行きます。」", "明日行きます。"), ("英語で「明日行きます」", "明日行きます"),
        // These belong to what the user said.
        ("In Englisch: „Hamlet“ ist ein gutes Stück.", "„Hamlet“ ist ein gutes Stück."), ("In Englisch: Ich habe „Hamlet“ gelesen.", "Ich habe „Hamlet“ gelesen."), ("In Englisch: Ich lese gerade „Hamlet“.", "Ich lese gerade „Hamlet“."),
        ("In Englisch: „Ich habe „Hamlet“ gelesen.“", "Ich habe „Hamlet“ gelesen."), ("In Englisch: „Ich habe „Hamlet“ gelesen.", "Ich habe „Hamlet“ gelesen."), ("In Englisch: „Ich lese gerade „Hamlet““", "Ich lese gerade „Hamlet“"),
        ("In Englisch: „Kommst du?“, hat er gefragt.", "„Kommst du?“, hat er gefragt."), ("In Englisch: Mein Bildschirm hat 27\"", "Mein Bildschirm hat 27\""), ("In Englisch: 's ist schon spät.", "'s ist schon spät."), ("In Englisch: Das sind Lukas’", "Das sind Lukas’")])
    func withoutQuotationMarks(_ text: String, _ rest: String) { let c = find(text); #expect(c?.target == "en" && c?.rest == rest, "\(text): \(c?.rest ?? "no order")") }
    /// Arabic has its own comma and question mark.
    @Test(arguments: [("بالإنجليزية: «أراك غدًا»،", "أراك غدًا،"), ("بالإنجليزية، كيف حالك؟", "كيف حالك؟"), ("بالإنجليزية، كيف حالك؟ كلمة جميلة.", "كيف حالك؟ كلمة جميلة.")])
    func inArabic(_ text: String, _ rest: String) { let c = find(text); #expect(c?.target == "en" && c?.rest == rest, "\(text): \(c?.rest ?? "no order")") }
    @Test func quotationMarksDontMakeAnOrder() {
        for text in ["In Englisch „Haus“ heißt das.", "„In Englisch“ ist kein Satz.", "„Ich komme morgen.“", "In Englisch: „“", "In Englisch: \"", "\"", "„", "''"] { #expect(find(text) == nil, "\(text)") }
        #expect(find("In Englisch: „", isBeginning: true)?.target == "en" && find("In Englisch: „Also ich", isBeginning: true)?.target == "en" && find("„In Englisch", isBeginning: true)?.target == "en")
    }

    @Test func whileStillTalking() {
        #expect(find("In Englisch.", isBeginning: true)?.target == "en" && find("In Englisch", isBeginning: true)?.target == "en" && find("Translate to French", isBeginning: true)?.target == "fr")
        #expect(find("In Englisch bin ich", isBeginning: true) == nil && find("Ich komme", isBeginning: true) == nil)
        #expect(SpokenCommand.find(in: "Auf Finnisch, ich komme.", available: ["en", "de"]) == nil, "the Mac can't translate into it")
    }

    /// "In English, …" and "Translate into Spanish: …" in every language SayPill understands.
    static let everywhere: [(String, String, String)] = [
        ("en", "In English", "Translate into Spanish"), ("de", "Auf Englisch", "Übersetze ins Spanische"), ("fr", "En anglais", "Traduis en espagnol"), ("es", "En inglés", "Traduce al español"), ("it", "In inglese", "Traduci in spagnolo"), ("pt", "Em inglês", "Traduz para espanhol"),
        ("pt", "Em inglês", "Traduza para o espanhol"), ("nl", "In het Engels", "Vertaal naar het Spaans"), ("pl", "Po angielsku", "Przetłumacz na hiszpański"), ("el", "Στα αγγλικά", "Μετάφρασε στα ισπανικά"), ("ar", "بالإنجليزية", "ترجم إلى الإسبانية"), ("ar", "باللغة الإنجليزية", "ترجم هذا إلى الإسبانية"),
        ("ja", "英語で", "スペイン語に翻訳して"), ("zh", "用英语", "翻译成西班牙语"), ("zh", "用英文", "請翻譯成西班牙文"), ("vi", "Bằng tiếng Anh", "Dịch sang tiếng Tây Ban Nha"), ("ko", "영어로", "스페인어로 번역해 줘"), ("bg", "На английски", "Преведи на испански"), ("hr", "Na engleskom", "Prevedi na španjolski"),
        ("cs", "Anglicky", "Přelož do španělštiny"), ("cs", "V angličtině", "Přelož to do španělštiny"), ("da", "På engelsk", "Oversæt til spansk"), ("et", "Inglise keeles", "Tõlgi hispaania keelde"), ("fi", "Englanniksi", "Käännä espanjaksi"), ("hu", "Angolul", "Fordítsd spanyolra"), ("hu", "Angolul", "Fordítsd le spanyolra"),
        ("lv", "Angliski", "Tulko spāņu valodā"), ("lv", "Angļu valodā", "Iztulko spāniski"), ("lt", "Angliškai", "Išversk į ispanų kalbą"), ("lt", "Anglų kalba", "Išversk ispaniškai"), ("mt", "Bl-Ingliż", "Ittraduċi għall-Ispanjol"), ("ro", "În engleză", "Tradu în spaniolă"), ("ro", "În limba engleză", "Traduceți în spaniolă"),
        ("ru", "По-английски", "Переведи на испанский"), ("ru", "На английском", "Переведите на испанский язык"), ("sk", "Po anglicky", "Prelož do španielčiny"), ("sk", "V angličtine", "Prelož do španielčiny"), ("sl", "V angleščini", "Prevedi v španščino"), ("sl", "Po angleško", "Prevedi v španščino"), ("sv", "På engelska", "Översätt till spanska"),
        ("tr", "İngilizce olarak", "İspanyolcaya çevir"), ("tr", "İngilizce'ye", "Bunu İspanyolca'ya çevir"), ("hi", "अंग्रेज़ी में", "स्पेनिश में अनुवाद करो"), ("hi", "इंग्लिश में", "इसे स्पेनिश में ट्रांसलेट करो"), ("id", "Dalam bahasa Inggris", "Terjemahkan ke bahasa Spanyol"), ("nb", "På engelsk", "Oversett til spansk"),
        ("fa", "به انگلیسی", "به اسپانیایی ترجمه کن"), ("fa", "به زبان انگلیسی", "این را به اسپانیایی ترجمه کنید"), ("sr", "На енглеском", "Преведи на шпански"), ("sr", "Na engleskom jeziku", "Prevedi na španski"), ("th", "เป็นภาษาอังกฤษ", "แปลเป็นภาษาสเปน"), ("th", "เป็นภาษาอังกฤษ", "ช่วยแปลประโยคนี้เป็นภาษาสเปน"),
        ("uk", "Англійською", "Переклади іспанською"), ("uk", "Англійською мовою", "Переклади на іспанську")]
    @Test(arguments: everywhere) func inEveryLanguage(_ code: String, _ short: String, _ order: String) {
        let comma = ["ja", "zh"].contains(code) ? "、" : ["ar", "fa"].contains(code) ? "، " : code == "th" ? " " : ", "
        for (said, target) in [(short, "en"), (order, "es")] {
            #expect(find(said + comma + "Xyz abc def")?.target == target && find(said + ": xyz abc def")?.rest == "Xyz abc def", "\(code): \(said)")
            #expect(find(said) == nil && find(said, isBeginning: true)?.target == target, "\(code): \(said)")
        }
        #expect(Set(Self.everywhere.map(\.0)) == Set(SpokenLanguage.allCases.map(\.rawValue)).subtracting(["auto"]) && Set(SpokenCommand.grammars.map(\.code)) == Set(Self.everywhere.map(\.0)))
    }

    /// Speech models leave out the comma, so the pause in the sound counts.
    @Test func thePauseTells() async {
        func sound(_ parts: [(Double, Bool)], noise: Float = 0) -> [Float] { parts.flatMap { seconds, isLoud in (0..<Int(seconds * 16_000)).map { (isLoud ? 0.3 * sin(Float($0) * 0.08) : 0) + noise * sin(Float($0) * 1.7) } } }
        let paused = sound([(0.3, false), (0.9, true), (0.3, false), (2, true)])
        for noise in [Float(0), 0.02] { let found = SpokenCommand.pauses(in: sound([(0.3, false), (0.9, true), (0.3, false), (2, true)], noise: noise)); #expect(found.count == 1 && abs(found[0] - 21_600) < 800, "\(noise): \(found)") }
        for other in [[], sound([(3, false)]), sound([(3, true)]), sound([(0.9, true), (0.08, false), (2, true)]), sound([(0.1, true), (0.3, false), (2, true)]), sound([(4, true), (0.4, false), (1, true)])] { #expect(SpokenCommand.pauses(in: other).isEmpty) }
        let text = "Auf Ungarisch mein Bruder bringt später die Schlüssel mit.", asked = Asked()
        func alone(_ text: String, _ sound: [Float], _ answers: [String?]) async -> String? { asked.count = 0; return await SpokenCommand.alone(in: text, sound, available: Self.all) { _ in asked.count += 1; return answers[min(asked.count, answers.count) - 1] } }
        #expect(await alone(text, paused, ["Auf Ungarisch."]) == "hu"); #expect(asked.count == 1)
        #expect(await alone(text, paused, ["Aufung, Garage", "Mein Bruder bringt später die"]) == "hu", "the short order was misheard, but the sentence begins after the pause")
        #expect(await alone(text, paused, ["Auf Ungarisch mein", "Bruder bringt später die"]) == nil, "the pause was somewhere else")
        #expect(await alone(text, paused, [nil]) == nil)
        for (text, sound) in [(text, [Float]()), ("Auf Ungarisch, mein Bruder kommt.", paused), ("Mein Bruder kommt morgen.", paused), ("In German, we say Schmetterling.", paused), ("In German we say Schmetterling.", paused)] { #expect(await alone(text, sound, ["Auf Ungarisch."]) == nil); #expect(asked.count == 0, "\(text): nobody had to listen") }
    }
    private final class Asked: @unchecked Sendable { var count = 0 }
    @Test func aPauseInsteadOfAComma() {
        func find(_ text: String, _ alone: String?) -> SpokenCommand? { SpokenCommand.find(in: text, available: Self.all, alone: alone) }
        for (text, target, rest) in [("In German the meeting starts at eight.", "de", "The meeting starts at eight."), ("Auf Ungarisch mein Bruder kommt später.", "hu", "Mein Bruder kommt später."), ("Angolul a megbeszélés holnap kezdődik.", "en", "A megbeszélés holnap kezdődik."), ("På tjeckiska mötet börjar klockan åtta.", "cs", "Mötet börjar klockan åtta.")] {
            #expect(find(text, target)?.rest == rest && find(text, nil) == nil && find(text, "fr") == nil, "\(text)")
        }
        #expect(find("In German we say Schmetterling.", "de") == nil)
    }
    /// Slovak and Slovenian are easily mixed up.
    @Test(arguments: [("V slovenščini, xyz abc", "sl"), ("V slovaščini, xyz abc", "sk"), ("Po slovensky, xyz abc", "sk"), ("Po slovinsky, xyz abc", "sl"), ("Slovensky, xyz abc", "sk"), ("Slovinsky, xyz abc", "sl"), ("Na slovačkom, xyz abc", "sk"), ("Na slovenskom, xyz abc", "sl"), ("Auf Slowakisch, xyz abc", "sk"), ("Auf Slowenisch, xyz abc", "sl"),
                      ("Po czesku, xyz abc", "cs"), ("Česky, xyz abc", "cs"), ("Řecky, xyz abc", "el"), ("Po grécky, xyz abc", "el"), ("По-гречески, xyz abc", "el"), ("Magyarul, xyz abc", "hu"), ("Görögül, xyz abc", "el"), ("Kreikaksi, xyz abc", "el"), ("Viroksi, xyz abc", "et"), ("Latviski, xyz abc", "lv"), ("Lietuviškai, xyz abc", "lt"), ("Čehiski, xyz abc", "cs"), ("Türkçe olarak, xyz abc", "tr"), ("Macarca olarak, xyz abc", "hu"), ("În greacă, xyz abc", "el"), ("Румунською, xyz abc", "ro")])
    func moreLanguages(_ text: String, _ target: String) { #expect(SpokenCommand.find(in: text, available: Self.all)?.target == target, "\(text)") }

    /// The names macOS uses, in languages where they stand unchanged after "in". None may be taken for another language.
    @Test func everyName() {
        let frames = ["en": "In %, xyz abc", "de": "Auf %, xyz abc", "fr": "En %, xyz abc", "es": "En %, xyz abc", "it": "In %, xyz abc", "pt": "Em %, xyz abc", "nl": "In het %, xyz abc", "el": "Στα %, xyz abc", "ja": "%で、xyz abc", "ko": "%로, xyz abc", "vi": "Bằng %, xyz abc",
                      "da": "På %, xyz abc", "sv": "På %, xyz abc", "ro": "În %, xyz abc", "zh": "用%，xyz abc", "ru": "На %, xyz abc", "bg": "На %, xyz abc", "hr": "Na %, xyz abc", "pl": "Na %, xyz abc", "sl": "V %, xyz abc", "cs": "V %, xyz abc", "sk": "V %, xyz abc", "et": "% keeles, xyz abc", "lv": "% valodā, xyz abc", "lt": "% kalba, xyz abc", "ar": "ب%، xyz abc", "mt": "Bil-%, xyz abc",
                      "tr": "% olarak, xyz abc", "hi": "% में, xyz abc", "id": "Dalam bahasa %, xyz abc", "nb": "På %, xyz abc", "fa": "به %، xyz abc", "sr": "На %, xyz abc", "sr-Latn": "Na %, xyz abc", "th": "เป็นภาษา% xyz abc"]  // Ukrainian names only appear with an ending
        for (code, frame) in frames { for target in SpokenCommand.targets where target != "nb" {
            let name = Locale(identifier: code).localizedString(forLanguageCode: target)!.replacingOccurrences(of: "ภาษา", with: "")
            #expect(find(frame.replacingOccurrences(of: "%", with: name))?.target == target, "\(code): \(name)")
        } }
    }
    /// Speech models often leave out the comma.
    @Test(arguments: ["英語で明日は少し遅れます。", "영어로 내일 조금 늦을 거예요.", "Englanniksi tulen huomenna vähän myöhemmin.", "Na engleskom sutra dolazim malo kasnije.", "Po angielsku jutro przyjdę trochę później.", "V angleščini jutri pridem malo pozneje.", "Англійською завтра я прийду трохи пізніше.", "Bằng tiếng Anh ngày mai tôi sẽ đến muộn một chút", "На английски утре ще дойда малко по-късно.", "En anglais demain j’arriverai plus tard.", "用英语我明天会晚一点到。"])
    func withoutAComma(_ text: String) { #expect(find(text)?.target == "en", "\(text)") }
    @Test(arguments: ["Po angielsku mówię słabo.", "英語で話すのは難しい。", "En inglés hablo muy mal.", "En anglais on dit butterfly.", "По-английски я говорю плохо.", "Po angielsku ja mówię słabo.", "In German I can speak a little.", "Em inglês eu falo pouco.", "영어로 말하기는 어려워요.", "På engelska heter det butterfly."])
    func onlyTalkingAboutItElsewhere(_ text: String) { #expect(find(text) == nil, "\(text)") }
    /// As TinyASR writes them, and sentences that only talk about a language.
    @Test(arguments: [("Bunu İspanyolca'ya çevir, saat sekizde buluşuyoruz.", "es", "Saat sekizde buluşuyoruz."), ("İngilizce olarak, ismin ne?", "en", "İsmin ne?"), ("अंग्रेज़ी में मैं कल थोड़ी देर से आऊँगा.", "en", "मैं कल थोड़ी देर से आऊँगा."), ("इसी स्पेनिश में अनुवाद करो हम 8 बजे मिलते हैं.", "es", "हम 8 बजे मिलते हैं."),
                      ("Dalam bahasa Inggris saya akan datang besok.", "en", "Saya akan datang besok."), ("På engelsk jeg kommer litt senere.", "en", "Jeg kommer litt senere."), ("به انگلیسی، فردا دیرتر می‌آیم.", "en", "فردا دیرتر می‌آیم."), ("На енглеском сутра долазим касније.", "en", "Сутра долазим касније."), ("แปลกเป็นภาษาสเปน เราเจอกันตอนแปดโมง", "es", "เราเจอกันตอนแปดโมง")])
    func inTheLanguagesOfTinyASR(_ text: String, _ target: String, _ rest: String) { let c = find(text); #expect(c?.target == target && c?.rest == rest, "\(text): \(c?.rest ?? "no order")") }
    @Test(arguments: ["İngilizce, matematik ve tarih.", "İngilizce konuşuyorum.", "अंग्रेज़ी में मैं कम बोलता हूँ.", "अंग्रेज़ी में इसे क्या कहते हैं?", "Dalam bahasa Inggris saya kurang bisa berbicara.", "Dalam bahasa Inggris, artinya kupu-kupu.", "Ke Jepang, saya mau pergi.", "På engelsk heter det sommerfugl.", "به انگلیسی، یعنی پروانه.", "به آلمان، فردا می‌روم.", "На енглеском, каже се лептир.", "เป็นภาษาอังกฤษ เรียกว่าผีเสื้อ", "ภาษาอังกฤษ ยากมาก"])
    func onlyTalkingAboutItInTheLanguagesOfTinyASR(_ text: String) { let c = find(text); #expect(c == nil, "\(text): \(c?.target ?? "")") }
    @Test func isFast() {
        let long = String(repeating: "Ich komme morgen etwas später, weil mein Zug ausfällt. ", count: 200); _ = find(long)
        let start = Date(); for _ in 0..<50 { _ = find(long) }
        #expect(Date().timeIntervalSince(start) < 1.5)
    }

    @MainActor @Test func inADictation() async throws {
        let name = "saypill-said-\(UUID())", store = UserDefaults(suiteName: name)!, folder = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        defer { store.removePersistentDomain(forName: name); try? FileManager.default.removeItem(at: folder) }
        struct Fake: Translator { func targets() async -> Set<String> { ["de", "es", "en", "zh"] }; func state(from: String, to: String) async -> LanguageState { to == "es" ? .missing : .ready }
            func translate(_ text: String, from: String, to: String) async throws -> String { "\(from)>\(to): \(text)" } }
        let settings = Settings(store: store, folder: folder); settings.formatting = false
        let c = DictationController(settings: settings); c.languages = Languages(translator: Fake()); await c.languages.refresh(target: nil)
        func session(_ change: (inout Output) -> Void = { _ in }) -> DictationController.Session {
            let one = DictationController.Session(AudioRecorder(), Transcript { _, _ in "" }, .auto)
            one.output = Output(recent: ["en"], usual: ["es"], available: ["de", "es", "en", "zh"], home: "de"); change(&one.output); return one
        }
        let own = "In Englisch, ich komme morgen etwas später."
        #expect(await c.worded(own, for: session()) == (own, .yes("de>en: Ich komme morgen etwas später.", language: "en")), "every word is kept, in case it wasn't meant")
        #expect(settings.recentLanguages == ["en"])
        #expect(await c.worded(own, for: session { $0.find("es") }) == (own, .yes("de>en: Ich komme morgen etwas später.", language: "en")), "what the user says counts more than the chat")
        #expect(await c.worded("Auf Spanisch, ich komme morgen etwas später.", for: session()).other == .missing(LanguagePair(from: "de", to: "es")))
        #expect(await c.worded("Auf Deutsch, ich komme morgen etwas später.", for: session { $0.find("en") }) == ("Ich komme morgen etwas später.", .no), "not translated, although the chat is in English")
        let it = "In Englisch. Der Brief wird morgen übersetzt."; #expect(await c.worded(it, for: session()) == (it, .yes("de>en: Der Brief wird morgen übersetzt.", language: "en")))
        #expect(await c.worded("Auf Deutsch, ich komme morgen etwas später.", for: session()) == ("Auf Deutsch, ich komme morgen etwas später.", .no))
        #expect(await c.worded("Übersetze in Deutsch, ich komme morgen etwas später.", for: session()) == ("Ich komme morgen etwas später.", .no), "an order is never part of the text")
        #expect(await c.worded(own, for: session { $0.toggle(); $0.toggle() }) == (own, .no), "switched off by hand")
        for (said, written) in [("OK.", "OK"), ("Really?", "Really?"), ("Alles klar.", "Alles klar.")] { #expect(await c.worded(said, for: session()) == (written, .no), "one word is no sentence") }
        #expect(await c.worded("Auf Englisch, danke.", for: session()).other == .yes("de>en: Danke", language: "en"), "and not in another language either")
        // The pill had shown it already, and then the user switched it off.
        let off = session { $0.say("en") }; off.said = "en"; #expect(off.output.chosen == "en" && off.output.isSpoken); off.output.toggle(); #expect(await c.worded(own, for: off) == (own, .no))
        // It sounded like it, but it was a sentence.
        let sentence = session { $0.say("en") }; sentence.said = "en"; #expect(await c.worded("In Englisch heißt das anders, glaube ich.", for: sentence) == ("In Englisch heißt das anders, glaube ich.", .no))
        let chat = session { $0.find("en"); $0.say("es") }; chat.said = "es"; #expect(await c.worded("In Spanisch heißt das anders, glaube ich.", for: chat).other == .yes("de>en: In Spanisch heißt das anders, glaube ich.", language: "en"))
        var o = session { $0.find("zh-Hant"); $0.toggle(); $0.toggle() }.output; o.say("zh"); #expect(o.chosen == "zh-Hant" && o.isSwitchedOff == nil, "what is said counts for one dictation and is not remembered")
    }
}
