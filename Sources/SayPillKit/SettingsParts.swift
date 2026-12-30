import SwiftUI

/// Puts things next to each other and goes on in the next line.
struct Flow: Layout {
    var gap: CGFloat = 8
    private func places(_ width: CGFloat, _ views: Subviews) -> (all: [CGPoint], size: CGSize) {
        var all: [CGPoint] = [], x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0, widest: CGFloat = 0
        for view in views {
            let size = view.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width { x = 0; y += line + gap; line = 0 }
            all.append(CGPoint(x: x, y: y)); x += size.width + gap; line = max(line, size.height); widest = max(widest, x - gap)
        }
        return (all, CGSize(width: widest, height: y + line))
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { let size = places(proposal.width ?? .infinity, subviews).size; return CGSize(width: proposal.width ?? size.width, height: size.height) }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, place) in zip(subviews, places(bounds.width, subviews).all) { view.place(at: CGPoint(x: bounds.minX + place.x, y: bounds.minY + place.y), proposal: .unspecified) }
    }
}

/// The languages someone speaks, or wants to translate into. The same in the setup and the settings.
struct LanguageChips: View {
    enum Kind { case speak, write }
    @ObservedObject var controller: DictationController
    @ObservedObject var settings: Settings
    @ObservedObject var languages: Languages
    let kind: Kind
    init(controller: DictationController, kind: Kind) { self.controller = controller; settings = controller.settings; languages = controller.languages; self.kind = kind }

    private var chosen: [String] { kind == .speak ? settings.spoken.map(\.rawValue) : settings.writesIn }
    private func choose(_ all: [String]) { if kind == .speak { controller.speak(all.compactMap(SpokenLanguage.init)) } else { controller.write(in: all) } }
    static func sorted(_ all: some Sequence<String>) -> [String] { all.sorted { Translation.name($0).localizedStandardCompare(Translation.name($1)) == .orderedAscending } }

    var body: some View {
        Flow {
            ForEach(chosen, id: \.self, content: chip)
            add
        }.task { await languages.refresh(target: settings.translateTo) }
    }
    private func chip(_ language: String) -> some View {
        let name = Translation.name(language), progress = progress(language)
        return HStack(spacing: 6) {
            Text(verbatim: name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
            if let progress {
                ProgressView().controlSize(.small).scaleEffect(0.7).frame(width: 14, height: 14)
                Text(progress, format: .percent.precision(.fractionLength(0))).font(.system(size: 12)).monospacedDigit().foregroundStyle(.secondary)
            }
            if kind == .write || chosen.count > 1 {  // SayPill has to listen for something
                Button { choose(chosen.filter { $0 != language }) } label: { Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(.secondary).frame(width: 18, height: 18).contentShape(Rectangle()) }
                    .buttonStyle(.plain).accessibilityLabel("Remove \(name)").help("Remove \(name)")
            }
        }.padding(.leading, 12).padding(.trailing, kind == .write || chosen.count > 1 ? 6 : 12).frame(height: 30)
            .background(Capsule().fill(LanguageTag.color.opacity(0.14))).overlay(Capsule().strokeBorder(LanguageTag.color.opacity(0.55), lineWidth: 1))
    }
    /// What is on its way for this language.
    private func progress(_ language: String) -> Double? {
        if kind == .write { return controller.needsBig(for: language) ? controller.downloads[BetterTranslation.model.id] : nil }
        guard let spoken = SpokenLanguage(rawValue: language), !controller.isHere(settings.model) || !settings.model.languages.contains(spoken) else { return nil }
        return controller.missingSpeech.first { $0.languages.contains(spoken) }.flatMap { controller.downloads[$0.id] }
    }
    private var add: some View {
        Menu {
            if kind == .speak {
                let all = Set(SpokenLanguage.allCases.map(\.rawValue)).subtracting(["auto"])
                items(Self.sorted(all.subtracting(chosen)))
                let others = Self.sorted(Set(languages.writable).subtracting(all))
                if !others.isEmpty { Section("SayPill can’t write these down yet") { ForEach(others, id: \.self) { Button(Translation.name($0)) {}.disabled(true) } } }
            } else {
                let free = Set(languages.writable).union(languages.needsBig).subtracting(chosen)
                items(Self.sorted(free.filter { !controller.needsBig(for: $0) }))
                let big = Self.sorted(free.filter(controller.needsBig))
                if !big.isEmpty { Section("One download for all of these") { ForEach(big, id: \.self) { language in Button("\(Translation.name(language)) (needs a \(BetterTranslation.size) download)") { choose(chosen + [language]) } } } }
            }
        } label: { Label("Add a language", systemImage: "plus").font(.system(size: 13, weight: .medium)) }
            .menuStyle(.button).buttonStyle(.bordered).buttonBorderShape(.capsule).controlSize(.large).menuIndicator(.hidden).fixedSize()
    }
    private func items(_ all: [String]) -> some View { ForEach(all, id: \.self) { language in Button(Translation.name(language)) { choose(chosen + [language]) } } }
}

/// The bigger translation model while it comes, or when that didn't work.
struct BigDownload: View {
    @ObservedObject var controller: DictationController
    var body: some View {
        let id = BetterTranslation.model.id
        if let progress = controller.downloads[id] {
            LabeledContent {
                HStack(spacing: 8) {
                    ProgressView(value: progress).frame(width: 110)
                    Text(progress, format: .percent.precision(.fractionLength(0))).monospacedDigit().foregroundStyle(.secondary)
                    Button("Stop", action: controller.stopBig)
                }
            } label: {
                Text("Loading more languages")
                if let left = DownloadPace.text(controller.pace[id]?.left) { Text("About \(left) left. You can go on using SayPill.") } else { Text("You can go on using SayPill.") }
            }
        } else if controller.bigProblem, let problem = controller.downloadProblem {
            LabeledContent { Button("Try Again", action: controller.loadBig) } label: { Text("The download didn’t work. \(problem)").foregroundStyle(.orange) }
        }
    }
}

/// The films of the setup, smaller. They stand still while nobody can see them.
struct StagePlayer: View {
    let clips: [Clip]
    @Binding var clip: Clip
    var talkKey = TriggerKey.fn.label, readKey = ReadKey.control.label
    static let width: CGFloat = 520
    @State private var isVisible = false
    var body: some View {
        let scale = Self.width / FilmScene.size.width
        Group {
            if isVisible { Film(clips: clips, clip: $clip, talkKey: talkKey, readKey: readKey) } else { FilmScene(clip: clip, talkKey: talkKey, readKey: readKey, t: clip.telling) }
        }.scaleEffect(scale, anchor: .topLeading).frame(width: Self.width, height: FilmScene.size.height * scale, alignment: .topLeading).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .onAppear { isVisible = true }.onDisappear { isVisible = false }
    }
}

/// One button for each film: what it is for, and how it works in words.
struct ClipCards: View {
    @ObservedObject var controller: DictationController
    @ObservedObject var settings: Settings
    let clips: [Clip]
    @Binding var clip: Clip
    init(controller: DictationController, clips: [Clip], clip: Binding<Clip>) { self.controller = controller; settings = controller.settings; self.clips = clips; _clip = clip }

    var body: some View {
        // Four in a row would be too narrow for long words.
        let perRow = clips.count > 3 ? 2 : clips.count
        VStack(spacing: 8) {
            ForEach(Array(stride(from: 0, to: clips.count, by: perRow)), id: \.self) { from in
                HStack(alignment: .top, spacing: clips.count > 3 ? 8 : 10) { ForEach(clips[from..<min(from + perRow, clips.count)]) { card($0) } }.fixedSize(horizontal: false, vertical: true)
            }
        }
    }
    private func card(_ one: Clip) -> some View {
        let on = clip == one, done = one.style.map(controller.practiced.contains)
        return Button { clip = one } label: {
            HStack(alignment: .top, spacing: 8) {
                if let done { Image(systemName: done ? "checkmark.circle.fill" : "circle").foregroundStyle(done ? .green : .secondary).font(.title3) }
                VStack(alignment: .leading, spacing: 3) {
                    Text(name(one)).font(.system(size: 13, weight: .semibold))
                    keyText(how(one), size: 11.5).font(.system(size: 11.5)).foregroundStyle(.secondary)
                }.multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }.padding(.horizontal, 12).padding(.vertical, clips.count > 3 ? 9 : 12).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(on ? LanguageTag.color.opacity(0.12) : .primary.opacity(0.05)))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(on ? LanguageTag.color : .primary.opacity(0.2), lineWidth: on ? 1.5 : 1)).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : []).accessibilityValue(done.map { $0 ? Text("Done") : Text("Not done yet") } ?? Text(verbatim: "")).accessibilityHint("Shows how it works")
    }
    private func name(_ clip: Clip) -> LocalizedStringResource {
        switch clip {
        case .hold: "Short messages"
        case .handsFree: "Hands-free"
        case .emojis: "Just an emoji"
        case .lists: "Lists"
        case .translate: "Answer in any language"
        case .shift: "Turn translation on or off"
        case .pick: "Choose another language"
        case .read: "Listen to any text"
        case .readTranslated: "Listen in your language"
        }
    }
    private func how(_ clip: Clip) -> LocalizedStringResource {
        switch clip {
        case .hold: "Hold `\(settings.trigger.label)`, talk, then let go"
        case .handsFree: "Tap `\(settings.trigger.label)` twice, talk, then tap once to stop"
        case .emojis: settings.trigger.opensWithTab ? "Hold `\(settings.trigger.label)`, tap `⇥ Tab` until you have it, then let go" : "Tap `\(settings.trigger.label)` three times, choose one, then press `↩ Return`"
        case .lists: settings.makesLists ? "Say “my list is” and what’s on it. For numbers, count “first, second, third”." : "First turn on “\(String(localized: "Make lists for me"))”"
        case .translate: settings.recognizesChat ? "Turns on by itself in chats in other languages" : "First turn on “\(String(localized: "Recognize the language of the chat"))”"
        case .shift: "Tap `⇧ Shift` while you talk"
        case .pick: "Tap `⇧ Shift`, then press `⇥ Tab`, `←` or `→`"
        case .read: "Point at it, then press `\(settings.readWith.label)` and `\(settings.trigger.label)`"
        case .readTranslated: "SayPill translates it while it reads"
        }
    }
}

/// A box to dictate into. It says itself when that isn't possible yet.
struct PracticeBox: View {
    @ObservedObject var controller: DictationController
    @ObservedObject var settings: Settings
    let hint: LocalizedStringResource
    var height: CGFloat = 104, isFirst = false
    /// Smaller than `height` where the page is full.
    var least: CGFloat?
    /// The cursor is in it, or not any more.
    var onFocus: (Bool) -> Void = { _ in }
    @State private var text = ""
    @FocusState private var typing: Bool
    init(controller: DictationController, hint: LocalizedStringResource, height: CGFloat = 104, least: CGFloat? = nil, isFirst: Bool = false, onFocus: @escaping (Bool) -> Void = { _ in }) {
        self.controller = controller; settings = controller.settings; self.hint = hint; self.height = height; self.least = least; self.isFirst = isFirst; self.onFocus = onFocus
    }
    var body: some View {
        let progress = controller.isHere(settings.model) ? nil : controller.downloads[settings.model.id]
        TextEditor(text: $text).font(.title3).scrollContentBackground(.hidden).padding(8).focused($typing)
            .overlay(alignment: .topLeading) {
                if text.isEmpty {
                    Group {
                        if let progress { Text("SayPill is still loading: \(progress.formatted(.percent.precision(.fractionLength(0))))") } else { keyText(hint, size: 15) }
                    }.font(.title3).foregroundStyle(.secondary).padding(.horizontal, 13).padding(.vertical, 9).allowsHitTesting(false)
                }
            }
            .background(RoundedRectangle(cornerRadius: 12).fill(Color(nsColor: .textBackgroundColor))).overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(typing ? LanguageTag.color : .secondary.opacity(0.3), lineWidth: typing ? 1.5 : 1))
            .frame(minHeight: least ?? height, maxHeight: height).accessibilityLabel("Practice text")
            .onAppear { if isFirst { typing = true } }
            .onChange(of: typing) { _, now in onFocus(now) }.onDisappear { onFocus(false) }
    }
}

/// A message in another language, and a box to answer in one's own. The translation is real.
struct TranslationPractice: View {
    @ObservedObject var controller: DictationController
    @ObservedObject var settings: Settings
    @ObservedObject var languages: Languages
    var isFirst = false
    init(controller: DictationController, isFirst: Bool = false) { self.controller = controller; settings = controller.settings; languages = controller.languages; self.isFirst = isFirst }

    /// The first one they want to translate into and that works already, or else one that most people know.
    static func language(writes: [String], spoken: [String], needsBig: Set<String>, own: String? = nil) -> String {
        writes.first { !needsBig.contains($0) && $0 != own ?? spoken.first } ?? ["en", "es", "fr"].first { !spoken.contains($0) } ?? (spoken.first == "en" ? "es" : "en")
    }
    private var own: String { let all = settings.spoken.map(\.rawValue); return all.first { !languages.needsBig.contains($0) } ?? all.first ?? controller.home() ?? "en" }
    private var other: String { Self.language(writes: settings.writesIn, spoken: settings.spoken.map(\.rawValue), needsBig: languages.needsBig, own: own) }
    /// The same sentence as in the film, in the languages SayPill is translated into.
    static func message(in language: String) -> String? {
        let key = "Are you coming tonight?"
        guard language != "en" else { return key }
        guard let name = Bundle.preferredLocalizations(from: Bundle.main.localizations.filter { $0 != "Base" }, forPreferences: [language]).first, Translation.base(name) == language,
              let bundle = Bundle.main.path(forResource: name, ofType: "lproj").flatMap(Bundle.init(path:)) else { return nil }
        let text = bundle.localizedString(forKey: key, value: nil, table: nil)
        return text == key ? nil : text
    }

    var body: some View {
        if languages.needsBig.contains(own) {
            let id = BetterTranslation.model.id
            if controller.downloads[id] == nil, !controller.bigProblem {
                LabeledContent { Button("Download \(BetterTranslation.size)", action: controller.loadBig) } label: { Text("\(Translation.name(own)) needs a big download") }
            } else { BigDownload(controller: controller) }
        } else { practice }
    }
    private var practice: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .bottom, spacing: 8) {
                Image(systemName: "person.crop.circle.fill").font(.system(size: 26)).foregroundStyle(.secondary).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: Translation.name(other)).font(.caption).foregroundStyle(.secondary)
                    Text(verbatim: Self.message(in: other) ?? "…").font(.system(size: 14)).padding(.horizontal, 12).padding(.vertical, 8).background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.primary.opacity(0.09)))
                }
            }.accessibilityElement(children: .combine)
            PracticeBox(controller: controller, hint: "Hold `\(settings.trigger.label)` and answer in \(Translation.name(own))", height: 76, isFirst: isFirst) { controller.practice(in: $0 ? other : nil) }
            if let said = controller.practiceSaid { Text("You said: \(said)").font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
        }
        .task(id: own + other) {
            guard let translator = languages.translator else { return }
            await languages.refresh(target: settings.translateTo)
            if await translator.state(from: own, to: other) == .missing { controller.missingPair = LanguagePair(from: own, to: other) }
        }
    }
}

/// A text to point at.
struct ReadingPractice: View {
    @ObservedObject var settings: Settings
    /// In a language that has to be translated.
    var isForeign = false
    private var foreign: String { let mine = settings.spoken.map(\.rawValue) + [settings.translateTo].compactMap { $0 }; return ["en", "es", "fr", "it"].first { !mine.contains($0) } ?? "it" }
    static let foreign = ["en": "Good morning! The market opens at eight today. You will find fresh bread, fruit and flowers there.", "es": "¡Buenos días! Hoy el mercado abre a las ocho. Allí encontrará pan fresco, fruta y flores.",
                          "fr": "Bonjour ! Aujourd’hui, le marché ouvre à huit heures. Vous y trouverez du pain frais, des fruits et des fleurs.", "it": "Buongiorno! Oggi il mercato apre alle otto. Troverete pane fresco, frutta e fiori."]
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Group { if isForeign { Text(verbatim: Self.foreign[foreign]!) } else if !Voice.speaksByDefault(Translation.base(Bundle.main.preferredLocalizations.first ?? "en")) { Text(verbatim: Self.foreign["en"]!) } else { Text("Good morning! The market opens at eight today. You will find fresh bread, fruit and flowers there.") } }
                .font(.system(size: 17)).lineSpacing(4).fixedSize(horizontal: false, vertical: true).padding(14).frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 12).fill(Color(nsColor: .textBackgroundColor))).overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.secondary.opacity(0.3)))
            keyText("Point at this text, then press `\(settings.readWith.label)` and `\(settings.trigger.label)`", size: 12).font(.callout).foregroundStyle(.secondary)
        }
    }
}
