import AppKit
import NaturalLanguage
import Testing
@testable import InputLink
@testable import SayPillKit

/// Dictating into the middle of a sentence. `[word]` is selected and replaced, `|` is only the cursor.
@Suite @MainActor struct FitTests {
    private func write(_ said: String, into field: String, names: [String] = [], language: String? = nil) -> String {
        let parts = field.split(omittingEmptySubsequences: false, whereSeparator: { "[]|".contains($0) }).map(String.init), selected = field.contains("[") ? parts[1] : ""
        let box = NSTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 50))
        box.string = parts[0] + selected + parts.last!
        box.setSelectedRange(NSRange(location: (parts[0] as NSString).length, length: (selected as NSString).length))
        Inserter.type(said, into: box, .init(names: names, language: language))
        return box.string
    }
    /// İ and i, I and ı, also on Macs where the Turkish dictionary isn't there yet.
    @Test func turkishLetters() {
        var without = Fit.Words.system; without.knows = { _, _ in nil }
        print("Turkish dictionary on this Mac: \(["bir", "iyi", "ışık"].map { Fit.Words.system.knows($0, "tr").map(String.init) ?? "none" })")
        for words in [without, .system] {
            #expect(Fit.apply("İyi misin?", before: "Merhaba, ", after: "", language: "tr", words: words) == "iyi misin?")
            #expect(Fit.apply("Işık yok.", before: "Burada ", after: "", language: "tr", words: words) == "ışık yok.")
        }
    }
    /// On GitHub, a new Mac knew "bir" already, but not "iyi" yet.
    @Test func turkishDictionaryStillLoads() {
        #expect(!Fit.isTurkishHere { $0 == "bir" } && !Fit.isTurkishHere { $0 != "iyi" } && !Fit.isTurkishHere { _ in false } && Fit.isTurkishHere { _ in true })
        print("Turkish dictionary complete on this Mac: \(Fit.Words.system.knows("kitap", "tr").map(String.init) ?? "not yet")")
    }
    /// Arabic has its own comma, semicolon and question mark.
    @Test(arguments: [("مساء الجمعة.", "هل نلتقي ", "؟", "", "مساء الجمعة"), ("مساء الجمعة؟", "هل نلتقي ", "؟", "", "مساء الجمعة"), ("مساء الجمعة.", "نلتقي ", "، ثم نأكل.", "", "مساء الجمعة"), ("مساء الجمعة.", "نلتقي ", "؛ ثم نأكل.", "", "مساء الجمعة"),
                      ("مساء الجمعة.", "شكرًا، ", "", "غدًا", "مساء الجمعة"), ("هل أنت هنا؟", "", "", "", "هل أنت هنا؟"), ("هل نلتقي؟ مساء الجمعة.", "شكرًا، ", "", "غدًا", "هل نلتقي؟ مساء الجمعة."), ("مساء الجمعة؟", "نلتقي ", "", "غدًا؟", "مساء الجمعة؟")])
    func inArabic(_ said: String, _ before: String, _ after: String, _ selected: String, _ written: String) { #expect(Fit.apply(said, before: before, after: after, selected: selected, language: "ar") == written, "\(before)[\(selected)]\(after)") }
    @Test(arguments: [
        ("Tomorrow.", "See you [today] at five.", "See you tomorrow at five."), ("Monday.", "See you [today] at five.", "See you Monday at five."), ("Tomorrow.", "See you [today]", "See you tomorrow"),
        ("Tomorrow.", "See you [today].", "See you tomorrow."), ("Beautiful.", "What a [nice] day!", "What a beautiful day!"), ("I'll bring cake.", "See you at five, |", "See you at five, I'll bring cake."),
        ("London.", "We fly to [Paris] in May.", "We fly to London in May."), ("NASA.", "She works at [home] now.", "She works at NASA now."), ("German.", "I speak [French] a little.", "I speak German a little."),
        ("And then we can eat.", "First we meet |", "First we meet and then we can eat."), ("Tomorrow.", "[Today] I will call you.", "Tomorrow I will call you."), ("Really great.", "It was|, thanks.", "It was really great, thanks."),
        ("Are you coming?", "Hi Anna, |", "Hi Anna, are you coming?"), ("The house.", "I love [it] so much.", "I love the house so much.")])
    func english(_ said: String, _ field: String, _ result: String) { #expect(write(said, into: field, language: "en") == result) }

    @Test(arguments: [
        ("Morgen.", "Wir sehen uns [heute] um fünf.", "Wir sehen uns morgen um fünf."), ("Montag.", "Wir sehen uns am [Freitag] um fünf.", "Wir sehen uns am Montag um fünf."), ("Termin.", "Der [Tag] passt mir gut.", "Der Termin passt mir gut."),
        ("Schnell.", "Das ging aber [langsam] heute.", "Das ging aber schnell heute."), ("Haus.", "Das [Auto] ist schön.", "Das Haus ist schön."), ("Blaue.", "Ich mag das [rote] Haus.", "Ich mag das blaue Haus."),
        ("Weil ich krank bin.", "Ich komme heute nicht, |", "Ich komme heute nicht, weil ich krank bin."), ("Berlin.", "Wir fahren nach [Hamburg] und zurück.", "Wir fahren nach Berlin und zurück."), ("Essen.", "Das [Wetter] war gut.", "Das Essen war gut."),
        ("Laufen.", "Wir [fahren] nach Hause.", "Wir laufen nach Hause."), ("Kuchen und Kaffee.", "Ich bringe [etwas] mit.", "Ich bringe Kuchen und Kaffee mit."), ("Übermorgen.", "[Morgen] rufe ich an.", "Übermorgen rufe ich an."),
        ("Ich komme später.", "Hallo Anna, |", "Hallo Anna, ich komme später.")])
    func german(_ said: String, _ field: String, _ result: String) { #expect(write(said, into: field, language: "de") == result) }

    @Test(arguments: [
        ("fr", "Demain.", "On se voit [lundi] à midi.", "On se voit demain à midi."), ("fr", "Paris.", "On va à [Lyon] demain.", "On va à Paris demain."), ("fr", "Italie.", "On va en [voiture] demain.", "On va en Italie demain."), ("sv", "I.", "Vi ses [på] parken.", "Vi ses i parken."), ("fr", "Lundi.", "On se voit [demain] à midi.", "On se voit lundi à midi."), ("es", "Mañana.", "Nos vemos [hoy] a las ocho.", "Nos vemos mañana a las ocho."),
        ("es", "Madrid.", "Vamos a [Sevilla] en coche.", "Vamos a Madrid en coche."), ("it", "Domani.", "Ci vediamo [oggi] alle otto.", "Ci vediamo domani alle otto."), ("nl", "Morgen.", "Ik zie je [vandaag] om acht uur.", "Ik zie je morgen om acht uur."),
        ("ru", "Завтра.", "Увидимся [сегодня] вечером.", "Увидимся завтра вечером."), ("pl", "Jutro.", "Widzimy się [dzisiaj] wieczorem.", "Widzimy się jutro wieczorem."), ("ja", "明日。", "[今日]会いましょう。", "明日会いましょう。")])
    func others(_ language: String, _ said: String, _ field: String, _ result: String) { #expect(write(said, into: field, language: language) == result) }

    /// Nothing changes where a sentence begins.
    @Test(arguments: [("Tomorrow at five.", "|"), ("Tomorrow at five.", "See you. |"), ("Tomorrow at five.", "Hi Anna,\n|"), ("Tomorrow at five.", "Really? |"), ("Milk", "- |"), ("Milk", "1. |"), ("Fresh milk.", "- |"), ("Tomorrow at five.", "Note: |"), ("Tomorrow at five.", "[See you today.]"), ("Yes. Tomorrow.", "See you [then]")])
    func sentences(_ said: String, _ field: String) { #expect(write(said, into: field, language: "en").contains(said == "Yes. Tomorrow." ? "yes. Tomorrow." : said)) }

    /// Single words get no full stop, wherever they go.
    @Test(arguments: ["OK.": "OK", "Okay.": "Okay", "Ja.": "Ja", "Danke.": "Danke", "I'm.": "I'm", "E-Mail.": "E-Mail", "SayPill.com.": "SayPill.com", "5.": "5", "27.12.": "27.12.", "Спасибо.": "Спасибо", "はい。": "はい", "谢谢。": "谢谢", "네.": "네", "धन्यवाद।": "धन्यवाद",
                      "Really?": "Really?", "Stop!": "Stop!", "Well...": "Well...", "Well…": "Well…", "etc.": "etc.", "p.m.": "p.m.", "z.B.": "z.B.", "Dr.": "Dr.", "Inc.": "Inc.", "OK": "OK", "": "", ".": ".", "❤️": "❤️",
                      "Thank you.": "Thank you.", "OK. Tomorrow.": "OK. Tomorrow.", "Alles klar.": "Alles klar.", "明日は行きます。": "明日は行きます。", "OK.\nBye.": "OK.\nBye."])
    func singleWords(_ said: String, _ result: String) {
        #expect(Fit.withoutStop(said) == result); #expect(Fit.apply(said, before: "", after: "") == result); #expect(Fit.apply(said, before: "See you soon. ", after: "") == result)
    }
    @Test func singleWordsInText() {
        #expect(write("Tomorrow.", into: "See you |", language: "en") == "See you tomorrow" && write("Tomorrow.", into: "See you [today.]", language: "en") == "See you tomorrow.")
        #expect(write("Foo.", into: "|", names: ["Foo."]) == "Foo." && write("Well...", into: "It was [good] then.", language: "en") == "It was well... then.")
    }
    @Test func ownWordsStay() {
        #expect(write("Luma.", into: "Ask [him] about it.", names: ["Luma"], language: "en") == "Ask Luma about it.")
        #expect(write("Will.", into: "Ask [him] about it.", names: ["Will Smith"], language: "en") == "Ask Will about it.")
        #expect(write("Around 5 p.m.", into: "Come [later] today.", language: "en") == "Come around 5 p.m. today." && write("Really?", into: "It is [good] so.", language: "en") == "It is really so.")
    }
    @Test func addresses() { #expect(write("SayPill.com.", into: "Go to [it] now.", language: "en") == "Go to SayPill.com now.") }
    /// The language is found in the field when none is picked.
    @Test func findsTheLanguage() {
        #expect(write("Termin.", into: "Leider kann ich den [Tag] morgen nicht einhalten.") == "Leider kann ich den Termin morgen nicht einhalten.")
        #expect(write("Appointment.", into: "Unfortunately I can't make the [day] tomorrow.") == "Unfortunately I can't make the appointment tomorrow.")
    }
    /// Asked for only when they're missing and someone dictates in German, at most once an hour.
    @Test func getsGermanWordTypes() async throws {
        let words = GermanWords(), start = Date(); var here = false, asked = 0
        words.areHere = { here }; words.request = { asked += 1 }
        func need(_ language: String?, after seconds: Double) async -> Int { words.need(for: language, now: start + seconds); for _ in 0..<20 { await Task.yield() }; return asked }
        var counts: [Int] = []
        for (language, seconds) in [("en", 0), (nil, 0), ("de", 1), ("de", 60), ("de", 3700)] as [(String?, Double)] { counts.append(await need(language, after: seconds)) }
        #expect(counts == [0, 0, 1, 1, 2], "again after an hour: maybe there was no internet")
        here = true
        #expect(await need("de", after: 9000) == 2)
    }
    /// Real sentences: each word is replaced by itself, spoken alone. FIT=1 prints what goes wrong.
    @Test(arguments: ["de", "fr", "es", "it", "nl", "pl", "ru", "sv", "pt-BR"]) func realTexts(_ language: String) async throws {
        // GitHub's Mac doesn't have Apple's German word types, and tests download nothing. Without them, SayPill only has a short list of small words.
        let limit = language != "de" || Fit.Words.system.kind("Das Haus ist groß.", 4, "de") == .noun ? 0.06 : 0.4
        if language == "de" { print("German word types on this Mac: \(GermanWords().areHere()), allowed \(limit)") }
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Languages/\(language).lproj/Localizable.strings").standardizedFileURL
        let texts = try #require(NSDictionary(contentsOf: file) as? [String: String]), base = Translation.base(language)
        var all = 0, wrong: [String] = []
        for text in texts.keys.sorted().compactMap({ texts[$0] }) where text.count > 40 && !text.contains("%") {
            for s in text.split(whereSeparator: { ".!?:\n".contains($0) }).map({ $0.trimmingCharacters(in: .whitespaces) }) where all < 400 {
                await Task.yield()  // tests that play sound wait for the same thread
                s.enumerateSubstrings(in: s.startIndex..., options: .byWords) { w, r, _, _ in
                    guard let w, r.lowerBound > s.startIndex, s[..<r.lowerBound].last == " ", w.dropFirst().allSatisfy(\.isLowercase), w.first!.isLetter, !s[..<r.lowerBound].contains(where: { "„«‘'\"“”".contains($0) }), base == "de" || w.first!.isLowercase, !["App", "Store", "Labs", "Apple", "Cohere", "Face", "Universal", "Everything", "huggingface"].contains(w) else { return }
                    all += 1
                    let said = w.prefix(1).uppercased() + w.dropFirst() + "."
                    let new = Fit.apply(said, before: String(s[..<r.lowerBound]), after: String(s[r.upperBound...]) + " ", language: base)
                    if new.hasPrefix(w) == false { wrong.append("\(w): \(s)") }
                }
            }
        }
        if ProcessInfo.processInfo.environment["FIT"] != nil { print("FIT \(language) \(wrong.count) of \(all)"); wrong.prefix(25).forEach { print("   ", $0) } }
        #expect(Double(wrong.count) < Double(all) * limit, "\(language): \(wrong.count) of \(all), allowed \(limit)")
    }

    /// A text field in another app: how much it tells differs.
    private func look(_ text: String, _ location: Int, _ length: Int = 0, tells: Int? = nil, strict: Bool = false) -> Around? {
        let all = text as NSString
        return Around.read(selection: NSRange(location: location, length: length), length: tells) { part in
            if NSMaxRange(part) > all.length { return strict || part.location >= all.length ? nil : all.substring(from: part.location) }
            return all.substring(with: part)
        }
    }
    @Test func readsOnlyWhatIsAround() {
        let expected = Around(before: "See you ", selected: "today", after: " at five.")
        #expect(look("See you today at five.", 8, 5, tells: 22) == expected && look("See you today at five.", 8, 5) == expected)
        // It gives nothing beyond the end and doesn't tell where that is: at least what follows directly.
        #expect(look("See you today at five.", 8, 5, strict: true)?.after == " at fi")
        let long = String(repeating: "abc ", count: 500), around = look(long, 1000, 400, tells: 2000)
        #expect(around?.before.count == 200 && around?.selected.count == 200 && around?.after.count == 100)
        #expect(look("", 0) == Around(before: "") && look("Hi", 2, tells: 2) == Around(before: "Hi"))
        #expect(Around.read(selection: NSRange(location: NSNotFound, length: 0), length: nil) { _ in "a" } == nil)
        #expect(Around.read(selection: NSRange(location: 5, length: 0), length: nil) { _ in nil } == nil, "nothing is known, so nothing changes")
        #expect(look("See you \u{200B}", 9, tells: 9)?.before == "See you ")
        #expect(Fit.apply("Tomorrow.", .init(language: "en"), into: nil) == "Tomorrow.")
    }
    /// SayPill Input is replaced only after an update, so both ends have to understand the messages of the version before.
    @Test func understandsOlderVersions() throws {
        let request = try JSONDecoder().decode(InputLink.Request.self, from: Data(#"{"text":"Hi"}"#.utf8)), reply = try JSONDecoder().decode(InputLink.Reply.self, from: Data(#"{"result":"noField"}"#.utf8))
        #expect(request.look == nil && reply.around == nil)
    }
    @Test func terminals() {
        #expect(["com.apple.Terminal", "com.googlecode.iterm2", "com.mitchellh.ghostty", "dev.warp.Warp-Stable"].allSatisfy(Place.isTerminal) && !["com.apple.TextEdit", "com.tinyspeck.slackmacgap", "com.apple.mail"].contains(where: Place.isTerminal))
    }
}
