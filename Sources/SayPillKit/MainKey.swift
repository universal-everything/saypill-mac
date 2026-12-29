import SwiftUI

/// The key for everything: held it dictates, and together with one more it reads the screen.
/// All of them can be held without typing anything. Caps Lock can't, and Shift is needed for typing.
struct MainKeyChoice: View {
    @ObservedObject var settings: Settings
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Main key")
                Text("For dictating and for Read Screen.").font(.callout).foregroundStyle(.secondary)
            }
            // In some languages the names are too long for one row.
            ViewThatFits(in: .horizontal) {
                row(TriggerKey.allCases)
                VStack(alignment: .leading, spacing: 6) { row(Array(TriggerKey.allCases.prefix(2))); row(Array(TriggerKey.allCases.dropFirst(2))) }
            }.accessibilityElement(children: .contain).accessibilityLabel("Main key")
            if let hint = settings.trigger.hint { Text(hint).font(.callout).foregroundStyle(.secondary) }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
    private func row(_ keys: [TriggerKey]) -> some View { KeyCaps(keys: keys.map { ($0, $0.label) }, chosen: $settings.trigger) }
}

/// In the setup, for keyboards without Fn.
struct MainKeyMenu: View {
    @ObservedObject var settings: Settings
    var body: some View {
        HStack {
            Picker("Main key", selection: $settings.trigger) { ForEach(TriggerKey.allCases) { Text(verbatim: $0.label).tag($0) } }.fixedSize()
            if let hint = settings.trigger.hint { Text(hint).font(.callout).foregroundStyle(.secondary).lineLimit(2) }
        }
    }
}
