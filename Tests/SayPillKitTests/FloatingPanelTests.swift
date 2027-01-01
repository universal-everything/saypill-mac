import AppKit
import Testing
@testable import SayPillKit

/// macOS can leave a hidden window on one desktop, where nobody sees it when it opens again. These stay outside the visible screen.
@Suite(.serialized) @MainActor struct FloatingPanelTests {
    private func settings(_ name: String) throws -> (Settings, () -> Void) {
        let store = UserDefaults(suiteName: name)!, folder = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        store.removePersistentDomain(forName: name); try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return (Settings(store: store, folder: folder), { store.removePersistentDomain(forName: name); try? FileManager.default.removeItem(at: folder) })
    }
    private func soon(_ isThere: () -> Bool) async throws { for _ in 0..<300 where !isThere() { try await Task.sleep(for: .milliseconds(10)) } }
    private static let place = CGRect(x: -3000, y: -3000, width: 440, height: 46)

    @Test func allEmojisAreANewWindowEachTime() async throws {
        let (settings, clean) = try settings("saypill-floating-test"); defer { clean() }
        let controller = DictationController(settings: settings), emojis = EmojiPanel(controller: controller) { Self.place }
        defer { emojis.panel.orderOut(nil) }
        controller.emojiSeconds = 60; controller.openEmojis()
        var numbers: [Int] = []
        for _ in 0..<3 {
            controller.picksEmojis = true; try await soon { emojis.panel.isVisible }
            #expect(emojis.panel.isVisible && emojis.panel.frame.size == EmojiPicker.size && emojis.panel.frame.minY > Self.place.maxY && !emojis.panel.canBecomeMain)
            #expect(emojis.panel.collectionBehavior.isSuperset(of: [.canJoinAllSpaces, .fullScreenAuxiliary]))
            let old = emojis.panel; numbers.append(old.windowNumber)
            controller.picksEmojis = false; try await soon { !old.isVisible }; #expect(!old.isVisible)
        }
        #expect(Set(numbers).count == 3, "\(numbers)")
    }
    @Test func renewedKeepsWhatItShows() {
        let old = NSPanel.floating(level: .popUpMenu), view = NSView(); old.ignoresMouseEvents = true; old.contentView = view; old.setFrame(Self.place, display: false)
        let new = old.renewed()
        #expect(new !== old && new.contentView === view && new.frame == Self.place && new.level == .popUpMenu && new.ignoresMouseEvents && !new.isVisible && !old.isVisible)
        #expect(new.collectionBehavior == old.collectionBehavior && new.styleMask == old.styleMask && !new.isOpaque && !new.hasShadow && !new.hidesOnDeactivate)
    }
}
