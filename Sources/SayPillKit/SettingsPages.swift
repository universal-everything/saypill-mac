import SwiftUI

/// Which languages someone speaks and writes, what works in them, and at the very end the models.
struct LanguagesPage: View {
    @ObservedObject var controller: DictationController
    @ObservedObject var settings: Settings
    @ObservedObject var languages: Languages
    let open: (SettingsView.Page) -> Void
    init(controller: DictationController, open: @escaping (SettingsView.Page) -> Void = { _ in }) { self.controller = controller; settings = controller.settings; languages = controller.languages; self.open = open }

    var body: some View {
        Section {
            LanguageChips(controller: controller, kind: .speak)
            OnlyThisLanguage(controller: controller)
        } header: { Text("Which languages do you speak?") } footer: { note("SayPill listens for these and gets what it needs for them.") }
        if languages.translator != nil {
            Section {
                LanguageChips(controller: controller, kind: .write)
                BigDownload(controller: controller)
            } header: { Text("Which languages do you want to translate into?") } footer: { note("Up to three. They come first when you choose a language in the pill. All others stay one click away.") }
        }
        Section { works; Loading(controller: controller) } header: { Text("What works in your languages") }
        Section { LabeledContent { Button(SettingsView.Page.models.label + "…") { open(.models) } } label: { Text("SayPill chooses the speech model that fits your languages. You can also do that yourself.") } }
    }
    private func note(_ text: LocalizedStringResource) -> some View { Text(text).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading) }

    // MARK: What works
    enum Works: Equatable { case yes, loading, download, no }
    static func writes(_ language: String, _ controller: DictationController) -> Works {
        guard let one = SpokenLanguage(rawValue: language) else { return .no }
        let models = SpeechModel.all.filter { $0.languages.contains(one) }
        return models.contains(where: controller.isHere) ? .yes : models.contains { controller.downloads[$0.id] != nil } ? .loading : .download
    }
    static func reads(_ language: String, _ controller: DictationController) -> Works {
        if Voice.speaksByDefault(language) { return controller.isHere(Voice.model) ? .yes : controller.downloads[Voice.model.id] != nil ? .loading : .download }
        guard let pack = KokoroPack.with(language), KokoroPack.isPossible else { return .no }
        return pack.isActive ? .yes : controller.downloads[pack.id] != nil || controller.preparing.contains(pack.id) ? .loading : .download
    }
    static func translates(_ language: String, _ controller: DictationController) -> Works {
        guard !controller.languages.writable.isEmpty else { return .loading }  // macOS is still telling
        guard controller.languages.writable.contains(language) else { return .no }
        guard controller.languages.needsBig.contains(language) else { return .yes }
        return controller.downloads[BetterTranslation.model.id] != nil ? .loading : .download
    }
    private var works: some View {
        let mine = (settings.spoken.map(\.rawValue) + settings.writesIn + [settings.translateTo].compactMap { $0 }).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
        return Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 10) {
            GridRow(alignment: .bottom) {
                Text(verbatim: "")
                head("Write down what you say"); if languages.translator != nil { head("Translate") }; head("Read aloud")
            }
            ForEach(mine, id: \.self) { language in
                GridRow {
                    Text(verbatim: Translation.name(language)).fontWeight(.medium).frame(maxWidth: .infinity, alignment: .leading)
                    if settings.spoken.contains(where: { $0.rawValue == language }) { mark(Self.writes(language, controller), nil) { controller.speak(settings.spoken) } }
                    else { Text(verbatim: "–").foregroundStyle(.tertiary).accessibilityHidden(true) }  // they only translate into it
                    if languages.translator != nil { mark(Self.translates(language, controller), BetterTranslation.size, controller.loadBig) }
                    mark(Self.reads(language, controller), KokoroPack.with(language).flatMap { Voice.speaksByDefault(language) ? nil : "\($0.model.megabytes) MB" }) {
                        if Voice.speaksByDefault(language) { controller.download(Voice.model) } else if let pack = KokoroPack.with(language) { controller.download(pack) }
                    }
                }.accessibilityElement(children: .contain)
            }
        }.padding(.vertical, 4)
    }
    private func head(_ text: LocalizedStringResource) -> some View { Text(text).font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true).frame(width: 108).gridColumnAlignment(.center) }
    @ViewBuilder private func mark(_ works: Works, _ size: String?, _ load: @escaping () -> Void) -> some View {
        switch works {
        case .yes: Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).accessibilityLabel("Ready")
        case .loading: ProgressView().controlSize(.small)
        case .download: Button(action: load) { if let size { Text("Download \(size)") } else { Text("Download") } }.controlSize(.small)
        case .no: Text("Not yet").font(.caption).foregroundStyle(.secondary)
        }
    }
}

/// For people who want to choose the speech model themselves.
struct ModelsPage: View {
    @ObservedObject var controller: DictationController
    @ObservedObject var settings: Settings
    init(controller: DictationController) { self.controller = controller; settings = controller.settings }

    var body: some View {
        Section {
            ForEach(SpeechModel.all) { model in
                LabeledContent {
                    if let progress = controller.downloads[model.id] {
                        ProgressView(value: progress).frame(width: 110)
                    } else if !controller.isHere(model) {
                        Button("Download \(model.megabytes) MB") { controller.getSpeech(model) }
                    } else if controller.isInUse(model) {
                        Label("In use", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    } else {
                        HStack {
                            Button { controller.removeSpeech(model) } label: { Image(systemName: "trash") }.help("Remove").accessibilityLabel("Remove")
                            Button("Use") { controller.use(model) }
                        }
                    }
                } label: { Text(model.name); Text(model.about()); Text(model.languageNames); Text(model.credit).font(.caption).foregroundStyle(.secondary) }
            }
        }
        Section {
            Picker(selection: $settings.idleMinutes) {
                Text("1 minute").tag(1); Text("5 minutes").tag(5); Text("15 minutes").tag(15); Text("Never").tag(0)
            } label: {
                Text("Free up memory after")
                Text("SayPill uses about 600 MB of memory while it’s ready to listen. If you don’t dictate for a while, it frees that memory. It gets ready again when you start your next dictation.")
            }
        }
    }
}

/// Only for people with a single language, because SayPill then hears nothing else.
struct OnlyThisLanguage: View {
    @ObservedObject var controller: DictationController
    @ObservedObject var settings: Settings
    init(controller: DictationController) { self.controller = controller; settings = controller.settings }
    var body: some View {
        if settings.spoken.count == 1, let one = settings.spoken.first {
            Toggle(isOn: Binding { settings.language == one } set: { controller.speakOnly($0) }) {
                Text("I only speak \(one.label)")
                Text("SayPill then understands short sentences better.")
            }.disabled(!settings.model.languages.contains(one))
        }
    }
}

/// What is still on its way. Nothing if everything is here.
struct Loading: View {
    @ObservedObject var controller: DictationController
    static func names(_ controller: DictationController) -> [(id: String, name: String)] {
        (SpeechModel.all.map { ($0.id, String(localized: "Speech recognition")) } + [(Voice.model.id, String(localized: "Voices"))] + KokoroPack.allCases.map { ($0.id, String(localized: "More natural voices")) } + [(BetterTranslation.model.id, String(localized: "More languages"))])
            .filter { controller.downloads[$0.0] != nil }.map { (id: $0.0, name: $0.1) }
    }
    var body: some View {
        let all = Self.names(controller).filter { $0.id != BetterTranslation.model.id }
        ForEach(all, id: \.id) { one in
            LabeledContent {
                HStack(spacing: 8) { ProgressView(value: controller.downloads[one.id] ?? 0).frame(width: 110); Text(controller.downloads[one.id] ?? 0, format: .percent.precision(.fractionLength(0))).monospacedDigit().foregroundStyle(.secondary) }
            } label: { Text(verbatim: one.name) }
        }
        if let problem = controller.downloadProblem, !controller.bigProblem, let missing = controller.missingSpeech.first, controller.downloads[missing.id] == nil {
            LabeledContent { Button("Try Again") { controller.download(missing) } } label: { Text("The download didn’t work. \(problem)").foregroundStyle(.orange) }
        }
    }
}

/// How to dictate, with a film and a box to try it.
struct DictationPage: View {
    @ObservedObject var controller: DictationController
    @ObservedObject var settings: Settings
    let open: (SettingsView.Page) -> Void
    @State private var clip = Clip.hold
    init(controller: DictationController, open: @escaping (SettingsView.Page) -> Void) { self.controller = controller; settings = controller.settings; self.open = open }

    var body: some View {
        Section {
            StagePlayer(clips: Clip.dictation, clip: $clip, talkKey: settings.trigger.label)
            ClipCards(controller: controller, clips: Clip.dictation, clip: $clip)
            if !controller.isHere(settings.model), controller.downloads[settings.model.id] == nil { MissingModel(controller: controller) }
            PracticeBox(controller: controller, hint: "Try it here: hold `\(settings.trigger.label)` and say something", height: 70)
        }
        Section("Keys") {
            KeyChoice(title: "Dictation key", keys: TriggerKey.allCases.map { ($0, $0.label) }, chosen: $settings.trigger)
            if controller.fnClashes { FnHint(controller: controller) }
            KeyRow(keys: "Hold `\(settings.trigger.label)`", does: "Records until you let go")
            KeyRow(keys: "Tap `\(settings.trigger.label)` twice", does: "Records until you tap it again")
            KeyRow(keys: "Press `Esc`", does: "Cancels the recording")
        }
        Section { MicrophonePicker(settings: settings) }
        Section("Your text") {
            Toggle(isOn: $settings.formatting) {
                Text("Add paragraphs for me")
                Text("Splits longer dictations into short paragraphs. Your words stay the same. In English and German, greetings and sign-offs also get their own lines, and you can say “new paragraph” or “new line”.")
            }
            Toggle(isOn: $settings.shortNumbers) {
                Text("Shorten round numbers")
                Text("In English, “200,000” becomes “200K” and “2,300,000” becomes “2.3 million”. In German, only millions get shorter. Exact numbers stay as they are.")
            }
            link("SayPill writes a name wrong?", .dictionary)
            link("Say an emoji", .emojis)
        }
    }
    private func link(_ text: LocalizedStringResource, _ page: SettingsView.Page) -> some View { LabeledContent { Button(page.label + "…") { open(page) } } label: { Text(text) } }
}

/// Both ways to translate, so that nobody mixes them up.
struct TranslationPage: View {
    enum Way { case write, listen }
    @ObservedObject var controller: DictationController
    @ObservedObject var settings: Settings
    @ObservedObject var languages: Languages
    @State private var way: Way
    @State private var clip = Clip.translate
    init(controller: DictationController, way: Way = .write) { self.controller = controller; settings = controller.settings; languages = controller.languages; _way = State(initialValue: way) }

    var body: some View {
        if languages.translator == nil {
            Section { LabeledContent { Text("Needs macOS 26 or later") } label: { Text("Translation") } }
        } else {
            Section {
                HStack(alignment: .top, spacing: 10) {
                    card(.write, "mic.fill", "When you write", "You speak your language, and it comes out in another.")
                    card(.listen, "speaker.wave.2.fill", "When you listen", "SayPill reads foreign texts to you in your language.")
                }.fixedSize(horizontal: false, vertical: true)
                if way == .write { StagePlayer(clips: Clip.translation, clip: $clip, talkKey: settings.trigger.label) }
                else { StagePlayer(clips: [.readTranslated], clip: .constant(.readTranslated), readKey: settings.readKey.label) }
            }
            if way == .write { DictationTranslation(controller: controller) } else { listen }
            Section {
                LanguageChips(controller: controller, kind: .write)
                BigDownload(controller: controller)
            } header: { Text("Which languages do you want to translate into?") }
            if BetterTranslation.isPossible { quality }
        }
    }
    private func card(_ one: Way, _ icon: String, _ title: LocalizedStringResource, _ why: LocalizedStringResource) -> some View {
        let on = way == one
        return Button { way = one } label: {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: icon).font(.system(size: 15, weight: .semibold)).foregroundStyle(on ? LanguageTag.color : .secondary).frame(width: 20)
                VStack(alignment: .leading, spacing: 3) { Text(title).font(.system(size: 13, weight: .semibold)); Text(why).font(.system(size: 11.5)).foregroundStyle(.secondary) }.multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }.padding(12).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(on ? LanguageTag.color.opacity(0.12) : .primary.opacity(0.05)))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(on ? LanguageTag.color : .primary.opacity(0.2), lineWidth: on ? 1.5 : 1)).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }
    @ViewBuilder private var listen: some View {
        if settings.translateTo != nil { MissingLanguages(languages: languages) }
        Section {
            if !settings.readAloud { Toggle("Read my screen", isOn: $settings.readAloud) }
            TranslationPicker(controller: controller)
            if settings.translateTo != nil, !languages.missing.isEmpty { AppleLanguages(languages: languages) }
            if settings.translateTo != nil, settings.readAloud { ReadingPractice(settings: settings, isForeign: true) }
        }
        if settings.readAloud {
            Section("Keys while it reads") {
                KeyRow(keys: "Tap `⇧ Shift` while it reads", does: "Turns translation on or off")
                KeyRow(keys: "Then press `⇥ Tab`, `←` or `→`", does: "Changes the language")
                KeyRow(keys: "Press `↩ Return`", does: "Takes this language")
            }
        }
    }
    private var quality: some View {
        let better = BetterTranslation.model, isHere = controller.isHere(better), inUse = settings.betterTranslation && isHere
        return Section {
            LabeledContent {
                if inUse { Button("Use") { settings.betterTranslation = false } } else { Label("In use", systemImage: "checkmark.circle.fill").foregroundStyle(.green) }
            } label: { Text("Fast"); Text("Comes from Apple. Uses little memory.") }
            LabeledContent {
                if controller.downloads[better.id] != nil { ProgressView().controlSize(.small) }
                else if !isHere { Button("Download \(BetterTranslation.size)") { settings.betterTranslation = true; controller.loadBig() } }
                else if inUse { Label("In use", systemImage: "checkmark.circle.fill").foregroundStyle(.green) }
                else {
                    HStack {
                        Button { controller.removeBetterTranslation() } label: { Image(systemName: "trash") }.help("Remove").accessibilityLabel("Remove")
                        Button("Use") { settings.betterTranslation = true }
                    }
                }
            } label: { Text("More natural"); Text("Above all in everyday language. Uses about 2.3 GB of memory while it translates."); Text(better.credit).font(.caption) }
        } header: { Text("Quality") }
    }
}

/// Everything macOS has to allow, in one place.
struct PermissionsPage: View {
    @ObservedObject var controller: DictationController
    @ObservedObject var settings: Settings
    init(controller: DictationController) { self.controller = controller; settings = controller.settings }
    private var needsScreen: Bool { settings.readAloud || settings.translatesDictation && settings.recognizesChat }
    var body: some View {
        if controller.allAllowed, controller.screenAllowed || !needsScreen { Section { Label("SayPill has everything it needs", systemImage: "checkmark.circle.fill").foregroundStyle(.green) } }
        Section("For dictation") {
            if MoveToApplications.isNeeded { MoveToApplications() }
            PermissionRow(controller.neededPermissions[0])
            TypingPermission(controller: controller, canStop: true)
            if controller.fnClashes { FnHint(controller: controller) }
        }
        Section(needsScreen ? "For Read Screen and translation" : "For Read Screen and translation (not needed right now)") {
            PermissionRow(controller.screenPermission("Lets SayPill see the text under your mouse, or the messages in a chat. It looks only when you use it. The pictures are never saved or sent."))
        }
        if InputSource.isAvailable { Section("Rarely needed") { ExtendedAccess(controller: controller) } }
    }
}
