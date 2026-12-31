import AVFoundation
import FluidAudio
import NaturalLanguage
import os

/// The computer voices that read the screen. All ten come with one download.
public enum Voice: String, CaseIterable, Identifiable, Sendable {
    case f1 = "F1", f2 = "F2", f3 = "F3", f4 = "F4", f5 = "F5", m1 = "M1", m2 = "M2", m3 = "M3", m4 = "M4", m5 = "M5"
    public var id: String { rawValue }
    /// Our own names for them. Supertone only numbers its voices.
    public var name: String {
        switch self {
        case .f1: return "Emma"; case .f2: return "Clara"; case .f3: return "Nora"; case .f4: return "Mia"; case .f5: return "Ella"
        case .m1: return "Leo"; case .m2: return "Max"; case .m3: return "Theo"; case .m4: return "Hugo"; case .m5: return "Finn"
        }
    }
    // Two lines on purpose: in one declaration, Swift 6.4 gives both lists the first closure, and the male voices disappear.
    static let female = allCases.filter { $0.rawValue.first == "F" }
    static let male = allCases.filter { $0.rawValue.first == "M" }

    /// Downloaded and checked like a speech model, but it speaks instead of listening. The folder name is the one FluidAudio looks for.
    static let model = SpeechModel(id: "supertonic-3", name: "Supertonic 3", note: "Ten natural computer voices that speak 31 languages.",
                                   repo: "FluidInference/supertonic-3-coreml", revision: "2b5b939dfa1bca362c5212dcafeb8aadde90b1bc", subfolder: "", contents: ModelFile.supertonic,
                                   megabytes: 219, credit: "By Supertone, OpenRAIL-M. Core ML version by FluidInference.", languages: [],
                                   load: { _ in throw ModelDownloader.Failure(errorDescription: "This model can’t listen.") })

    /// None on this Mac speaks this language, but it can be downloaded.
    struct Missing: LocalizedError { let language: String; var errorDescription: String? { String(localized: "The voices don’t speak this language") } }
    static func speaks(_ language: String) -> Bool { speaksByDefault(language) || KokoroPack.active(for: language) != nil }
    static func speaksByDefault(_ language: String) -> Bool { Supertonic3Constants.availableLanguages.contains(language) }
    var isMale: Bool { rawValue.first == "M" }
    /// The language to read a text in, or nil if the voice doesn't speak it. Short texts are easy to mistake, so they follow what was read before.
    static func language(of text: String, after previous: String?) -> String? {
        if let previous, text.count < 60 { return previous }
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        guard let found = recognizer.dominantLanguage else { return previous ?? "en" }
        if let small = unknownToMac(text, guess: found) { return small }
        let sure = (recognizer.languageHypotheses(withMaximum: 1)[found] ?? 0) > 0.6
        if !sure { return previous ?? "en" }
        let code = String(found.rawValue.prefix(2))
        return speaks(code) ? code : nil
    }

    /// macOS doesn't recognize these and takes them for Croatian, Turkish or English. Their small words and letters tell.
    static func unknownToMac(_ text: String, guess: NLLanguage) -> String? {
        guard !["pl", "nl", "en", "fr", "es", "it", "de"].contains(guess.rawValue) || text.lowercased().contains(where: "õėųįūģķļņčšžāēī".contains) else { return nil }
        let words = text.lowercased().split { !$0.isLetter }.map(String.init)
        guard words.count >= 6 else { return nil }
        let found = smallWords.map { language, own in (language, words.count { own.words.contains($0) || $0.contains(where: own.letters.contains) }) }.sorted { $0.1 > $1.1 }
        guard let best = found.first, let next = found.dropFirst().first, best.1 >= 2, best.1 * 7 >= words.count, best.1 >= next.1 * 2 else { return nil }
        return best.0
    }
    /// Only words and letters that the other languages of the voices don't have.
    private static let smallWords: [String: (words: Set<String>, letters: Set<Character>)] = [
        "sl": (["ki", "pa", "tudi", "še", "že", "kot", "pri", "lahko", "ker", "bodo", "vse", "kaj", "če", "brez", "ko", "sem", "tem", "zelo", "med", "kjer", "vsak", "naj", "kateri", "katere", "katera", "jih", "jo", "potem", "tukaj", "vedno", "preden", "dokler", "ampak", "torej", "nič", "dveh", "zdaj", "kadar", "več", "tega", "teh", "pred", "zato", "ter", "nekaj", "nato", "vašega", "in", "ga", "bo", "vašem", "vašega", "jezika", "besedilo", "besedila", "kje", "sami", "drugih", "izberite", "nato"], []),
        "et": (["ei", "kui", "või", "ning", "oma", "aga", "see", "seda", "selle", "siis", "ka", "mis", "kus", "teie", "mida", "ainult", "kõik", "pole", "üks", "saab", "nii", "et", "iga", "juba", "ära", "sind", "sinu", "sa", "kuid", "välja", "saate", "on", "ja", "mille", "kuidas", "teda", "teise", "peale", "enne", "pärast", "vaid", "nende", "need", "veel", "olla", "olete", "saa", "te", "ta", "teil", "teksti", "uuesti", "eesti"], ["õ"]),
        "lv": (["un", "ir", "nav", "bet", "arī", "kā", "lai", "tas", "kas", "vai", "jūs", "jūsu", "var", "tikai", "tiek", "pēc", "šis", "ar", "uz", "no", "par", "ja"], ["ā", "ē", "ī", "ū", "ģ", "ķ", "ļ", "ņ"]),
        "lt": (["ir", "yra", "kad", "iš", "į", "tai", "bet", "kaip", "buvo", "jau", "arba", "jūs", "jūsų", "tik", "gali", "nuo", "kai", "ar", "jei", "bus", "šis", "už", "dar", "nes", "galite", "kiekvienas", "kokia", "kuris", "kuri", "tas", "jos", "jie", "čia", "taip", "mes", "savo", "prie", "dėl", "po"], ["ė", "ų", "į", "ū"]),
    ]

    /// The voice can say about 110 characters at once and would end each part of a longer sentence like a sentence of its own.
    /// So long sentences are split where a speaker would breathe, and a comma keeps the voice up.
    static func parts(_ text: String, language: String) -> [String] {
        let limit = ["ko", "ja"].contains(language) ? 80 : 108
        func size(_ s: some StringProtocol) -> Int { s.decomposedStringWithCompatibilityMapping.unicodeScalars.count }
        guard size(text) > limit else { return [text] }
        let joining: Set<String> = ["and", "or", "but", "because", "which", "that", "when", "while", "if", "where", "so", "und", "oder", "aber", "weil", "dass", "wenn", "während", "sondern", "sowie", "denn", "damit", "et", "ou", "mais", "que", "y", "o", "pero", "e", "ma", "che"]
        let words = text.split(whereSeparator: \.isWhitespace)
        guard words.count > 1 else { return [text] }
        let total = Double(text.count)
        var best = 1, cost = Double.infinity, place = 0.0
        for n in 1..<words.count {
            place += Double(words[n - 1].count) + 1
            let end = words[n - 1].last!
            let kind = ".!?;:,–—".contains(end) ? 0 : joining.contains(words[n].lowercased()) ? 0.12 : 0.35
            let new = kind + abs(place / total - 0.5)
            if new < cost { cost = new; best = n }
        }
        var left = words[..<best].joined(separator: " ")
        if !".!?;:,–—-".contains(left.last!) { left += "," }
        return parts(left, language: language) + parts(words[best...].joined(separator: " "), language: language)
    }

    /// The voice can't say these. The patterns are regular expressions.
    private static let abbreviations: [String: [(String, String)]] = [
        "de": [("z\\. ?B\\.", "zum Beispiel"), ("d\\. ?h\\.", "das heißt"), ("u\\. ?a\\.", "unter anderem"), ("ca\\.", "circa"), ("bzw\\.", "beziehungsweise"), ("usw\\.", "und so weiter"), ("Nr\\.", "Nummer"), ("vgl\\.", "vergleiche"), ("ggf\\.", "gegebenenfalls"), ("inkl\\.", "inklusive")],
        "en": [("e\\.g\\.,?", "for example,"), ("i\\.e\\.,?", "that is,"), ("approx\\.", "approximately"), ("vs\\.", "versus")]]

    /// Numbers, prices, dates and times become words: the voices skip digits, mix them up or leave out signs.
    static func spoken(_ text: String, language: String) -> String {
        var text = text
        for (short, long) in abbreviations[language] ?? [] { text = text.replacingOccurrences(of: "(?<![\\p{L}.])" + short + "(?!\\p{L})", with: long, options: .regularExpression) }
        return NumbersAloud.written(text, language: language)
    }
}

/// Turns text into sound. It stays in memory, about 150 MB together with the text recognition (measured December 2026), so that reading starts at once every time.
actor VoiceHost {
    private var loading: Task<Supertonic3Manager, Error>?
    private var styles: [Voice: Supertonic3VoiceStyle] = [:]
    private let root: URL
    let natural: KokoroHost
    init(root: URL = SpeechModel.root) { self.root = root; natural = KokoroHost(root: root) }
    static let sampleRate = Double(Supertonic3Constants.sampleRate)

    func prepare() async throws -> Supertonic3Manager {
        if let loading { return try await loading.value }
        ModelHub.offlineMode = true  // the library may otherwise download its own copy while loading
        let task = Task { [root] in try await Supertonic3Manager.downloadAndCreate(cacheDirectory: root) }
        loading = task
        do { return try await task.value } catch { loading = nil; throw error }
    }

    /// Always at the voice's natural speed. Asked to hurry, it swallows the end of every sentence, so `VoicePlayer` plays faster instead.
    func speak(_ text: String, language: String, voice: Voice, speed: Double = 1, steps: Int = 16, natural useNatural: Bool = true) async throws -> [Float] {
        if useNatural, KokoroPack.active(for: language) != nil, let name = KokoroPack.voice(language, male: voice.isMale) {
            do { return try await natural.speak(Voice.spoken(text, language: language), language: language, voice: name) } catch {
                try Task.checkCancellation()
                Logger(subsystem: "io.universaleverything.saypill", category: "reading").error("natural voice failed: \((error as NSError).domain, privacy: .public) \((error as NSError).code)")
                guard Supertonic3Constants.availableLanguages.contains(language) else { throw error }  // otherwise the usual voice takes over
            }
        }
        let manager = try await prepare()
        if styles[voice] == nil { styles[voice] = try Supertonic3VoiceStyle.load(from: root.appendingPathComponent("\(Voice.model.id)/voice_styles/\(voice.rawValue).json")) }
        var sound: [Float] = []
        for part in Voice.parts(Voice.spoken(text, language: language), language: language) {
            // It sounds a little different every time, and sometimes stops short. Then another try is better.
            var new: [Float] = [], best = -1
            for _ in 0..<3 where best < 70 {
                let take = Self.trimmed(try await manager.synthesize(text: part, language: language, style: styles[voice]!, totalSteps: steps, speed: Float(speed)).samples), fading = Self.fading(take)
                if fading > best { best = fading; new = take }
            }
            if !sound.isEmpty { sound += Self.silence(0.1) }  // a breath at a comma
            sound += new
        }
        return sound
    }
    /// How many milliseconds the sound takes to die away at the end: from the last loud moment to 38 dB below the loudest one.
    static func fading(_ sound: [Float]) -> Int {
        let step = Int(sampleRate / 200)
        guard sound.count > step * 4 else { return 0 }
        let level = stride(from: 0, to: sound.count - step, by: step).map { i in 10 * log10(sound[i..<i + step].reduce(0) { $0 + $1 * $1 } / Float(step) + 1e-12) }
        let top = level.max() ?? 0, loud = level.lastIndex { $0 > top - 12 } ?? 0
        return ((level.indices.first { $0 > loud && level[$0] < top - 38 } ?? level.count) - loud) * 5
    }
    static func silence(_ seconds: Double) -> [Float] { [Float](repeating: 0, count: Int(sampleRate * seconds)) }

    /// The voice puts between a fifth of a second and a whole second of silence around everything it says. Takes that away, so that all pauses have the length we want, and fades out what is left.
    static func trimmed(_ sound: [Float]) -> [Float] {
        let step = Int(sampleRate / 100)
        guard sound.count > step * 10 else { return sound }
        let power = stride(from: 0, to: sound.count - step + 1, by: step).map { i in sound[i..<i + step].reduce(0) { $0 + $1 * $1 } }
        let limit = (power.max() ?? 0) * 0.00003  // 45 dB below the loudest moment, so quiet endings stay
        guard limit > 0, let first = power.firstIndex(where: { $0 > limit }), let last = power.lastIndex(where: { $0 > limit }) else { return sound }
        var kept = Array(sound[max(0, first - 3) * step..<min(sound.count, (last + 9) * step)])
        let fade = min(kept.count, step * 4)
        for i in 0..<fade { kept[kept.count - 1 - i] *= Float(i) / Float(fade) }
        return kept
    }

    /// The first sentence in every new version of SayPill takes a few seconds, because macOS prepares the model for this Mac. Better before the first text.
    func warmUp() async { _ = try? await speak("Ready.", language: "en", voice: .f1); _ = try? await speak(String(repeating: "This one is longer, so that every part is ready. ", count: 2), language: "en", voice: .f1) }
    func unload() async { loading = nil; styles = [:]; await natural.free() }
}

/// Plays one passage after the other on whatever the Mac uses for sound right now.
@MainActor final class VoicePlayer {
    private var player: AVAudioPlayer?

    /// Returns when the passage is over, or at once when the task is cancelled.
    /// `speed` changes only the speed, not how high the voice is.
    func play(_ samples: [Float], speed: Double = 1, volume: Float = 1) async throws {
        let player = try AVAudioPlayer(data: Self.wav(samples, rate: Int(VoiceHost.sampleRate)))
        player.enableRate = true; player.rate = Float(speed); player.volume = volume
        if begin > 0 { player.currentTime = min(begin, player.duration) }
        self.player = player
        isPaused = false; place = nil
        defer { player.stop(); if self.player === player { self.player = nil; isPaused = false; place = nil } }
        guard player.play() else { throw ModelDownloader.Failure(errorDescription: String(localized: "SayPill can’t play sound right now")) }
        while player.isPlaying || isPaused { try await Task.sleep(for: .milliseconds(20)) }
    }
    var isPlaying: Bool { player?.isPlaying ?? false }
    /// Seconds of the passage that were played.
    var time: Double { place ?? player?.currentTime ?? begin }
    /// Where the next passage starts, if someone jumps into the middle of it.
    var begin = 0.0
    var onSeek: (Double) -> Void = { _ in }
    /// Goes on at another place of the same passage, or stays paused there.
    func seek(to seconds: Double) { begin = seconds; if isPaused { place = seconds } else { player?.currentTime = seconds }; onSeek(seconds) }
    /// The quietest place nearby, so that it doesn't go on in the middle of a word.
    nonisolated static func quiet(_ samples: [Float], near seconds: Double, rate: Double) -> Double {
        let part = Int(rate * 0.03), first = max(Int((seconds - 0.5) * rate), 0), last = min(Int((seconds + 0.5) * rate), samples.count) - part
        guard seconds > 0, part > 0, first < last else { return max(seconds, 0) }
        let best = stride(from: first, to: last, by: part / 2).min { a, b in
            func loud(_ n: Int) -> Float { samples[n..<n + part].reduce(0) { $0 + $1 * $1 } }
            return loud(a) < loud(b)
        }
        return best.map { Double($0 + part / 2) / rate } ?? seconds
    }
    private(set) var isPaused = false
    /// Where it goes on after a pause. macOS doesn't keep it at the end of a passage: once it has taken in the last sound, a paused player jumps back to the beginning, and then plays nothing and never ends.
    private var place: Double?
    /// Goes on later at exactly the same place.
    func pause() {
        guard let player, player.isPlaying else { return }
        let now = player.currentTime
        guard player.isPlaying else { return }  // it ended just now, and the place is the beginning again
        player.pause(); place = now; isPaused = true
    }
    func resume() {
        guard isPaused, let player else { return }
        isPaused = false; player.stop()
        guard let place, player.duration - place > 0.02 else { self.place = nil; return }  // nothing is left, so the passage is over
        player.currentTime = place; player.play(); self.place = nil
    }
    /// How loud it is right now, for the pill.
    var level: Float {
        guard let player, player.isPlaying else { return 0 }
        if !player.isMeteringEnabled { player.isMeteringEnabled = true }
        player.updateMeters()
        return min(1, max(0, (player.averagePower(forChannel: 0) + 45) / 35))
    }

    nonisolated static func wav(_ samples: [Float], rate: Int) -> Data {
        var data = Data()
        func add<T: FixedWidthInteger>(_ v: T) { withUnsafeBytes(of: v.littleEndian) { data.append(contentsOf: $0) } }
        let size = UInt32(samples.count * 2)
        data.append(contentsOf: Array("RIFF".utf8)); add(36 + size); data.append(contentsOf: Array("WAVEfmt ".utf8))
        add(UInt32(16)); add(UInt16(1)); add(UInt16(1)); add(UInt32(rate)); add(UInt32(rate * 2)); add(UInt16(2)); add(UInt16(16))
        data.append(contentsOf: Array("data".utf8)); add(size)
        samples.map { Int16(max(-1, min(1, $0)) * 32767).littleEndian }.withUnsafeBytes { data.append(contentsOf: $0) }
        return data
    }
}
