import AppKit
import os
import SwiftUI

extension HistoryEntry {
    /// The words as they were spoken.
    var own: String { original ?? text }

    /// The same dictation in one language. Without a language, these are the user's own words.
    struct Version: Equatable { let language: String?; let text: String }
    /// The user's own words first, the newest translation last.
    @MainActor var versions: [Version] {
        [Version(language: nil, text: own)] + (original == nil ? [] : [Version(language: written, text: text)]) + (later.map { [Version(language: $0.language, text: $0.text)] } ?? [])
    }
    /// The language that was inserted, if it was a translation. Older entries don't say it, so it has to be recognized.
    @MainActor var written: String? {
        guard original != nil else { return nil }
        if let language { return Translation.base(language) }
        if let known = Self.recognized[id] { return known }
        let found = Translation.base(Translation.language(of: text, after: nil))
        Self.recognized[id] = found
        return found
    }
    @MainActor private static var recognized: [UUID: String] = [:]
}

private let log = Logger(subsystem: "io.universaleverything.saypill", category: "history")

/// Translates dictations from the history, long after they were written. What was inserted back then stays as it is.
@MainActor final class HistoryTranslation: ObservableObject {
    enum Step: Equatable { case working, missing(LanguagePair), big(String), failed }
    struct Wish: Equatable { let from: String, to: String; var step = Step.working }
    /// What someone asked for and doesn't have yet.
    @Published private(set) var wishes: [UUID: Wish] = [:]
    private var tasks: [UUID: Task<Void, Never>] = [:]
    private unowned let controller: DictationController
    init(controller: DictationController) { self.controller = controller }

    /// The languages in the menu: the ones used last and those the person has chosen, then all of them. `big` needs a download first.
    struct Choices: Equatable {
        var first: [String] = [], others: [String] = [], big: [String] = []
        init(recent: [String], usual: [String], mine: [String] = [], writable: [String], needsBig: Set<String>, without: Set<String>) {
            let free = writable.filter { !without.contains($0) }, now = free.filter { !needsBig.contains($0) }
            let last = Output.unique((recent + usual).map(Translation.base)).filter(now.contains).prefix(Output.most)
            first = Output.unique(last + mine.filter(now.contains))
            others = now.filter { !first.contains($0) }
            big = free.filter(needsBig.contains)
        }
    }
    func choices(for entry: HistoryEntry) -> Choices {
        let languages = controller.languages, from = Translation.base(source(of: entry))
        // If the dictation itself is in such a language, all of them need the download. SayPill says so afterwards.
        return Choices(recent: controller.settings.recentLanguages, usual: controller.usualLanguages, mine: controller.settings.writesIn, writable: languages.writable,
                       needsBig: languages.needsBig.contains(from) ? [] : languages.needsBig, without: Set([from, entry.written].compactMap { $0 }))
    }
    private func source(of entry: HistoryEntry) -> String { ChatLanguage.spoken(entry.own, chosen: .auto) ?? controller.home() ?? "en" }

    func translate(_ entry: HistoryEntry, into target: String) {
        let settings = controller.settings
        settings.recentLanguages = Array(Output.unique([target] + settings.recentLanguages).prefix(Output.most))
        // The menu says how big the download is, so it can start.
        let from = source(of: entry)
        if controller.languages.needsBig.contains(target), !controller.languages.needsBig.contains(Translation.base(from)) { controller.loadBig() }
        start(entry.id, Wish(from: from, to: target))
    }
    /// Also after a download, or when it didn't work.
    func again(_ id: UUID) { if let wish = wishes[id] { start(id, Wish(from: wish.from, to: wish.to)) } }
    func stop(_ id: UUID) { tasks.removeValue(forKey: id)?.cancel(); wishes[id] = nil }
    func bigArrived() { for (id, wish) in wishes { if case .big = wish.step { again(id) } } }

    private func start(_ id: UUID, _ wish: Wish) {
        tasks.removeValue(forKey: id)?.cancel()
        guard let translator = controller.languages.translator, let entry = controller.settings.history.first(where: { $0.id == id }) else { wishes[id] = nil; return }
        wishes[id] = wish
        tasks[id] = Task {
            let state = await translator.state(from: wish.from, to: wish.to)
            var words = "", step = Step.failed
            switch state {
            case .ready: words = (try? await ChatLanguage.translate(entry.own, from: wish.from, to: wish.to, with: translator, all: true)) ?? ""
            case .missing: step = .missing(LanguagePair(from: wish.from, to: wish.to))
            case .big: step = .big(BetterTranslation.extra.contains(Translation.base(wish.to)) ? wish.to : wish.from)
            case .impossible: break
            }
            guard !Task.isCancelled else { return }
            tasks[id] = nil
            log.info("history: \(wish.from, privacy: .public) into \(wish.to, privacy: .public): \(String(describing: state), privacy: .public), \(words.isEmpty ? "nothing" : "translated", privacy: .public)")
            guard !words.isEmpty else { wishes[id]?.step = step; return }
            controller.settings.keep(Fit.withoutStop(words, names: controller.ownWords), in: wish.to, for: id)
            wishes[id] = nil
        }
    }
}

/// One dictation in the history, in the language someone wants to see.
struct HistoryRow: View {
    let entry: HistoryEntry, search: HistorySearch
    @ObservedObject var controller: DictationController
    @ObservedObject var later: HistoryTranslation
    @State private var chosen: HistoryEntry.Version?
    init(entry: HistoryEntry, search: HistorySearch, controller: DictationController) { self.entry = entry; self.search = search; self.controller = controller; later = controller.later }

    /// The translation, unless someone searches for words that are only in another version.
    static func usual(_ versions: [HistoryEntry.Version], _ search: HistorySearch) -> HistoryEntry.Version {
        // With as many words in several of them, the newest one wins.
        versions.reversed().max { search.count(in: $0.text) < search.count(in: $1.text) }!
    }

    var body: some View {
        let versions = entry.versions, now = chosen.flatMap { versions.contains($0) ? $0 : nil } ?? Self.usual(versions, search)
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 5) {
                Text(search.marked(now.text)).textSelection(.enabled)
                HStack(spacing: 8) {
                    Text(entry.date, format: .dateTime.day().month().hour().minute()).font(.caption).foregroundStyle(.secondary)
                    if versions.count > 1 {
                        HStack(spacing: 2) { ForEach(Array(versions.enumerated()), id: \.offset) { _, one in tab(one, isOn: one == now) } }
                            .padding(2).background(Capsule().fill(.primary.opacity(0.06)))
                    }
                }
                if let wish = later.wishes[entry.id] { progress(wish).padding(.top, 3) }
            }
            Spacer()
            if controller.languages.translator != nil { TranslateButton { menu } }
            Button("Copy") { copyToClipboard(now.text) }.controlSize(.small)
        }
        .onChange(of: entry.later) { chosen = nil }
        .onChange(of: search.words) { chosen = nil }
    }
    private func tab(_ one: HistoryEntry.Version, isOn: Bool) -> some View {
        Button { chosen = one } label: {
            Text(one.language.map(Translation.name) ?? String(localized: "Original")).font(.caption.weight(isOn ? .semibold : .regular)).lineLimit(1).fixedSize()
                .foregroundStyle(isOn ? AnyShapeStyle(.white) : AnyShapeStyle(.secondary)).padding(.horizontal, 8).padding(.vertical, 2)
                .background(Capsule().fill(isOn ? LanguageTag.color : .clear)).contentShape(Capsule())
        }.buttonStyle(.plain).accessibilityAddTraits(isOn ? .isSelected : [])
    }

    @ViewBuilder private func progress(_ wish: HistoryTranslation.Wish) -> some View {
        HStack(alignment: .center, spacing: 8) {
            switch wish.step {
            case .working:
                ProgressView().controlSize(.small)
                Text(DictationController.patience(entry.own) ?? String(localized: "Translating…")).font(.callout).foregroundStyle(.secondary)
                Button("Stop") { later.stop(entry.id) }.controlSize(.small)
            case .missing(let pair):
                MissingPair(controller: controller, pair: pair) { later.again(entry.id) }; close
            case .big(let language):
                if controller.downloads[BetterTranslation.model.id] == nil, !controller.bigProblem {
                    LabeledContent { Button("Download \(BetterTranslation.size)", action: controller.loadBig) } label: { Text("\(Translation.name(language)) needs a big download") }
                } else { BigDownload(controller: controller) }
                close
            case .failed:
                Label("This text couldn’t be translated", systemImage: "exclamationmark.circle").font(.callout).foregroundStyle(.orange)
                Button("Try Again") { later.again(entry.id) }.controlSize(.small)
                close
            }
        }
    }
    private var close: some View {
        Button { later.stop(entry.id) } label: { Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).foregroundStyle(.secondary).frame(width: 20, height: 20).contentShape(Rectangle()) }
            .buttonStyle(.plain).accessibilityLabel("Cancel").help("Cancel")
    }

    private var menu: NSMenu {
        let all = later.choices(for: entry), menu = NSMenu()
        func add(_ languages: [String], _ title: (String) -> String = Translation.name) { for one in languages { menu.addItem(MenuAction(title(one)) { later.translate(entry, into: one) }) } }
        add(all.first)
        if !all.first.isEmpty, !all.others.isEmpty { menu.addItem(.separator()) }
        add(all.others)
        if !all.big.isEmpty {
            menu.addItem(.separator()); menu.addItem(.sectionHeader(title: String(localized: "One download for all of these")))
            add(all.big) { String(localized: "\(Translation.name($0)) (needs a \(BetterTranslation.size) download)") }
        }
        return menu
    }
}

/// Builds its menu only when someone clicks. 200 menus with 40 languages each would make the page slow.
struct TranslateButton: View {
    let menu: () -> NSMenu
    @State private var place = Place()
    var body: some View {
        Button { if let view = place.view { menu().popUp(positioning: nil, at: NSPoint(x: 0, y: view.isFlipped ? view.bounds.height + 5 : -5), in: view) } } label: { Image(systemName: "translate") }
            .controlSize(.small).background(Anchor(place: place)).accessibilityLabel("Translate").help("Translate")
    }
    @MainActor private final class Place { weak var view: NSView? }
    private struct Anchor: NSViewRepresentable {
        let place: Place
        func makeNSView(context: Context) -> NSView { let view = NSView(); place.view = view; return view }
        func updateNSView(_ view: NSView, context: Context) { place.view = view }
    }
}

final class MenuAction: NSMenuItem {
    private let run: () -> Void
    init(_ title: String, _ run: @escaping () -> Void) { self.run = run; super.init(title: title, action: #selector(act), keyEquivalent: ""); target = self }
    required init(coder: NSCoder) { fatalError("not from a file") }
    @objc private func act() { run() }
}
