import SwiftUI

/// The language SayPill is shown in: the one of this Mac, unless the user chose another. macOS stores its own choice for an app (Language & Region) in the same place, so both always agree.
struct AppLanguage {
    static let key = "AppleLanguages"
    var store = UserDefaults.standard, domain = Bundle.main.bundleIdentifier ?? "", all = Bundle.main.localizations.filter { $0 != "Base" }

    /// nil: the same as this Mac.
    var chosen: String? { (store.persistentDomain(forName: domain)?[Self.key] as? [String]).flatMap(match) }
    func choose(_ language: String?) {
        guard let language else { return ([Self.key] + Self.direction).forEach(store.removeObject) }
        store.set([language], forKey: Self.key)
        // macOS turns the windows around for Arabic only if these say so.
        let fromTheRight = Locale(identifier: language).language.characterDirection == .rightToLeft
        for key in Self.direction { store.set(fromTheRight, forKey: key) }
    }
    static let direction = ["AppleTextDirection", "NSForceRightToLeftWritingDirection"]
    /// What SayPill shows at its next start.
    var next: String? { chosen ?? match(store.persistentDomain(forName: UserDefaults.globalDomain)?[Self.key] as? [String] ?? []) }
    private func match(_ wanted: [String]) -> String? { Bundle.preferredLocalizations(from: all, forPreferences: wanted).first }

    /// Every language in its own words, so that everyone finds theirs, whatever SayPill shows right now.
    var names: [(id: String, name: String)] {
        all.map { id in
            let own = Locale(identifier: id), name = own.localizedString(forIdentifier: id) ?? id
            return (id, name.prefix(1).uppercased(with: own) + name.dropFirst())
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}

struct AppLanguagePicker: View {
    @ObservedObject var controller: DictationController
    var language = AppLanguage()
    @State private var chosen: String?
    init(controller: DictationController) { self.controller = controller; _chosen = State(initialValue: AppLanguage().chosen) }

    var body: some View {
        Picker(selection: $chosen) {
            Text("Same as this Mac").tag(String?.none)
            Divider()
            ForEach(language.names, id: \.id) { Text(verbatim: $0.name).tag(Optional($0.id)) }
        } label: {
            Text("App language")
            Text("SayPill restarts when you change this.")
        }
        .disabled(controller.phase != .idle)  // a restart would lose the dictation
        .onChange(of: chosen) { _, new in
            language.choose(new)
            if language.next != Bundle.main.preferredLocalizations.first { controller.restart() }
        }
    }
}
