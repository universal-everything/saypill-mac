import Foundation
import Testing
@testable import SayPillKit

@MainActor @Suite struct SmallModelTests {
    private let tr = "tinyasr-tr-az", lv = "tinyasr-lt-lv", nano = "nano", big = "parakeet-ultra-coreml"
    private func plan(_ spoken: [SpokenLanguage], now: String? = nil, off: Set<String> = []) -> [String] { LanguagePlan.speech(for: spoken, now: now.map(SpeechModel.with), off: off).map(\.id) }

    @Test func everyoneGetsOnlyWhatTheyNeed() {
        #expect(plan([.tr]) == [tr] && plan([.lv, .lt]) == [lv], "one download for both")
        #expect(plan([.en, .tr]) == [nano, tr] && plan([.tr, .en]) == [tr, nano], "the first language first")
        #expect(plan([.en, .lv], now: big) == [big, lv] && plan([.de, .hu, .tr]) == [big, tr], "the big model stays")
        #expect(plan([.ja, .sv, .th]) == [nano, big, "tinyasr-th-lo"])
        #expect(plan([.en, .de, .sv, .da, .cs, .sk]) == [big] && plan([.en, .de]) == [nano], "no small one where today's models are as good or better")
        #expect(plan([.lv], off: [lv]) == [big] && plan([.tr], off: [tr]) == [tr], "only if a big one knows the language")
        #expect(LanguagePlan.spoken(own: ["nb-NO", "no", "sr-Latn-RS", "tr-TR", "he-IL"]) == [.nb, .sr, .tr])
        let languages = SmallModels.all.flatMap(\.languages)
        #expect(languages.count == 12 && Set(languages).count == 12 && SmallModels.onlyWritten.isSubset(of: Set(languages)))
        #expect(SmallModels.all.allSatisfy { $0.isSmall && (37...44).contains($0.megabytes) && $0.files.contains("tinylid.bin") && $0.files.contains("silero_vad.onnx") && $0.files.count == 3 })
        #expect(SpeechModel.all.filter(\.isSmall).isEmpty)
    }
    @Test func serbianInTheAlphabetOfTheMac() {
        #expect(SmallModels.writing(.sr, own: ["en-US", "sr-Latn-RS"]) == "sr_latn" && SmallModels.writing(.sr, own: ["sr-RS"]) == "sr" && SmallModels.writing(.nb, own: []) == "no" && SmallModels.writing(.tr, own: []) == "tr")
    }

    private func fresh(_ spoken: [SpokenLanguage], model: String, here: Set<String>, _ test: (DictationController, _ arrive: (String) -> Void, _ loaded: () -> [String]) throws -> Void) throws {
        let domain = "saypill-small-\(UUID())", store = UserDefaults(suiteName: domain)!, folder = FileManager.default.temporaryDirectory.appendingPathComponent(domain)
        defer { store.removePersistentDomain(forName: domain); try? FileManager.default.removeItem(at: folder) }
        store.set(spoken.map(\.rawValue), forKey: "spoken"); store.set(model, forKey: "model")
        let c = DictationController(settings: Settings(store: store, folder: folder)); var here = here, loaded: [String] = []
        c.isHere = { here.contains($0.id) }; c.loads = { model, _ in loaded.append(model.id); c.downloads[model.id] = 0 }
        try test(c, { here.insert($0); c.downloads[$0] = nil; c.modelArrived(SpeechModel.with(id: $0)) }, { loaded })
    }
    @Test func theSmallOneComesAlong() throws {
        try fresh([.en], model: nano, here: [nano]) { c, arrive, loaded in
            c.speak([.en, .tr]); #expect(loaded() == [tr] && c.settings.modelID == nano && c.settings.waitsForSpeech, "English goes on working")
            arrive(tr); #expect(c.settings.modelID == nano && !c.settings.waitsForSpeech && c.isInUse(SpeechModel.with(id: tr)) && c.isInUse(SpeechModel.with(id: nano)))
            c.listen(for: .tr); #expect(c.settings.language == .tr && c.settings.modelID == nano); c.listen(for: .auto); #expect(c.settings.language == .auto && c.settings.modelID == nano)
            c.speak([.tr]); #expect(c.settings.modelID == tr && !c.isInUse(SpeechModel.with(id: nano)), "one is enough")
            c.speak([.en]); #expect(c.settings.modelID == nano && loaded() == [tr])
        }
        try fresh([.tr, .en], model: tr, here: []) { c, arrive, loaded in  // the setup of someone new
            c.settle(); #expect(loaded() == [tr]); arrive(tr); #expect(c.settings.modelID == tr && loaded() == [tr, nano]); arrive(nano); #expect(c.settings.modelID == nano && !c.settings.waitsForSpeech)
        }
    }
    /// The setup on a new Mac: its languages are suggested, everything comes by itself, and nobody has to wait for all of it.
    @Test func onboarding() throws {
        for (own, first, then) in [(["tr-TR", "en-TR"], tr, nano), (["nb-NO", "en-US"], "tinyasr-nl-sv-no-da-is-af", nano), (["en-US", "sr-Latn-RS"], nano, "tinyasr-bg-sr-hr-bs-sl-mk"), (["lv-LV", "ru-RU"], lv, big)] {
            let spoken = LanguagePlan.spoken(own: own); #expect(spoken.count == 2)
            try fresh(spoken, model: LanguagePlan.main(LanguagePlan.speech(for: spoken)).id, here: []) { c, arrive, loaded in
                let setup = SetupModel(controller: c, from: .languages)
                #expect(loaded() == [first] && setup.canContinue && c.settings.modelID == first, "\(own)")
                arrive(first); #expect(loaded() == [first, then] && setup.canContinue)
                arrive(then); #expect(c.missingSpeech.isEmpty && !c.settings.waitsForSpeech && c.isInUse(SpeechModel.with(id: first)) && c.isInUse(SpeechModel.with(id: then)))
            }
        }
        // A big model is here already, from another time.
        try fresh([.en, .hi], model: nano, here: [nano]) { c, _, loaded in _ = SetupModel(controller: c, from: .languages); #expect(loaded() == ["tinyasr-hi-mr-ur"]) }
        #expect(Translation.unknownToApple("Ноћас ће бити хладно, а сутра ћемо видети.") == "sr" && Translation.unknownToApple("Утре ще бъде студено.") == nil)
    }
    /// Someone who speaks Latvian has used Parakeet until now.
    @Test func comesOnceByItselfAfterTheUpdate() throws {
        try fresh([.lv, .en], model: big, here: [big]) { c, arrive, loaded in
            c.goOnWaiting(); #expect(loaded() == [lv] && c.settings.modelID == big, "Parakeet writes until it is here"); arrive(lv)
            #expect(c.settings.modelID == big && c.isInUse(SpeechModel.with(id: lv)))
            c.use(SpeechModel.with(id: big)); #expect(!c.isInUse(SpeechModel.with(id: lv)) && c.missingSpeech.isEmpty, "chosen by hand")
            c.goOnWaiting(); #expect(!c.isInUse(SpeechModel.with(id: lv)) && loaded() == [lv])
            c.use(SpeechModel.with(id: lv)); #expect(c.isInUse(SpeechModel.with(id: lv)) && c.settings.modelID == big)
        }
        try fresh([.de, .en], model: nano, here: [nano]) { c, _, loaded in c.goOnWaiting(); #expect(loaded().isEmpty && c.settings.modelID == nano) }
    }
    @Test func whoWrites() {
        let two = [Float](repeating: 0.1, count: 32_000)
        func small(_ model: String, _ language: SpokenLanguage, _ spoken: [SpokenLanguage], off: Set<String> = [], here: Set<String>? = nil) -> (SpeechModel, SpokenLanguage)? {
            Listening(SpeechModel.with(id: model), language, spoken, off: off) { here?.contains($0.id) ?? true }.small(for: two)
        }
        #expect(small(tr, .auto, [.tr])?.1 == .tr && small(nano, .tr, [.en, .tr])?.0.id == tr && small(nano, .en, [.en, .tr]) == nil, "a single language needs no guessing")
        #expect(small(big, .auto, [.lv], off: [lv]) == nil && small(nano, .auto, [.en, .de]) == nil && small(big, .auto, [.lv], here: [big]) == nil)
        // The end of a dictation is like the part before it.
        let one = Listening(SpeechModel.with(id: nano), .auto, [.en, .tr]) { _ in true }; one.before.withLock { $0 = .tr }; #expect(one.small(for: two)?.1 == .tr); one.before.withLock { $0 = .en }; #expect(one.small(for: two) == nil)
        #expect(Listening(SpeechModel.with(id: big), .auto, [.ja, .sv, .th]) { _ in true }.ears == TwoEars([.ja, .sv]) { _ in true }, "two big ones and a small one")
    }
    @Test func unpacks() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("unpack-\(UUID())"), file = folder.appendingPathComponent("text.txt.gz"), text = String(repeating: "Labdien! ", count: 9_000)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true); defer { try? FileManager.default.removeItem(at: folder) }
        for name in [true, false] {
            let plain = folder.appendingPathComponent("text.txt"); try text.write(to: plain, atomically: true, encoding: .utf8)
            let gzip = Process(); gzip.executableURL = URL(fileURLWithPath: "/usr/bin/gzip"); gzip.arguments = [name ? "-N" : "-n", plain.path]; try gzip.run(); gzip.waitUntilExit()
            try SmallModels.unpack(file)
            let now = try String(contentsOf: plain, encoding: .utf8); #expect(now == text && !FileManager.default.fileExists(atPath: file.path))
        }
        try Data(repeating: 7, count: 100).write(to: file); #expect(throws: (any Error).self) { try SmallModels.unpack(file) }
        try Data([0x1f, 0x8b, 8]).write(to: file); #expect(throws: (any Error).self) { try SmallModels.unpack(file) }
    }

    /// People can speak a language they didn't choose, and it comes out in that one. SMALL_EAR=<folder with silero_vad.onnx and tinylid.bin> LANGUAGE_CLIPS=<folder/language/*.f32>
    nonisolated static let ear = ProcessInfo.processInfo.environment["SMALL_EAR"], others = ProcessInfo.processInfo.environment["LANGUAGE_CLIPS"]
    @Test(.enabled(if: ear != nil && others != nil)) func hearsLanguagesNobodyChose() throws {
        let folder = URL(fileURLWithPath: Self.ear!), nano = SpeechModel.with(id: "nano").languages, parakeet = SpeechModel.with(id: "parakeet-ultra-coreml").languages
        func sounds(_ name: String, _ most: Int = 8) throws -> [[Float]] {
            try FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: Self.others!).appendingPathComponent(name).resolvingSymlinksInPath(), includingPropertiesForKeys: nil).filter { $0.pathExtension == "f32" }.sorted { $0.path < $1.path }.prefix(most)
                .map { try Data(contentsOf: $0).withUnsafeBytes { Array($0.bindMemory(to: Float.self)) } }
        }
        func hear(_ sound: [Float], _ spoken: [SpokenLanguage], _ main: some Sequence<SpokenLanguage>) -> SpokenLanguage? { SmallModels.language(of: sound, among: spoken, or: main.filter { !spoken.contains($0) }, in: folder) }
        for (name, language) in [("en_us", SpokenLanguage.en), ("de_de", .de)] {
            for sound in try sounds(name) { for chosen in [SpokenLanguage.tr, .hi, .fa, .lv] { #expect(hear(sound, [chosen], nano) == language && hear(sound, [chosen], parakeet) == language, "\(name), only \(chosen) chosen") } }
        }
        for (name, language) in [("tr_tr", SpokenLanguage.tr), ("nb_no", .nb), ("sr_rs", .sr), ("hi_in", .hi), ("id_id", .id_), ("fa_ir", .fa), ("th_th", .th), ("lt_lt", .lt), ("et_ee", .et), ("bg_bg", .bg)] {
            for sound in try sounds(name) { #expect(hear(sound, [language], nano) == language && hear(sound, [language, .en], parakeet) == language, "\(name) stays") }
        }
        // Swedish and Norwegian are hard to tell apart. Most Swedish is heard, and Norwegian never gets lost.
        let swedish = try sounds("sv_se", 100), heard = swedish.filter { hear($0, [.nb], parakeet) == .sv }.count
        #expect(heard * 10 >= swedish.count * 7, "\(heard) of \(swedish.count)")
        for sound in try sounds("nb_no", 100) { for from in stride(from: 0, to: sound.count - 128_000, by: 128_000) { #expect(hear(Array(sound[from..<from + 128_000]), [.nb, .en], parakeet) == .nb) } }
    }
    /// With real downloads and recordings: SMALL_MODELS=<folder with the .tzf files, silero_vad.onnx and tinylid.bin> SMALL_CLIPS=<folder/language/*.f32>
    nonisolated static let models = ProcessInfo.processInfo.environment["SMALL_MODELS"], clips = ProcessInfo.processInfo.environment["SMALL_CLIPS"]
    @Test(.enabled(if: models != nil && clips != nil), arguments: [("tr-az", "tr_tr", SpokenLanguage.tr), ("fa", "fa_ir", .fa), ("th-lo", "th_th", .th), ("nl-sv-no-da-is-af", "nb_no", .nb), ("bg-sr-hr-bs-sl-mk", "sr_rs", .sr), ("hi-mr-ur", "hi_in", .hi), ("id-ms", "id_id", .id_), ("hu-fi-et", "et_ee", .et), ("lt-lv", "lt_lt", .lt)])
    func realRecordings(_ file: String, _ folder: String, _ language: SpokenLanguage) async throws {
        let models = URL(fileURLWithPath: Self.models!), engine = try TinyEngine(pack: models.appendingPathComponent("\(file).tzf"), voice: models.appendingPathComponent("silero_vad.onnx"), first: language)
        let all = try FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: Self.clips!).appendingPathComponent(folder), includingPropertiesForKeys: nil).filter { $0.pathExtension == "f32" }.sorted { $0.path < $1.path }.prefix(6)
        #expect(all.count == 6)
        for clip in all {
            let sound = try Data(contentsOf: clip).withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }, start = Date()
            #expect(SmallModels.language(of: sound, among: [.en, language, .de], in: models) == language); let found = Date()
            let text = try await engine.transcribe(sound, language: language)
            #expect(text.count > 10 && !text.contains("[…]"), "\(text)")
            print("\(language) \(sound.count / 16_000) s, language \(Int(found.timeIntervalSince(start) * 1000)) ms, text \(Int(Date().timeIntervalSince(found) * 1000)) ms: \(text.prefix(70))")
        }
        let nothing = try await engine.transcribe([Float](repeating: 0, count: 48_000), language: language); #expect(nothing.isEmpty)
    }
}
