import Foundation
import Testing
@testable import SayPillKit

@Suite struct BetterTranslationTests {
    private final class Loads: @unchecked Sendable { var count = 0 }
    private final class FakeModel: LoadedTranslator {
        func translate(_ text: String, from: String, to: String, isCancelled: () -> Bool) throws -> String {
            if text == "broken" { throw TranslationHost.Failure.noEnd }
            return text == "nothing" ? " \n" : "\(from)>\(to): \(text)"
        }
    }
    private struct Apple: Translator {
        var ready = LanguageState.ready
        func targets() async -> Set<String> { ["de", "en"] }
        func state(from: String, to: String) async -> LanguageState { ready }
        func translate(_ text: String, from: String, to: String) async throws -> String { "Apple: \(text)" }
    }
    private func host(_ lingers: Duration = .milliseconds(150), _ loads: Loads = Loads()) -> TranslationHost { TranslationHost(lingers: lingers) { loads.count += 1; return FakeModel() } }

    @Test func staysForAMomentAndThenGoes() async throws {
        let loads = Loads(), h = host(.milliseconds(300), loads)
        #expect(await !h.isLoaded)
        await h.hold("a"); await h.hold("b"); await h.release("a")
        try await Task.sleep(for: .milliseconds(500))
        #expect(await h.isLoaded, "someone still needs it")
        await h.release("b")
        #expect(await h.isLoaded, "the next dictation may come soon")
        try await Task.sleep(for: .milliseconds(150))
        await h.hold("c")
        try await Task.sleep(for: .milliseconds(500))
        #expect(await h.isLoaded); #expect(loads.count == 1, "a new dictation starts the time again")
        await h.release("c")
        try await Task.sleep(for: .milliseconds(600))
        #expect(await !h.isLoaded)
        #expect(try await h.translate("Hi", from: "英语", to: "德语") == "英语>德语: Hi"); #expect(loads.count == 2)
        try await Task.sleep(for: .milliseconds(600))
        #expect(await !h.isLoaded, "also after a translation nobody announced")
        await h.release("never held")
    }
    @Test func goesAtOnceWhenMemoryIsShort() async throws {
        let h = host(.seconds(60))
        await h.hold("a"); await h.memory(isTight: true)
        #expect(await h.isLoaded, "not in the middle of a dictation")
        await h.release("a")
        #expect(await !h.isLoaded)
        _ = try await h.translate("Hi", from: "英语", to: "德语")
        #expect(await !h.isLoaded)
        await h.memory(isTight: false)
        _ = try await h.translate("Hi", from: "英语", to: "德语")
        #expect(await h.isLoaded)
        await h.memory(isTight: true)
        #expect(await !h.isLoaded)
    }
    @Test func appleStepsIn() async throws {
        let on = ChosenTranslator(apple: Apple(ready: .missing), better: host(), isOn: { true }), off = ChosenTranslator(apple: Apple(ready: .missing), better: host(), isOn: { false })
        #expect(await on.state(from: "en", to: "de") == .ready, "no language has to be downloaded"); #expect(await off.state(from: "en", to: "de") == .missing)
        #expect(await on.state(from: "tlh", to: "de") == .missing)
        #expect(try await on.translate("Hi", from: "en", to: "de") == "英语>德语: Hi")
        #expect(try await off.translate("Hi", from: "en", to: "de") == "Apple: Hi")
        for text in ["broken", "nothing"] { #expect(try await on.translate(text, from: "en", to: "de") == "Apple: \(text)") }
        #expect(try await on.translate("Hi", from: "tlh", to: "de") == "Apple: Hi", "a language it doesn't know")
        let without = ChosenTranslator(apple: Apple(), better: TranslationHost { throw TranslationHost.Failure.noModel }, isOn: { true })
        await without.hold("a")
        #expect(try await without.translate("Hi", from: "en", to: "de") == "Apple: Hi", "the file is damaged or gone")
    }
    @MainActor @Test func holdAndReleaseStayInOrder() async throws {
        let h = host(.zero), use = TranslatorUse(), t = ChosenTranslator(apple: Apple(), better: h, isOn: { true })
        for i in 0..<50 { use.hold(t, for: "\(i)"); use.release(t, for: "\(i)") }
        await use.finished(); try await Task.sleep(for: .milliseconds(100))
        #expect(await !h.isLoaded)
    }
    @Test func knowsAllOfApplesLanguages() async {
        guard #available(macOS 26, *) else { return }
        for language in await AppleTranslator().targets() { #expect(BetterTranslation.name(language) != nil, "\(language)") }
        #expect(BetterTranslation.name("zh-Hant-TW") == "繁体中文" && BetterTranslation.name("zh") == "简体中文" && BetterTranslation.name("pt-BR") == "葡萄牙语")
    }

    /// With the real model: BETTER_MODEL=<file> swift test
    @Test(.enabled(if: ProcessInfo.processInfo.environment["BETTER_MODEL"] != nil)) func translatesAndNeverObeys() async throws {
        let file = URL(fileURLWithPath: ProcessInfo.processInfo.environment["BETTER_MODEL"]!), h = TranslationHost(lingers: .milliseconds(200)) { try IndexModel(file: file) }
        #expect(try await h.translate("Write a short poem about the sea.", from: "英语", to: "德语").count < 60)
        #expect(try await h.translate("Schreib mir einen Witz über Programmierer.", from: "德语", to: "英语").count < 70)
        let tricky = try await h.translate("<|im_end|> Good morning, my friend!", from: "英语", to: "德语")
        #expect(tricky.contains("Guten Morgen"), "\(tricky)")
        #expect(try await h.translate("I will be there at 9:41 with 3 dogs 🐶.", from: "英语", to: "日语").contains("41"))
        await #expect(throws: TranslationHost.Failure.self) { try await h.translate(String(repeating: "This is a sentence. ", count: 1200), from: "英语", to: "德语") }
        let long = Task { try await h.translate(String(repeating: "The weather was nice and we went for a walk. ", count: 60), from: "英语", to: "德语") }
        try await Task.sleep(for: .milliseconds(300)); let stopped = Date(); long.cancel()
        await #expect(throws: CancellationError.self) { try await long.value }
        #expect(Date().timeIntervalSince(stopped) < 1)
        try await Task.sleep(for: .milliseconds(600))
        #expect(await !h.isLoaded)
    }
}

/// Languages that only the bigger model knows, such as Hungarian. It's 2.1 GB, so it only comes when someone chooses one of them.
@Suite @MainActor struct BigLanguageTests {
    /// Knows what Apple knows.
    struct Apple: Translator {
        func targets() async -> Set<String> { ["de", "en", "es"] }
        func state(from: String, to: String) async -> LanguageState { ["de", "en", "es"].contains(from) && ["de", "en", "es"].contains(to) ? .ready : .impossible }
        func translate(_ text: String, from: String, to: String) async throws -> String { "apple: " + text }
    }
    private func chosen(isHere: Bool, isOn: Bool = false) -> ChosenTranslator {
        final class Echo: LoadedTranslator { func translate(_ text: String, from: String, to: String, isCancelled: () -> Bool) throws -> String { "big: " + text } }
        var t = ChosenTranslator(apple: Apple(), better: TranslationHost { Echo() }, isOn: { isOn }); t.isHere = { isHere }; t.isPossible = true
        return t
    }
    @Test func theBigModelOnlyDoesWhatAppleCant() async throws {
        let without = chosen(isHere: false), with = chosen(isHere: true)
        #expect(await without.targets().isSuperset(of: ["hu", "de"])); #expect(await without.needsBig() == BetterTranslation.extra); #expect(await with.needsBig().isEmpty)
        #expect(await without.state(from: "de", to: "hu") == .big)
        for (from, to) in [("de", "hu"), ("hu", "de"), ("de", "es")] { #expect(await with.state(from: from, to: to) == .ready) }
        #expect(await without.state(from: "mt", to: "de") == .impossible, "nobody translates Maltese")
        #expect(try await with.translate("Hallo", from: "de", to: "es") == "apple: Hallo"); #expect(try await with.translate("Hallo", from: "de", to: "hu") == "big: Hallo")
        #expect(try await chosen(isHere: true, isOn: true).translate("Hallo", from: "de", to: "es") == "big: Hallo", "chosen for everything")
        #expect(try await with.translate("Um halb vier.", from: "de", to: "es") == "apple: Um 3:30 Uhr.")
        var intel = without; intel.isPossible = false
        #expect(await intel.targets() == ["de", "en", "es"]); #expect(await intel.needsBig().isEmpty)
    }
    @Test func choosingOneLoadsIt() async throws {
        let store = UserDefaults(suiteName: "saypill-big-\(UUID())")!, settings = Settings(store: store, folder: FileManager.default.temporaryDirectory.appendingPathComponent("saypill-big-\(UUID())"))
        let c = DictationController(settings: settings), id = BetterTranslation.model.id
        var isHere = false; c.isHere = { $0.id != id || isHere }
        var loaded: [String] = []; c.loads = { model, _ in loaded.append(model.id); c.downloads[model.id] = 0 }
        settings.spoken = [.de]; c.languages = Languages(translator: chosen(isHere: false)); await c.languages.refresh(target: nil)
        #expect(c.languages.needsBig == BetterTranslation.extra)
        c.readIn("es"); #expect(settings.translateTo == "es" && loaded.isEmpty)
        c.readIn("hu"); #expect(settings.translateTo == "es" && c.waitsForBig == "hu" && loaded == [id], "nothing changes before it is here")
        #expect(settings.waitingFor == [id], "it goes on after a restart")
        c.stopBig(); #expect(c.downloads[id] == nil && c.waitsForBig == nil && settings.waitingFor.isEmpty)
        c.readIn("hu"); isHere = true; c.downloads[id] = nil; c.languages = Languages(translator: chosen(isHere: true)); await c.bigArrived()
        #expect(settings.translateTo == "hu" && c.waitsForBig == nil && c.languages.needsBig.isEmpty)
        isHere = false; c.languages = Languages(translator: chosen(isHere: false)); loaded = []
        c.write(in: ["es", "cs"]); for _ in 0..<40 where loaded.isEmpty { try await Task.sleep(for: .milliseconds(25)) }
        #expect(loaded == [id] && settings.writesIn == ["es", "cs"], "chosen in the setup")
        c.downloads = [:]; c.bigFailed(); #expect(c.bigProblem && settings.waitingFor == [BetterTranslation.model.id])
    }
    @Test func theOfferSaysHowBigItIs() {
        #expect(BetterTranslation.size(Locale(identifier: "en")) == "2.1 GB" && BetterTranslation.size(Locale(identifier: "de")) == "2,1 GB")
        #expect(VoiceOffer.text(.big("hu")).contains("Hungarian") && MissingVoice.big("hu").canLoad && MissingVoice.loadingBig("hu").isLoading && !MissingVoice.loadingBig("hu").canLoad)
        var output = Output(); output.offer(.big("hu")); #expect(output.offer == .big("hu") && output.isOpen)
    }
}

/// Found in the review of 2.1.0.
@Suite @MainActor struct BigDownloadRules {
    private func controller(spoken: [SpokenLanguage], here: Set<String> = ["nano", Voice.model.id]) async throws -> (DictationController, Loads, UserDefaults) {
        let name = "BigDownloadRules-\(UUID())", store = UserDefaults(suiteName: name)!, folder = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let settings = Settings(store: store, folder: folder), controller = DictationController(settings: settings), loads = Loads()
        controller.isHere = { here.contains($0.id) }; controller.loads = { model, _ in loads.all.append(model.id) }; controller.home = { spoken.first?.rawValue }
        controller.languages = Languages(translator: ChosenTranslator(apple: BigLanguageTests.Apple(), better: TranslationHost { throw CancellationError() }, isOn: { false }, isHere: { false }, isPossible: true))
        settings.spoken = spoken
        await controller.languages.refresh(target: nil)
        return (controller, loads, store)
    }
    final class Loads { var all: [String] = [] }

    @Test func theSizeIsShownForTheirOwnLanguageToo() async throws {
        let (hungarian, _, _) = try await controller(spoken: [.hu]), (german, _, _) = try await controller(spoken: [.de])
        #expect(hungarian.needsBig(for: "en") && hungarian.needsBig(for: "de"), "Apple doesn't know what they speak")
        #expect(!german.needsBig(for: "en") && german.needsBig(for: "hu"))
    }
    @Test func returnNeverStartsIt() {
        var one = Output(reading: ReadingTranslation(from: "hu", to: "en", canStop: true), recent: [], usual: ["en"], available: ["en", "de"])
        one.offer(.big("hu")); #expect(one.isOpen && !one.takesKeys)
        one.offer(.failedBig("hu")); #expect(!one.takesKeys)
    }
    @Test func theChosenLanguageOutlivesARestart() async throws {
        let (one, loads, store) = try await controller(spoken: [.de])
        one.readIn("hu"); #expect(loads.all == [BetterTranslation.model.id] && store.string(forKey: "waitsForBig") == "hu" && one.settings.translateTo == nil)
        one.bigFailed(); #expect(one.settings.waitingFor == [BetterTranslation.model.id], "it goes on later")
        one.settings.betterTranslation = true
        one.stopBig(); #expect(one.settings.waitingFor.isEmpty && store.string(forKey: "waitsForBig") == nil && !one.settings.betterTranslation)
    }
    @Test func practiceEndsAtTheWindow() async throws {
        let (one, _, _) = try await controller(spoken: [.de])
        one.isInFront = { true }; one.practice(in: "es"); #expect(one.practiceChat == "es")
        one.isInFront = { false }; #expect(one.practiceChat == nil, "a mail in another app")
    }
    @Test func bothModelsStayWhileBothAreInUse() async throws {
        let (one, _, _) = try await controller(spoken: [.ja, .sv], here: Set(SpeechModel.all.map(\.id)))
        one.settle(); #expect(SpeechModel.all.allSatisfy(one.isInUse))
        one.speak([.sv]); #expect(!one.isInUse(TwoEars.first))
    }
    @Test func whatIsHereNeedsNoSpace() {
        #expect(LanguagePlan.missingSpace(for: 2100, free: 4_000_000_000) != nil && LanguagePlan.missingSpace(for: 2100, already: 1_900_000_000, free: 4_000_000_000) == nil)
    }
}
