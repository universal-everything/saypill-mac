import AppKit
import Testing
@testable import SayPillKit

struct WhatsNewTests {
    private static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    private func file(_ name: String) throws -> String { try String(contentsOf: Self.root.appendingPathComponent(name), encoding: .utf8) }

    /// Nobody should publish a version and forget to say what's new in it.
    @Test func theNewestVersionIsAtTheTop() throws {
        let all = VersionNews.read(try file("WHATS_NEW.md")), build = try file("build.sh")
        let version = try #require(build.firstMatch(of: #/CFBundleShortVersionString</key><string>([0-9.]+)</#)).1
        // Versions only for trying out may be lower than the next one that everybody gets.
        #expect(all.first.map { String(version).compare($0.version, options: .numeric) != .orderedDescending } == true, "\(version) has no entry")
        #expect(all.map(\.version) == all.map(\.version).sorted { $0.compare($1, options: .numeric) == .orderedDescending } && Set(all.map(\.version)).count == all.count)
        for one in all { for change in one.changes { #expect((try? AttributedString(markdown: change)).map { !String($0.characters).contains("**") } == true, "\(one.version): \(change)") } }
        #expect(build.contains("WHATS_NEW.md"), "it has to be inside the app")
    }
    @Test func reading() {
        #expect(VersionNews.read("## 2.1\n- **A:** b\n- c\n\n## 2.0\n- d\n") == [VersionNews(version: "2.1", changes: ["**A:** b", "c"]), VersionNews(version: "2.0", changes: ["d"])])
        #expect(VersionNews.read("").isEmpty && VersionNews.read("## 2.1\n").isEmpty)
    }
    @MainActor @Test func theMenuSaysItOnce() {
        let name = "saypill-news-\(UUID())", store = UserDefaults(suiteName: name)!; defer { store.removePersistentDomain(forName: name) }
        let settings = Settings(store: store, folder: FileManager.default.temporaryDirectory), all = VersionNews.read("## 2.2.2\n- a\n## 2.2.0\n- b\n")
        settings.setup = .started; #expect(AppDelegate.newsItem("2.2.2", settings: settings, all: all) == nil, "not during the setup")
        settings.setup = .done; #expect(AppDelegate.newsItem("2.2.2", settings: settings, all: all)?.title == "New in SayPill 2.2.2…")
        #expect(AppDelegate.newsItem("2.2.3", settings: settings, all: all) == nil, "nothing to tell"); #expect(AppDelegate.newsItem(nil, settings: settings, all: all) == nil)
        settings.seenNews = "2.2.2"; #expect(AppDelegate.newsItem("2.2.2", settings: settings, all: all) == nil)
        settings.seenNews = "2.2.0"; #expect(AppDelegate.newsItem("2.2.2", settings: settings, all: all) != nil)
    }
}
