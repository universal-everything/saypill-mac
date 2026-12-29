import SwiftUI

/// The page Read Screen in the settings.
struct ReadAloudSections: View {
    @ObservedObject var controller: DictationController
    @ObservedObject var settings: Settings
    /// While something is missing, it comes first. The order doesn't change under the mouse, only when the page opens again.
    @State private var needsFirst: Bool
    @State private var showAccess = false
    @State private var clip = Clip.read
    let open: (SettingsView.Page) -> Void
    init(controller: DictationController, open: @escaping (SettingsView.Page) -> Void = { _ in }) { self.controller = controller; settings = controller.settings; self.open = open; _needsFirst = State(initialValue: !controller.screenAllowed || !controller.isHere(Voice.model)) }

    var body: some View {
        if settings.readAloud, settings.translateTo != nil { MissingLanguages(languages: controller.languages) }
        if settings.readAloud, needsFirst { needs }
        Section { StagePlayer(clips: [.read], clip: $clip, talkKey: settings.trigger.label, readKey: settings.readWith.label) }
        Section {
            Toggle(isOn: $settings.readAloud) {
                Text("Read my screen")
                Text("SayPill reads the text on your screen aloud, in any app.")
            }
            if settings.readAloud {
                ReadingPractice(settings: settings)
                Toggle(isOn: $settings.scrolls) {
                    Text("Scroll for me")
                    Text(!settings.scrolls ? "You scroll, and SayPill keeps reading." : controller.fullAccess ? "When a text is longer than the window, SayPill scrolls on by itself." : "This needs extended access. You can set it up below.")
                }
            }
        }
        if settings.readAloud {
            usage
            if !needsFirst { needs }
        }
    }

    @ViewBuilder private var usage: some View {
        Section("How it works") {
            MainKeyChoice(settings: settings)
            KeyChoice(title: "Keys", keys: ReadKey.all(with: settings.trigger).map { ($0, $0.label) }, chosen: Binding { settings.readWith } set: { settings.readKey = $0 }, with: settings.trigger.label)
            KeyRow(keys: "Point at a text and press `\(settings.readWith.label)` + `\(settings.trigger.label)`", does: "Reads from that sentence on")
            KeyRow(keys: "Press them again, or `Esc`", does: "Stops reading")
            KeyRow(keys: "Press `Space` while it reads", does: "Pauses, and again to go on")
            KeyRow(keys: "Press `←` or `→` while it reads", does: "Jumps back or ahead 10 seconds")
            if controller.languages.translator != nil { LabeledContent { Button(SettingsView.Page.translation.label + "…") { open(.translation) } } label: { Text("Listen to foreign texts in your language") } }
        }
        if Voice.model.isInstalled {
            if KokoroPack.isPossible { allVoices; downloads } else {
                Section("Voice") {
                    voices("Female", Voice.female)
                    voices("Male", Voice.male)
                    speed { Button("Listen", action: controller.tryVoice) }
                }
            }
        }
    }
    private func speed(@ViewBuilder _ more: () -> some View = { EmptyView() }) -> some View {
        LabeledContent("Speed") {
            HStack {
                Picker("Speed", selection: $settings.voiceSpeed) { Text("Slower").tag(0.9); Text("Normal").tag(1.05); Text("Faster").tag(1.25); Text("Very fast").tag(1.5) }.labelsHidden().fixedSize()
                more()
            }
        }
    }

    // MARK: Voices

    private func isReady(_ pack: KokoroPack) -> Bool { pack.model.isInstalled && controller.downloads[pack.id] == nil && !controller.preparing.contains(pack.id) }

    /// One list: the default voice, and below it the languages that can have their own.
    private var allVoices: some View {
        let own = KokoroPack.allCases.filter(isReady).flatMap(\.languages)
        return Section("Voices") {
            LabeledContent {
                HStack(spacing: 10) {
                    Picker("Default voice", selection: Binding(get: { settings.voice }, set: { settings.voice = $0; controller.tryVoice() })) {
                        Section("Female") { ForEach(Voice.female) { Text(verbatim: $0.name).tag($0) } }
                        Section("Male") { ForEach(Voice.male) { Text(verbatim: $0.name).tag($0) } }
                    }.labelsHidden().fixedSize()
                    Button("Listen", action: controller.tryVoice)
                }
            } label: {
                Text("Default voice")
                if !own.isEmpty { Text("Reads every language that has no voice of its own below.") }
            }
            // Their own languages are in view, the others one click away.
            let mine = Set(settings.spoken.map(\.rawValue) + [settings.translateTo].compactMap { $0 }), others = own.filter { !mine.contains($0) }
            ForEach(own.filter(mine.contains), id: \.self, content: choice)
            if !others.isEmpty { Disclosure("More languages") { ForEach(others, id: \.self, content: choice) } }
            speed()
        }
    }
    private func choice(_ language: String) -> some View {
        let all = KokoroPack.voices(language), title = Translation.name(language), pack = KokoroPack.with(language)
        let isUsual = pack != .chinese && (settings.naturalVoice[language] == KokoroPack.usual || !settings.naturalVoices.contains(pack?.id ?? ""))
        return LabeledContent {
            HStack(spacing: 10) {
                Picker(selection: Binding(get: { isUsual ? KokoroPack.usual : KokoroPack.voice(language, male: settings.voice.isMale, chosen: settings.naturalVoice) ?? "" }, set: { controller.choose($0, for: language) })) {
                    if pack != .chinese { Text("Default voice").tag(KokoroPack.usual) }
                    ForEach([false, true], id: \.self) { male in
                        let some = all.filter { KokoroPack.isMale($0) == male }
                        if !some.isEmpty { Section(male ? "Male" : "Female") { ForEach(some, id: \.self) { Text(verbatim: KokoroPack.name($0, language)).tag($0) } } }
                    }
                } label: { Text(verbatim: title) }.labelsHidden().fixedSize()
                Button("Listen") { controller.tryVoice(for: language) }
            }
        } label: { Text(verbatim: title) }
    }

    private var downloads: some View {
        Section {
            ForEach(KokoroPack.allCases) { pack in
                LabeledContent {
                    if let progress = controller.downloads[pack.id] { ProgressView(value: progress).frame(width: 110) }
                    else if controller.preparing.contains(pack.id) { ProgressView().controlSize(.small); Text("Getting ready…") }
                    else if !pack.model.isInstalled { Button("Download \(pack.model.megabytes) MB") { controller.download(pack) } }
                    else {
                        HStack(spacing: 10) {
                            Label("Ready", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                            Button { controller.remove(pack) } label: { Image(systemName: "trash") }.help("Remove").accessibilityLabel("Remove")
                        }
                    }
                } label: {
                    Text(verbatim: Self.names(pack))
                    if pack == .chinese { Text("The default voice doesn’t speak this language.") }
                }
            }
        } header: { Text("More natural voices (optional)") } footer: {
            VStack(alignment: .leading, spacing: 3) {
                Text("They are made for one language each and sound more like a person. After the download, you choose them above.")
                Text(KokoroPack.western.model.credit).font(.caption)
            }.font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
        }
    }
    private static func names(_ pack: KokoroPack) -> String {
        let list = ListFormatter(); list.locale = Locale(identifier: Bundle.main.preferredLocalizations.first ?? "en")
        return list.string(from: pack.languages.map(Translation.name)) ?? ""
    }

    private var needs: some View {
        Section("Permissions") {
            PermissionRow(controller.screenPermission("Lets SayPill see the text under your mouse. It looks only while it reads to you. The pictures are never saved or sent."))
            LabeledContent { VoicesState(controller: controller) } label: {
                Text("Voices"); Text(Voice.model.note)
                if let problem = controller.voicesProblem { Text("The download didn’t work. \(problem)").foregroundStyle(.orange) }
                VoiceRules()
            }
            if settings.scrolls || controller.fullAccess { LabeledContent {
                if controller.fullAccess { Label("Allowed", systemImage: "checkmark.circle.fill").foregroundStyle(.green) }
                else { Button(showAccess ? "Hide" : "Set Up…") { showAccess.toggle() } }
            } label: {
                Text("Extended access (optional)")
                Text("SayPill can only read what’s on the screen. To scroll by itself in longer texts, it needs extended access. Without it, you scroll and SayPill keeps reading.")
            } }
            if showAccess, settings.scrolls, !controller.fullAccess {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Extended access is much bigger than the other permissions. It allows an app to control your whole Mac, so your Mac shows a strong warning. SayPill then also uses it to paste into apps like Spark.")
                        .font(.callout).fixedSize(horizontal: false, vertical: true)
                    HStack { Text("How to allow it").font(.callout.weight(.semibold)); Spacer(); Button("Allow…", action: controller.askForExtendedAccess) }
                    AccessStepList()
                }.padding(.vertical, 4)
            }
        }
    }

    /// All names are in view, so nobody has to open a menu to find the other half.
    private func voices(_ title: LocalizedStringKey, _ voices: [Voice]) -> some View {
        LabeledContent(title) {
            Picker(title, selection: $settings.voice) { ForEach(voices) { Text($0.name).tag($0) } }.pickerStyle(.segmented).labelsHidden().fixedSize()
        }
    }
}

/// A text couldn't be translated because its language isn't on this Mac. Right at the top, where nobody misses it.
struct MissingLanguages: View {
    @ObservedObject var languages: Languages
    var body: some View {
        let wanted = languages.missing.filter { Set(languages.wanted.map(Translation.base)).contains($0) }
        if !wanted.isEmpty {
            Section {
                ForEach(wanted, id: \.self) { language in
                    LabeledContent { Button("Download…") { languages.asking = language }.buttonStyle(.borderedProminent).disabled(languages.asking != nil) } label: {
                        Label { Text(verbatim: Translation.name(language)) } icon: { Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.orange) }
                        Text("Your Mac needs this language to translate your text.")
                    }
                }
            }
        }
    }
}

/// The languages this Mac still needs. macOS downloads one only after asking.
struct AppleLanguages: View {
    @ObservedObject var languages: Languages
    var body: some View {
        LabeledContent {
            Menu("Choose…") { ForEach(languages.missing, id: \.self) { language in Button(Translation.name(language)) { languages.asking = language } } }.fixedSize().disabled(languages.asking != nil)
        } label: {
            Text("More languages")
            Text("Your Mac downloads each language from Apple once. You can do that now or when you need it.")
        }
    }
}
/// Which language to read foreign texts in.
struct TranslationPicker: View {
    @ObservedObject var controller: DictationController
    @ObservedObject var settings: Settings
    @ObservedObject var languages: Languages
    init(controller: DictationController) { self.controller = controller; settings = controller.settings; languages = controller.languages }
    var body: some View {
        // A language that is still loading is shown as chosen, but nothing changes until it is here.
        Picker(selection: Binding { controller.waitsForBig ?? settings.translateTo } set: { controller.readIn($0) }) {
            Text("Off").tag(String?.none)
            Divider()
            let first = languages.suggested().filter { !languages.needsBig.contains($0) }, rest = languages.targets.filter { !first.contains($0) && !languages.needsBig.contains($0) }, big = languages.targets.filter(languages.needsBig.contains)
            entries(first)
            if !first.isEmpty { Divider() }
            entries(rest)
            if !big.isEmpty { Section("One download for all of these") { ForEach(big, id: \.self) { Text("\(Translation.name($0)) (needs a \(BetterTranslation.size) download)").tag(String?.some($0)) } } }
            if let chosen = settings.translateTo, !languages.targets.contains(chosen) { entries([chosen]) }  // the list isn't there yet
        } label: {
            Text("Translate to")
            Text("SayPill reads texts in other languages to you in the language you choose. The translation happens on this Mac.")
        }
    }
    private func entries(_ codes: [String]) -> some View { ForEach(codes, id: \.self) { Text(verbatim: Translation.name($0)).tag(String?.some($0)) } }
}

/// The voices come by themselves. A button is only there when that didn't work.
struct VoicesState: View {
    @ObservedObject var controller: DictationController
    var body: some View {
        if let progress = controller.downloads[Voice.model.id] {
            HStack(spacing: 8) {
                ProgressView(value: progress).frame(width: 110)
                Text(progress, format: .percent.precision(.fractionLength(0))).monospacedDigit().foregroundStyle(.secondary)
            }
        } else if Voice.model.isInstalled { Label("Ready", systemImage: "checkmark.circle.fill").foregroundStyle(.green) }
        else if controller.voicesProblem != nil { Button("Try Again") { controller.download(Voice.model) }.buttonStyle(.borderedProminent) }
        else { Button("Download \(Voice.model.megabytes) MB") { controller.download(Voice.model) }.buttonStyle(.borderedProminent) }
    }
}
/// Who made the voices, and the rules that come with them. Always in view, because the voices are downloaded without a click.
struct VoiceRules: View {
    @State private var isOpen = false
    var body: some View {
        VStack(alignment: .leading, spacing: 2) { Text(Voice.model.credit); Text("By using them, you accept the [rules for their use](voices:rules).") }.font(.caption)
            .environment(\.openURL, OpenURLAction { _ in isOpen = true; return .handled })
            .sheet(isPresented: $isOpen) { LicenceText(text: Credit.voiceRules) { isOpen = false } }
    }
}
/// The same in the setup.
struct VoicesCard: View {
    @ObservedObject var controller: DictationController
    var body: some View {
        let isLoading = controller.downloads[Voice.model.id] != nil, isReady = Voice.model.isInstalled && !isLoading
        SetupCard(icon: "person.wave.2.fill", title: Text("Voices"), why: isLoading ? "You can continue while it downloads." : Voice.model.note, state: isReady ? .done : controller.voicesProblem != nil ? .next : .later, control: {
            if isReady { Button("Listen", action: controller.tryVoice).controlSize(.large) } else { VoicesState(controller: controller) }
        }, more: {
            if let problem = controller.voicesProblem { Text("The download didn’t work. \(problem)").font(.callout).foregroundStyle(.orange) }
            VoiceRules().foregroundStyle(.secondary).padding(.leading, 52)
        })
    }
}
