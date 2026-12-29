import SwiftUI

/// Which settings page is open, so the menu can go straight to one.
@MainActor final class SettingsPlace: ObservableObject {
    @Published var page: SettingsView.Page
    init(_ page: SettingsView.Page = .general) { self.page = page }
}

public struct SettingsView: View {
    public enum Page: String, CaseIterable { case general = "General", languages = "Languages", dictation = "Dictation", translation = "Translation", reading = "Read Screen", dictionary = "Dictionary", emojis = "Emojis", history = "History", models = "Language Models", permissions = "Permissions", privacy = "Privacy", about = "About"
        var label: String {
            switch self {
            case .general: return String(localized: "General"); case .languages: return String(localized: "Languages"); case .dictation: return String(localized: "Dictation"); case .translation: return String(localized: "Translation")
            case .reading: return String(localized: "Read Screen"); case .dictionary: return String(localized: "Dictionary"); case .emojis: return String(localized: "Emojis"); case .history: return String(localized: "History")
            case .models: return String(localized: "Language Models"); case .permissions: return String(localized: "Permissions"); case .privacy: return String(localized: "Privacy"); case .about: return String(localized: "About")
            }
        }
        var icon: String {
            switch self {
            case .general: return "gearshape"; case .languages: return "globe"; case .dictation: return "mic"; case .translation: return "character.bubble"; case .reading: return "speaker.wave.2"
            case .dictionary: return "character.book.closed"; case .emojis: return "face.smiling"; case .history: return "clock"; case .models: return "cpu"; case .permissions: return "checkmark.shield"; case .privacy: return "lock"; case .about: return "info.circle"
            }
        }
        /// One sentence below the title. Some pages explain themselves.
        var intro: LocalizedStringResource? {
            switch self {
            case .languages: "SayPill gets the right speech recognition and voices for your languages by itself."
            case .dictation: "Talk instead of typing, in any app."
            case .translation: "SayPill translates in two ways, both on this Mac."
            case .reading: "Point at any text, and SayPill reads it aloud."
            case .models: "SayPill chooses the speech model that fits your languages. You can also do that yourself."
            case .permissions: "Your Mac asks you once for each of these."
            default: nil
            }
        }
        static let groups: [(title: String?, pages: [Page])] = [(nil, [.general, .languages]), (String(localized: "Use SayPill"), [.dictation, .translation, .reading]), (String(localized: "Your words"), [.dictionary, .emojis, .history]), ("SayPill", [.models, .permissions, .privacy, .about])]
    }
    @ObservedObject var controller: DictationController
    @ObservedObject var settings: Settings
    @ObservedObject var languages: Languages
    @ObservedObject var updates: Updates
    @State private var newWord = ""
    @State private var search = ""
    /// Permissions are at the very top while one is missing. That only changes when the window opens, never under the mouse.
    @State private var permissionsFirst: Bool
    var showSetup: () -> Void
    /// Higher in pictures that show a whole page.
    let height: CGFloat
    /// Drawn as on a Mac where everything is allowed.
    let isPicture: Bool
    @ObservedObject var place: SettingsPlace

    init(controller: DictationController, updates: Updates? = nil, page: Page = .general, place: SettingsPlace? = nil, height: CGFloat = size.height, isPicture: Bool = false, search: String = "", showSetup: @escaping () -> Void = {}) {
        self.updates = updates ?? Updates(info: nil)
        self.controller = controller; settings = controller.settings; languages = controller.languages; self.place = place ?? SettingsPlace(page); self.showSetup = showSetup
        self.height = height; _search = State(initialValue: search)
        self.isPicture = isPicture; _permissionsFirst = State(initialValue: !controller.allAllowed && !isPicture)
    }

    static let size = CGSize(width: 780, height: 640), sidebar: CGFloat = 200
    public var body: some View {
        HStack(spacing: 0) {
            side.frame(width: Self.sidebar)
            Divider()
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
        }.frame(width: Self.size.width, height: height)
        .downloadsLanguages(languages, target: settings.translateTo)
        .onAppear { controller.watching = true; controller.refreshPermissions(); permissionsFirst = !controller.allAllowed && !isPicture }
        .onDisappear { controller.watching = false }
    }

    // MARK: Sidebar

    private var side: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    if permissionsFirst { row(.permissions) }
                    ForEach(Page.groups.indices, id: \.self) { i in
                        let group = Page.groups[i]
                        if let title = group.title { Text(verbatim: title).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary).padding(.horizontal, 10).padding(.top, 14).padding(.bottom, 3).accessibilityAddTraits(.isHeader) }
                        ForEach(group.pages.filter { $0 != .permissions || !permissionsFirst }, id: \.self, content: row)
                    }
                }.padding(10)
            }.scrollBounceBehavior(.basedOnSize)
            Divider()
            // Closing the window doesn't quit SayPill, and not everyone looks for its icon in the menu bar.
            VStack(alignment: .leading, spacing: 8) {
                Text("SayPill keeps running when you close this window.").font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Button("Quit SayPill") { NSApp.terminate(nil) }.controlSize(.small)
            }.padding(14)
        }.background(.primary.opacity(0.03))
    }
    private func row(_ page: Page) -> some View {
        let open = place.page == page
        return Button { place.page = page } label: {
            HStack(spacing: 9) {
                Image(systemName: page.icon).font(.system(size: 13, weight: .medium)).foregroundStyle(open ? .white : LanguageTag.color).frame(width: 20)
                Text(page.label).font(.system(size: 13)).lineLimit(1).minimumScaleFactor(0.8).foregroundStyle(open ? .white : .primary)
                Spacer(minLength: 0)
                if needsSomething(page) { Circle().fill(.orange).frame(width: 8, height: 8).accessibilityLabel("Something is missing here") }
            }.padding(.horizontal, 9).frame(height: 28).background(open ? LanguageTag.color : .clear, in: RoundedRectangle(cornerRadius: 7, style: .continuous)).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(open ? .isSelected : [])
    }
    /// An orange dot, so that people find what doesn't work yet.
    func needsSomething(_ page: Page) -> Bool {
        func isMissing(_ model: SpeechModel) -> Bool { !controller.isHere(model) && controller.downloads[model.id] == nil }
        switch page {
        case .permissions: return !controller.allAllowed
        case .dictation: return !controller.allAllowed || isMissing(settings.model)
        case .reading: return settings.readAloud && (!controller.screenAllowed || isMissing(Voice.model))
        case .translation: return languages.translator != nil && settings.translatesDictation && (settings.recognizesChat && !controller.screenAllowed || controller.missingPair != nil)
        default: return false
        }
    }

    // MARK: Pages

    private var content: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 3) {
                Text(place.page.label).font(.system(size: 21, weight: .bold)).accessibilityAddTraits(.isHeader)
                if let intro = place.page.intro { Text(intro).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
            }.padding(.horizontal, 22).padding(.top, 16).padding(.bottom, 2)
            switch place.page {
            case .general: general
            case .languages: form { LanguagesPage(controller: controller) { place.page = $0 } }
            case .dictation: form { if !controller.allAllowed { missing }; DictationPage(controller: controller) { place.page = $0 } }
            case .translation: form { TranslationPage(controller: controller) }
            case .reading: form { ReadAloudSections(controller: controller) { place.page = $0 } }
            case .dictionary: dictionary
            case .emojis: EmojisView(settings: settings)
            case .history: history
            case .models: form { ModelsPage(controller: controller) }
            case .permissions: form { PermissionsPage(controller: controller) }
            case .privacy: PrivacyView()
            case .about: AboutView()
            }
        }
    }
    private func form<V: View>(@ViewBuilder _ content: () -> V) -> some View { Form(content: content).formStyle(.grouped) }
    /// Nothing works without these, so they come first where someone looks for the reason.
    private var missing: some View {
        Section("Needed first") {
            if !controller.micAllowed { PermissionRow(controller.neededPermissions[0]) }
            TypingPermission(controller: controller, onlyMissing: true)
        }
    }

    private var general: some View {
        form {
            Section {
                AppLanguagePicker(controller: controller)
                Toggle(isOn: $settings.showBar) {
                    Text("Always show the pill")
                    Text("The pill is the small shape at the bottom of your screen. If you turn this off, it only appears while SayPill is at work or has a message for you.")
                }
                Toggle("Play sounds when recording starts and stops", isOn: $settings.sounds)
                Toggle("Open SayPill when my Mac starts", isOn: Binding(get: { settings.openAtLogin }, set: { settings.openAtLogin = $0 }))
            }
            if updates.isAvailable {
                Section("Updates") {
                    Toggle(isOn: Binding(get: { updates.automatic }, set: { updates.automatic = $0 })) {
                        Text("Check for updates once a day")
                        Text("SayPill tells you when there’s a new version. You decide when to install it.")
                    }
                    Button(updates.menuTitle ?? "", action: updates.check)
                }
            }
            Section { LabeledContent { Button("Show Setup Again…", action: showSetup) } label: { Text("Go through all steps once more") } }
            Section {
                Label("Runs entirely on this Mac", systemImage: "lock.fill")
                Text("Your voice and your text never leave it.").foregroundStyle(.secondary)
            }
        }
    }

    private var dictionary: some View {
        Form {
            Section {
                HStack {
                    TextField("New word", text: $newWord, prompt: Text("Add a name or word")).labelsHidden().onSubmit(addWord)
                    Button("Add", action: addWord).disabled(newWord.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                ForEach(settings.dictionary, id: \.self) { word in
                    HStack {
                        Text(word)
                        Spacer()
                        Button { settings.dictionary.removeAll { $0 == word } } label: { Image(systemName: "minus.circle") }.buttonStyle(.borderless).accessibilityLabel("Remove \(word)")
                    }
                }
            } header: { Text("Your words") } footer: {
                Text("Add words that SayPill often gets wrong, spelled the way you want them. When SayPill hears something that sounds similar, it writes your word. SayPill also uses your words when it reads your screen to you.")
                    .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
            }
            Section {
                ForEach($settings.corrections) { $item in
                    HStack {
                        TextField("You say", text: $item.heard, prompt: Text("You say")).labelsHidden()
                        Image(systemName: "arrow.right").foregroundStyle(.secondary)
                        TextField("SayPill writes", text: $item.write, prompt: Text("SayPill writes")).labelsHidden()
                        Button { settings.corrections.removeAll { $0.id == item.id } } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.borderless).accessibilityLabel("Remove")
                    }
                }
                Button("Add Shortcut") { settings.corrections.append(Correction(heard: "", write: "")) }
            } header: { Text("Shortcuts") } footer: {
                Text("Say “my email”, for example, and SayPill writes your email address.")
                    .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
            }
        }.formStyle(.grouped)
    }
    private func addWord() {
        let word = newWord.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !word.isEmpty else { return }
        settings.dictionary = [word] + settings.dictionary.filter { $0.caseInsensitiveCompare(word) != .orderedSame }
        newWord = ""
    }

    private var history: some View {
        let words = HistorySearch(search), found = settings.history.filter(words.finds)
        return VStack(spacing: 0) {
            if !settings.history.isEmpty { SearchField(text: $search, prompt: "Search your dictations").padding(.horizontal, 20).padding(.top, 10) }
            Form {
                // While someone searches, the results come first.
                if words.isEmpty {
                    Section {
                        Toggle("Keep the last 200 dictations on this Mac", isOn: $settings.keepHistory)
                        if !settings.history.isEmpty { Button("Delete All", role: .destructive) { settings.history = [] } }
                    } footer: {
                        Text("You can copy them again here. They’re saved only on this Mac and are not part of your Time Machine backups. After 200, each new dictation replaces the oldest one. If you turn this off, all saved dictations are deleted.")
                            .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                Section {
                    if settings.history.isEmpty { Text("Your dictations will appear here.").foregroundStyle(.secondary) }
                    else if found.isEmpty { Text("Nothing found").foregroundStyle(.secondary) }
                    ForEach(found) { entry in
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(words.marked(entry.text)).textSelection(.enabled)
                                if let original = entry.original { Text(words.marked(original)).font(.callout).foregroundStyle(.secondary).textSelection(.enabled) }
                                Text(entry.date, format: .dateTime.day().month().hour().minute()).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Copy") { copyToClipboard(entry.text) }.controlSize(.small)
                        }
                    }
                }
            }.formStyle(.grouped)
        }
    }
}

@MainActor func copyToClipboard(_ text: String) {
    NSPasteboard.general.prepareForNewContents()
    NSPasteboard.general.setString(text, forType: .string)
}

struct MicrophonePicker: View {
    @ObservedObject var settings: Settings
    @StateObject private var microphones = MicrophoneList()
    var body: some View {
        Picker(selection: Binding(get: { settings.microphone?.id }, set: { id in settings.microphone = microphones.all.first { $0.id == id } ?? (id == settings.microphone?.id ? settings.microphone : nil) })) {
            Text(verbatim: MicrophoneChoice.automatic(microphones.current)).tag(String?.none)
            Divider()
            ForEach(MicrophoneChoice.list(microphones.all, chosen: settings.microphone), id: \.choice.id) { Text(verbatim: $0.title).tag(Optional($0.choice.id)) }
        } label: {
            Text("Microphone")
            Text("Automatic is the one your Mac uses. If the one you choose isn’t connected, SayPill uses that one too.")
        }
    }
}
