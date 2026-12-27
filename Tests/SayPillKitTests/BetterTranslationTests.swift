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
