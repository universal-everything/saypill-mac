import SwiftUI

/// Which settings page is open, so the menu can go straight to one.
@MainActor final class SettingsPlace: ObservableObject {
    @Published var page: SettingsView.Page
    init(_ page: SettingsView.Page = .general) { self.page = page }
}

public struct SettingsView: View {
    public enum Page: String, CaseIterable { case general = "General", reading = "Read Screen", dictionary = "Dictionary", emojis = "Emojis", history = "History", models = "Models", privacy = "Privacy", about = "About"
        var label: String {
            switch self {
            case .general: return String(localized: "General"); case .reading: return String(localized: "Read Screen"); case .dictionary: return String(localized: "Dictionary"); case .emojis: return String(localized: "Emojis"); case .history: return String(localized: "History")
            case .models: return String(localized: "Models"); case .privacy: return String(localized: "Privacy"); case .about: return String(localized: "About")
            }
        }
        var icon: String {
            switch self {
            case .general: return "gearshape"; case .reading: return "speaker.wave.2"; case .dictionary: return "character.book.closed"; case .emojis: return "face.smiling"; case .history: return "clock"
            case .models: return "cpu"; case .privacy: return "lock"; case .about: return "info.circle"
            }
        }
    }
    @ObservedObject var controller: DictationController
    @ObservedObject var settings: Settings
    @ObservedObject var updates: Updates
    @State private var newWord = ""
    var showSetup: () -> Void
    @ObservedObject var place: SettingsPlace

    init(controller: DictationController, updates: Updates? = nil, page: Page = .general, place: SettingsPlace? = nil, showSetup: @escaping () -> Void = {}) {
        self.updates = updates ?? Updates(info: nil)
        self.controller = controller; settings = controller.settings; self.place = place ?? SettingsPlace(page); self.showSetup = showSetup
    }

    public var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) { ForEach(Page.allCases, id: \.self, content: tab) }.padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 8)
            Divider()
            switch place.page {
            case .general: general
            case .models: models
            case .dictionary: dictionary
            case .emojis: EmojisView(settings: settings)
            case .history: history
            case .reading: Form { ReadAloudSections(controller: controller, canStop: true) }.formStyle(.grouped).downloadsLanguages(controller.languages, target: settings.translateTo)
            case .privacy: PrivacyView()
            case .about: AboutView()
            }
            Divider()
            // Closing the window doesn't quit SayPill, and not everyone looks for its icon in the menu bar.
            HStack {
                Text("SayPill keeps running when you close this window.").font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button("Quit SayPill") { NSApp.terminate(nil) }
            }.padding(.horizontal, 20).padding(.vertical, 12)
        }.frame(width: 640, height: 610)
        .onAppear { controller.watching = true; controller.refreshPermissions() }
        .onDisappear { controller.watching = false }
    }

    private func tab(_ page: Page) -> some View {
        let open = place.page == page
        return Button { place.page = page } label: {
            VStack(spacing: 3) {
                Image(systemName: page.icon).font(.system(size: 17)).frame(height: 22)
                Text(page.label).font(.caption).lineLimit(1).minimumScaleFactor(0.8).padding(.horizontal, 4)
            }
            .foregroundStyle(open ? Color.accentColor : .secondary)
            .frame(maxWidth: .infinity).padding(.vertical, 6)
            .background(open ? Color.primary.opacity(0.08) : .clear, in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(open ? .isSelected : [])
    }

    private var general: some View {
        Form {
            Section {
                LabeledContent { Button("Privacy…") { place.page = .privacy } } label: {
                    Label("Runs entirely on this Mac", systemImage: "lock.fill")
                    Text("Your voice and your text never leave it.")
                }
            }
            // Something is missing: show it first, because nothing works without it.
            if !controller.allAllowed { permissions }
            Section("Dictation") {
                KeyChoice(title: "Dictation key", keys: TriggerKey.allCases.map { ($0, $0.label) }, chosen: $settings.trigger)
                KeyRow(keys: "Hold `\(settings.trigger.label)`", does: "Records until you let go")
                KeyRow(keys: "Tap `\(settings.trigger.label)` twice", does: "Records until you tap it again")
                KeyRow(keys: "Press `Esc`", does: "Cancels the recording")
                MicrophonePicker(settings: settings)
                LanguagePicker(controller: controller)
                Toggle(isOn: $settings.formatting) {
                    Text("Add paragraphs for me")
                    Text("Splits longer dictations into short paragraphs. Your words stay the same. In English and German, greetings and sign-offs also get their own lines, and you can say “new paragraph” or “new line”.")
                }
                Toggle(isOn: $settings.shortNumbers) {
                    Text("Shorten round numbers")
                    Text("In English, “200,000” becomes “200K” and “2,300,000” becomes “2.3 million”. In German, only millions get shorter. Exact numbers stay as they are.")
                }
            }
            DictationTranslation(controller: controller)
            if controller.allAllowed { permissions }
            Section("App") {
                AppLanguagePicker(controller: controller)
                Toggle(isOn: $settings.showBar) {
                    Text("Always show the pill")
                    Text("The pill is the small shape at the bottom of your screen. If you turn this off, it only appears while SayPill is at work or has a message for you.")
                }
                Toggle("Play sounds when recording starts and stops", isOn: $settings.sounds)
                Toggle("Open SayPill when my Mac starts", isOn: Binding(get: { settings.openAtLogin }, set: { settings.openAtLogin = $0 }))
                if updates.isAvailable {
                    Toggle(isOn: Binding(get: { updates.automatic }, set: { updates.automatic = $0 })) {
                        Text("Check for updates once a day")
                        Text("SayPill tells you when there’s a new version. You decide when to install it.")
                    }
                    Button(updates.menuTitle ?? "", action: updates.check)
                }
                Button("Show Setup Again…", action: showSetup)
            }
        }.formStyle(.grouped)
    }

    private var permissions: some View {
        Section("Permissions") {
            if MoveToApplications.isNeeded { MoveToApplications() }
            PermissionRow(name: "Microphone", why: "Lets SayPill hear you while you dictate. Your voice is never saved.", ok: controller.micAllowed, ask: controller.askForMicrophone, stop: controller.stopMicrophone)
            TypingPermission(controller: controller, canStop: true)
            if controller.fnClashes { FnHint(controller: controller) }
            if InputSource.isAvailable { ExtendedAccess(controller: controller) }
        }
    }

    private var models: some View {
        Form {
            Section("Speech model") {
                ForEach(SpeechModel.all) { model in
                    LabeledContent {
                        if let progress = controller.downloads[model.id] {
                            ProgressView(value: progress).frame(width: 110)
                        } else if !model.isInstalled {
                            Button("Download \(model.megabytes) MB") { controller.download(model) }
                        } else if settings.modelID == model.id {
                            Label("In use", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                        } else {
                            Button("Use") { settings.modelID = model.id }
                        }
                    } label: { Text(model.name); Text(model.about()); Text(model.languageNames); Text(model.credit).font(.caption).foregroundStyle(.secondary) }
                }
            }
            if controller.languages.translator != nil, BetterTranslation.isPossible { translators }
            Section {
                Picker("Free up memory after", selection: $settings.idleMinutes) {
                    Text("1 minute").tag(1); Text("5 minutes").tag(5); Text("15 minutes").tag(15); Text("Never").tag(0)
                }
            } footer: {
                Text("SayPill uses about 600 MB of memory while it’s ready to listen. If you don’t dictate for a while, it frees that memory. It gets ready again when you start your next dictation.")
                    .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
            }
        }.formStyle(.grouped)
    }

    private var translators: some View {
        let better = BetterTranslation.model, inUse = settings.betterTranslation && better.isInstalled
        return Section("Translation") {
            LabeledContent {
                if inUse { Button("Use") { settings.betterTranslation = false } } else { Label("In use", systemImage: "checkmark.circle.fill").foregroundStyle(.green) }
            } label: { Text(verbatim: "Apple"); Text("Fast, and nothing extra to download.") }
            LabeledContent {
                if let progress = controller.downloads[better.id] {
                    ProgressView(value: progress).frame(width: 110)
                } else if !better.isInstalled {
                    Button("Download \(better.megabytes) MB") { settings.betterTranslation = true; controller.download(better) }
                } else if inUse {
                    Label("In use", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                } else {
                    HStack {
                        Button { controller.removeBetterTranslation() } label: { Image(systemName: "trash") }.help("Remove").accessibilityLabel("Remove")
                        Button("Use") { settings.betterTranslation = true }
                    }
                }
            } label: { Text("Better translation"); Text(better.note); Text(better.credit).font(.caption) }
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
        Form {
            Section {
                Toggle("Keep the last 200 dictations on this Mac", isOn: $settings.keepHistory)
                if !settings.history.isEmpty { Button("Delete All", role: .destructive) { settings.history = [] } }
            } footer: {
                Text("You can copy them again here. They’re saved only on this Mac and are not part of your Time Machine backups. After 200, each new dictation replaces the oldest one. If you turn this off, all saved dictations are deleted.")
                    .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
            }
            Section {
                if settings.history.isEmpty { Text("Your dictations will appear here.").foregroundStyle(.secondary) }
                ForEach(settings.history) { entry in
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(entry.text).textSelection(.enabled)
                            if let original = entry.original { Text(original).font(.callout).foregroundStyle(.secondary).textSelection(.enabled) }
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
