import Foundation
import os
import TinySpeech

/// TinyASR by Telegram, for languages that the big speech models don't know or understand less well. One small download for each language, or for a few that belong together.
/// Measured in December 2026 with the FLEURS recordings, wrong words per 100, TinyASR and Parakeet Ultra: Latvian 8 and 18, Slovenian 16 and 22, Estonian 11 and 15,
/// Lithuanian 12 and 16, Bulgarian 8 and 10. Slovak was too close to call, and Hebrew isn't good enough yet (26).
enum SmallModels {
    static let all: [SpeechModel] = [
        pack("lt-lv", [.lv, .lt], 36_807_639, "908d833e27a77289c20ff114b9567e45836d33eb7b79af037df649906b7d6991"),
        pack("bg-sr-hr-bs-sl-mk", [.bg, .sr, .sl], 36_792_910, "5a0818f88129b4ca15a6e5684901329a056661d9b8b8025d69ac8bb242d9d189"),
        pack("hu-fi-et", [.et], 37_774_766, "1a9748a89206e1dd0d34111d36e9c26e6ce81118da9258287601adcaaebca353"),
        pack("nl-sv-no-da-is-af", [.nb], 38_278_216, "f3953e13b986071c11fc333ae6d9ca973fc0a67e9364fb5203e4ac7082e8d234"),
        pack("tr-az", [.tr], 31_313_496, "8c24de3262e4615cb0734a32be7ebf9e48eaddf60d9a9bfd4f95d16bb0691a78"),
        pack("id-ms", [.id_], 31_307_736, "5f4dc3a9a59b4ffbac3dfcef3cbd487c1859cb3967f38c1400e7a85230ae7eac"),
        pack("hi-mr-ur", [.hi], 31_845_582, "e3e961db0dfb0fc7508b70015280a1e7aae97d5a458840ca08b7d475e59a94ed"),
        pack("fa", [.fa], 35_815_690, "88dce8f9af55e337f325834222808017fe5764a35e5a8ac52375b4779808e71f"),
        pack("th-lo", [.th], 36_804_870, "0293cfe94a3a344c308365e348570427d6436f7bcc737da961d69eedc4c2b7d8"),
    ]
    /// Finds where someone speaks, and which language. Every download has its own copy, so that each one can be removed alone.
    private static let voice = "silero_vad.onnx", ear = "tinylid.bin"
    private static func pack(_ file: String, _ languages: [SpokenLanguage], _ size: Int64, _ sha256: String) -> SpeechModel {
        let contents = [ModelFile(path: "\(file).tzf.gz", size: size, sha256: sha256),
                        ModelFile(path: "\(voice).gz", size: 1_936_861, sha256: "4f4fd094f7d05a852d037c5c190c91fd2c0b87047f4f788da63ad7322e7fbc13"),
                        ModelFile(path: "\(ear).gz", size: 3_877_996, sha256: "40237963d6012b31ac8a62a3efe887f0a1a1a07ed6dd99bf0b3e48b739029876")]
        return SpeechModel(id: "tinyasr-\(file)", name: "TinyASR", note: "", repo: "TelegramMessenger/TinyASR", revision: "0b8ad96c026b90e3d47e20fa2b3d7b0c87a68239", subfolder: "models/", contents: contents,
                           megabytes: Int((Double(contents.reduce(0) { $0 + $1.size }) / 1_000_000).rounded()), credit: "By Telegram, Apache 2.0.", languages: languages, hasCopy: false,
                           finish: { folder in for one in contents { try unpack(folder.appendingPathComponent(one.path)) } },
                           load: { try TinyEngine(pack: $0.appendingPathComponent("\(file).tzf"), voice: $0.appendingPathComponent(voice), first: languages[0]) })
    }

    /// The downloads for these languages. `off`: the person chose a big model instead. That only counts if a big one knows the language.
    static func packs(for spoken: [SpokenLanguage], off: Set<String> = []) -> [SpeechModel] {
        spoken.compactMap { one in
            all.first { $0.languages.contains(one) && !(off.contains($0.id) && SpeechModel.all.contains { $0.languages.contains(one) }) }
        }.reduce(into: []) { list, model in if !list.contains(where: { $0.id == model.id }) { list.append(model) } }
    }

    /// Which language someone speaks. Nil if nobody does. Takes about 50 ms for a dictation of 30 seconds.
    /// People can also speak one they didn't choose. `others`: those the big model knows. Because close languages are easy to mix up, one of them has to be much more likely.
    /// Measured in December 2026 with 304 recordings in 19 languages: 10 times costs the chosen languages nothing, and only 2 % of the others went to a small model instead of 20 %. With less than 4 seconds that takes 100 times.
    static func language(of samples: [Float], among languages: [SpokenLanguage], or others: [SpokenLanguage] = [], in folder: URL) -> SpokenLanguage? {
        guard let model = tinyspeech_ear_load(folder.appendingPathComponent(ear).path, folder.appendingPathComponent(voice).path) else { return nil }
        defer { tinyspeech_ear_free(model) }
        // It doesn't know Maltese. That sounds like Arabic and Italian to it.
        let codes = languages.filter { $0 != .mt }.map(code) + (languages.contains(.mt) ? ["ar", "it"].filter { !languages.map(\.rawValue).contains($0) } : [])
        let lead: Float = samples.count < Listening.enough ? 100 : 10
        func hear(_ own: [String], or others: [String], lead: Float) -> String? {
            guard let found = tinyspeech_language(model, samples, samples.count, own.joined(separator: ","), others.joined(separator: ","), 2) else { return nil }
            defer { tinyspeech_free_text(found) }
            return String(cString: found)
        }
        guard var language = hear(codes, or: others.filter { $0 != .mt }.map(code), lead: lead) else { return nil }
        // Swedish is seldom 10 times more likely than Norwegian, but Norwegian never sounds like Swedish. Measured with 23 Swedish recordings and 12 Norwegian ones, also cut into pieces from 4 seconds on:
        // with twice as likely, 18 of the 23 are heard as Swedish instead of 5, and none of the Norwegian pieces are.
        if language == code(.nb), others.contains(.sv), samples.count >= Listening.enough { language = hear([language], or: [code(.sv)], lead: 2) ?? language }
        return (languages + others).first { code($0) == language } ?? (languages.contains(.mt) ? .mt : nil)
    }
    /// A short sound, when one language is much more likely. Nil without the files for it, or with Maltese, which it doesn't know.
    /// Twice as likely, measured with 10 of the small languages: with more, a real change of language goes unnoticed, and with less, short German and English words end up there.
    static func language(of samples: [Float], expecting guess: ExpectedLanguage.Guess, in folder: URL) -> SpokenLanguage? {
        let all = ([guess.language] + guess.others).compactMap(SpokenLanguage.init)
        guard all.first?.rawValue == guess.language, !all.contains(.mt), let model = tinyspeech_ear_load(folder.appendingPathComponent(ear).path, folder.appendingPathComponent(voice).path) else { return nil }
        defer { tinyspeech_ear_free(model) }
        guard let found = tinyspeech_language(model, samples, samples.count, code(all[0]), all.dropFirst().map(code).joined(separator: ","), 2) else { return nil }
        defer { tinyspeech_free_text(found) }
        return all.first { code($0) == String(cString: found) }
    }
    private static func code(_ language: SpokenLanguage) -> String { language == .nb ? "no" : language.rawValue }

    /// Serbian has two alphabets. SayPill writes the one of the Mac.
    static func writing(_ language: SpokenLanguage, own: [String] = Translation.ownLanguages) -> String {
        language == .sr && own.contains { $0.hasPrefix("sr-Latn") } ? "sr_latn" : code(language)
    }

    /// The files come packed with gzip.
    static func unpack(_ file: URL) throws {
        let data = try Data(contentsOf: file, options: .alwaysMapped), damaged = ModelDownloader.Failure(errorDescription: String(localized: "A downloaded file is damaged."))
        guard data.count > 18, data[0] == 0x1f, data[1] == 0x8b, data[2] == 8, data[3] & 0b1_0110 == 0 else { throw damaged }
        var start = 10
        if data[3] & 8 != 0 { while start < data.count, data[start] != 0 { start += 1 }; start += 1 }  // its old name
        guard start < data.count - 8 else { throw damaged }
        let size = data.suffix(4).reversed().reduce(0) { $0 << 8 | Int($1) }, text = try (data[start..<(data.count - 8)] as NSData).decompressed(using: .zlib) as Data
        guard text.count == size else { throw damaged }
        try text.write(to: file.deletingPathExtension())
        try FileManager.default.removeItem(at: file)
    }
}
extension SpeechModel {
    var isSmall: Bool { id.hasPrefix("tinyasr-") }
}

/// Runs on the processor, one dictation after the other. It hears again what TinyASR left out, see TinySpeech/src/lib.rs.
final class TinyEngine: SpeechEngine, @unchecked Sendable {
    private let speech: OpaquePointer, first: SpokenLanguage
    private let queue = DispatchQueue(label: "io.universaleverything.saypill.tinyasr", qos: .userInitiated)
    init(pack: URL, voice: URL, first: SpokenLanguage) throws {
        guard let speech = tinyspeech_load(pack.path, voice.path, min(4, ProcessInfo.processInfo.activeProcessorCount)) else { throw CocoaError(.fileReadCorruptFile) }
        self.speech = speech; self.first = first
    }
    deinit { tinyspeech_free(speech) }
    func transcribe(_ samples: [Float], language: SpokenLanguage) async throws -> String {
        let code = SmallModels.writing(language == .auto ? first : language)
        return try await withCheckedThrowingContinuation { done in
            queue.async { [self] in
                guard let text = tinyspeech_transcribe(speech, samples, samples.count, code) else { return done.resume(throwing: CocoaError(.featureUnsupported)) }
                defer { tinyspeech_free_text(text) }
                done.resume(returning: String(cString: text))
            }
        }
    }
}

/// Who writes down a dictation: the big model, or for some of the person's languages a small one.
struct Listening: Sendable {
    let model: SpeechModel, language: SpokenLanguage
    let ears: TwoEars?
    /// The person's languages with a small model on this Mac.
    let small: [SpokenLanguage: SpeechModel]
    let spoken: [SpokenLanguage]
    /// What else the big model could write.
    let others: [SpokenLanguage]
    /// The end of a dictation can be too short to tell. Then it is in the language of what came before.
    let before = OSAllocatedUnfairLock<SpokenLanguage?>(initialState: nil)
    static let enough = 4 * 16_000

    init(_ model: SpeechModel, _ language: SpokenLanguage, _ spoken: [SpokenLanguage], off: Set<String> = [], isHere: (SpeechModel) -> Bool = \.isInstalled) {
        self.model = model; self.language = language; self.spoken = spoken
        others = !model.isSmall && isHere(model) ? model.languages.filter { !spoken.contains($0) } : []
        let packs = SmallModels.packs(for: spoken + (language == .auto ? [] : [language]), off: off).filter(isHere)
        small = Dictionary(uniqueKeysWithValues: Set(spoken + [language]).compactMap { one in packs.first { $0.languages.contains(one) }.map { (one, $0) } })
        let rest = spoken.filter { [small] in small[$0] == nil }
        ears = language == .auto && model.id == TwoEars.second.id ? TwoEars(rest, isHere: isHere) : nil
    }
    /// The small model for this sound, with its language. Nil: the big one writes it.
    func small(for audio: [Float], guess: ExpectedLanguage.Guess? = nil) -> (SpeechModel, SpokenLanguage)? {
        guard let any = small.values.first else { return nil }
        if language != .auto { return small[language].map { ($0, language) } }
        guard spoken.count > 1 || !others.isEmpty else { return small[spoken[0]].map { ($0, spoken[0]) } }
        let short = audio.count < Self.enough ? before.withLock { $0 } : nil
        let said = short ?? guess.flatMap { !$0.isSure ? nil : SmallModels.language(of: audio, expecting: $0, in: any.folder) } ?? SmallModels.language(of: Array(audio.prefix(30 * 16_000)), among: spoken, or: others, in: any.folder) ?? (spoken.count == 1 ? spoken[0] : nil)
        if let said, audio.count >= Self.enough { before.withLock { $0 = said } }
        if let said, let pack = small[said] { guess?.said = said.rawValue; return (pack, said) }
        // The big model for this language is still on its way, so the small one has to do.
        return model.isSmall ? spoken.first { small[$0]?.id == model.id }.map { (model, $0) } : nil
    }
}
