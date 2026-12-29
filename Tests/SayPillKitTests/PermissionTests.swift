import Foundation
import Testing
@testable import SayPillKit

@MainActor struct PermissionTests {
    /// Writes down what happens instead of doing it.
    private func asking(allowed: Bool = false, later: Set<Right> = [], question: Bool = true) -> (Asking, () -> [String]) {
        final class Log { var all: [String] = [] }
        let log = Log(), a = Asking()
        a.isAllowed = { _ in allowed }; a.afterRestart = { log.all.append("look"); return later }; a.pause = .zero
        a.forget = { log.all.append("forget \($0.rawValue)") }; a.request = { log.all.append("ask \($0.rawValue)") }
        a.questionIsOpen = { question }; a.open = { log.all.append("open \($0.rawValue)") }
        return (a, { log.all })
    }
    @Test func clearsAnOldEntryBeforeItAsks() async {
        let (a, log) = asking()
        #expect(await a.ask(for: .keys) == false)
        #expect(log() == ["look", "forget ListenEvent", "ask ListenEvent"])
        // From now on someone may be turning it on, so nothing is cleared any more.
        _ = await a.ask(for: .keys)
        #expect(Array(log().dropFirst(3)) == ["look", "ask ListenEvent", "open ListenEvent"])
    }
    @Test func opensSystemSettingsIfTheMacDoesNotAsk() async {
        let (a, log) = asking(question: false)
        _ = await a.ask(for: .screen)
        #expect(log() == ["look", "forget ScreenCapture", "ask ScreenCapture", "open ScreenCapture"])
    }
    @Test func neverClearsWhatIsAllowed() async {
        let (a, log) = asking(later: [.keys])
        #expect(await a.ask(for: .keys), "allowed, SayPill only has to start again")
        #expect(log() == ["look"])
        let (b, other) = asking(allowed: true)
        #expect(await b.ask(for: .keys) == false); #expect(other() == [])
    }
    @Test func understandsTheAnswerOfTheNewProcess() {
        #expect(Right.read("ListenEvent Accessibility\n") == [.keys, .apps] && Right.read("\n") == [] && Right.read("something else") == [])
    }
    @Test func theButtonReopensSayPillWhenOnlyThatIsMissing() {
        let c = DictationController(settings: settings("button").0); InputSource.isAvailable = true; c.keysAllowed = false
        let key = { String(localized: c.neededPermissions[1].button) }
        #expect(key() == String(localized: "Allow…"))
        c.allowedAfterRestart = [.keys]; #expect(key() == String(localized: "Reopen SayPill"))
        c.keysAllowed = true; #expect(key() == String(localized: "Allow…"))
    }

    private func settings(_ name: String) -> (Settings, UserDefaults) {
        let store = UserDefaults(suiteName: "saypill-tests-\(name)")!; store.removePersistentDomain(forName: "saypill-tests-\(name)")
        return (Settings(store: store, folder: FileManager.default.temporaryDirectory.appendingPathComponent("saypill-tests-\(name)")), store)
    }
    @Test func theSetupGoesOnAtTheSameStep() {
        let (one, store) = settings("step"); defer { store.removePersistentDomain(forName: "saypill-tests-step") }
        #expect(one.setupStep == nil)
        let model = SetupModel(controller: DictationController(settings: one), from: .permissions)
        #expect(one.setupStep == .permissions)
        model.step = .reading
        #expect(settings2(store).setupStep == .reading, "also in the next start")
        #expect(SetupModel.goOn(at: .permissions, allowed: true) == .permissions, "so that people see it worked")
        #expect(SetupModel.goOn(at: .reading, allowed: false) == .permissions && SetupModel.goOn(at: .languages, allowed: false) == .languages && SetupModel.goOn(at: nil, allowed: true) == nil)
    }
    private func settings2(_ store: UserDefaults) -> Settings { Settings(store: store, folder: FileManager.default.temporaryDirectory.appendingPathComponent("saypill-tests-step")) }
    @Test func theSettingsComeBackToTheirPageOnlySoonAndOnce() {
        let (one, store) = settings("page"), now = Date(); defer { store.removePersistentDomain(forName: "saypill-tests-page") }
        #expect(one.comeBack() == nil)
        one.leave(.reading, now: now); #expect(one.comeBack(now: now + 60) == .reading); #expect(one.comeBack(now: now + 61) == nil)
        one.leave(.permissions, now: now); #expect(one.comeBack(now: now + 3600) == nil)
    }
}

struct HistorySearchTests {
    private func finds(_ search: String, _ text: String, original: String? = nil) -> Bool { HistorySearch(search).finds(HistoryEntry(date: .now, text: text, original: original)) }
    @Test func findsAllWordsInAnyOrder() {
        #expect(finds("", "Anything") && finds("  ", "Anything"))
        #expect(finds("budapest train", "The train to Budapest leaves at 6:15.") && !finds("budapest plane", "The train to Budapest leaves at 6:15."))
        #expect(finds("cafe MÜLLER", "Wir treffen uns im Café Müller.") && finds("tref", "Wir treffen uns."))
        #expect(finds("電車", "電車で行きます"))
    }
    @Test func findsWhatWasSaidBeforeATranslation() {
        #expect(finds("Zug", "A vonat hatkor indul.", original: "Der Zug fährt um sechs.") && finds("vonat zug", "A vonat hatkor indul.", original: "Der Zug fährt um sechs."))
    }
    @Test func marksWhatItFound() {
        let marked = HistorySearch("cafe").marked("Café, cafe 😊 and tea")
        #expect(marked.runs.filter { $0.backgroundColor != nil }.map { String(marked[$0.range].characters) } == ["Café", "cafe"])
        #expect(String(HistorySearch("x").marked("abc").characters) == "abc")
        _ = HistorySearch("a").marked(String(repeating: "a b ", count: 20))
    }
}
