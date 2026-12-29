import AppKit
import AVFoundation
import Sparkle
import Testing
import InputLink
@testable import SayPillKit

private typealias A = HotkeyMachine.Action
private let space: UInt16 = 49, esc: UInt16 = 53, leftArrow: UInt16 = 123

@Suite struct HotkeyTests {
    @Test func holdAndRelease() {
        var m = HotkeyMachine()
        #expect(m.trigger(down: true, at: 0) == [.begin])
        #expect(m.trigger(down: true, at: 0.1) == [])
        #expect(m.trigger(down: false, at: 2) == [.finish])
        #expect(m.state == .idle)
    }
    @Test func singleTapDoesNothing() {
        var m = HotkeyMachine()
        _ = m.trigger(down: true, at: 0)
        #expect(m.trigger(down: false, at: 0.1) == [.cancel])
        #expect(m.trigger(down: true, at: 5) == [.begin])
        #expect(m.trigger(down: false, at: 7) == [.finish])
    }
    @Test func doubleTapLocksUntilPressedAgain() {
        var m = HotkeyMachine()
        _ = m.trigger(down: true, at: 0); _ = m.trigger(down: false, at: 0.1)
        #expect(m.trigger(down: true, at: 0.3) == [.begin, .lock])
        #expect(m.trigger(down: false, at: 0.4) == [])
        #expect(m.key(0, down: true).actions == [])          // typing while hands-free is fine
        #expect(m.trigger(down: true, at: 9) == [.finish])
        #expect(m.trigger(down: false, at: 9.1) == [])
        #expect(m.trigger(down: true, at: 9.3) == [.begin])  // stopping is not half of a double tap
    }
    @Test func realisticDoubleTaps() {
        for (press, gap) in [(0.05, 0.08), (0.15, 0.2), (0.3, 0.45)] {
            var m = HotkeyMachine(), t = 100.0
            #expect(m.trigger(down: true, at: t) == [.begin]); t += press
            #expect(m.trigger(down: false, at: t) == [.cancel]); t += gap
            #expect(m.trigger(down: true, at: t) == [.begin, .lock], "press \(press), gap \(gap)"); t += press
            #expect(m.trigger(down: false, at: t) == [])
            #expect(m.state == .locked); t += 60
            #expect(m.trigger(down: true, at: t) == [.finish])
        }
    }
    @Test func spaceLocksAndIsSwallowed() {
        var m = HotkeyMachine()
        _ = m.trigger(down: true, at: 0)
        var r = m.key(space, down: true); #expect(r.actions == [.lock] && r.swallow)
        r = m.key(space, down: true); #expect(r.actions == [] && r.swallow)      // key repeat
        r = m.key(space, down: false); #expect(r.actions == [] && r.swallow)
        #expect(m.trigger(down: false, at: 1) == [])
        r = m.key(space, down: true); #expect(r.actions == [] && !r.swallow)     // typing while hands-free
        #expect(m.trigger(down: true, at: 3) == [.finish])
    }
    @Test func escapeDiscardsAndIsSwallowedOnlyWhileRecording() {
        var m = HotkeyMachine()
        var r = m.key(esc, down: true); #expect(r.actions == [] && !r.swallow)
        _ = m.trigger(down: true, at: 0)
        r = m.key(esc, down: true); #expect(r.actions == [.cancel] && r.swallow)
        r = m.key(esc, down: false); #expect(r.swallow)
        #expect(m.trigger(down: false, at: 2) == [])
        r = m.key(esc, down: true); #expect(!r.swallow)
    }
    @Test func otherShortcutsDiscardButStillWork() {
        var m = HotkeyMachine()
        _ = m.trigger(down: true, at: 0)
        let r = m.key(leftArrow, down: true); #expect(r.actions == [.cancel] && !r.swallow)
        #expect(m.trigger(down: false, at: 2) == [])
    }
    /// What a MacBook keyboard really sends for two taps of Fn, with the timing from a real log.
    @Test func realFnDoubleTapLocksAndStaysHidden() {
        let monitor = HotkeyMonitor(trigger: .fn), fn = CGEventFlags.maskSecondaryFn.rawValue
        var actions: [A] = []
        func send(_ type: CGEventType, _ code: Int64, _ flags: UInt64, _ t: Double) {
            let r = monitor.process(type, code: code, flags: flags, at: t)
            actions += r.actions; #expect(r.swallow, "macOS must not see code \(code) at \(t)")
        }
        for t in [10.0, 10.142] {
            send(.flagsChanged, 63, fn, t); send(.keyDown, 179, fn, t + 0.001)
            send(.flagsChanged, 63, 0, t + 0.083); send(.keyUp, 179, 0, t + 0.084)
        }
        #expect(actions == [.begin, .cancel, .begin, .lock])
        send(.flagsChanged, 63, fn, 40)
        #expect(actions.last == .finish)
    }
    @Test func otherKeysStayUntouched() {
        let option = HotkeyMonitor(trigger: .rightOption)
        #expect(!option.process(.flagsChanged, code: 63, flags: CGEventFlags.maskSecondaryFn.rawValue, at: 1).swallow)
        #expect(!option.process(.flagsChanged, code: 61, flags: 0x40, at: 2).swallow)
        #expect(!HotkeyMonitor(trigger: .fn).process(.keyDown, code: 0, flags: 0, at: 1).swallow)
    }
    @Test func clickingTheBar() {
        var m = HotkeyMachine()
        #expect(m.click() == [.begin, .lock]); #expect(m.click() == [.finish]); #expect(m.state == .idle)
    }
}

@Suite struct SegmenterTests {
    @Test func cutsAtThePause() {
        var audio = [Float](repeating: 0.2, count: 29 * 16_000)
        for i in (22 * 16_000)..<(22 * 16_000 + 4_800) { audio[i] = 0 }
        let cut = Segmenter.cutPoint(in: audio)!
        #expect((22 * 16_000...22 * 16_000 + 4_800).contains(cut))
        #expect(Segmenter.cutPoint(in: Array(audio.prefix(20 * 16_000))) == nil)
    }
    @Test func silence() { #expect(Segmenter.isSilent([0, 0.0005])); #expect(!Segmenter.isSilent([0, 0.05])) }
}

@Suite struct TextTests {
    @Test(arguments: [
        // Codes, phone numbers, years and times, as the speech models left them.
        ("Seventeen sixty one, seventeen sixty six, seventeen seventy one.", "1761, 1766, 1771."), ("One seven six seven has conflicts.", "1767 has conflicts."),
        ("My number is zero one seven six two three four five six seven eight nine.", "My number is 017623456789."), ("I moved in nineteen oh five and twenty twenty six.", "I moved in 1905 and 2026."),
        ("The code is four, eight, one, five.", "The code is 4, 8, 1, 5."), ("Meet me at two thirty.", "Meet me at 2:30."), ("Flight one seventy six leaves at ten fifteen.", "Flight 176 leaves at 10:15."), ("Open twenty four seven.", "Open 24/7."),
        ("Call plus four nine one seven six double two three four five.", "Call +4917622345."),
        // Amounts.
        ("twenty-three.", "23."), ("Two hundred and fifty tickets, three thousand and five seats.", "250 tickets, 3005 seats."), ("A hundred and fifty people.", "150 people."), ("It was three million five hundred thousand.", "It was 3,500,000."),
        ("Five percent of twelve is zero point six.", "5% of 12 is 0.6."), ("It takes two or three minutes, five to ten at most.", "It takes 2 or 3 minutes, 5 to 10 at most."),
        // German.
        ("Siebzehn sechsundsechzig.", "1766."), ("Wir haben zweihundertfünfzig Karten und dreiundzwanzig Stühle.", "Wir haben 250 Karten und 23 Stühle."), ("Es dauert zwei Minuten oder drei Stunden.", "Es dauert 2 Minuten oder 3 Stunden."),
        ("Das sind fünfzehn Prozent, also null Komma eins fünf.", "Das sind 15%, also 0,15."), ("Der Code ist vier acht eins fünf.", "Der Code ist 4815."), ("Es waren zwölftausenddreihundert Leute da.", "Es waren 12.300 Leute da."), ("Im Jahr zweitausendsechsundzwanzig.", "Im Jahr 2026."),
    ]) func spokenNumbers(_ said: String, _ written: String) { #expect(Numbers.apply(to: said) == written) }

    @Test(arguments: ["One of us has two dogs, and no one knows the third one.", "One day I will. Even though there's these three stops, it's one thing.", "Eine von uns hat zwei Hunde und acht Katzen.", "Kann man auch zwei Controller anschließen?",
                      "Gib acht, das ist hundert Mal besser. Tausend Dank!", "A thousand thanks, a hundred times.", "It costs one or two hundred.", "It is the twenty first of May.", "A double one, please.", "The elf found null values.", "At one point two people left.", "It is 5 and 1984 already.", ""])
    func ordinaryWordsStay(_ text: String) { #expect(Numbers.apply(to: text) == text) }

    /// The language decides how the model writes a number, the region how it should look.
    @Test(arguments: [
        ("en_US@rg=dezzzz", "The invoice is 1,234.50 euros and we had 12,300 visitors in 2026.", "The invoice is 1.234,50 euros and we had 12.300 visitors in 2026."),
        ("en_DE", "It costs three thousand five hundred euros, about 3.5% more.", "It costs 3.500 euros, about 3,5% more."), ("de_DE", "It was three million five hundred thousand.", "It was 3.500.000."),
        ("de_DE", "The average was 4.5 and it cost $15000 in total.", "The average was 4,5 and it cost $15.000 in total."), ("de_DE", "Five percent of twelve is zero point six.", "5% of 12 is 0,6."),
        ("en_US", "Das kostet 1.500,75 Euro, und es waren 12.300 Leute da.", "Das kostet 1,500.75 Euro, und es waren 12,300 Leute da."), ("de_CH", "Das kostet 1.500,75 Franken, ganz sicher.", "Das kostet 1'500.75 Franken, ganz sicher."),
        ("en_US", "The invoice is 1,234.50 dollars for 12,300 visitors.", "The invoice is 1,234.50 dollars for 12,300 visitors."),
    ]) func numbersFollowTheRegion(_ region: String, _ said: String, _ written: String) { #expect(Numbers.apply(to: said, locale: Locale(identifier: region)) == written) }

    /// Versions, dates, times, addresses, years, postcodes and phone numbers are not amounts.
    @Test(arguments: ["Please install macOS 27.3 and version 0.2 today.", "We released SayPill 0.2.1 on 24.12.2026 at 10:30.", "The server is 192.168.100.200 on port 8080.", "She was born in 1984 and lives in 10317 Berlin.",
                      "Das Treffen ist am 24.12.2026 um 10:30 Uhr in 10317 Berlin.", "My number is 017623456789, call me at 2:30.", "I like Claude Opus 5.5 and Python 3.12 best.", "It works with versions 1.5, 1.6 and 2.0 of the app.", "Please run curl --max-time 2.5 for me today."])
    func otherNumbersKeepTheirFormat(_ text: String) {
        for region in ["de_DE", "en_US", "de_CH"] { #expect(Numbers.apply(to: text, locale: Locale(identifier: region)) == text) }
    }

    /// "Please test 2.1" was "please test 2,1" with German numbers. The sentences are what the speech models wrote.
    @Test(arguments: ["Please test 2.1 today.", "The fix will be in 2.1, not in 2.0.", "Can you upload 2.0.6 and then start with 2.1?", "Say pill 2.0 is live now.", "We go from 2.0 to 2.1 next week.", "The 2.1 update comes on Monday.", "The 0.9 release was good.", "Something like 2.0 or 2.1.", "It should come out as 2.0.7, 2.0.5.",
                      "The new version is 2.0.7.", "I am still on version 1.0.12.", "2.1", "2.0.7", "2.0 is out, 2.1 is next.", "I think 1.5 was better than 1.6.", "Do you have 2.0 installed?", "We just released version 2.0.", "Version 2.10 fixes that.", "Let's call it V2.1.", "Is 2.1 worth the wait?", "We tested 2.1 and 2.0.3.", "We use 2026.1 at work.",
                      "Bitte teste heute die 2.1.", "Der Fehler ist in 2.1 behoben, nicht in 2.0.", "Kannst du 2.0.6 hochladen?", "Das Update auf 2.1 kommt am Montag.", "Die neue Version ist 2.0.7."])
    func versionsKeepTheirDots(_ text: String) {
        for region in ["de_DE", "en_US@rg=dezzzz", "en_US", "de_CH", "fr_FR"] { #expect(Numbers.written(text, locale: Locale(identifier: region)) == text) }
    }
    @Test(arguments: [
        ("We go from two point zero point seven to two point one.", "We go from 2.0.7 to 2.1."), ("It is one point zero point twelve now.", "It is 1.0.12 now."), ("Pi is three point one four one five nine.", "Pi is 3.14159."), ("Wir testen zwei Punkt null Punkt sieben und zwei Punkt eins.", "Wir testen 2.0.7 und 2.1."),
    ]) func spokenVersions(_ said: String, _ written: String) { for region in ["de_DE", "en_US"] { #expect(Numbers.written(said, locale: Locale(identifier: region)) == (said.hasPrefix("Pi") && region == "de_DE" ? "Pi is 3,14159." : written)) } }
    @Test(arguments: [
        ("The apartment costs 2.5 million euros.", "The apartment costs 2,5 million euros."), ("It is 2.5 kilometers away.", "It is 2,5 kilometers away."), ("Inflation was 2.1%.", "Inflation was 2,1%."), ("Between 2.1 and 2.5%.", "Between 2,1 and 2,5%."), ("It takes about 2.5 hours.", "It takes about 2,5 hours."),
        ("The average rating is 4.7.", "The average rating is 4,7."), ("It rose by 2.1 last year.", "It rose by 2,1 last year."), ("A 2.5-hour flight is fine.", "A 2,5-hour flight is fine."), ("Pi is 3.14159.", "Pi is 3,14159."), ("We pay $1.5 to 2.5 per day.", "We pay $1,5 to 2,5 per day."), ("2.1 took 2.5 hours to build.", "2.1 took 2,5 hours to build."),
    ]) func amountsStillFollowTheRegion(_ said: String, _ german: String) {
        #expect(Numbers.written(said, locale: Locale(identifier: "de_DE")) == german); #expect(Numbers.written(said, locale: Locale(identifier: "en_US")) == said)
    }

    /// "Until 9.30" would be "until 9,30" with German numbers.
    @Test(arguments: ["en_US", "de_DE", "de_CH", "en_US@rg=dezzzz"]) func timesAreNotDecimals(_ region: String) {
        for (said, written) in ["The shop is open until 9.30.": "The shop is open until 9:30.", "See you at 6.15.": "See you at 6:15.", "It starts at 6.15 pm and I am ready.": "It starts at 6:15 pm and I am ready."] { #expect(Numbers.apply(to: said, locale: Locale(identifier: region)) == written) }
    }

    /// All steps together: what the speech models wrote, and what arrives in the text field.
    @Test(arguments: [
        ("en_US", "We raised three and a half million and have 200,000 users.", "We raised 3.5 million and have 200K users."), ("en_US", "It was two million three hundred thousand.", "It was 2.3 million."), ("en_US", "Exactly 200,345 people voted.", "Exactly 200,345 people voted."), ("en_US", "The invoice is €12,350.", "The invoice is €12,350."),
        ("en_US@rg=dezzzz", "She has 200,000 followers and made $2,300,000.", "She has 200K followers and made $2,3 million."), ("en_US", "The deadline is March twenty first twenty twenty seven.", "The deadline is March 21, 2027."), ("en_US@rg=dezzzz", "The deadline is March 21, 2027.", "The deadline is 21 March 2027."),
        ("en_US", "From the third to the fifth of June we are away.", "From the 3rd to the 5th of June we are away."), ("de_DE", "Das kostet ungefähr 200.000 Euro, am dritten Januar.", "Das kostet ungefähr 200.000 Euro, am 3. Januar."), ("de_DE", "Es waren zwei Millionen dreihunderttausend Leute da.", "Es waren 2,3 Millionen Leute da."),
        ("en_US", "My email is Daniel at heavy example.io.", "My email is daniel@heavyexample.io."), ("en_US", "Daniel at heavyexample.io.", "daniel@heavyexample.io"), ("en_US", "He works at Apple.com.", "He works at Apple.com."),
    ]) func wholeDictations(_ region: String, _ heard: String, _ right: String) { #expect(Fit.withoutStop(SpokenEmail.apply(to: Numbers.written(heard, locale: Locale(identifier: region))), names: []) == right) }
    @Test func shortNumbersCanBeOff() { #expect(Numbers.written("We have 200,000 users and need more.", locale: Locale(identifier: "en_US"), short: false) == "We have 200,000 users and need more.") }

    @Test func numbersInTheDictionaryStay() {
        #expect(Numbers.apply(to: "We met at Studio Fifty Four with twenty people.", keep: ["Studio Fifty Four"]) == "We met at Studio Fifty Four with 20 people.")
    }
    @Test func dictionaryFindsWhatSoundsSimilar() {
        let words = ["Vogelsteller", "LUKSO", "SayPill", "Universal Everything", "Wispr Flow", "Supabase", "Meier", "Claude", "Jon", "Max", "Ben", "Jan"]
        let names: Set = ["meyer", "john", "jane", "luke"], unknown: Set = ["vajlstiller", "luxo", "superbase", "seipel", "whisperflow", "fogel", "macos"]
        func fix(_ s: String) -> String { WordList.apply(words, to: s) { unknown.contains($0.lowercased()) ? .unknown : names.contains($0.lowercased()) ? .name : .common } }
        // What the speech models really wrote for these names.
        #expect(fix("Send it to Mr. Vajlstiller, please.") == "Send it to Mr. Vogelsteller, please.")
        #expect(fix("Luxo's team and the luxo network.") == "LUKSO's team and the LUKSO network.")
        #expect(fix("I like say pill from universal everything!") == "I like SayPill from Universal Everything!")
        #expect(fix("Whisper Flow, Whisperflow and Superbase.") == "Wispr Flow, Wispr Flow and Supabase.")
        #expect(fix("Seipel, Frau Meyer, John.") == "SayPill, Frau Meier, Jon.")
        #expect(fix("Fogel Stella called.") == "Vogelsteller called.")
        for same in ["You look so good, and the cloud is gone.", "We whisper and it flows.", "Use the max size, I have ben there on macOS.", "Jane said: say. Pill two.", ""] { #expect(fix(same) == same) }
        #expect(WordList.apply(["", " ", "+"], to: "Hello +.") { _ in .unknown } == "Hello +.")
    }
    /// What the speech models really wrote for "say pill dot com", in five languages.
    @MainActor @Test func dictionaryKnowsAddresses() {
        func fix(_ s: String, _ words: [String] = [Settings.address]) -> String { WordList.apply(words, to: s, judge: WordList.spelling(for: s)) }
        for heard in ["saypill.com", "sapil.com", "saipil.com", "seipil.com", "Seipel.com", "saypil.com", "Say pill.com", "say-pill.COM", "say pill com"] {
            #expect(fix("Go to \(heard) and click download.").lowercased() == "go to saypill.com and click download.", "\(heard)")
            #expect(fix("Du kannst es auf \(heard) herunterladen.").contains("auf SayPill."), "\(heard)")
        }
        #expect(fix("Saypill.com") == "SayPill.com" && fix("www.sapil.com") == "www.SayPill.com" && fix("See sapil.com.", ["saypill", Settings.address]) == "See SayPill.com.", "wins over the user's own word without the ending")
        for same in ["Herr Seipel kommt morgen.", "Sibyl.com, supple.com, simple.com, sample.com, paypal.com and apple.com.", "Did you say pill or bill?", "Seipel.community", "I like sapil.", "saipil.de", "Go to supply.com.", "See pillow.com for more.", "So people.com is nice.", "Look at sale.com today.", "Write to hello@saypill.com.", "Write to info@sapil.com", "https://sapil.com/x", "shop.sapil.com", "supply.com", "sale.com", "people.com"] { #expect(fix(same) == same) }
        #expect(fix("We use node.js here.", ["Node.js"]) == "We use Node.js here." && fix("Write to tom@sapil.com", ["tom@example.com"]) == "Write to tom@sapil.com")
    }
    /// Once for everyone, also for people who had SayPill before. Whoever removes it doesn't get it back.
    @MainActor @Test func addressIsThereFromTheStart() {
        let store = UserDefaults(suiteName: "saypill-address-\(UUID())")!, folder = FileManager.default.temporaryDirectory.appendingPathComponent("saypill-address-\(UUID())")
        store.set(["LUKSO", "saypill"], forKey: "dictionary")
        let old = Settings(store: store, folder: folder)
        #expect(old.dictionary == ["LUKSO", "saypill", "SayPill.com"] && Settings(store: store, folder: folder).dictionary == old.dictionary)
        old.dictionary.removeLast()
        #expect(Settings(store: store, folder: folder).dictionary == ["LUKSO", "saypill"])
        #expect(Settings(store: UserDefaults(suiteName: "saypill-address-\(UUID())")!, folder: folder).dictionary == ["SayPill.com"])
    }
    @MainActor @Test func dictionaryKnowsRealWords() {
        let text = "The weather is nice. I met John Miller in Berlin, and Vajlstiller called."
        let judge = WordList.spelling(for: text)
        #expect(judge("weather") == .common && judge("Weather") == .common && judge("John") == .name && judge("Vajlstiller") == .unknown && judge("john") == .common)
        #expect(WordList.apply(["Jon", "Claude"], to: "I met John Miller under a cloud.", judge: WordList.spelling(for: "I met John Miller under a cloud.")) == "I met Jon Miller under a cloud.")
    }
    @Test func corrections() {
        let rules = [Correction(heard: "Akme", write: "ACME"), Correction(heard: "pulver  quest", write: "Pull Request"), Correction(heard: "", write: "x"), Correction(heard: "cost", write: "$1 \\n")]
        #expect(TextRules.apply(rules, to: "akme, Akmer und Akme.") == "ACME, Akmer und ACME.")
        #expect(TextRules.apply(rules, to: "den Pulver Quest") == "den Pull Request")
        #expect(TextRules.apply(rules, to: "the cost") == "the $1 \\n")
        #expect(TextRules.apply([Correction(heard: "über", write: "ueber")], to: "darüber über") == "darüber ueber")
    }
    @Test func fillers() {
        #expect(TextRules.removeFillers("Um, so can we, uh, meet?") == "So can we meet?")
        #expect(TextRules.removeFillers("Hmm, I think we should uh move it. Uh, tomorrow.") == "I think we should move it. Tomorrow.")
        #expect(TextRules.removeFillers("Wir treffen uns um acht, ähm, am Bahnhof.") == "Wir treffen uns um acht am Bahnhof.")
        #expect(TextRules.removeFillers("Huh, the drum, is Uhland") == "Huh, the drum, is Uhland")
    }
    @Test func chineseAndJapaneseGetNoSpaces() {
        #expect(TextRules.join("今日は。", "明日") == "今日は。明日"); #expect(TextRules.join("안녕", "하세요") == "안녕 하세요")
        #expect(!Spacing.needsSpace(after: "(", before: "a") && Spacing.needsSpace(after: ".", before: "A") && !Spacing.needsSpace(after: nil, before: "a"))
    }
    @Test func joining() { #expect(TextRules.join("a. ", " b") == "a. b"); #expect(TextRules.join("", "b") == "b") }
}

@Suite @MainActor struct ClipboardTests {
    @Test func givesBackWhatWasThere() {
        let board = NSPasteboard.withUniqueName(); defer { board.releaseGlobally() }
        let item = NSPasteboardItem()
        item.setString("old", forType: .string); item.setData(Data([1, 2, 3]), forType: .png)
        board.clearContents(); board.writeObjects([item])
        let loan = ClipboardLoan("new", on: board)
        #expect(!loan.wasRead)
        #expect(board.string(forType: .string) == "new")
        #expect(loan.wasRead)
        loan.giveBack()
        #expect(board.string(forType: .string) == "old"); #expect(board.data(forType: .png) == Data([1, 2, 3]))
    }
    @Test func keepsADictationForAWhile() async throws {
        let board = NSPasteboard.withUniqueName(); defer { board.releaseGlobally() }
        board.clearContents(); board.setString("old", forType: .string)
        ClipboardLoan.keep("first", on: board, seconds: 0.3); #expect(board.string(forType: .string) == "first" && ClipboardLoan.keepSeconds >= 60)
        // Another one meanwhile: the clipboard still gets back what was there before both.
        ClipboardLoan.keep("second", on: board, seconds: 0.8); #expect(board.string(forType: .string) == "second")
        try await Task.sleep(for: .milliseconds(500)); #expect(board.string(forType: .string) == "second", "pasting twice works")
        for _ in 0..<50 where board.string(forType: .string) != "old" { try await Task.sleep(for: .milliseconds(100)) }  // a busy Mac takes longer
        #expect(board.string(forType: .string) == "old")
        ClipboardLoan.keep("third", on: board, seconds: 0.2); board.clearContents(); board.setString("copied since", forType: .string)
        try await Task.sleep(for: .milliseconds(500)); #expect(board.string(forType: .string) == "copied since")
    }
    @Test func aCursorThatDoesntMoveProvesNothing() {
        #expect(InputSource.hasMoved(from: 0, to: 5)); #expect(!InputSource.hasMoved(from: 3, to: 3) && !InputSource.hasMoved(from: nil, to: nil) && !InputSource.hasMoved(from: 0, to: nil))
    }
    @Test func saysSoWhenTheTextMayBeLost() {
        func result(_ o: Inserter.Outcome, _ f: Focus, _ role: String?, _ app: String, noField: Bool = false) -> Inserter.Outcome { Inserter.unproven(o, f, role: role, app: app, noField: noField) }
        #expect(result(.perhapsLost, .unknown, "AXGroup", "com.apple.Safari", noField: true) == .nowhereToPaste, "Safari took Command V, but no field was connected")
        #expect(result(.perhapsLost, .unknown, "AXGroup", "com.apple.Safari") == .perhapsLost, "SayPill Input didn't answer, so nothing is certain")
        #expect(result(.unsure, .unknown, "AXWebArea", "com.google.Chrome") == .nowhereToPaste)
        #expect(result(.perhapsLost, .unknown, "AXGroup", "com.1password.1password") == .perhapsLost)
        // No note where the text most likely arrived.
        #expect(result(.perhapsLost, .text, "AXTextArea", "com.apple.Safari", noField: true) == .inserted)
        #expect(result(.unsure, .unknown, "AXGroup", "com.google.Chrome") == .unsure, "Google Docs: a cursor that never moves")
        #expect(result(.unsure, .unknown, nil, "com.readdle.SparkDesktop.appstore", noField: true) == .unsure && result(.perhapsLost, .unknown, nil, "com.googlecode.iterm2") == .unsure)
    }
    @Test func leavesNewerCopiesAlone() {
        let board = NSPasteboard.withUniqueName(); defer { board.releaseGlobally() }
        let loan = ClipboardLoan("new", on: board)
        #expect(loan.isCurrent)
        board.clearContents(); board.setString("copied since", forType: .string)
        #expect(!loan.isCurrent && !loan.wasRead)
        loan.giveBack()
        #expect(board.string(forType: .string) == "copied since")
    }
}

@Suite struct FocusTests {
    @Test func classifies() {
        #expect(Focus.classify(role: "AXTextArea", acceptsText: false) == .text)
        #expect(Focus.classify(role: "AXGroup", acceptsText: true) == .text)
        #expect(Focus.classify(role: "AXButton", acceptsText: false) == .notText)
        #expect(Focus.classify(role: "AXOutline", acceptsText: false) == .notText)
        for unclear in ["AXWebArea", "AXGroup", "AXCell", nil] { #expect(Focus.classify(role: unclear, acceptsText: false) == .unknown) }
    }
}

@Suite struct AudioTests {
    @Test func averagesChannels() {
        let layout = AVAudioChannelLayout(layoutTag: kAudioChannelLayoutTag_DiscreteInOrder | 3)!
        let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 48_000, interleaved: false, channelLayout: layout)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 2)!
        buffer.frameLength = 2
        for c in 0..<3 { for i in 0..<2 { buffer.floatChannelData![c][i] = Float(c + 1) * 0.3 } }
        let mono = AudioRecorder.mono(buffer)!
        #expect(abs(mono.floatChannelData![0][1] - 0.6) < 0.0001)
        #expect(mono.format.channelCount == 1)
        for i in 0..<2 { buffer.floatChannelData![0][i] = 0; buffer.floatChannelData![1][i] = 0.001 }  // during a call
        let call = AudioRecorder.mono(buffer)!  // kept: its memory goes away with it
        #expect(abs(call.floatChannelData![0][1] - 0.9) < 0.0001, "silent channels don't make the voice quieter")
        for c in 0..<3 { for i in 0..<2 { buffer.floatChannelData![c][i] = 0 } }
        let silence = AudioRecorder.mono(buffer)!
        #expect(silence.floatChannelData![0][0] == 0)
    }
}

@Suite @MainActor struct SettingsTests {
    /// Plays both microphones in steps of 0.05 s and tells which one was used: m for the Mac's own, h for the headphones.
    /// # is sound, _ pure silence, . nothing at all. `talking` has no pauses.
    private func used(headphones: String, mac: String, talking: Bool = false) -> String {
        var choice = MicrophoneSwitch(), used = ""
        for (h, m) in zip(headphones, mac) {
            if h != "." { choice.chosen(decibels: h == "#" ? -40 : -120, seconds: 0.05) }
            if m != "." { choice.own(decibels: m == "#" ? -40 : -120, seconds: 0.05); _ = choice.moves(level: talking ? 0.5 : 0, seconds: 0.05) }
            used += choice.usesChosen ? "h" : "m"
        }
        return used
    }
    @Test func movesToTheHeadphonesOnceTheyAreReady() {
        let mac = String(repeating: "#", count: 60)
        let headphones = String(repeating: "_", count: 20) + String(repeating: "#", count: 40)  // ready after one second
        #expect((25...26).contains(Array(used(headphones: headphones, mac: mac)).firstIndex(of: "h") ?? 0))
        // Somebody who never pauses isn't cut off, but nobody waits forever.
        #expect((53...57).contains(Array(used(headphones: headphones, mac: mac, talking: true)).firstIndex(of: "h") ?? 0))
    }
    @Test func aBitOfSoundFromTheHeadphonesIsNotEnough() {
        // Two seconds after the last dictation: a short rest of the old connection, then silence or nothing, then the new one.
        let mac = "__" + String(repeating: "#", count: 58)
        for hole in ["_", "."] {
            let short = used(headphones: "####" + String(repeating: hole, count: 26) + String(repeating: "#", count: 30), mac: mac)
            #expect(!short.dropFirst(7).prefix(23).contains("h") && short.last == "h", "\(short)")
            let long = used(headphones: "############" + String(repeating: hole, count: 18) + String(repeating: "#", count: 30), mac: mac)
            #expect(!long.dropFirst(15).prefix(15).contains("h") && long.last == "h", "\(long)")
        }
    }
    @Test func aClosedMacDoesNotHoldUpTheHeadphones() {
        for mac in ["_", "."] { #expect(used(headphones: "_____###############", mac: String(repeating: mac, count: 20)) == "mmmmmhhhhhhhhhhhhhhh") }
    }
    @Test func copiesEveryChannelOfTheMicrophone() {
        var two: [Float] = [1, 2, 3, 4, 5, 6], one: [Float] = [7, 8, 9]  // a stereo stream and a mono stream
        two.withUnsafeMutableBytes { a in one.withUnsafeMutableBytes { b in
            let list = AudioBufferList.allocate(maximumBuffers: 2); defer { free(list.unsafeMutablePointer) }
            list[0] = AudioBuffer(mNumberChannels: 2, mDataByteSize: 24, mData: a.baseAddress); list[1] = AudioBuffer(mNumberChannels: 1, mDataByteSize: 12, mData: b.baseAddress)
            let copy = MicrophoneInput.copy(list.unsafePointer, rate: 48_000)!, data = copy.floatChannelData!
            #expect(copy.format.channelCount == 3 && copy.frameLength == 3 && copy.format.sampleRate == 48_000)
            #expect((0..<3).map { c in (0..<3).map { data[c][$0] } } == [[1, 3, 5], [2, 4, 6], [7, 8, 9]])
            #expect(AudioRecorder.mono(copy)?.frameLength == 3)
        } }
    }
    @Test @MainActor func opensAtLoginAfterInstalling() {
        let installed = URL(fileURLWithPath: "/Applications/SayPill.app"), image = URL(fileURLWithPath: "/Volumes/SayPill/SayPill.app")
        func check(_ steps: (Settings, () -> Bool) -> Void) -> Int {
            let name = "saypill-login-\(UUID())", store = UserDefaults(suiteName: name)!; defer { store.removePersistentDomain(forName: name) }
            var count = 0
            steps(Settings(store: store, folder: FileManager.default.temporaryDirectory.appendingPathComponent(name)), { count += 1; return true })
            return count
        }
        #expect(check { $0.openAtLoginOnce(isNew: true, app: installed, register: $1); $0.openAtLoginOnce(isNew: true, app: installed, register: $1) } == 1)  // only once, so switching it off lasts
        #expect(check { $0.openAtLoginOnce(isNew: false, app: installed, register: $1) } == 0)  // an update changes nothing
        #expect(check { $0.openAtLoginOnce(isNew: true, app: image, register: $1) } == 0)  // not from the disk image
        #expect(check { $0.openAtLoginOnce(isNew: true, app: image, register: $1); $0.openAtLoginOnce(isNew: false, app: installed, register: $1) } == 1)  // set up from the disk image, installed later
        #expect(check { s, r in s.openAtLoginOnce(isNew: true, app: installed) { false }; s.openAtLoginOnce(isNew: false, app: installed, register: r) } == 1)  // macOS refused, so again
        var shown: [Bool] = []
        let count = check { s, r in
            s.openAtLoginOnce(isNew: true, app: image, register: r); shown.append(s.openAtLogin)
            s.openAtLogin = false; shown.append(s.openAtLogin)
            s.openAtLoginOnce(isNew: true, app: installed, register: r); shown.append(s.openAtLogin)
        }
        #expect(shown == [true, false, false] && count == 0, "on by itself, also before it is installed, and switched off in the setup stays off")
        #expect(Settings.isInstalled(FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications/SayPill.app")))
        #expect(!Settings.isInstalled(FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads/SayPill.app")))
    }
    @Test func survivesARestart() throws {
        let name = "saypill-test-\(UUID())", store = UserDefaults(suiteName: name)!
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { store.removePersistentDomain(forName: name); try? FileManager.default.removeItem(at: folder) }
        let a = Settings(store: store, folder: folder, memory: 16 << 30)
        #expect(a.trigger == .fn && a.modelID == "nano" && a.idleMinutes == 5)
        a.trigger = .rightOption; a.idleMinutes = 0; a.corrections = [Correction(heard: "x", write: "y")]; a.dictionary = ["SayPill"]
        for i in 0..<205 { a.remember("t\(i)") }
        let b = Settings(store: store, folder: folder)
        #expect(b.trigger == .rightOption && b.idleMinutes == 0 && b.corrections.first?.write == "y" && b.dictionary == ["SayPill"])
        #expect(b.history.count == 200 && b.history[0].text == "t204")
        b.keepHistory = false
        #expect(Settings(store: store, folder: folder).history.isEmpty)
    }
}

@Suite @MainActor struct SetupTests {
    private func fresh(_ body: (Settings, UserDefaults, URL) throws -> Void) throws {
        let name = "saypill-setup-\(UUID())", store = UserDefaults(suiteName: name)!, folder = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { store.removePersistentDomain(forName: name); try? FileManager.default.removeItem(at: folder) }
        try body(Settings(store: store, folder: folder), store, folder)
    }
    @Test func newUsersStartClean() throws {
        try fresh { settings, store, folder in
            #expect(settings.corrections.isEmpty && settings.history.isEmpty && settings.setup == .new && settings.language == .auto)
            settings.setup = .done
            #expect(Settings(store: store, folder: folder).setup == .done)
        }
    }
    @Test func smallMacsFreeTheMemorySooner() throws {
        try fresh { _, store, folder in
            #expect(Settings(store: store, folder: folder, memory: 8 << 30).idleMinutes == 1)
            #expect(Settings(store: store, folder: folder, memory: 16 << 30).idleMinutes == 5)
        }
    }
    @Test func continuesWhereSomethingIsMissing() {
        #expect(SetupModel.firstOpen(allowed: false, installed: true) == .permissions)
        #expect(SetupModel.firstOpen(allowed: false, installed: false) == .languages, "the languages come first, so that the downloads run meanwhile")
        #expect(SetupModel.firstOpen(allowed: true, installed: true) == .microphone)
        #expect(SetupModel.firstOpen(allowed: true, installed: true, reading: true) == .reading)
        #expect(SetupModel.firstOpen(allowed: true, installed: true, translating: true) == .translation, "macOS restarted SayPill there")
        #expect(!SetupModel.steps(translates: false).contains(.translation) && SetupModel.steps(translates: true) == SetupModel.Step.allCases)
    }
    @Test func blocksOnlyWhatIsRequired() {
        func can(_ s: SetupModel.Step, _ a: Bool, _ i: Bool, _ d: Bool) -> Bool { SetupModel.canContinue(s, allowed: a, installed: i, downloading: d) }
        #expect(!can(.permissions, false, true, false) && can(.permissions, true, false, false))
        #expect(!can(.languages, true, false, false) && can(.languages, true, false, true) && can(.languages, true, true, false))
        #expect(can(.microphone, true, false, true) && can(.practice, true, true, false))
    }
    @Test func walksThroughAndFinishes() throws {
        try fresh { settings, _, _ in
            let controller = DictationController(settings: settings)
            controller.micAllowed = false; controller.inputAdded = true; controller.keysAllowed = true; controller.fullAccess = false
            var finished = false, loaded: [String] = []
            controller.isHere = { _ in false }; controller.loads = { model, _ in loaded.append(model.id) }
            let setup = SetupModel(controller: controller, from: .welcome) { finished = true }
            #expect(setup.canContinue); setup.next(); setup.back(); #expect(setup.step == .welcome); setup.next()
            #expect(setup.step == .languages && Set(loaded) == [settings.modelID], "the speech model comes without a click")
            controller.downloads[settings.modelID] = 0.2; loaded = []
            setup.next(); #expect(setup.step == .permissions)
            setup.next(); #expect(setup.step == .permissions, "needs every permission")
            controller.micAllowed = true; controller.keysAllowed = false
            setup.next(); #expect(setup.step == .permissions, "macOS wouldn't report Fn")
            controller.keysAllowed = true
            setup.next(); #expect(setup.step == .microphone)
            setup.next(); #expect(setup.step == .practice && !finished)
            setup.back(); #expect(setup.step == .microphone)
            setup.next(); setup.next()
            if controller.languages.translator != nil { #expect(setup.step == .translation && !settings.recognizesChat); setup.next() }
            #expect(setup.step == .reading && !finished && settings.readAloud, "on, so that nobody has to find the switch")
            settings.readAloud = false; setup.back(); setup.next()
            #expect(setup.step == .reading && !settings.readAloud, "whoever turned it off, keeps it off")
            setup.next(); #expect(setup.step == .ready && !finished)
            setup.next(); #expect(finished)
        }
    }
    @Test func hearsAVoiceButNotSilenceOrAClick() throws {
        try fresh { settings, _, _ in
            let setup = SetupModel(controller: DictationController(settings: settings), from: .microphone)
            for _ in 0..<100 { setup.hear(0.02) }
            setup.hear(0.9); setup.hear(0.8); #expect(!setup.heard)
            for _ in 0..<6 { setup.hear(0.4) }
            #expect(setup.heard)
        }
    }
    @Test func practiceBoxGetsTheText() {
        let box = NSTextView(frame: NSRect(x: 0, y: 0, width: 200, height: 50))
        Inserter.type("Hello there.", into: box); Inserter.type("How are you?", into: box)
        #expect(box.string == "Hello there. How are you?")
        box.setSelectedRange(NSRange(location: 0, length: 5)); Inserter.type("Hi", into: box)
        #expect(box.string == "Hi there. How are you?")
    }
    @Test func languageFitsTheModel() throws {
        #expect(SpeechModel.with(id: "nano").languages.count == 14 && SpeechModel.with(id: "parakeet-ultra-coreml").languages.count == 25)
        #expect(SpokenLanguage.allCases.allSatisfy { $0 == .auto || $0.label.count > 2 })
        try fresh { settings, _, _ in
            settings.language = .ja; settings.modelID = "parakeet-ultra-coreml"; #expect(settings.language == .auto)
            settings.language = .de; settings.modelID = "nano"; #expect(settings.language == .de)
        }
    }
    @Test func theModelsFollowTheLanguages() throws {
        try fresh { settings, _, _ in
            let c = DictationController(settings: settings), big = "parakeet-ultra-coreml"; var here: Set = ["nano"]; c.isHere = { here.contains($0.id) }
            var loaded: [String] = []; c.loads = { model, _ in loaded.append(model.id); c.downloads[model.id] = 0 }
            settings.modelID = "nano"
            @MainActor func arrive(_ id: String) { here.insert(id); c.downloads[id] = nil; c.modelArrived(SpeechModel.with(id: id)) }
            c.speak([.de]); #expect(settings.modelID == "nano" && settings.language == .auto && loaded.isEmpty)
            c.speakOnly(true); #expect(settings.language == .de)
            c.speak([.de, .hu]); #expect(settings.modelID == "nano" && settings.language == .auto && loaded == [big] && settings.waitsForSpeech, "German goes on working until the other model is here")
            c.speak([.de]); #expect(c.downloads[big] == nil && !settings.waitsForSpeech, "nobody waits for a model they don't need any more")
            c.speak([.de, .hu]); arrive(big); #expect(settings.modelID == big && !settings.waitsForSpeech)
            c.speak([.de, .en]); #expect(settings.modelID == big, "the model stays if it knows the languages")
            c.speak([.ja]); #expect(settings.modelID == "nano")
            c.speak([.ja, .sv]); #expect(settings.modelID == big && settings.language == .auto, "both listen, see TwoEars")
            // By hand, also after a restart.
            c.speak([.de]); c.use(SpeechModel.with(id: "nano")); DictationController(settings: settings).goOnWaiting(); #expect(settings.modelID == "nano")
            // From the menu of the pill, only among what is here.
            c.speak([.de, .hu]); c.listen(for: .hu); #expect(settings.language == .hu && settings.modelID == big); c.listen(for: .auto); #expect(settings.language == .auto)
            // Nothing is here, as in the setup.
            here = []; loaded = []; c.speak([.sv]); #expect(settings.modelID == big && loaded == [big])
            c.speak([.ja, .sv]); arrive(big); #expect(loaded.contains("nano") && settings.modelID == big, "the second one comes after the first")
            // SayPill was closed meanwhile.
            let next = DictationController(settings: settings); next.isHere = { here.contains($0.id) }; loaded = []; next.loads = { model, _ in loaded.append(model.id) }; next.goOnWaiting()
            #expect(loaded == ["nano"], "the download goes on after a restart")
        }
    }
    @Test func languagesFromEarlierVersionsStay() throws {
        try fresh { _, store, folder in
            @MainActor func now() -> Settings { Settings(store: store, folder: folder) }
            #expect(now().spoken == LanguagePlan.spoken() && !now().hasChosenLanguages, "the languages of this Mac")
            store.set("de", forKey: "language"); #expect(now().spoken == [.de] && now().language == .de)
            store.set("hu", forKey: "waitingLanguage"); store.removeObject(forKey: "spoken"); #expect(now().spoken == [.hu])
            store.removeObject(forKey: "language"); #expect(now().spoken == [.hu] && now().hasChosenLanguages && now().waitsForSpeech, "also after the next start")
        }
        #expect(LanguagePlan.spoken(own: ["de-DE", "en-US", "de-AT", "he-IL"]) == [.de, .en] && LanguagePlan.spoken(own: ["he-IL"]).isEmpty)
        #expect(LanguagePlan.speech(for: []).map(\.id) == ["nano"], "a Mac in a language nobody can dictate")
    }
    @Test func twoModelsOnlyWhenNoneKnowsAll() {
        let all: (SpeechModel) -> Bool = { _ in true }
        #expect(TwoEars([.de, .ja], isHere: all) == nil && TwoEars([.de, .hu], isHere: all) == nil && TwoEars([], isHere: all) == nil && TwoEars([.ja, .sv]) { $0.id == "nano" } == nil)
        let ears = TwoEars([.ja, .sv, .de], isHere: all)!
        #expect(ears.only == ["ja"] && ears.others == ["sv", "de"] && ears.language == .ja)
        #expect(ears.isFirst("はい、わかりました。", "Hai, wakarimashita.") && !ears.isFirst("Ja, det är bra.", "Ja, det är bra.") && !ears.isFirst("", ""))
        #expect(!ears.isFirst("今日は", "Vi ses imorgon klockan åtta vid stationen, och sedan äter vi middag tillsammans."), "a clear sentence of the other model counts more")
    }
    @Test func spaceAndTime() {
        #expect(LanguagePlan.missingSpace(for: 2000, free: 100_000_000_000) == nil && LanguagePlan.missingSpace(for: 2000, free: 4_000_000_000) == 1_000_000_000 && LanguagePlan.missingSpace(for: 2000, free: nil) == nil)
        var pace = DownloadPace(); let start = Date()
        pace.note(0.1, at: start); pace.note(0.11, at: start + 1); #expect(pace.left == nil, "too early to tell")
        pace.note(0.2, at: start + 60); #expect(abs((pace.left ?? 0) - 480) < 1 && DownloadPace.text(pace.left, locale: Locale(identifier: "en")) == "8 min")
        #expect(DownloadPace.text(nil) == nil)
    }
    @Test func practiceNeedsALanguageTheyDontSpeakFirst() {
        #expect(TranslationPractice.language(writes: ["hu", "fr"], spoken: ["de"], needsBig: ["hu"]) == "fr" && TranslationPractice.language(writes: [], spoken: ["de"], needsBig: []) == "en")
        #expect(TranslationPractice.language(writes: [], spoken: ["en", "es"], needsBig: []) == "fr" && TranslationPractice.language(writes: [], spoken: ["en", "es", "fr"], needsBig: []) == "es")
    }
    @Test func unfinishedDownloadsLeaveAfterAWeek() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("saypill-unfinished-\(UUID())"), old = root.appendingPathComponent(".a-download"), model = root.appendingPathComponent("nano")
        for one in [old, model] { try FileManager.default.createDirectory(at: one, withIntermediateDirectories: true) }
        defer { try? FileManager.default.removeItem(at: root) }
        ModelDownloader.removeOldUnfinished(in: root); #expect(FileManager.default.fileExists(atPath: old.path))
        ModelDownloader.removeOldUnfinished(in: root, now: Date() + 8 * 86_400); #expect(!FileManager.default.fileExists(atPath: old.path) && FileManager.default.fileExists(atPath: model.path))
    }
}

@Suite @MainActor struct UpdateTests {
    /// Someone's own build must never replace itself with the published app.
    @Test func ownBuildsNeverLookForUpdates() {
        #expect(!Updates(info: nil).isAvailable)
        #expect(!Updates(info: ["SUFeedURL": "https://example.com/appcast.xml"]).isAvailable)
        #expect(!Updates().isAvailable)
        #expect(Updates(info: ["SUFeedURL": "https://example.com/appcast.xml", "SUPublicEDKey": "key"], start: false).isAvailable)
    }
    @Test func menuCanOpenHistory() {
        let place = SettingsPlace(), settings = SettingsView(controller: DictationController(settings: Settings(store: UserDefaults(suiteName: "saypill-tests-place")!, folder: FileManager.default.temporaryDirectory)), place: place)
        #expect(settings.place.page == .general)
        place.page = .history
        #expect(settings.place.page == .history)
    }
    @Test func fnUse() {
        #expect(FnKey.use(press: 0, dictation: false) == .nothing)
        #expect(FnKey.use(press: 2, dictation: false) == .press && FnKey.use(press: nil, dictation: nil) == .press)  // nil: as Apple set it
        #expect(FnKey.use(press: 0, dictation: true) == .dictation && FnKey.use(press: 0, dictation: nil) == .dictation)
    }
    /// Without access to all apps, SayPill listens to the other keys only while something is being dictated.
    @MainActor @Test func otherKeysOnlyWhileDictating() async {
        let monitor = HotkeyMonitor(trigger: .fn), fn = CGEventFlags.maskSecondaryFn.rawValue
        #expect(!monitor.isRunning && !monitor.listensToOthers)
        _ = monitor.process(.flagsChanged, code: 63, flags: fn, at: 1); #expect(monitor.listensToOthers)
        #expect(monitor.process(.keyDown, code: 49, flags: fn, at: 1.1).actions == [.lock])  // Space
        _ = monitor.process(.keyUp, code: 49, flags: fn, at: 1.2)
        _ = monitor.process(.flagsChanged, code: 63, flags: 0, at: 1.3); #expect(monitor.listensToOthers)
        #expect(monitor.process(.keyDown, code: 0, flags: 0, at: 1.4).actions.isEmpty, "typing during a hands-free dictation is fine")
        #expect(monitor.process(.keyDown, code: 53, flags: 0, at: 1.5).actions == [.cancel]); #expect(!monitor.listensToOthers)  // Esc
        monitor.click(); #expect(monitor.listensToOthers)
        monitor.reset(); #expect(!monitor.listensToOthers)
    }
    @MainActor @Test func forgetsOnlyTheSavedList() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("saypill-list-\(UUID())")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        for name in ["com.apple.IntlDataCache.le", "com.apple.IntlDataCache.le.kbdx", "other"] { try Data([1]).write(to: folder.appendingPathComponent(name)) }
        InputSource.forgetSavedList(in: folder)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["other"])
        InputSource.forgetSavedList(in: folder.appendingPathComponent("missing")); InputSource.forgetSavedList(in: nil)
    }
    /// Waits until the old one is gone, and passes the path on as it is.
    @Test func startsAgainOnlyAfterQuitting() throws {
        let old = Process(); old.executableURL = URL(fileURLWithPath: "/bin/sleep"); old.arguments = ["0.6"]; try old.run()
        var arguments = startAgainArguments(process: old.processIdentifier, app: URL(fileURLWithPath: "/My \"Apps\"/Say Pill.app"))
        arguments[1] = arguments[1].replacingOccurrences(of: "/usr/bin/open", with: "/bin/echo")
        let helper = Process(), pipe = Pipe(), began = Date(); helper.executableURL = URL(fileURLWithPath: "/bin/sh"); helper.arguments = arguments; helper.standardOutput = pipe
        try helper.run(); old.waitUntilExit(); helper.waitUntilExit()
        #expect(String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self) == "/My \"Apps\"/Say Pill.app\n")
        #expect(Date().timeIntervalSince(began) > 0.5)
    }
    /// macOS 27.0 has a bug: it never asks. See InputSource.macOSAsks.
    @Test func avoidsTheMacOSVersionThatNeverAsks() {
        func asks(_ a: Int, _ b: Int, _ c: Int = 0) -> Bool { InputSource.macOSAsks(.init(majorVersion: a, minorVersion: b, patchVersion: c)) }
        #expect(!asks(27, 0) && !asks(27, 0, 1))
        #expect(asks(14, 0) && asks(15, 0) && asks(26, 0) && asks(27, 1) && asks(27, 3, 1) && asks(28, 0))
    }
    /// The setup is only for new people. Everyone else finds the old permission in the settings.
    @Test func modelFilesAreComplete() {
        for model in SpeechModel.everything + [Voice.model] + KokoroPack.allCases.map(\.model) {
            #expect(!model.contents.isEmpty && Set(model.contents.map { ModelDownloader.assetName(model.id, $0.path) }).count == model.contents.count)
            #expect(model.contents.allSatisfy { $0.sha256.count == 64 && $0.size > 0 && !$0.path.split(separator: "/").contains("..") })
            #expect(Int((Double(model.contents.reduce(0) { $0 + $1.size }) / 1_000_000).rounded()) == model.megabytes, "\(model.name)")
        }
    }
    @Test func noticesATemporaryPlace() {
        #expect(!MoveToApplications.isTemporary("/Applications/SayPill.app", readOnly: false))
        #expect(!MoveToApplications.isTemporary("/Volumes/Extern/Applications/SayPill.app", readOnly: false))
        #expect(MoveToApplications.isTemporary("/Volumes/SayPill/SayPill.app", readOnly: true))
        #expect(MoveToApplications.isTemporary("/private/var/folders/x/T/AppTranslocation/1-2/d/SayPill.app", readOnly: false))
    }
    @MainActor @Test func showsTheSetupOnlyToNewPeople() throws {
        #expect(AppDelegate.stateAtLaunch(.new, ready: false) == .new && AppDelegate.stateAtLaunch(.new, ready: true) == .done)
        #expect(AppDelegate.stateAtLaunch(.started, ready: true) == .started && AppDelegate.stateAtLaunch(.done, ready: false) == .done)
        let store = UserDefaults(suiteName: "saypill-tests-setup")!; defer { store.removePersistentDomain(forName: "saypill-tests-setup") }
        store.set("switching", forKey: "setup")  // left over from 0.2
        #expect(Settings(store: store, folder: FileManager.default.temporaryDirectory).setup == .done)
    }
    @Test func strangersCannotUseTheLink() throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("link-\(getpid()).sock").path
        nonisolated(unsafe) var asked = false
        try InputLink.listen(at: path, client: "io.universaleverything.saypill") { _ in asked = true; return .init(.inserted) }
        #expect(throws: (any Error).self) { try InputLink.send(.init(text: "x"), to: path, server: "io.universaleverything.inputmethod.saypill") }
        #expect(!asked)
        #expect(throws: (any Error).self) { try InputLink.send(.init(text: "x"), to: path + "-missing", server: "a") }
        unlink(path)
    }
    @Test func menuOffersTheCheck() {
        #expect(Updates(info: nil).menuTitle == nil)
        #expect(Updates(info: ["SUFeedURL": "https://example.com/appcast.xml", "SUPublicEDKey": "key"], start: false).menuTitle == "Check for Updates…")
    }
    @Test func menuEndsWithTheCheck() {
        let app = AppDelegate(), menu = NSMenu()
        app.updates = Updates(info: ["SUFeedURL": "x", "SUPublicEDKey": "x"], start: false)
        app.menuNeedsUpdate(menu)
        #expect(menu.items.last?.title == "Check for Updates…" && menu.items.last?.action != nil)
        #expect(menu.items.filter { $0.title.contains("Update") }.count == 1 && menu.items.contains { $0.title == "Quit SayPill" })
    }
    @Test func dictationIsNotInterrupted() {
        #expect(!Updates(info: nil, isBusy: { true }).standardUserDriverShouldHandleShowingScheduledUpdate(.empty(), andInImmediateFocus: true))
        #expect(Updates(info: nil, isBusy: { false }).standardUserDriverShouldHandleShowingScheduledUpdate(.empty(), andInImmediateFocus: false))
    }
}

@Suite struct CreditTests {
    /// Every speech model and every package SayPill uses must be credited on the About page.
    @Test func everythingIsCredited() throws {
        for model in SpeechModel.everything + [Voice.model] + KokoroPack.allCases.map(\.model) { #expect(Credit.all.contains { $0.name == model.name }, "\(model.name)") }
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let package = try String(contentsOf: root.appendingPathComponent("Package.swift"), encoding: .utf8)
        #expect(package.components(separatedBy: ".package(").count - 1 == 2, "a new package needs a credit")
        let license = try String(contentsOf: root.appendingPathComponent("Licenses/Apache-2.0.txt"), encoding: .utf8)
        #expect(license.contains("Apache License") && license.contains("Version 2.0"))
        let own = try String(contentsOf: root.appendingPathComponent("LICENSE.md"), encoding: .utf8), notice = try String(contentsOf: root.appendingPathComponent("NOTICE.md"), encoding: .utf8)
        #expect(own.hasPrefix("# PolyForm Shield License 1.0.0") && own.contains(Links.license.absoluteString))
        #expect(notice.hasPrefix("Required Notice: Copyright 2026 Universal Everything GmbH"))
        for credit in Credit.all { #expect(notice.contains(credit.name) && notice.contains(credit.source.absoluteString), "\(credit.name)") }
        for file in Credit.all.compactMap(\.file) { #expect(FileManager.default.fileExists(atPath: root.appendingPathComponent("Licenses/\(file).txt").path), "\(file)") }
    }
    /// Whoever downloads the default voices agrees to these rules, so they must be the first thing in the window.
    @Test func voiceRulesComeFirst() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let license = try String(contentsOf: root.appendingPathComponent("Licenses/OpenRAIL-M.txt"), encoding: .utf8), shown = Credit.rulesFirst(license)
        #expect(shown.hasPrefix("Use Restrictions") && shown.hasSuffix(license) && shown.contains("\n\n(b) For the purpose of exploiting, harming or attempting to exploit or harm minors in any way;\n"))
        let voices = try String(contentsOf: root.appendingPathComponent("Licenses/Kokoro.txt"), encoding: .utf8)
        for name in ["hexgrad", "laishere", "mattmireles", "UniDic Consortium", "ipa-dict", "CharsiuG2P", "jieba", "mozillazg", "g2pW", "Apache License"] { #expect(voices.contains(name), "\(name)") }
    }
}
