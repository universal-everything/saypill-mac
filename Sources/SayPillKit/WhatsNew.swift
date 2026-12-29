import SwiftUI

/// What changed in one published version. The list is WHATS_NEW.md, which travels inside the app, so it opens without the internet.
struct VersionNews: Identifiable, Equatable {
    let version: String, changes: [String]
    var id: String { version }

    static let current = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
    @MainActor static var all = Bundle.main.url(forResource: "WHATS_NEW", withExtension: "md").flatMap { try? String(contentsOf: $0, encoding: .utf8) }.map(read) ?? []
    /// "## 2.2.0" begins a version, "- " a change. The newest comes first, as in the file.
    static func read(_ text: String) -> [VersionNews] {
        text.components(separatedBy: "\n## ").compactMap { part in
            let lines = part.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
            guard let first = lines.first else { return nil }
            let version = first.replacingOccurrences(of: "## ", with: ""), changes = lines.filter { $0.hasPrefix("- ") }.map { String($0.dropFirst(2)) }
            return changes.isEmpty ? nil : VersionNews(version: version, changes: changes)
        }
    }

    /// The menu says once that something is new: after an update, and only if this version has something to tell. Never to someone who has just installed SayPill.
    static func isUnread(_ version: String?, seen: String?, setup: Settings.SetupState, all: [VersionNews]) -> Bool {
        setup == .done && version != nil && seen != version && all.contains { $0.version == version }
    }
}

/// All versions, the newest at the top.
struct WhatsNew: View {
    let all: [VersionNews], current: String, done: () -> Void
    var body: some View {
        VStack(spacing: 0) {
            ScrollView { WhatsNewList(all: all, current: current).padding(24) }
            Divider()
            Button("Done", action: done).keyboardShortcut(.defaultAction).padding(14)
        }.frame(width: 520, height: 540)
    }
}

/// The texts are in English in every language, so they always run from left to right.
struct WhatsNewList: View {
    let all: [VersionNews], current: String
    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            Text("What’s New").font(.system(size: 21, weight: .bold)).accessibilityAddTraits(.isHeader)
            ForEach(all) { one in
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Text(verbatim: one.version).font(.system(size: 15, weight: .semibold)).accessibilityAddTraits(.isHeader)
                        if one.version == current { Text("Your version").font(.system(size: 11, weight: .medium)).foregroundStyle(LanguageTag.color).padding(.horizontal, 7).padding(.vertical, 2).background(LanguageTag.color.opacity(0.12), in: Capsule()) }
                    }
                    ForEach(one.changes, id: \.self) { change in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Circle().fill(.secondary).frame(width: 4, height: 4).offset(y: -3).accessibilityHidden(true)
                            Text((try? AttributedString(markdown: change)) ?? AttributedString(change)).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }.environment(\.layoutDirection, .leftToRight)
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}
