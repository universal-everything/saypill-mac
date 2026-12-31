import AVFoundation
import Foundation
import Testing
@testable import SayPillKit

/// Nano listens again where a word sounds like one of the user's.
@Suite struct SecondListenTests {
    /// The model isn't there on GitHub.
    static let nano = SpeechModel.with(id: "nano"), isHere = nano.isInstalled
    /// A folder with corpus.json and its sound.
    static let folder = ProcessInfo.processInfo.environment["SAYPILL_OWN_WORDS"]
    struct Corpus: Decodable { struct Item: Decodable { var id: String, kind: String, lang: String, term: String, text: String, file: String }; var terms: [String], items: [Item] }

    private static let sentence = "The cat is coming to dinner, and Sirsha brings the soup."
    @Test func onlyWhatSoundsAlike() {
        func places(_ words: [String], _ text: String = Self.sentence, keep: [String] = []) -> [String] { OwnWords.maybes(words, in: text, keep: keep) { !["sirsha", "Sirsha", "kat", "Kat"].contains($0) }.map { "\(text[$0.range]) \($0.term)" } }
        #expect(places(["Kat"]).contains("cat Kat"))
        #expect(places(["Vogelsteller", "SayPill.com", "", "!"]) == [] && places([]) == [] && places(["Kat"], "") == [])
        #expect(places(["Saoirse"]).contains("Sirsha Saoirse") && places(["Saoirse"], keep: ["sirsha"]) == [], "a shortcut waits for it")
        #expect(places(["Kat"], "Kat is here.") == [] && places(["Kat"], "See cat.com or tom@cat.com.") == [], "right already, and addresses stay")
        #expect(SecondListen.written([.init(range: Self.sentence.range(of: "cat")!, word: "Kat"), .init(range: Self.sentence.range(of: "Sirsha")!, word: "Saoirse")], in: Self.sentence) == "The Kat is coming to dinner, and Saoirse brings the soup.")
    }
    /// The same sound without the word in the list, with it, and an ordinary cat. And no time left: the text is there anyway, as it was.
    @Test(.enabled(if: isHere)) func hearsTheDifference() async throws {
        // All tests run at the same time, so the real 0.4 s can be too short here.
        let engine = try await NanoEngine(folder: Self.nano.folder, patience: 60), slow = try await NanoEngine(folder: Self.nano.folder, patience: 0)
        func write(_ clip: String, _ words: [String], keep: [String] = [], _ e: NanoEngine) async throws -> String { try await e.transcribe(Self.read(Bundle.module.url(forResource: clip, withExtension: "wav", subdirectory: "Clips")!.path), language: .auto, own: .init(words: words, keep: keep)) }
        #expect(try await write("kat", [], engine).lowercased().contains("cat "))
        #expect(try await write("kat", ["Vogelsteller", "Kat"], engine).contains("Kat "))
        #expect(try await write("kat", ["Kat"], keep: ["cat"], engine).lowercased().contains("cat "))
        for clip in ["cat", "hamlet"] { #expect(try await write(clip, ["Vogelsteller", "Kat"], engine).lowercased().contains("the cat "), "\(clip)") }
        #expect(try await write("kat", ["Kat"], slow).lowercased().contains("cat ") && SecondListen.patience <= 0.5)
    }
    /// The left sides are what the model really wrote when computer voices said these words. The iPhone app has the same list.
    @MainActor @Test func bothRulesTogether() {
        let words = ["LUKSO", "SayPill", "Universal Everything", "Siobhan", "Supabase", "Vercel", "Wieczorek", "FluidAudio", "Kaithlyn", "Mayrhofer", "Kathrin", "Yilmaz", "Mark", "Bill", "Luca", "Haas", "Notion", "SayPill.com"]
        for (heard, right) in [("Wir bauen das Projekt auf Luke so auf.", "Wir bauen das Projekt auf LUKSO auf."), ("The website is hosted on Versal.", "The website is hosted on Vercel."), ("Tell Week Zorek that the meeting has moved.", "Tell Wieczorek that the meeting has moved."),
                               ("Caitlin will send you the slides.", "Kaithlyn will send you the slides."), ("Der Vertrag geht an Frau Jelmas.", "Der Vertrag geht an Frau Yilmaz."), ("Luxo's team and Luxo, too.", "LUKSO's team and LUKSO, too."), ("Go to sapil.com today.", "Go to SayPill.com today.")] { #expect(WordList.dictated(words, to: heard) == right) }
        for same in ["You look so good today.", "Can you pay the bill?", "Please mark this as done.", "The super base of the lamp is broken.", "Luke, so nice to see you.", "Der Hase läuft.", "Die Marke ist bekannt.", "Herr Seipel kommt morgen.", ""] { #expect(WordList.dictated(["LUKSO", "Mark", "Bill", "Supabase", "Haas", "SayPill.com"], to: same) == same) }
        #expect(WordList.dictated([], to: "Luxo") == "Luxo")
    }
    /// Five hours of talking with a long list must not make anyone wait. A debug build is many times slower.
    @MainActor @Test func isFast() {
        let many = ["LUKSO", "SayPill"] + (0..<100).map { "Name\($0)bertson" }, text = Array(repeating: "We are building this on Luxo and it works well for everyone here.", count: 100).joined(separator: " "), start = Date()
        #expect(WordList.dictated(many, to: text).components(separatedBy: "LUKSO").count == 101)
        print("OWN WORDS: 1300 words, \(Date().timeIntervalSince(start)) s"); #expect(Date().timeIntervalSince(start) < 20)
    }
    @Test(.enabled(if: folder != nil && isHere), .timeLimit(.minutes(10))) func measure() async throws {
        let corpus = try JSONDecoder().decode(Corpus.self, from: Data(contentsOf: URL(fileURLWithPath: Self.folder!).appendingPathComponent("corpus.json"))), list = corpus.terms, engine = try await NanoEngine(folder: Self.nano.folder)
        func has(_ word: String, _ text: String) -> Bool { text.range(of: "(?<!\\w)\(NSRegularExpression.escapedPattern(for: word))(?!\\w)", options: .regularExpression) != nil }
        var before = 0, after = 0, all = 0, first = 0.0, second = 0.0
        for item in corpus.items {
            let sound = try Self.read(item.file), language = SpokenLanguage(rawValue: item.lang) ?? .auto
            if first == 0 { _ = try await engine.transcribe(sound, language: language, own: .init(words: list)) }
            var t = Date(); let a = try await engine.transcribe(sound, language: language); first += Date().timeIntervalSince(t)
            t = Date(); let b = try await engine.transcribe(sound, language: language, own: .init(words: list)); second += Date().timeIntervalSince(t)
            let old = await MainActor.run { WordList.apply(list, to: a, judge: WordList.spelling(for: a)) }, new = await MainActor.run { WordList.dictated(list, to: b) }
            if !item.term.isEmpty { all += 1; before += has(item.term, old) ? 1 : 0; after += has(item.term, new) ? 1 : 0 }
            for word in list where word != item.term && has(word, new) && !has(word, a) { print("OWN WORDS WRONG \(word) \(has(word, old) ? "(before, too)" : "") | \(item.text) | \(a) | \(new)") }
            if item.kind == "control", a != new { print("OWN WORDS CHANGED | \(a) | \(new)") }
        }
        print("OWN WORDS RESULT \(all) sentences: before \(before), now \(after). Seconds for each: \(first / Double(corpus.items.count)), now \(second / Double(corpus.items.count))")
    }
    static func read(_ path: String) throws -> [Float] {
        let f = try AVAudioFile(forReading: URL(fileURLWithPath: path)), to = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false)!
        let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: AVAudioFrameCount(f.length))!, o = AVAudioPCMBuffer(pcmFormat: to, frameCapacity: AVAudioFrameCount(Double(f.length) * 16_000 / f.fileFormat.sampleRate) + 100)!
        try f.read(into: b); var done = false
        AVAudioConverter(from: f.processingFormat, to: to)!.convert(to: o, error: nil) { _, s in if done { s.pointee = .endOfStream; return nil }; done = true; s.pointee = .haveData; return b }
        return Array(UnsafeBufferPointer(start: o.floatChannelData![0], count: Int(o.frameLength)))
    }
}
