import Foundation
import Testing
@testable import SayPillKit

/// A word alone is in the language of the sentence around it, or of the one before. The other app has the same tests.
@Suite struct ExpectedLanguageTests {
    @Test func textsTellTheirLanguage() {
        let some = ["en", "de", "es", "fr", "it", "ja", "ar", "ru", "el", "ko", "pt", "nl", "pl", "zh", "vi", "tr"]
        for (text, language) in [("Wir treffen uns morgen vor dem", "de"), ("I will send you the invoice tomorrow", "en"), ("Nos vemos mañana en la oficina", "es"), ("Ich komme später.\n\nSee you tomorrow at the office", "en"), ("明日の会議は何時ですか", "ja"), ("Мы встретимся завтра вечером", "ru")] {
            #expect(ExpectedLanguage.language(before: text, after: "", among: some) == language, "\(text)")
        }
        for unclear in ["", "OK", "Haus", "Hi Anna,", "12:30 – 14:00", "👍👍👍"] { #expect(ExpectedLanguage.language(before: unclear, after: nil, among: some) == nil, "\(unclear)") }
        // The sentence with the cursor counts, and a selected word is a part of it.
        #expect(ExpectedLanguage.language(before: "Thank you so much for the lovely evening. Wir sehen uns dann ", selected: "House", after: " bei meiner Mutter. Good night, everyone, and sleep well!", among: some) == "de")
        #expect(ExpectedLanguage.language(before: "Wir treffen uns morgen vor dem Bahnhof. ", after: "", among: some) == "de", "a new sentence has no words yet")
    }
    /// Every language SayPill knows, next to English, and two that are alike.
    @Test(arguments: [("en", "I will send you the invoice tomorrow"), ("de", "Ich schicke dir morgen die Rechnung"), ("fr", "Je t’envoie la facture demain matin"), ("es", "Mañana te mando la factura por correo"), ("it", "Ti mando la fattura domani mattina"), ("pt", "Eu te mando a fatura amanhã de manhã"), ("nl", "Ik stuur je morgen de rekening"), ("pl", "Jutro wyślę ci fakturę mailem"), ("el", "Θα σου στείλω το τιμολόγιο αύριο το πρωί"), ("ar", "سأرسل لك الفاتورة غدا في الصباح"), ("ja", "明日の朝、請求書を送ります"), ("vi", "Ngày mai tôi sẽ gửi hóa đơn cho bạn"), ("ko", "내일 아침에 청구서를 보내 드릴게요"), ("zh", "我明天早上把发票发给你"), ("bg", "Утре сутринта ще ти изпратя фактурата"), ("hr", "Sutra ujutro ću ti poslati račun"), ("cs", "Zítra ráno ti pošlu fakturu e-mailem"), ("da", "Jeg sender dig regningen i morgen tidlig"), ("et", "Ma saadan sulle homme hommikul arve"), ("fi", "Lähetän sinulle laskun huomenna aamulla"), ("hu", "Holnap reggel elküldöm neked a számlát"), ("lv", "Es tev rīt no rīta nosūtīšu rēķinu"), ("lt", "Rytoj ryte atsiųsiu tau sąskaitą"), ("mt", "Għada filgħodu nibgħatlek il-kont"), ("ro", "Îți trimit factura mâine dimineață"), ("ru", "Завтра утром я пришлю тебе счёт"), ("sk", "Zajtra ráno ti pošlem faktúru e-mailom"), ("sl", "Jutri zjutraj ti bom poslal račun"), ("sv", "Jag skickar fakturan till dig i morgon bitti"), ("uk", "Завтра вранці я надішлю тобі рахунок"), ("tr", "Yarın sabah sana faturayı göndereceğim"), ("hi", "मैं कल सुबह आपको बिल भेज दूँगा"), ("id", "Besok pagi saya akan mengirim tagihannya kepadamu"), ("nb", "Jeg sender deg regningen i morgen tidlig"), ("fa", "فردا صبح صورتحساب را برایت می‌فرستم"), ("sr", "Сутра ујутру ћу ти послати рачун"), ("sr", "Sutra ujutru ću ti poslati račun"), ("th", "พรุ่งนี้เช้าฉันจะส่งใบแจ้งหนี้ให้คุณ")])
    func everyLanguageIsFound(_ language: String, _ text: String) {
        #expect(ExpectedLanguage.language(of: text, among: ["en", language]) == language)
        #expect(ExpectedLanguage.language(of: "I will send you the invoice tomorrow", among: [language, "en"]) == "en")
        if language != "en" { #expect(ExpectedLanguage.language(of: text, among: ["en"]) == nil, "nobody speaks it here") }
    }
    @Test func neighborsAreNotMixedUp() {
        #expect(ExpectedLanguage.language(of: "Jutri zjutraj ti bom poslal račun", among: ["sl", "hr"]) == nil, "Apple would say Croatian")
        #expect(ExpectedLanguage.language(of: "Jag skickar fakturan till dig i morgon bitti", among: ["et", "en"]) == nil, "Swedish isn’t Estonian")
    }
    @Test func countsForTwentySeconds() {
        let now = Date(), last = ExpectedLanguage.Last("de", at: now.addingTimeInterval(-19), place: "mail")
        #expect(last.language(now: now, in: "mail") == "de" && last.language(now: now, in: "notes") == nil && last.language(now: now) == nil)
        #expect(last.language(now: now.addingTimeInterval(2), in: "mail") == nil && last.language(now: now.addingTimeInterval(-60), in: "mail") == nil, "too old, or the clock was changed")
    }
    @Test func learnsFromWhatWasSaid() {
        let one = ExpectedLanguage(), short = 16_000
        let first = one.guess(samples: short, spoken: ["en", "de"]); #expect(first?.language == "en" && first?.others == ["de"] && first?.isSure == false, "nothing was said before: one of the chosen ones")
        #expect(one.guess(samples: short, spoken: []) == nil && one.now == nil)
        first?.said = "de"; one.heard("Haus", first, spoken: ["en", "de"]); #expect(one.now == "de" && one.lasting == nil, "known for this dictation, but not for the next one")
        #expect(one.guess(samples: short, spoken: ["en", "de"])?.isSure == false)
        one.begin(with: "de"); one.begin(with: "en"); #expect(one.now == "de")
        #expect(one.guess(samples: ExpectedLanguage.short, spoken: ["en"]) == nil, "long enough to tell by itself")
        let guess = one.guess(samples: short, spoken: ["en", "de", "tr"])!
        #expect(guess.language == "de" && guess.others == ["en", "tr"] && guess.said == nil)
        one.heard("House", guess, spoken: ["en", "de"]); #expect(one.now == "de", "nobody compared")
        guess.said = "en"; one.heard("House", guess, spoken: ["en", "de"]); #expect(one.now == "en")
        one.heard("Das ist ein ganzer Satz auf Deutsch.", nil, spoken: ["en", "de"]); #expect(one.now == "de")
        one.heard("OK", nil, spoken: ["en", "de"]); #expect(one.now == "de")
    }
    /// The model isn't there on GitHub.
    private static let root = SecondListenTests.nano.folder, isHere = SecondListenTests.isHere
    @Test(.enabled(if: isHere)) func hearsWordsInTheirLanguage() async throws {
        // Many tests run at the same time, so the real 0.4 s can be too short here.
        let engine = try await NanoEngine(folder: Self.root, patience: 60)
        func write(_ clip: String, _ language: String?, own: [String] = []) async throws -> (String, String?) {
            let guess = language.map { ExpectedLanguage.Guess($0, others: ["en", "de"]) }
            let text = try await engine.transcribe(SecondListenTests.read(Bundle.module.url(forResource: clip, withExtension: "wav", subdirectory: "Clips")!.path), language: .auto, own: .init(words: own), guess: guess)
            return (text.filter(\.isLetter), guess?.said)
        }
        #expect(try await write("haus", nil) == ("House", nil))
        #expect(try await write("haus", "de") == ("Haus", "de")); #expect(try await write("haus", "de", own: ["Vogelsteller"]) == ("Haus", "de"))
        for before in ["de", "en", "ja"] { #expect(try await write("very much", before).0 == "Verymuch", "after \(before)") }
        #expect(try await write("very much", "de").1 == "en"); #expect(try await write("haus", "tr").1 == nil, "Nano doesn't know Turkish")
    }
    /// A list of sounds: file, lang and text of each.
    private static let list = ProcessInfo.processInfo.environment["SAYPILL_ONE_WORD"]
    private struct Item: Decodable { var lang: String, text: String, file: String }
    @Test(.enabled(if: list != nil && isHere), .timeLimit(.minutes(10))) func measure() async throws {
        let items = try JSONDecoder().decode([Item].self, from: Data(contentsOf: URL(fileURLWithPath: Self.list!))), engine = try await NanoEngine(folder: Self.root)
        func bare(_ text: String) -> String { String(text.lowercased().filter { $0.isLetter || $0.isNumber }).replacingOccurrences(of: "3oclock", with: "threeoclock").replacingOccurrences(of: "3uhr", with: "dreiuhr").replacingOccurrences(of: "300oclock", with: "threeoclock") }
        func fits(_ text: String, _ item: Item) -> Bool { let a = bare(text), b = bare(item.text); return a == b || a == "7" && ["sieben", "seven"].contains(b) }
        var right = [0, 0, 0], seconds = [0.0, 0, 0]
        for item in items {
            let quiet = [Float](repeating: 0, count: 4_000), sound = try quiet + SecondListenTests.read(item.file) + quiet
            for (n, before) in [nil, item.lang, item.lang == "de" ? "en" : "de"].enumerated() {
                let guess = before.map { ExpectedLanguage.Guess($0, others: ["en", "de"]) }, t = Date()
                let text = try await engine.transcribe(sound, language: .auto, own: .init(), guess: guess)
                seconds[n] += Date().timeIntervalSince(t); right[n] += fits(text, item) ? 1 : 0
            }
        }
        print("ONE WORD \(items.count): without \(right[0]), same language \(right[1]), another one \(right[2]). Milliseconds: \(seconds.map { Int($0 / Double(items.count) * 1000) })")
    }
}
