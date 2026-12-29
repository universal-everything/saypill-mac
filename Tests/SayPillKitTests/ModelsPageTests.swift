import Foundation
import Testing
@testable import SayPillKit

/// Switching models off and on from the page with all of them.
@Suite @MainActor struct ModelsPageTests {
    private func with(_ test: (DictationController, Settings) -> Void) {
        let name = "saypill-tests-models-\(UUID())", store = UserDefaults(suiteName: name)!, folder = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { store.removePersistentDomain(forName: name); try? FileManager.default.removeItem(at: folder) }
        let settings = Settings(store: store, folder: folder), controller = DictationController(settings: settings)
        controller.loads = { _, _ in }
        test(controller, settings)
    }
    @Test func naturalVoicesGoOffAndOn() {
        with { c, s in
            c.turn(.western, true); s.naturalVoice["fr"] = "ff_siwis"; #expect(c.isOn(.western))
            c.turn(.western, false); #expect(!c.isOn(.western) && s.naturalVoice["fr"] == "ff_siwis", "the chosen voice is still known")
            c.turn(.western, true); #expect(c.isOn(.western) && s.naturalVoice["fr"] == "ff_siwis")
        }
    }
    /// Under Read Screen, someone can choose the default voice for each language. Then the switch is off, and turning it on has to change something.
    @Test func theSwitchFollowsTheVoices() {
        with { c, s in
            c.turn(.western, true)
            for language in ["en", "es"] { s.naturalVoice[language] = KokoroPack.usual }; #expect(c.isOn(.western))
            s.naturalVoice["fr"] = KokoroPack.usual; #expect(!c.isOn(.western))
            c.turn(.western, true); #expect(c.isOn(.western) && s.naturalVoice["en"] == nil)
        }
    }
    @Test func aStoppedDownloadStaysAway() {
        with { c, s in
            s.waitingFor = [KokoroPack.japanese.id, KokoroPack.chinese.id]; s.naturalVoices = [KokoroPack.japanese.id]; c.downloads[KokoroPack.japanese.id] = 0.3
            c.stopByHand(KokoroPack.japanese.model)
            #expect(c.downloads[KokoroPack.japanese.id] == nil && s.waitingFor == [KokoroPack.chinese.id] && s.naturalVoices.isEmpty)
        }
    }
}
