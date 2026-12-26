import class AppKit.NSEvent
import CoreGraphics
import Foundation
import Testing
@testable import SayPillKit

private actor FakeTranslator: Translator {
    let states: [String: LanguageState], fails: Bool
    var asked: [String] = []
    init(_ states: [String: LanguageState] = [:], fails: Bool = false) { self.states = states; self.fails = fails }
    func targets() async -> Set<String> { ["de", "en", "fr", "ko", "th", "zh"] }
    func state(from: String, to: String) async -> LanguageState { states[from] ?? .ready }
    func translate(_ text: String, from: String, to: String) async throws -> String {
        if fails { throw CocoaError(.featureUnsupported) }
        asked.append(text)
        return "\(from)→\(to): \(text)"
    }
}

@Suite struct TranslationTests {
    @Test func decidesWhatToDo() {
        #expect(ReadingPlan.make(found: "de", target: "de", state: .ready) == .original("de"), "already in that language")
        #expect(ReadingPlan.make(found: "ko", target: "de", state: .ready) == .translate(from: "ko"))
        #expect(ReadingPlan.make(found: "ko", target: "de", state: .missing) == .missing("ko"))
        #expect(ReadingPlan.make(found: "ko", target: "de", state: .missing, declined: true) == .original("ko"), "offered before")
        #expect(ReadingPlan.make(found: "et", target: "de", state: .impossible) == .original("et"))
        #expect(ReadingPlan.make(found: "zh-Hans", target: "de", state: .ready) == .translate(from: "zh-Hans"), "the voices needn't speak it")
        #expect(ReadingPlan.make(found: "zh-Hans", target: "de", state: .impossible) == .cannotSpeak)
        #expect(ReadingPlan.make(found: "th", target: "de", state: .missing, declined: true) == .cannotSpeak)
    }
    @Test func findsTheLanguageToTranslate() {
        let german = "Wir haben die Unterlagen geprüft und schicken sie bis Donnerstag."
        #expect(Translation.language(of: german, after: "ko") == "de")
        #expect(Translation.language(of: "도서관 이용 안내", after: "de") == "ko", "short, but with other letters")
        #expect(Translation.language(of: "Overview", after: "de") == "de" && Translation.language(of: "Overview", after: "ko") != "ko")
        #expect(Translation.language(of: "Info", after: nil, before: german) == "de", "a short heading belongs to the text below it")
        #expect(Translation.language(of: "我们已经检查了这些文件，并将在星期四之前发送给您。", after: "de") == "zh-Hans")
        #expect(Translation.language(of: "12:30", after: nil) == "en")
    }
    /// macOS takes the first for Finnish, and the translation was invented.
    @Test(arguments: [("et", "Linnavolikogu arutas eile uut rattateed jõe ääres ja kiitis kavandid heaks, ehitus algab kevadel."), ("lt", "Miesto taryba vakar aptarė naują dviračių taką palei upę ir patvirtino planus, statybos prasidės pavasarį."),
                      ("lv", "Pilsētas dome vakar apsprieda jauno veloceliņu gar upi un apstiprināja plānus, būvniecība sāksies pavasarī."), ("mt", "Il-kunsill tal-belt iddiskuta lbieraħ il-passaġġ il-ġdid għar-roti ħdejn ix-xmara u approva l-pjanijiet."),
                      ("fi", "Kaupunginvaltuusto keskusteli eilen uudesta pyörätiestä joen varrella ja hyväksyi suunnitelmat."), ("pt", "As opções não são muitas, mas as eleições põem questões importantes a todos os cidadãos.")])
    func knowsLanguagesThatMacOSMistakes(language: String, text: String) { #expect(Translation.language(of: text, after: nil) == language) }
    @Test func linesOfJapaneseHaveNoSpaces() {
        #expect(Translation.joined("香りが通りに広 がります。 店主は SayPill を使う") == "香りが通りに広がります。店主は SayPill を使う")
        #expect(Translation.joined("다섯 시에 문을") == "다섯 시에 문을")
    }
    @MainActor @Test func theChoiceIsKept() {
        let name = "saypill-translate-test", store = UserDefaults(suiteName: name)!, folder = FileManager.default.temporaryDirectory
        defer { store.removePersistentDomain(forName: name) }
        let settings = Settings(store: store, folder: folder)
        #expect(settings.translateTo == nil, "off until someone chooses a language")
        settings.translateTo = "de"; #expect(Settings(store: store, folder: folder).translateTo == "de")
        settings.translateTo = nil; #expect(Settings(store: store, folder: folder).translateTo == nil)
    }
    @MainActor @Test func offersOnlyWhatWorks() async {
        let languages = Languages(translator: FakeTranslator(["ko": .missing, "th": .missing, "fr": .impossible]))
        languages.want("ko"); languages.want("fr")
        await languages.refresh(target: "de")
        #expect(Set(languages.targets) == ["de", "en", "fr", "ko"], "the voices don't speak Thai or Chinese")
        #expect(Set(languages.missing) == ["ko", "th"] && languages.wanted == ["ko"])
        #expect(languages.suggested(["de-AT", "en-GB", "de-DE", "th"]) == ["de", "en"])
        await languages.refresh(target: nil); #expect(languages.missing.isEmpty)
    }
    /// Before macOS 26 there is no translator.
    @MainActor @Test func oldMacsReadTheOriginal() async {
        let languages = Languages(translator: nil)
        await languages.refresh(target: "de")
        #expect(languages.targets.isEmpty && languages.missing.isEmpty)
        if #available(macOS 26, *) { #expect(Languages.apple != nil) } else { #expect(Languages.apple == nil) }
    }
}

/// The whole way from the screen to the voice, without a sound. Needs the voices on this Mac.
@Suite(.enabled(if: Voice.model.isInstalled), .serialized) @MainActor struct TranslatedReadingTests {
    private struct Page: TextSource {
        let lines: [ScreenLine]
        init(_ texts: [String]) { lines = texts.enumerated().map { ScreenLine(text: $1, box: CGRect(x: 100, y: 100 + CGFloat($0) * 80, width: CGFloat($1.count) * 9, height: 16)) } }
        func look() async throws -> (lines: [ScreenLine], height: CGFloat) { (lines, 800) }
        func scroll(by points: CGFloat, until stopped: () -> Bool) async -> Bool { true }
    }
    private func read(_ texts: [String], _ translation: Translation?) async -> (original: [String], spoken: [String], languages: [String], missing: String?, problem: String?) {
        let reader = ReadAloud(play: { _, _ in }), page = Page(texts)
        var original: [String] = [], spoken: [String] = [], languages: [String] = [], missing: String?, problem: String?
        reader.onPiece = { original.append($0.text) }; reader.onSpoken = { spoken.append($0); languages.append($1) }
        reader.onMissing = { missing = $0 }; reader.onProblem = { problem = $0 }
        reader.start(page, at: CGPoint(x: 110, y: 105), voice: .f1, speed: 1, translation: translation)
        await reader.finished()
        return (original, spoken, languages, missing, problem)
    }
    private let english = "The library is open until eight in the evening on all weekdays.", german = "Wir haben die Unterlagen geprüft und schicken sie bis Donnerstag."

    @Test func translatesOnlyWhatIsForeign() async {
        let r = await read([english, german], Translation(target: "de", translator: FakeTranslator()))
        #expect(r.original == [english, german], "the place on the screen follows the original")
        #expect(r.spoken == ["en→de: " + english, german] && r.languages == ["de", "de"] && r.problem == nil)
    }
    @Test func withoutTranslationNothingChanges() async {
        let r = await read([english, german], nil)
        #expect(r.spoken == [english, german] && r.languages == ["en", "de"])
    }
    @Test func aMissingLanguageStopsOnceAndIsReadInTheOriginalAfterThat() async {
        let first = await read([german, english], Translation(target: "de", translator: FakeTranslator(["en": .missing])))
        #expect(first.missing == "en" && first.spoken == [german] && first.problem == nil)
        let again = await read([german, english], Translation(target: "de", translator: FakeTranslator(["en": .missing]), declined: ["en"]))
        #expect(again.missing == nil && again.spoken == [german, english] && again.languages == ["de", "en"])
    }
    /// Paused in the first passage, the second one waits.
    @Test func nothingIsReadInAPause() async throws {
        var played = 0, states: [ReadingState] = []
        let reader = ReadAloud(play: { _, _ in played += 1; try await Task.sleep(for: .milliseconds(200)) })
        reader.onChange = { states.append($0) }
        reader.togglePause(); #expect(reader.state == .stopped, "nothing to pause")
        reader.start(Page([english, german]), at: CGPoint(x: 110, y: 105), voice: .f1, speed: 1)
        for _ in 0..<600 where played == 0 { try await Task.sleep(for: .milliseconds(20)) }
        reader.togglePause()
        try await Task.sleep(for: .seconds(1.5))
        #expect(played == 1 && reader.state == .paused)
        reader.togglePause()
        await reader.finished()
        #expect(played == 2 && states == [.preparing, .reading, .paused, .reading, .stopped])
    }
    /// A click while the first passage is read: the same passage again in the original, and it stays that way. Another click brings the translation back.
    @Test func translationCanBeStoppedWhileReading() async throws {
        let second = "The market in the old town opens at nine on Saturday mornings."
        var played = 0, spoken: [String] = [], tags: [ReadingTranslation?] = [], states: [ReadingState] = []
        let reader = ReadAloud(play: { _, _ in played += 1; try await Task.sleep(for: .milliseconds(played == 1 || played == 3 ? 20_000 : 150)) })
        reader.onSpoken = { text, _ in spoken.append(text) }; reader.onTranslation = { tags.append($0) }; reader.onChange = { states.append($0) }
        reader.start(Page([english, second]), at: CGPoint(x: 110, y: 105), voice: .f1, speed: 1, translation: Translation(target: "de", translator: FakeTranslator()))
        func wait(for count: Int) async throws { for _ in 0..<600 where played < count { try await Task.sleep(for: .milliseconds(20)) }; try await Task.sleep(for: .milliseconds(700)) }
        try await wait(for: 1)
        #expect(reader.shown == ReadingTranslation(from: "en", to: "de", canStop: true))
        reader.toggleTranslation(); #expect(reader.shown?.isOn == false, "at once, not only when the voice is ready")
        try await wait(for: 3)  // the first again, then the second, both in the original
        #expect(spoken.filter { $0 == english }.count == 1 && spoken.last == second && reader.shown?.isOn == false, "\(spoken)")
        reader.toggleTranslation()
        await reader.finished()
        #expect(spoken.last == "en→de: " + second && played == 4 && reader.shown == nil && tags.last! == nil, "\(spoken)")
        #expect(states == [.preparing, .reading, .stopped], "the pill stays calm")
    }
    @Test func stoppingWhilePausedStaysPaused() async throws {
        var played = 0; let reader = ReadAloud(play: { _, _ in played += 1; try await Task.sleep(for: .milliseconds(played == 1 ? 20_000 : 100)) })
        reader.start(Page([english]), at: CGPoint(x: 110, y: 105), voice: .f1, speed: 1, translation: Translation(target: "de", translator: FakeTranslator()))
        for _ in 0..<600 where played == 0 { try await Task.sleep(for: .milliseconds(20)) }
        reader.togglePause(); reader.toggleTranslation(); try await Task.sleep(for: .seconds(1.2))
        #expect(reader.state == .paused && played == 1); reader.togglePause(); await reader.finished(); #expect(played == 2)
        // Nothing to stop: in the right language already, and after the end.
        reader.toggleTranslation(); #expect(reader.shown == nil && reader.state == .stopped)
        let right = ReadAloud(play: { _, _ in }); var tags: [ReadingTranslation?] = []; right.onTranslation = { tags.append($0) }
        right.start(Page([german]), at: CGPoint(x: 110, y: 105), voice: .f1, speed: 1, translation: Translation(target: "de", translator: FakeTranslator())); await right.finished(); #expect(tags.isEmpty)
    }
    /// Switched off once, it stays off for texts in this language, also after a restart, until someone switches it on again. With real clicks in the pill.
    @Test func offIsRememberedForTheNextText() async throws {
        let name = "saypill-original-\(UUID())", store = UserDefaults(suiteName: name)!, folder = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { store.removePersistentDomain(forName: name); try? FileManager.default.removeItem(at: folder) }
        let settings = Settings(store: store, folder: folder), c = DictationController(settings: settings); settings.translateTo = "de"
        c.reader = ReadAloud(play: { _, _ in try await Task.sleep(for: .seconds(20)) }); c.followReader()
        var spoken: [String] = []; c.reader.onSpoken = { text, _ in spoken.append(text) }
        let bar = BarPanel(controller: c, openSettings: {}); defer { c.reader.stop(); bar.panel.orderOut(nil) }
        func start(_ text: String, _ settings: Settings) async throws {
            spoken = []; c.reader.start(Page([text]), at: CGPoint(x: 110, y: 105), voice: .f1, speed: 1, translation: Translation(target: "de", translator: FakeTranslator()), originals: settings.readInOriginal)
            for _ in 0..<600 where c.reader.state != .reading { try await Task.sleep(for: .milliseconds(20)) }; try await Task.sleep(for: .milliseconds(500))
        }
        func click(right: Bool) async throws {
            let p = CGPoint(x: right ? bar.panel.frame.width - 22 : 22, y: 22)
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] { bar.panel.sendEvent(NSEvent.mouseEvent(with: type, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: bar.panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!); try await Task.sleep(for: .milliseconds(60)) }
            try await Task.sleep(for: .milliseconds(300))
        }
        try await start(english, settings); #expect(spoken == ["en→de: " + english] && c.readingTag?.translation.isOn == true)
        try await click(right: true); #expect(c.reader.state == .paused); try await click(right: true); #expect(c.reader.state == .reading, "the white button pauses and goes on")
        c.toggleReadingTranslation(); #expect(settings.readInOriginal == ["en"])
        try await click(right: false); #expect(c.reader.state == .stopped && c.phase == .idle, "the X stops")
        try await start(english, Settings(store: store, folder: folder)); #expect(spoken == [english] && c.readingTag?.translation.isOn == false, "still off, and the pill says so")
        try await start("La biblioteca está abierta hasta las ocho de la tarde todos los días.", settings); #expect(spoken.first?.hasPrefix("es→de: ") == true, "other languages are still translated")
        try await start(english, settings); c.toggleReadingTranslation(); #expect(settings.readInOriginal.isEmpty)
        try await start(english, settings); #expect(spoken == ["en→de: " + english], "on again")
        settings.readInOriginal = ["en"]; settings.translateTo = "fr"; #expect(settings.readInOriginal.isEmpty, "a fresh start with another language")
    }
    @Test func theTagGrowsUnderTheMouse() {
        let on = ReadingTranslation(from: "en", to: "de", canStop: true); var off = on; off.isOn = false
        let small = ReadingTag(translation: on, isNamed: false), over = ReadingTag(translation: on, isNamed: false, isOver: true), named = ReadingTag(translation: on)
        #expect(small.width == 50 && named.width > 50 && over.width == named.width + 21)
        #expect(ReadingTag(translation: off).name == Translation.name("en") && ReadingTag(translation: off, isOver: true).name == Translation.name("de"))
        #expect(ReadingTag(translation: ReadingTranslation(from: "th", to: "de", canStop: false), isOver: true).width == named.width - 22, "no button if the voices don't speak the original")
        let reading = DictationController.Phase.reading(.reading); #expect(BarView.size(for: reading).width == 170 && BarView.size(for: reading, tag: small).width == 228 && BarView.size(for: .reading(.preparing), tag: small).width == 170)
    }
    @Test func aFailedTranslationReadsTheOriginal() async {
        let r = await read([english], Translation(target: "de", translator: FakeTranslator(fails: true)))
        #expect(r.spoken == [english] && r.languages == ["en"] && r.problem == nil)
        let chinese = await read(["我们已经检查了这些文件，并将在星期四之前把简短的摘要发送给您，如果您有任何问题，请随时与我们联系。"], Translation(target: "de", translator: FakeTranslator(fails: true)))
        #expect(chinese.spoken.isEmpty && chinese.problem != nil)
    }
}
