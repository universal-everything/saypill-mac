import AVFoundation
import FluidAudio
import Foundation
import os

/// More natural voices for a few languages. Each is a download of its own, and all other languages stay with Supertonic.
enum KokoroPack: String, CaseIterable, Identifiable, Sendable {
    case western = "kokoro-en", japanese = "kokoro-ja", chinese = "kokoro-zh"
    var id: String { rawValue }
    var languages: [String] { switch self { case .western: ["en", "es", "fr"]; case .japanese: ["ja"]; case .chinese: ["zh"] } }
    static func with(_ language: String) -> KokoroPack? { allCases.first { $0.languages.contains(language) } }

    var model: SpeechModel {
        let (contents, megabytes) = switch self { case .western: (ModelFile.kokoroWestern, 253); case .japanese: (ModelFile.kokoroJapanese, 211); case .chinese: (ModelFile.kokoroChinese, 107) }
        return SpeechModel(id: rawValue, name: "Kokoro", note: "", repo: "FluidInference/kokoro-82m-coreml", revision: "", subfolder: "", contents: contents, megabytes: megabytes,
                           credit: "By hexgrad, Apache 2.0. Core ML version by FluidInference.", languages: [], hasCopy: false, finish: { try KokoroFiles.finish(contents, in: $0) },
                           load: { _ in throw ModelDownloader.Failure(errorDescription: "This model can’t listen.") })
    }

    static let key = "naturalVoices"
    /// It needs macOS 15, and Intel Macs are too slow for it.
    static var isPossible: Bool {
        #if arch(arm64)
        if #available(macOS 15, *) { return true }
        #endif
        return false
    }
    /// Without its own voices, SayPill can't read Chinese at all, so those are never off.
    var isActive: Bool {
        if let test = Self.forTests { return test.has.contains(self) }
        return Self.isPossible && (self == .chinese || (UserDefaults.standard.stringArray(forKey: Self.key) ?? []).contains(rawValue)) && model.isInstalled
    }
    /// The voices a test pretends to have, whatever is on the Mac.
    final class Pretended: @unchecked Sendable {
        private let lock = NSLock(); private var all: Set<KokoroPack> = []
        var has: Set<KokoroPack> { get { lock.withLock { all } } set { lock.withLock { all = newValue } } }
    }
    @TaskLocal static var forTests: Pretended?
    /// macOS prepares the voices for every version of SayPill and of macOS again.
    static let preparedKey = "naturalVoicesPrepared"
    var preparation: String { "\(rawValue) \(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "") \(ProcessInfo.processInfo.operatingSystemVersionString)" }
    static func active(for language: String) -> KokoroPack? { with(language).flatMap { $0.isActive && ($0 == .chinese || saved[language] != usual) ? $0 : nil } }
    /// Chosen for a language that should be read with the default voice.
    static let usual = "default"
    private static var saved: [String: String] { UserDefaults.standard.dictionary(forKey: voiceKey) as? [String: String] ?? [:] }

    /// The best ones first, and none that sounds much like another (measured December 2026: af_bella is close to af_heart, am_fenrir to am_puck). The second letter says whether it's a woman or a man.
    static func voices(_ language: String) -> [String] {
        switch language {
        case "en": ["af_heart", "af_kore", "af_sarah", "af_alloy", "am_michael", "am_onyx", "am_puck", "am_eric", "bm_george"]
        // Kokoro has three voices for Spanish and one for French. These from other languages were understood just as well, and the user picked them by ear.
        case "es": ["ef_dora", "if_sara", "af_sky", "hf_beta", "em_alex", "im_nicola", "am_michael", "bm_george"]
        case "fr": ["ff_siwis", "ef_dora", "if_sara", "em_alex", "im_nicola", "bm_george"]
        case "ja": ["jf_alpha", "jf_gongitsune", "jf_nezumi", "jf_tebukuro", "jm_kumo"]
        case "zh": ["zf_001", "zf_002", "zf_003", "zm_010", "zm_009", "zm_011"]
        default: []
        }
    }
    static func isMale(_ voice: String) -> Bool { voice.dropFirst().first == "m" }
    /// The same names as the default voices, instead of Puck and Gongitsune.
    static func name(_ voice: String, _ language: String) -> String {
        let names = isMale(voice) ? Voice.male : Voice.female, place = voices(language).filter { isMale($0) == isMale(voice) }.firstIndex(of: voice) ?? 0
        return names[min(place, names.count - 1)].name
    }
    static let voiceKey = "naturalVoiceNames"
    /// The one chosen for this language. Before that, a woman or a man like the voice for the other languages.
    static func voice(_ language: String, male: Bool, chosen: [String: String]? = nil) -> String? {
        let all = voices(language)
        if let mine = (chosen ?? saved)[language], all.contains(mine) { return mine }
        return all.first { isMale($0) == male } ?? all.first
    }
}

/// The library expects a few files in a form of its own. Made here, so that it never has to go online.
enum KokoroFiles {
    private struct Listed: Encodable { struct LFS: Encodable { let oid: String }; let type = "file", path: String, size: Int64, lfs: LFS
        enum CodingKeys: CodingKey { case type, path, size, lfs } }

    static func finish(_ files: [ModelFile], in folder: URL) throws {
        let base = files.filter { $0.path.contains("/base/") }
        guard let first = base.first, let end = first.path.range(of: "/base/") else { return }
        let root = folder.appendingPathComponent(String(first.path[..<end.lowerBound]))
        // Which files belong to the model, with their fingerprints. The library checks them again.
        let list = base.map { Listed(path: String($0.source!.split(separator: "/", maxSplits: 1)[1]), size: $0.size, lfs: .init(oid: $0.sha256)) }
        try JSONEncoder().encode(list).write(to: root.appendingPathComponent("base-index-v3.json"))
        // Some voices are published as text: 510 numbered rows of 256 numbers.
        for file in files where file.isTemporary {
            let source = folder.appendingPathComponent(file.path), rows = try JSONDecoder().decode([String: [Float]].self, from: Data(contentsOf: source))
            var data = Data(capacity: 510 * 256 * 4)
            for n in 1...510 {
                guard let row = rows[String(n)], row.count == 256 else { throw ModelDownloader.Failure(errorDescription: String(localized: "A downloaded file is damaged.")) }
                row.withUnsafeBytes { data.append(contentsOf: $0) }
            }
            let target = root.appendingPathComponent("voices/" + source.deletingPathExtension().lastPathComponent + ".bin")
            try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: target)
        }
        try? FileManager.default.removeItem(at: folder.appendingPathComponent("voices"))
    }
}

/// What Kokoro can't say by itself, written out.
enum KokoroText {
    static func prepared(_ text: String, language: String) -> String {
        var text = text
        func replace(_ pattern: String, _ new: ([String]) -> String) {
            let expression = try! NSRegularExpression(pattern: pattern, options: .caseInsensitive)
            for match in expression.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
                let parts = (0..<match.numberOfRanges).map { Range(match.range(at: $0), in: text).map { String(text[$0]) } ?? "" }
                text.replaceSubrange(Range(match.range, in: text)!, with: new(parts))
            }
        }
        if language == "zh" { text = text.applyingTransform(StringTransform("Hant-Hans"), reverse: false) ?? text }
        // 25 €, but "€25" too. English is done already.
        let money = ["es": ["€": " euros", "$": " dólares", "£": " libras"], "fr": ["€": " euros", "$": " dollars", "£": " livres"], "ja": ["€": "ユーロ", "$": "ドル", "£": "ポンド", "¥": "円"], "zh": ["€": "欧元", "$": "美元", "£": "英镑", "¥": "元"]][language] ?? [:]
        for (sign, word) in money {
            let sign = NSRegularExpression.escapedPattern(for: sign), number = #"(\d[\d.,]*\d|\d)"#
            replace(sign + #"\s?"# + number) { $0[1] + word }
            replace(number + #"\s?"# + sign) { $0[1] + word }
        }
        // 9:30
        replace(#"(?<![\d:.])([01]?\d|2[0-4]):([0-5]\d)(?![\d:])(\s?[ap]\.?m\b)?"#) { m in
            let hour = String(Int(m[1])!), minute = Int(m[2])!, half = m[3]
            switch language {
            case "en": return hour + (minute == 0 ? (half.isEmpty ? " o’clock" : "") : minute < 10 ? " oh \(minute)" : " \(minute)") + half
            case "es": return hour + (minute == 0 ? " en punto" : " y \(minute)") + half
            case "fr": return "\(hour) heures" + (minute == 0 ? "" : " \(minute)")
            case "ja": return "\(hour)時" + (minute == 0 ? "" : "\(minute)分")
            default: return "\(hour)点" + (minute == 0 ? "" : "\(minute)分")
            }
        }
        // 2.0.1
        // As words, because it skips a zero that stands alone.
        let words = NumberFormatter(); words.numberStyle = .spellOut; words.locale = Locale(identifier: language == "zh" ? "zh-Hans" : language)
        func written(_ number: String) -> String { Int(number).flatMap { words.string(from: $0 as NSNumber) } ?? number }
        let point = ["en": " point ", "es": " punto ", "fr": " point ", "ja": "点", "zh": "点"][language] ?? " "
        replace(#"(?<![\d.])v?(\d{1,3}(?:\.\d{1,3}){2,3})(?![\d.]*\d)"#) { m in m[1].split(separator: ".").map { written(String($0)) }.joined(separator: point) }
        // 15%
        replace(#"(\d[\d.,]*)\s?[%％]"#) { m in
            switch language { case "en": m[1] + " percent"; case "es": m[1] + " por ciento"; case "fr": m[1] + " pour cent"; case "ja": m[1] + "パーセント"; default: "百分之" + m[1] }
        }
        return text
    }

    /// Longer sentences would need three times the memory, and in Japanese it would stay taken. They are split where a speaker would breathe, and `count` says how many sounds a part has.
    static func parts(_ text: String, language: String, count: (String) async throws -> Int) async throws -> [String] {
        let asian = ["ja", "zh"].contains(language), sounds = try await count(text)
        guard sounds > (asian ? 60 : 124) else { return [text] }
        let letters = Array(text), middle = letters.count / 2
        guard letters.count > 9 else { return [text] }
        /// A sign inside a number or an address doesn't count.
        func best(_ signs: String, closing: Bool) -> Int? {
            letters.indices.dropFirst(4).dropLast(4).filter { signs.contains(letters[$0]) && (asian || !closing || letters[$0 + 1].isWhitespace) }.min { abs($0 - middle) < abs($1 - middle) }
        }
        guard let end = best(".!?。！？", closing: true) ?? best(",;:–—、，；：", closing: true) ?? best(asian ? "はがをにで的了和 " : " ", closing: false) ?? (asian ? middle : nil) else { return [text] }
        let first = String(letters[...end]).trimmingCharacters(in: .whitespaces), second = String(letters[(end + 1)...]).trimmingCharacters(in: .whitespaces)
        return try await parts(first, language: language, count: count) + parts(second, language: language, count: count)
    }
}

/// Speaks with Kokoro. Holds one language at a time and lets it go a minute after the last sentence.
actor KokoroHost {
    private var loaded: (language: String, manager: KokoroAneManager)?, timer: Task<Void, Never>?
    private let root: URL, lingers: Duration
    init(root: URL = SpeechModel.root, lingers: Duration = .seconds(60)) { self.root = root; self.lingers = lingers }

    func speak(_ text: String, language: String, voice: String) async throws -> [Float] {
        let manager = try await ready(language), voice = try file(for: voice, language)
        defer { letGoSoon() }
        var sound: [Float] = []
        let parts = try await KokoroText.parts(KokoroText.prepared(text, language: language), language: language) { try await manager.phonemes(for: $0).count }
        for part in parts where part.contains(where: { $0.isLetter || $0.isNumber }) {
            try Task.checkCancellation()
            let new = VoiceHost.trimmed(try Self.converted(try await manager.synthesizeDetailed(text: part, voice: voice, speed: 1).samples))
            if !sound.isEmpty { sound += VoiceHost.silence(0.1) }
            sound += new
        }
        guard !sound.isEmpty else { throw ModelDownloader.Failure(errorDescription: "nothing to say") }
        return sound
    }

    /// The library takes only voices whose file is named after the language. One from another language gets a second name, which takes no space.
    private func file(for voice: String, _ language: String) throws -> String {
        guard let first = ["es": "e", "fr": "f"][language], !voice.hasPrefix(first), let pack = KokoroPack.with(language),
              let source = pack.model.contents.first(where: { $0.path.contains("/base/") }), let end = source.path.range(of: "/base/") else { return voice }
        let name = "\(first)f_\(voice)", folder = root.appendingPathComponent(pack.rawValue + "/" + source.path[..<end.lowerBound] + "/voices"), new = folder.appendingPathComponent(name + ".bin")
        if !FileManager.default.fileExists(atPath: new.path) { try FileManager.default.linkItem(at: folder.appendingPathComponent(voice + ".bin"), to: new) }
        return name
    }

    private func ready(_ language: String) async throws -> KokoroAneManager {
        timer?.cancel()
        if let loaded, loaded.language == language { return loaded.manager }
        guard let pack = KokoroPack.with(language) else { throw ModelDownloader.Failure(errorDescription: "no voice") }
        await free()
        ModelHub.offlineMode = true  // everything is there already
        let variant: KokoroAneVariant = switch language { case "es": .spanish; case "fr": .french; case "ja": .japanese; case "zh": .mandarin; default: .english }
        // The other ways to run it are bigger, stop for seconds in the middle of a text, or crash on some Macs.
        let manager = KokoroAneManager(variant: variant, defaultVoice: KokoroPack.voices(language).first, directory: root.appendingPathComponent(pack.rawValue),
                                       computeUnits: .aneTailCpu, version: .v3, vocoderPrecision: .float16, foldedGenerator: false)
        try await manager.initialize()
        loaded = (language, manager)
        return manager
    }

    /// macOS prepares a new model for this Mac, which takes up to a minute. Better right after the download than in the first text.
    func prepare(_ pack: KokoroPack) async {
        for language in pack.languages {
            guard let voice = KokoroPack.voices(language).first, let samples = Self.samples[language] else { continue }
            for sample in samples { _ = try? await speak(sample, language: language, voice: voice) }
        }
    }
    private static let samples = [
        "en": ["Ready.", "This one is a little longer.", "This one is even longer, so that every part of the voice is ready when you need it."],
        "es": ["Listo.", "Esta frase es más larga, para que toda la voz esté preparada."], "fr": ["Prêt.", "Cette phrase est plus longue, pour que toute la voix soit prête."],
        "ja": ["はい。", "この文は少し長いので、声の準備がすべて整います。"], "zh": ["好。", "这句话长一点，这样声音就全部准备好了。"]]

    private func letGoSoon() {
        timer?.cancel()
        timer = Task { [lingers] in do { try await Task.sleep(for: lingers) } catch { return }; await free() }
    }
    func free() async { let old = loaded?.manager; loaded = nil; await old?.cleanup(); malloc_zone_pressure_relief(nil, 0) }

    /// Kokoro has 24,000 values a second. Everything else in SayPill counts on those of Supertonic.
    static func converted(_ samples: [Float]) throws -> [Float] {
        guard let from = AVAudioFormat(standardFormatWithSampleRate: 24_000, channels: 1), let to = AVAudioFormat(standardFormatWithSampleRate: VoiceHost.sampleRate, channels: 1),
              let converter = AVAudioConverter(from: from, to: to), let input = AVAudioPCMBuffer(pcmFormat: from, frameCapacity: AVAudioFrameCount(max(1, samples.count))),
              let output = AVAudioPCMBuffer(pcmFormat: to, frameCapacity: AVAudioFrameCount(Double(samples.count) * VoiceHost.sampleRate / 24_000) + 1024) else { return [] }
        input.frameLength = AVAudioFrameCount(samples.count)
        samples.withUnsafeBufferPointer { if let first = $0.baseAddress { input.floatChannelData![0].update(from: first, count: samples.count) } }
        var given = false, problem: NSError?
        converter.convert(to: output, error: &problem) { _, status in
            status.pointee = given ? .endOfStream : .haveData; defer { given = true }
            return given ? nil : input
        }
        if let problem { throw problem }
        return Array(UnsafeBufferPointer(start: output.floatChannelData![0], count: Int(output.frameLength)))
    }
}
