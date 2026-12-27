import SwiftUI

/// Turning on reading the screen, and what it needs. The same in the setup and in the settings.
struct ReadAloudSections: View {
    @ObservedObject var controller: DictationController
    @ObservedObject var settings: Settings
    /// In the settings, permissions can also be turned off again.
    var canStop = false
    @State private var showAccess = false
    @State private var showRules = false
    init(controller: DictationController, canStop: Bool = false) { self.controller = controller; settings = controller.settings; self.canStop = canStop }

    var body: some View {
        if settings.readAloud, settings.translateTo != nil { MissingLanguages(languages: controller.languages) }
        Section {
            Toggle(isOn: $settings.readAloud) {
                Text("Read my screen")
                Text("SayPill reads the text on your screen aloud, in any app.")
            }
            if settings.readAloud {
                Toggle(isOn: $settings.scrolls) {
                    Text("Scroll for me")
                    Text(!settings.scrolls ? "You scroll, and SayPill keeps reading." : controller.fullAccess ? "When a text is longer than the window, SayPill scrolls on by itself." : "This needs extended access. You can set it up below.")
                }
            }
        }
        if settings.readAloud {
            usage; needs
        }
    }

    @ViewBuilder private var usage: some View {
        Section("How it works") {
            KeyChoice(title: "Keys", keys: ReadKey.allCases.map { ($0, $0.label) }, chosen: $settings.readKey, with: TriggerKey.fn.label)
            KeyRow(keys: "Point at a text and press `\(settings.readKey.label)` + `\(TriggerKey.fn.label)`", does: "Reads from that sentence on")
            KeyRow(keys: "Press them again, or `Esc`", does: "Stops reading")
            KeyRow(keys: "Press `←` or `→` while it reads", does: "Jumps back or ahead 10 seconds")
            if controller.languages.translator != nil {
                KeyRow(keys: "Tap `⇧ Shift` while it reads", does: "Turns translation on or off")
                KeyRow(keys: "Then press `⇥ Tab`, `←` or `→`", does: "Changes the language")
                KeyRow(keys: "Press `↩ Return`", does: "Takes this language")
            }
        }
        TranslationSection(settings: settings, languages: controller.languages)
        if Voice.model.isInstalled {
            if canStop, KokoroPack.isPossible { allVoices; downloads } else {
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

    // MARK: Voices in the settings. The setup stays short.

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
            ForEach(own, id: \.self, content: choice)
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
        } header: { Text("More natural voices") } footer: {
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
            PermissionRow(name: "Screen Recording", why: "Lets SayPill see the text under your mouse. It looks only while it reads to you. The pictures are never saved or sent.",
                          how: "Click `Allow…`. In the list that opens, turn on the switch next to SayPill. If your Mac offers to quit and reopen SayPill, accept it.",
                          ok: controller.screenAllowed, ask: controller.askForScreen, stop: canStop ? { controller.stopScreen() } : nil)
            LabeledContent {
                if let progress = controller.downloads[Voice.model.id] { ProgressView(value: progress).frame(width: 110) }
                else if Voice.model.isInstalled { Label("Ready", systemImage: "checkmark.circle.fill").foregroundStyle(.green) }
                else { Button("Download \(Voice.model.megabytes) MB") { controller.download(Voice.model) } }
            } label: {
                Text("Voices"); Text(Voice.model.note)
                VStack(alignment: .leading, spacing: 2) {  // one text for the label, a fourth one would be too pale
                    Text(Voice.model.credit)
                    if !Voice.model.isInstalled { Text("By downloading them, you accept the [rules for their use](voices:rules).") }
                }.font(.caption)
            }
            .environment(\.openURL, OpenURLAction { _ in showRules = true; return .handled })
            .sheet(isPresented: $showRules) { LicenceText(text: Credit.voiceRules) { showRules = false } }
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

/// Which language to translate into, and the languages this Mac still needs for that.
struct TranslationSection: View {
    @ObservedObject var settings: Settings
    @ObservedObject var languages: Languages

    var body: some View {
        Section("Translation") {
            if languages.translator == nil {
                LabeledContent { Text("Needs macOS 26 or later") } label: { Text("Translate to") }
            } else {
                Picker(selection: $settings.translateTo) {
                    Text("Off").tag(String?.none)
                    Divider()
                    let first = languages.suggested(), rest = languages.targets.filter { !first.contains($0) }
                    entries(first)
                    if !first.isEmpty { Divider() }
                    entries(rest)
                    if let chosen = settings.translateTo, !languages.targets.contains(chosen) { entries([chosen]) }  // the list isn't there yet
                } label: {
                    Text("Translate to")
                    Text("SayPill reads texts in other languages to you in the language you choose. The translation happens on this Mac.")
                }
                if settings.translateTo != nil, !languages.missing.isEmpty { downloads }
            }
        }
    }

    private var downloads: some View {
        LabeledContent {
            Menu("Download…") { ForEach(languages.missing, id: \.self) { language in Button(Translation.name(language)) { languages.asking = language } } }.fixedSize().disabled(languages.asking != nil)
        } label: {
            Text("More languages")
            Text("Your Mac downloads each language from Apple once. You can do that now or when you need it.")
        }
    }
    private func entries(_ codes: [String]) -> some View { ForEach(codes, id: \.self) { Text(verbatim: Translation.name($0)).tag(String?.some($0)) } }
}
