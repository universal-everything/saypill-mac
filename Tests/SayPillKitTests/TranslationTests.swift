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
    @Test(.onlyDefaultVoices) func decidesWhatToDo() {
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
    @MainActor @Test(.onlyDefaultVoices) func offersOnlyWhatWorks() async {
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
    private let chinese = "我们已经检查了这些文件，并将在星期四之前把简短的摘要发送给您，如果您有任何问题，请随时与我们联系。"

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
        reader.change(target: "de", originals: ["en"]); #expect(reader.shown?.isOn == false, "at once, not only when the voice is ready")
        try await wait(for: 3)  // the first again, then the second, both in the original
        #expect(spoken.filter { $0 == english }.count == 1 && spoken.last == second && reader.shown?.isOn == false, "\(spoken)")
        reader.change(target: "de", originals: [])
        await reader.finished()
        #expect(spoken.last == "en→de: " + second && played == 4 && reader.shown == nil && tags.last! == nil, "\(spoken)")
        #expect(states == [.preparing, .reading, .stopped], "the pill stays calm")
    }
    /// A page that is longer than its window.
    private final class LongPage: TextSource {
        let texts: [String]; var offset: CGFloat = 0, scrolls: [CGFloat] = []
        init(_ texts: [String]) { self.texts = texts }
        var end: CGFloat { max(CGFloat(texts.count) * 80 + 150 - 500, 0) }
        func look() async throws -> (lines: [ScreenLine], height: CGFloat) {
            (texts.enumerated().map { ScreenLine(text: $1, box: CGRect(x: 100, y: 100 + CGFloat($0) * 80 - offset, width: CGFloat($1.count) * 9, height: 16)) }.filter { $0.box.minY > 0 && $0.box.maxY < 500 }, 500)
        }
        func scroll(by points: CGFloat, until stopped: () -> Bool) async -> Bool { scrolls.append(points); offset = min(max(offset + points, 0), end); return true }
    }
    /// The arrow keys: into other passages, within one, several at once, in a pause, and past the end. The page follows both ways.
    @Test func jumps() async throws {
        let numbers = ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve"]
        let page = LongPage(numbers.map { "House number \($0) belongs to a friendly family from the north of the country." })
        var clock = 0.0, plays = 0, finish = false
        let mine = ReadAloud(play: { _, _ in plays += 1; while !finish { try await Task.sleep(for: .milliseconds(5)) }; finish = false })
        mine.line.time = { clock }; mine.player.onSeek = { clock = $0 }
        func house() -> Int { numbers.firstIndex { mine.saying?.text.contains("number \($0) ") == true } ?? -1 }
        func wait(_ count: Int) async throws { for _ in 0..<1000 where plays < count && mine.state != .stopped { try await Task.sleep(for: .milliseconds(10)) }; clock = mine.player.begin }
        mine.start(page, at: CGPoint(x: 110, y: 105), voice: .f1, speed: 1)
        try await wait(1); #expect(house() == 0)
        clock = 2; mine.skip(-10); #expect(plays == 1 && clock == 0, "back to the very beginning")
        clock = 1; mine.skip(10); try await wait(2)
        let there = house(), at = clock; #expect(there > 0 && there < 5 && at < 8, "\(there) at \(at)")
        mine.skip(-10); try await wait(3); #expect(house() == 0 && abs(clock - 1) < 0.9, "exactly the same way back: \(house()) at \(clock)")
        mine.skip(10); mine.skip(10); mine.skip(10); mine.skip(10); try await wait(4)
        let far = house(); #expect(far > there + 3 && page.offset > 0, "\(far), \(page.offset)")
        mine.togglePause(); mine.skip(-10); for _ in 0..<1000 where !(0..<far).contains(house()) { try await Task.sleep(for: .milliseconds(10)) }
        try await Task.sleep(for: .milliseconds(300))
        #expect(mine.state == .paused && plays == 4 && house() < far && house() >= 0, "it stays paused, at the new place")
        mine.togglePause(); try await wait(5); #expect(mine.state == .reading)
        page.scrolls = []; for _ in 0..<8 { mine.skip(-10) }; try await wait(6); #expect(house() == 0 && clock == 0)
        for _ in 0..<500 where page.offset > 40 { try await Task.sleep(for: .milliseconds(10)) }
        #expect(page.offset <= 40 && page.scrolls.contains { $0 < 0 }, "the page goes back up: \(page.offset), \(page.scrolls)")
        finish = true; try await wait(7); #expect(house() == 1, "and from there it reads on")
        for _ in 0..<30 { mine.skip(10) }; for _ in 0..<1000 where mine.state != .stopped { try await Task.sleep(for: .milliseconds(10)) }
        #expect(mine.state == .stopped && plays == 7, "past the end it is over")
        mine.skip(-10); #expect(mine.state == .stopped)
    }
    /// The real player, with silence: it starts in the middle, jumps on, and stays where it is in a pause.
    @Test func thePlayerJumps() async throws {
        let player = VoicePlayer(), silence = VoiceHost.silence(6), start = Date(); player.begin = 2
        let playing = Task { try await player.play(silence) }
        for _ in 0..<200 where !player.isPlaying { try await Task.sleep(for: .milliseconds(10)) }
        #expect(player.time >= 2 && player.time < 3.5, "\(player.time)")
        player.pause(); player.seek(to: 4.5); try await Task.sleep(for: .milliseconds(200)); #expect(player.isPaused && abs(player.time - 4.5) < 0.05, "\(player.time)")
        player.resume(); try await playing.value; #expect(Date().timeIntervalSince(start) < 5)
    }
    @Test func stoppingWhilePausedStaysPaused() async throws {
        var played = 0; let reader = ReadAloud(play: { _, _ in played += 1; try await Task.sleep(for: .milliseconds(played == 1 ? 20_000 : 100)) })
        reader.start(Page([english]), at: CGPoint(x: 110, y: 105), voice: .f1, speed: 1, translation: Translation(target: "de", translator: FakeTranslator()))
        for _ in 0..<600 where played == 0 { try await Task.sleep(for: .milliseconds(20)) }
        reader.togglePause(); reader.change(target: "de", originals: ["en"]); try await Task.sleep(for: .seconds(1.2))
        #expect(reader.state == .paused && played == 1); reader.togglePause(); await reader.finished(); #expect(played == 2)
        // After the end there is nothing to change. In the right language already, there still is a language to choose.
        reader.change(target: "de", originals: []); #expect(reader.shown == nil && reader.state == .stopped)
        let right = ReadAloud(play: { _, _ in }); var tags: [ReadingTranslation?] = []; right.onTranslation = { tags.append($0) }
        right.start(Page([german]), at: CGPoint(x: 110, y: 105), voice: .f1, speed: 1, translation: Translation(target: "de", translator: FakeTranslator())); await right.finished(); #expect(tags == [ReadingTranslation(from: "de", to: nil, isOn: false, canStop: true), nil])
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
            let half = BarView.pillSize(for: c.phase, output: c.output).width / 2 - 22  // the window is wider than the pill while the languages are open
            let p = CGPoint(x: bar.panel.frame.width / 2 + (right ? half : -half), y: 22)
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] { bar.panel.sendEvent(NSEvent.mouseEvent(with: type, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: bar.panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!); try await Task.sleep(for: .milliseconds(60)) }
            try await Task.sleep(for: .milliseconds(300))
        }
        try await start(english, settings); #expect(spoken == ["en→de: " + english] && c.output.chosen == "de")
        try await click(right: true); #expect(c.reader.state == .paused); try await click(right: true); #expect(c.reader.state == .reading, "the white button pauses and goes on")
        c.handle(.toggleTranslation); #expect(settings.readInOriginal == ["en"] && settings.translateTo == "de" && c.output.isOpen)
        try await Task.sleep(for: .milliseconds(600))  // until they are open
        try await click(right: false); #expect(c.reader.state == .stopped && c.phase == .idle, "the X stops")
        try await start(english, Settings(store: store, folder: folder)); #expect(spoken == [english] && c.output.isOn && c.output.chosen == nil, "still off, and the pill says so")
        try await start("La biblioteca está abierta hasta las ocho de la tarde todos los días.", settings); #expect(spoken.first?.hasPrefix("es→de: ") == true, "other languages are still translated")
        try await start(english, settings); c.handle(.toggleTranslation); #expect(settings.readInOriginal.isEmpty)
        try await start(english, settings); #expect(spoken == ["en→de: " + english], "on again")
        settings.readInOriginal = ["en"]; settings.translateTo = "fr"; #expect(settings.readInOriginal.isEmpty, "a fresh start with another language")
    }
    /// The row of a dictation, for the text that is being read. What is chosen there is chosen in the settings too.
    @Test func theLanguageIsChosenInThePill() async throws {
        let name = "saypill-row-\(UUID())", store = UserDefaults(suiteName: name)!, folder = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { store.removePersistentDomain(forName: name); try? FileManager.default.removeItem(at: folder) }
        let settings = Settings(store: store, folder: folder), c = DictationController(settings: settings), translator = FakeTranslator(); c.stepSeconds = 0.3
        c.languages = Languages(translator: translator)
        await c.languages.refresh(target: nil); settings.recentLanguages = ["de", "ko", "fr"]
        c.reader = ReadAloud(play: { _, _ in try await Task.sleep(for: .seconds(20)) }); c.followReader(); defer { c.reader.stop() }
        var spoken: [String] = []; c.reader.onSpoken = { text, _ in spoken.append(text) }
        func wait(_ what: String, _ done: () -> Bool) async throws { for _ in 0..<600 where !done() { try await Task.sleep(for: .milliseconds(20)) }; #expect(done(), "\(what): \(spoken)") }
        func start(_ text: String) async throws {
            c.reader.stop(); spoken = []
            c.reader.start(Page([text]), at: CGPoint(x: 110, y: 105), voice: .f1, speed: 1, translation: Translation(target: settings.translateTo, translator: translator), originals: settings.readInOriginal)
            try await wait("start") { c.reader.state == .reading && c.output.isOn }
        }
        // Off in the settings. Shift switches it on, and the settings follow.
        try await start(english); #expect(spoken == [english] && c.output.choices == [nil, "de", "ko", "fr"] && c.output.chosen == nil, "its own language is no choice")
        c.handle(.toggleTranslation); #expect(c.output.isOpen && c.output.chosen == "de" && settings.translateTo == "de")
        #expect(BarView.size(for: c.phase, output: c.output).height == 44 + LanguageRow.height + 4)
        try await wait("German") { spoken.last == "en→de: " + english }
        // Two steps with Tab: only the language where the person stops is read and stored.
        c.handle(.nextLanguage); c.handle(.nextLanguage); #expect(c.output.chosen == "fr" && settings.translateTo == "de")
        try await wait("French") { spoken.last == "en→fr: " + english }
        #expect(settings.translateTo == "fr" && Settings(store: store, folder: folder).translateTo == "fr" && !spoken.contains { $0.hasPrefix("en→ko") } && c.output.chosen == "fr" && c.output.isOpen)
        // Return takes the language at once, and the arrow keys are free again.
        c.handle(.previousLanguage); #expect(c.output.chosen == "ko"); c.handle(.takeLanguage)
        #expect(!c.output.isOpen && c.output.chosen == "ko" && settings.translateTo == "ko" && c.output.showsName); try await wait("Korean at once") { spoken.last == "en→ko: " + english }
        c.handle(.takeLanguage); #expect(!c.output.isOpen && c.output.chosen == "ko", "without the row, Return does nothing")
        // A click, then "Don't translate": back to how it was.
        c.choose("ko"); #expect(settings.translateTo == "ko" && !c.output.isOpen); try await wait("Korean") { spoken.last == "en→ko: " + english }
        c.choose(nil); #expect(settings.translateTo == nil); try await wait("original") { spoken.last == english }
        // A German text with German chosen: a slip on Shift, and once more, leaves nothing behind.
        settings.translateTo = "de"; settings.readInOriginal = ["it"]; try await start(german); #expect(c.output.chosen == nil)
        c.handle(.toggleTranslation); #expect(settings.translateTo != "de" && settings.translateTo == c.output.chosen)
        c.handle(.toggleTranslation); #expect(settings.translateTo == "de" && settings.readInOriginal == ["it"])
        // Chosen, and stopped at once: it still counts for the next text.
        try await start(english); c.output.choose("de"); c.handle(.nextLanguage); let last = c.output.chosen; c.reader.stop(); #expect(!c.output.isOn && c.phase == .idle)
        try await Task.sleep(for: .milliseconds(600)); #expect(last == nil ? settings.readInOriginal.contains("en") : settings.translateTo == last)
    }
    /// "Don't translate" for a Chinese text, while no voice here speaks Chinese: SayPill offers the download, and reads the original as soon as it's there.
    @Test func aMissingVoiceIsOffered() async throws {
        let voices = KokoroPack.Pretended()
        try await KokoroPack.$forTests.withValue(voices) { try await missingVoice(voices) }
    }
    private func missingVoice(_ voices: KokoroPack.Pretended) async throws {
        let name = "saypill-voice-\(UUID())", store = UserDefaults(suiteName: name)!, folder = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { store.removePersistentDomain(forName: name); try? FileManager.default.removeItem(at: folder) }
        let settings = Settings(store: store, folder: folder), c = DictationController(settings: settings), translator = FakeTranslator(); c.stepSeconds = 0.2; c.rowSeconds = 0.9
        c.languages = Languages(translator: translator); await c.languages.refresh(target: nil); settings.translateTo = "en"; settings.recentLanguages = ["de"]
        c.reader = ReadAloud(play: { _, _ in try await Task.sleep(for: .seconds(20)) }); c.followReader(); defer { c.reader.stop() }
        var spoken: [String] = [], loads = 0; c.reader.onSpoken = { text, _ in spoken.append(text) }; c.getsVoice = { _, pack in #expect(pack == .chinese); loads += 1 }
        func wait(_ what: String, _ done: () -> Bool) async throws { for _ in 0..<600 where !done() { try await Task.sleep(for: .milliseconds(20)) }; #expect(done(), "\(what): \(spoken)") }
        func start() async throws {
            c.reader.stop(); spoken = []
            c.reader.start(Page([chinese]), at: CGPoint(x: 110, y: 105), voice: .f1, speed: 1, translation: Translation(target: settings.translateTo, translator: translator), originals: settings.readInOriginal)
            try await wait("start") { c.reader.state == .reading && c.output.isOn }
        }
        try await start(); #expect(spoken.count == 1 && spoken[0].hasPrefix("zh") && c.output.chosen == "en" && c.output.needsVoice == "zh" && c.output.choices.first == .some(nil))
        // Stepping there with the arrow keys, or a click: the translation goes on, and it goes away by itself.
        c.handle(.toggleTranslation); #expect(c.output.isOpen && c.output.offer == nil); c.handle(.previousLanguage); #expect(c.output.chosen == nil)
        try await wait("offer") { c.output.offer == .download("zh") }; #expect(c.output.chosen == "en" && c.reader.state == .reading && settings.readInOriginal.isEmpty)
        c.handle(.takeLanguage); #expect(loads == 0, "too soon after the first Return")
        try await wait("closes") { !c.output.isOpen }; #expect(loads == 0 && spoken.count == 1 && c.output.offer == nil)
        c.rowSeconds = 2.5  // room for a slow Mac
        // Return, and Return again. The arrow keys are free while it loads.
        c.choose(nil); #expect(c.output.offer == .download("zh") && c.output.takesKeys); try await Task.sleep(for: .milliseconds(600)); c.handle(.takeLanguage)
        #expect(loads == 1 && c.output.offer == .loading("zh") && !c.output.takesKeys)
        try await Task.sleep(for: .milliseconds(2800)); #expect(c.output.offer == .loading("zh"), "stays in sight")
        c.voiceFailed(.chinese); #expect(c.output.offer == .failed("zh")); c.loadVoice(); #expect(loads == 2 && c.output.offer == .loading("zh"))
        voices.has = [.chinese]; c.voiceArrived(.chinese)
        #expect(!c.output.isOpen && c.output.chosen == nil && settings.readInOriginal == ["zh"] && settings.translateTo == "en"); try await wait("original") { spoken.last == chinese }
        // Another language in the meantime counts more.
        voices.has = []; settings.readInOriginal = []; try await start(); c.choose(nil); c.loadVoice(); c.choose("de"); voices.has = [.chinese]; c.voiceArrived(.chinese)
        #expect(settings.readInOriginal.isEmpty && settings.translateTo == "de" && c.output.chosen == "de")
        // Without a translation there is nothing to read, so SayPill says which voice is missing.
        voices.has = []; var needed: String?; c.reader.stop(); c.reader.onNeedsVoice = { needed = $0 }
        c.reader.start(Page([chinese]), at: CGPoint(x: 110, y: 105), voice: .f1, speed: 1, translation: Translation(target: nil, translator: translator)); await c.reader.finished(); #expect(needed == "zh")
    }
    @Test func theRowForReading() {
        let known: Set = ["en", "de", "fr", "es", "it"]
        func row(_ from: String, _ to: String?, isOn: Bool = true, canStop: Bool = true) -> Output { Output(reading: ReadingTranslation(from: from, to: to, isOn: isOn, canStop: canStop), recent: ["it"], usual: ["de", "en"], available: known) }
        #expect(row("en-US", "de").choices == [nil, "de", "it"] && row("en-US", "de").chosen == "de")
        #expect(row("zh-Hans", nil, isOn: false).choices == [nil, "it", "de", "en"])
        var thai = row("th", "de", canStop: false); #expect(thai.choices.first == .some(nil) && thai.needsVoice == "th", "the voices can't read the original, and the row says so when asked")
        thai.toggle(); #expect(thai.isOpen && thai.chosen == "de" && thai.takesKeys)
        thai.move(-1); #expect(thai.chosen == nil); thai.close(); #expect(thai.chosen == "de", "nothing changed")
        thai.offer(.none("th")); #expect(thai.isOpen && thai.chosen == "de" && LanguageRow.width(thai) == VoiceOffer.width(.none("th"))); thai.move(1); #expect(thai.offer == nil && thai.chosen == "de")
        thai.offer(.loading("th")); #expect(thai.isOpen && !thai.takesKeys, "the arrow keys jump while a voice is downloaded")
        thai.follow(row("th", "it", canStop: false)); #expect(thai.offer != nil && thai.chosen == "it"); thai.follow(row("en", "it")); #expect(thai.offer == nil && thai.needsVoice == nil)
        var open = row("en", "de"); open.move(1); open.follow(row("en", "it")); #expect(open.isOpen && open.choices == [nil, "de", "it"] && open.chosen == "it", "nothing moves under the mouse")
        open.follow(row("fr", "de")); #expect(!open.isOpen && !open.choices.contains("fr"), "another language, another row")
        let reading = DictationController.Phase.reading(.reading), on = row("en", "de")
        #expect(BarView.size(for: reading).width == 170 && BarView.size(for: reading, output: on).width == 170 + LanguageTag.width(on) && BarView.size(for: .reading(.preparing), output: on).width == 170)
    }
    @Test func aFailedTranslationReadsTheOriginal() async {
        let r = await read([english], Translation(target: "de", translator: FakeTranslator(fails: true)))
        #expect(r.spoken == [english] && r.languages == ["en"] && r.problem == nil)
        let silent = await KokoroPack.$forTests.withValue(KokoroPack.Pretended()) { await read([chinese], Translation(target: "de", translator: FakeTranslator(fails: true))) }
        #expect(silent.spoken.isEmpty && silent.problem != nil)
    }
}

/// As on a new Mac: only the default voices, whatever has been downloaded here.
struct OnlyDefaultVoices: TestTrait, TestScoping {
    func provideScope(for test: Test, testCase: Test.Case?, performing function: @Sendable () async throws -> Void) async throws {
        try await KokoroPack.$forTests.withValue(KokoroPack.Pretended()) { try await function() }
    }
}
extension Trait where Self == OnlyDefaultVoices { static var onlyDefaultVoices: Self { Self() } }
