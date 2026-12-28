import AppKit
import AVFoundation
import os
import SwiftUI

/// First start: permissions, speech model, microphone, practice.
@MainActor
public final class SetupModel: ObservableObject {
    public enum Step: Int, CaseIterable { case welcome, permissions, model, microphone, practice, translation, reading }
    /// Translating needs macOS 26.
    static func steps(translates: Bool) -> [Step] { Step.allCases.filter { $0 != .translation || translates } }
    var steps: [Step] { Self.steps(translates: controller.languages.translator != nil) }

    @Published public internal(set) var step: Step
    /// The microphone picked up a voice.
    @Published var heard = false
    @Published var micProblem: String?
    let meter = LevelMeter()
    let controller: DictationController
    var onFinish: () -> Void
    private var loudMoments = 0
    private let log = Logger(subsystem: "io.universaleverything.saypill", category: "setup")
    private var recorder: AudioRecorder?

    public init(controller: DictationController, from step: Step? = nil, onFinish: @escaping () -> Void = {}) {
        self.controller = controller; self.onFinish = onFinish
        self.step = step ?? Self.firstOpen(allowed: controller.allAllowed, installed: controller.settings.model.isInstalled, reading: controller.settings.readAloud, translating: controller.settings.recognizesChat && controller.languages.translator != nil)
    }

    /// Someone who quit halfway continues where something is missing.
    /// Reading the screen is only on if they got to that step, and macOS restarted SayPill there.
    static func firstOpen(allowed: Bool, installed: Bool, reading: Bool = false, translating: Bool = false) -> Step { !allowed ? .permissions : !installed ? .model : reading ? .reading : translating ? .translation : .microphone }

    /// The model may still be downloading while the microphone is tested.
    static func canContinue(_ step: Step, allowed: Bool, installed: Bool, downloading: Bool) -> Bool {
        switch step {
        case .permissions: return allowed
        case .model: return installed || downloading
        case .welcome, .microphone, .practice, .translation, .reading: return true
        }
    }
    var canContinue: Bool {
        let model = controller.settings.model
        return Self.canContinue(step, allowed: controller.allAllowed, installed: model.isInstalled, downloading: controller.downloads[model.id] != nil)
    }

    func next() {
        guard canContinue else { return }
        if let next = steps.first(where: { $0.rawValue > step.rawValue }) { step = next } else { onFinish() }
    }
    func back() { if let previous = steps.last(where: { $0.rawValue < step.rawValue }) { step = previous } }

    /// Single clicks and bumps don't count as a voice.
    func hear(_ level: Float) {
        meter.push(level)
        if level > 0.12 { loudMoments += 1 }
        if loudMoments >= 6, !heard { heard = true }
    }

    func startListening() {
        guard recorder == nil, controller.micAllowed else { return }
        let new = AudioRecorder()
        recorder = new
        micProblem = nil
        log.info("microphone test on")
        new.onLevel = { [weak self, weak new] level in
            _ = new?.take { $0.count }  // only the loudness is needed, so the sound is dropped at once
            DispatchQueue.main.async { MainActor.assumeIsolated { if let self, let new, self.recorder === new { self.hear(level) } } }
        }
        Task {
            do { try await new.start() } catch { if recorder === new { recorder = nil; micProblem = error.localizedDescription } }
            if recorder !== new { await new.stop() }  // stopped while it was still starting
        }
    }
    func stopListening() {
        guard let old = recorder else { return }
        recorder = nil
        log.info("microphone test off")
        meter.clear()
        Task { await old.stop() }
    }
    var isListening: Bool { recorder != nil }
}

public struct SetupView: View {
    @ObservedObject var setup: SetupModel
    @ObservedObject var controller: DictationController
    @ObservedObject var settings: Settings
    @State private var practiceText = ""
    @State private var showPrivacy = false
    @State private var clip = Clip.hold
    @FocusState private var typing: Bool

    public init(setup: SetupModel) { self.setup = setup; controller = setup.controller; settings = setup.controller.settings }

    static let size = CGSize(width: 720, height: 720)
    public var body: some View {
        VStack(spacing: 0) {
            stage.frame(maxWidth: .infinity).clipped()
            VStack(spacing: 6) {
                Text(title).font(.system(size: setup.step == .welcome ? 34 : 24, weight: .bold)).accessibilityAddTraits(.isHeader)
                Text(subtitle).font(setup.step == .welcome ? .title3 : .body).foregroundStyle(.secondary).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true).frame(maxWidth: 540)
            }.padding(.horizontal, 32).padding(.top, setup.step == .welcome ? 40 : 18).padding(.bottom, 6)
            Group {
                switch setup.step {
                case .welcome: Label("Free, and without an account", systemImage: "checkmark.seal.fill").font(.title3).foregroundStyle(.secondary).symbolRenderingMode(.multicolor).padding(.top, 14)
                case .permissions: permissions
                case .model: model
                case .microphone: microphone
                case .practice: practice
                case .translation: VStack(spacing: 0) {
                    cards(Clip.translation)
                    Form { DictationTranslation(controller: controller, showsKeys: false) }.formStyle(.grouped).scrollContentBackground(.hidden)
                }
                case .reading: VStack(spacing: 0) {
                    if translates { cards(Clip.reading(translates: true)) }
                    Form { ReadAloudSections(controller: controller) }.formStyle(.grouped).scrollContentBackground(.hidden).downloadsLanguages(controller.languages, target: settings.translateTo)
                }
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            HStack {
                Button("Back", action: setup.back).opacity(setup.step == .welcome ? 0 : 1).disabled(setup.step == .welcome).accessibilityHidden(setup.step == .welcome)
                Spacer()
                HStack(spacing: 7) {
                    ForEach(setup.steps, id: \.self) { Capsule().fill($0 == setup.step ? LanguageTag.color : .secondary.opacity(0.28)).frame(width: $0 == setup.step ? 22 : 7, height: 7) }
                }.animation(.snappy, value: setup.step).accessibilityElement(children: .ignore).accessibilityLabel("Step \((setup.steps.firstIndex(of: setup.step) ?? 0) + 1) of \(setup.steps.count)")
                Spacer()
                Button(nextLabel, action: setup.next).buttonStyle(.borderedProminent).tint(LanguageTag.color).disabled(!setup.canContinue)
            }.controlSize(.large).padding(.horizontal, 24).padding(.vertical, 16)
        }.frame(width: Self.size.width, height: Self.size.height).background(Color(nsColor: .windowBackgroundColor)).ignoresSafeArea()
        .onAppear { controller.watching = true; controller.refreshPermissions() }
        .onDisappear { controller.watching = false }
        .onChange(of: setup.step, initial: true) { _, step in
            switch step { case .translation: clip = .translate; case .reading: clip = .read; default: clip = .hold }
        }
    }

    private var translates: Bool { controller.languages.translator != nil }
    /// The upper part: what this page is about, without words.
    @ViewBuilder private var stage: some View {
        switch setup.step {
        case .welcome: WelcomeStage()
        case .permissions: PermissionStage(allowed: InputSource.isAvailable ? [("mic.fill", controller.micAllowed), ("keyboard.fill", controller.keysAllowed), ("character.cursor.ibeam", controller.inputAdded)] : [("mic.fill", controller.micAllowed), ("keyboard.fill", controller.fullAccess)])
        case .model: ModelStage(progress: controller.downloads[settings.model.id], isInstalled: settings.model.isInstalled)
        case .microphone:
            Waveform(meter: setup.meter).scaleEffect(3).frame(width: 440, height: 124).background(Capsule().fill(.black.opacity(0.92)).shadow(color: LanguageTag.color.opacity(setup.heard ? 0.6 : 0.25), radius: 28, y: 10))
                .padding(.top, 14).frame(maxWidth: .infinity).frame(height: 300).background(StageBackground())
        case .practice: Film(clips: Clip.dictation, clip: clips(Clip.dictation), talkKey: settings.trigger.label)
        case .translation: Film(clips: Clip.translation, clip: clips(Clip.translation), talkKey: settings.trigger.label)
        case .reading: Film(clips: Clip.reading(translates: translates), clip: clips(Clip.reading(translates: translates)), readKey: settings.readKey.label)
        }
    }
    /// The page changes a moment before the clip does.
    private func clips(_ all: [Clip]) -> Binding<Clip> { Binding { all.contains(clip) ? clip : all[0] } set: { clip = $0 } }
    private func cards(_ all: [Clip]) -> some View {
        HStack(alignment: .top, spacing: 10) {
            ForEach(all) { one in
                let on = clips(all).wrappedValue == one, done = one == .hold ? controller.practiced.contains(.hold) : one == .handsFree ? controller.practiced.contains(.handsFree) : nil
                Button { clip = one } label: {
                    HStack(alignment: .top, spacing: 8) {
                        if let done { Image(systemName: done ? "checkmark.circle.fill" : "circle").foregroundStyle(done ? .green : .secondary).font(.title3) }
                        VStack(alignment: .leading, spacing: 3) {
                            Text(name(one)).font(.system(size: 13, weight: .semibold))
                            keyText(how(one), size: 11.5).font(.system(size: 11.5)).foregroundStyle(.secondary)
                        }.multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }.padding(12).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(on ? LanguageTag.color.opacity(0.12) : .primary.opacity(0.05)))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(on ? LanguageTag.color : .primary.opacity(0.2), lineWidth: on ? 1.5 : 1)).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : []).accessibilityValue(done.map { $0 ? Text("Done") : Text("Not done yet") } ?? Text(verbatim: "")).accessibilityHint("Shows how it works")
            }
        }.fixedSize(horizontal: false, vertical: true).padding(.horizontal, 24).padding(.top, 8)
    }
    private func name(_ clip: Clip) -> LocalizedStringResource {
        switch clip {
        case .hold: "Short messages"
        case .handsFree: "Hands-free"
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
        case .translate: settings.recognizesChat ? "Turns on by itself in chats in other languages" : "First turn on “\(String(localized: "Recognize the language of the chat"))” below"
        case .shift: "Tap `⇧ Shift` while you talk"
        case .pick: "Tap `⇧ Shift`, then press `⇥ Tab`, `←` or `→`"
        case .read: "Point at it, then press `\(settings.readKey.label)` and `\(TriggerKey.fn.label)`"
        case .readTranslated: "SayPill translates it while it reads"
        }
    }

    private var title: String {
        switch setup.step {
        case .welcome: return String(localized: "Welcome to SayPill")
        case .permissions: return String(localized: "Let SayPill listen and type")
        case .model: return String(localized: "Download the speech model")
        case .microphone: return String(localized: "Say something")
        case .practice: return String(localized: "Try it")
        case .translation: return String(localized: "Should SayPill also translate for you?")
        case .reading: return String(localized: "Should SayPill also read your screen?")
        }
    }
    private var subtitle: String {
        switch setup.step {
        case .welcome: return String(localized: "Talk, and SayPill types it into the app you’re using. Everything happens on this Mac. Your voice and your text never leave it.")
        case .permissions: return String(localized: "Your Mac asks you once for each of these.")
        case .model: return String(localized: "SayPill needs it to turn your voice into text. You only download it once. After that, SayPill works without the internet.")
        case .microphone: return String(localized: "The bars should move when you talk and stay flat when you’re quiet.")
        case .practice: return String(localized: "Click into the box and dictate something. It works the same way in all your other apps.")
        case .translation: return String(localized: "If a chat is in another language, your words can come out in that language. You can also change this later in Settings.")
        case .reading: return String(localized: "Point at any text, and SayPill reads it to you. This is an extra. You can also turn it on later in Settings.")
        }
    }
    private var nextLabel: String {
        switch setup.step {
        case .welcome: return String(localized: "Get Started")
        case .microphone: return setup.heard ? String(localized: "Continue") : String(localized: "Skip")
        case .reading: return settings.readAloud ? String(localized: "Done") : String(localized: "Skip")
        default: return String(localized: "Continue")
        }
    }

    private var permissions: some View {
        Form {
            if MoveToApplications.isNeeded { Section { MoveToApplications() } }
            Section {
                PermissionRow(name: "Microphone", why: "Lets SayPill hear you while you dictate. Your voice is never saved.", ok: controller.micAllowed, ask: controller.askForMicrophone)
                TypingPermission(controller: controller)
            } footer: { if !InputSource.isAvailable { note("\(Self.accessHelp)") } }
            if controller.fnClashes { Section { FnHint(controller: controller) } }
            Section { Button("How SayPill Protects Your Privacy…") { showPrivacy = true } }
        }.formStyle(.grouped).scrollContentBackground(.hidden)
        .sheet(isPresented: $showPrivacy) {
            VStack(spacing: 0) {
                PrivacyView()
                Button("Done") { showPrivacy = false }.keyboardShortcut(.defaultAction).padding(14)
            }.frame(width: 500, height: 520)
        }
    }
    static var accessHelp: String {
        let use = String(localized: "SayPill uses this access only to notice the dictation key, see where your cursor is, paste your text there, and scroll when it reads to you.")
        if InputSource.isSigned { return use + " " + String(localized: "It can work with less access, but a bug in macOS 27.0 prevents that. Once you’ve updated macOS, you can switch in SayPill’s settings.") }
        if #available(macOS 27.3, *) { return String(localized: "The warning looks alarming because macOS lists everything an app with this access could do.") + " " + use }
        return use
    }

    private var model: some View {
        Form {
            Section {
                LanguagePicker(controller: controller)
            } header: { Text("Which language do you speak?") } footer: { note("Choose Automatic if you speak more than one language. If you only speak one, choose it here. SayPill then understands short sentences better.") }
            Section {
                LabeledContent {
                    if let progress = controller.downloads[settings.model.id] {
                        ProgressView(value: progress).frame(width: 130)
                        Text(progress, format: .percent.precision(.fractionLength(0))).monospacedDigit().foregroundStyle(.secondary)
                    } else if settings.model.isInstalled {
                        Label("Ready", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    } else if controller.downloadProblem == nil {
                        Button("Download \(settings.model.megabytes) MB") { controller.download(settings.model) }
                    }
                } label: { Text(settings.model.name); Text(settings.model.about()) }
                if controller.downloadProblem != nil, controller.wantedLanguage == nil { MissingModel(controller: controller) }
            } footer: { if controller.downloads[settings.model.id] != nil { note("You can continue while it downloads.") } else { note("You can choose a different speech model later in Settings.") } }
        }.formStyle(.grouped).scrollContentBackground(.hidden)
    }

    private var microphone: some View {
        VStack(spacing: 22) {
            Group {
                if let problem = setup.micProblem { Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
                else if setup.heard { Label("SayPill hears you", systemImage: "checkmark.circle.fill").foregroundStyle(.green) }
                else { Text("Listening…").foregroundStyle(.secondary) }
            }.font(.title3)
            VStack(spacing: 8) {
                if let name = AVCaptureDevice.default(for: .audio)?.localizedName { Text("Microphone: \(name)").foregroundStyle(.secondary) } else { Text("No microphone found").foregroundStyle(.secondary) }
                Button("Choose Another in Sound Settings…") { openSystemSettings("com.apple.Sound-Settings.extension") }
            }
        }.padding(.top, 26)
        .onAppear(perform: setup.startListening).onDisappear(perform: setup.stopListening)
        // A dictation needs the microphone for itself.
        .onChange(of: controller.phase) { _, phase in if phase == .idle { setup.startListening() } else { setup.stopListening() } }
    }

    private var practice: some View {
        VStack(alignment: .leading, spacing: 12) {
            cards(Clip.dictation).padding(.horizontal, -24)
            if let progress = controller.downloads[settings.model.id] {
                HStack { Text("The speech model is still downloading"); ProgressView(value: progress).frame(width: 130) }.foregroundStyle(.secondary)
            } else if !settings.model.isInstalled {
                MissingModel(controller: controller)
            }
            TextEditor(text: $practiceText).font(.title3).scrollContentBackground(.hidden).padding(8).focused($typing)
                .background(RoundedRectangle(cornerRadius: 12).fill(.background)).overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(typing ? LanguageTag.color : .secondary.opacity(0.3), lineWidth: typing ? 1.5 : 1))
                .frame(height: 72).accessibilityLabel("Practice text")
            if controller.fnClashes { FnHint(controller: controller) }
            Toggle("Open SayPill when my Mac starts", isOn: Binding(get: { settings.openAtLogin }, set: { settings.openAtLogin = $0 }))
        }.padding(.horizontal, 24).onAppear { typing = true }
    }
    private func note(_ text: LocalizedStringResource) -> some View {
        Text(text).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// What SayPill may do so far. Each picture turns green.
struct PermissionStage: View {
    let allowed: [(icon: String, isOn: Bool)]
    var body: some View {
        HStack(spacing: 0) {
            ForEach(allowed.indices, id: \.self) { i in
                let one = allowed[i]
                if i > 0 { Capsule().fill(.white.opacity(0.8)).frame(width: 56, height: 3) }
                Image(systemName: one.icon).font(.system(size: 26, weight: .medium)).foregroundStyle(LanguageTag.color).frame(width: 68, height: 68)
                    .background(Circle().fill(.white).shadow(color: .black.opacity(0.12), radius: 9, y: 4))
                    .overlay(alignment: .bottomTrailing) { if one.isOn { Image(systemName: "checkmark.circle.fill").font(.system(size: 22)).foregroundStyle(.white, .green).transition(.scale) } }
                    .animation(.spring(duration: 0.4, bounce: 0.4), value: one.isOn)
            }
        }.padding(.top, 20).frame(maxWidth: .infinity).frame(height: 150).background(StageBackground()).environment(\.colorScheme, .light).accessibilityHidden(true)
    }
}

/// The speech model comes to this Mac.
struct ModelStage: View {
    let progress: Double?, isInstalled: Bool
    var body: some View {
        ZStack {
            Circle().fill(.white).shadow(color: .black.opacity(0.12), radius: 16, y: 7)
            Circle().stroke(LanguageTag.color.opacity(0.15), lineWidth: 9).padding(13)
            Circle().trim(from: 0, to: isInstalled ? 1 : progress ?? 0).stroke(isInstalled ? .green : LanguageTag.color, style: StrokeStyle(lineWidth: 9, lineCap: .round)).rotationEffect(.degrees(-90)).padding(13).animation(.easeOut(duration: 0.3), value: progress)
            Image(systemName: isInstalled ? "checkmark" : "waveform").font(.system(size: 46, weight: .semibold)).foregroundStyle(isInstalled ? .green : LanguageTag.color).contentTransition(.symbolEffect(.replace))
        }.frame(width: 164, height: 164).padding(.top, 14).frame(maxWidth: .infinity).frame(height: 260).background(StageBackground()).environment(\.colorScheme, .light).accessibilityHidden(true)
    }
}

/// The speech model isn't there, usually because the download failed. The button starts it right here, on any page.
struct MissingModel: View {
    @ObservedObject var controller: DictationController
    var body: some View {
        HStack(spacing: 12) {
            Label { Group { if let problem = controller.downloadProblem { Text("The download didn’t work. \(problem)") } else { Text("The speech model is missing.") } }.fixedSize(horizontal: false, vertical: true) }
                icon: { Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange) }
            Spacer(minLength: 0)
            Button(controller.downloadProblem == nil ? "Download" : "Try Again") { controller.download(controller.settings.model) }
        }
    }
}

/// What to click after "Allow…", in the words macOS uses. Shown until access is there.
struct AccessSteps: View {
    @ObservedObject var controller: DictationController
    struct Step { let text: LocalizedStringResource; var picture: AccessPicture.Window? }
    static var steps: [Step] {
        if #available(macOS 27.3, *) {
            return [Step(text: "Click `Allow…` above. If the System Settings list opens, click `+` below the list and choose **SayPill**.", picture: .addApp),
                    Step(text: "Click **Override System Protections** on the left, not the coloured button.", picture: .choose),
                    Step(text: "Click `OK` on every row, scrolling down to see them all. Then click **Allow System & App Protection Override** at the bottom left and confirm.", picture: .warning)]
        }
        return [Step(text: "Click `Allow…` above."), Step(text: "In System Settings, switch on SayPill under **\(place)**.")]
    }
    /// What macOS calls the page. It got a new name twice.
    static var place: String {
        if #available(macOS 27.3, *) { return String(localized: "System & App Protection Override") }
        if #available(macOS 27, *) { return String(localized: "Device Control and Data Access") }
        return String(localized: "Accessibility")
    }
    var body: some View { if !controller.fullAccess { AccessStepList() } }
}

struct AccessStepList: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(AccessSteps.steps.indices, id: \.self) { i in
                let step = AccessSteps.steps[i]
                HStack(alignment: .top, spacing: 10) {
                    Text(verbatim: "\(i + 1)").font(.callout.weight(.semibold)).monospacedDigit().foregroundStyle(.secondary).frame(width: 14)
                    keyText(step.text, size: 12).font(.callout).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                    if let picture = step.picture { AccessPicture(window: picture) }
                }.accessibilityElement(children: .combine)
            }
        }.padding(.vertical, 5)
    }
}

/// The permission to type: SayPill Input where possible, access to all apps in builds without a certificate.
struct TypingPermission: View {
    @ObservedObject var controller: DictationController
    /// In the settings, everything can also be turned off again.
    var canStop = false
    var body: some View {
        if InputSource.isAvailable {
            PermissionRow(name: "Dictation key", why: "Lets SayPill notice when you press `\(controller.settings.trigger.label)`.", how: "Click `Allow…`. In the list that opens, turn on the switch next to SayPill. If your Mac offers to quit and reopen SayPill, accept it.", ok: controller.keysAllowed, ask: controller.askForKeys, stop: canStop ? { controller.stopKeys() } : nil)
            if controller.askedForKeys, !controller.keysAllowed { MissingInList() }  // most Macs add SayPill by themselves
            PermissionRow(name: "Typing into your apps", why: "Lets SayPill put your words where your cursor is.", how: "Click `Allow…`, then allow it again when your Mac asks. Your Mac warns that the developer could see what you type. It says that about every app of this kind. SayPill never saves or sends what you type.", ok: controller.inputAdded, ask: controller.askToType, stop: canStop ? { controller.stopTyping() } : nil)
            if let problem = controller.inputProblem, !controller.inputAdded { Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
            else if controller.askedInVain, !controller.inputAdded { Label { keyText("Did your Mac not ask? Some versions of macOS have a bug here. Update macOS in System Settings, under General, then click `Allow…` again.") } icon: { Image(systemName: "questionmark.circle") }.foregroundStyle(.orange) }
        } else {
            PermissionRow(name: "Access to all apps", why: "Lets SayPill notice the dictation key and paste your text into any app.", ok: controller.fullAccess, ask: controller.askForAppsOrOpenSettings, stop: canStop ? { controller.giveUpOldAccess() } : nil)
            AccessSteps(controller: controller)
        }
    }
}

/// Some versions of macOS refuse Input Monitoring without a word and leave the app out of the list, seen on a new Mac with 27.2.1. No request adds it there, only the person can.
struct MissingInList: View {
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            keyText("**SayPill isn’t in the list?** Click `+` below the list, then choose **SayPill** in your Applications folder.", size: 12)
                .font(.callout).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
            AccessPicture(window: .addKey)
        }.accessibilityElement(children: .combine)
    }
}

/// Opened from the download window or the Downloads folder, macOS runs SayPill from a temporary read-only place, and permissions given there don't last.
struct MoveToApplications: View {
    static let isNeeded = isTemporary(Bundle.main.bundleURL.path, readOnly: (try? Bundle.main.bundleURL.resourceValues(forKeys: [.volumeIsReadOnlyKey]))?.volumeIsReadOnly ?? false)
    static func isTemporary(_ path: String, readOnly: Bool) -> Bool { readOnly || path.contains("/AppTranslocation/") }
    var body: some View {
        Label { Text("**Please move SayPill first.** Quit SayPill, drag it into your Applications folder and open it from there. Otherwise your Mac may forget what you allow here.") }
            icon: { Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange) }
    }
}

/// Access to all apps, which only apps like Spark need. People who come from a version before 0.2 still have it, and can remove it with one click.
struct ExtendedAccess: View {
    @ObservedObject var controller: DictationController
    @ObservedObject var settings: Settings
    @State var open = false
    init(controller: DictationController, open: Bool = false) { self.controller = controller; settings = controller.settings; _open = State(initialValue: open) }
    var body: some View {
        LabeledContent {
            if controller.hasOldAccess { Button("Remove", action: controller.giveUpOldAccess) }
            else if controller.fullAccess {
                HStack(spacing: 10) {
                    Label("Allowed", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    Button("Turn Off", action: controller.giveUpOldAccess).accessibilityLabel("Turn off: \(String(localized: "Extended access"))")
                }
            } else { Button(open ? "Hide" : "Set Up…") { open.toggle() } }
        } label: {
            if controller.hasOldAccess {
                Text("Extended access from an earlier version")
                if controller.inputAdded && controller.keysAllowed { Text("SayPill now works without it. It’s only still needed for a few apps, like Spark, and to scroll by itself when it reads to you. If you don’t need that, you can remove it.") } else { Text("SayPill still uses it until you’ve allowed everything above.") }
            } else {
                Text("Extended access (optional)")
                keyText("You only need it for two things. In a few apps that don’t let SayPill type, like Spark, SayPill then presses `⌘V` for you. And it can scroll by itself when it reads to you.", size: 11)
            }
        }
        if open, !controller.fullAccess {
            VStack(alignment: .leading, spacing: 10) {
                Text("What this means").font(.callout.weight(.semibold))
                Text("This permission is much bigger than the others. It allows an app to control your whole Mac, so your Mac shows a strong warning. There’s no smaller permission for this. SayPill uses it only to paste your text, to scroll when it reads to you, to notice the dictation key, and to see what kind of field your cursor is in. In browsers, it also checks the window title to recognize emails. None of this is saved or sent.")
                    .font(.callout).fixedSize(horizontal: false, vertical: true)
                keyText("Without it, nothing gets lost: SayPill copies your text, and you press `⌘V` yourself.", size: 12).font(.callout).fixedSize(horizontal: false, vertical: true)
                HStack { Text("How to allow it").font(.callout.weight(.semibold)); Spacer(); Button("Allow…", action: controller.askForExtendedAccess) }.padding(.top, 4)
                AccessStepList()
            }.padding(.vertical, 4)
        }
        if controller.removeByHand {
            Label { keyText("Please remove it by hand. In System Settings, open **Privacy & Security**, then **\(AccessSteps.place)**. Select **SayPill** and click `−` below the list.").fixedSize(horizontal: false, vertical: true) } icon: { Image(systemName: "hand.point.right").foregroundStyle(.orange) }
        }
    }
}

/// Shown only while Fn also does something in macOS.
struct FnHint: View {
    @ObservedObject var controller: DictationController
    private var text: LocalizedStringResource {
        controller.fnUse == .press ? "Your Mac also does something when you press `Fn 🌐︎`. To stop that, open Keyboard Settings and set **Press 🌐︎ key to** to **Do Nothing**."
            : "Tapping `Fn 🌐︎` twice can also start Apple’s own dictation. To stop that, open Keyboard Settings, find **Dictation** and set **Shortcut** to **Off**."
    }
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Label { keyText(text).fixedSize(horizontal: false, vertical: true) } icon: { Image(systemName: "globe").foregroundStyle(.orange) }.frame(maxWidth: .infinity, alignment: .leading)
            Button("Keyboard Settings…") { openSystemSettings("com.apple.Keyboard-Settings.extension") }
        }
    }
}

/// Which keys, and what they do.
struct KeyRow: View {
    let keys: LocalizedStringResource, does: LocalizedStringResource
    var body: some View { LabeledContent { Text(does) } label: { keyText(keys) } }
}

struct PermissionRow: View {
    let name: LocalizedStringResource, why: LocalizedStringResource
    /// What to do, shown only until it is allowed.
    var how: LocalizedStringResource?
    let ok: Bool, ask: () -> Void
    var stop: (() -> Void)?
    var body: some View {
        LabeledContent {
            if ok {
                HStack(spacing: 10) {
                    Label("Allowed", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    if let stop { Button("Turn Off", action: stop).accessibilityLabel("Turn off: \(String(localized: name))") }
                }
            } else { Button("Allow…", action: ask) }
        } label: {
            Text(name)
            keyText(why, size: 11)
            if !ok, let how { keyText(how, size: 12).font(.callout).foregroundStyle(.primary) }
        }
    }
}

/// Every language that any model knows. The right model comes along by itself.
struct LanguagePicker: View {
    @ObservedObject var controller: DictationController
    @ObservedObject var settings: Settings
    /// Says below which languages "Automatic" recognizes.
    var explains = true
    /// The language needs a download first.
    var needsMore = {}
    init(controller: DictationController, explains: Bool = true, needsMore: @escaping () -> Void = {}) {
        self.controller = controller; settings = controller.settings; self.explains = explains; self.needsMore = needsMore
    }
    var body: some View {
        Picker(selection: Binding { controller.wantedLanguage ?? settings.language } set: { controller.speak($0); if controller.wantedLanguage != nil { needsMore() } }) {
            Text(SpokenLanguage.auto.label).tag(SpokenLanguage.auto)
            Divider()
            ForEach(SpeechModel.allLanguages) { Text($0.label).tag($0) }
        } label: {
            Text("Spoken language")
            if explains, settings.language == .auto, controller.wantedLanguage == nil { Text("Automatic recognizes these languages: \(settings.model.languageNames).") }
        }
        if explains, let language = controller.wantedLanguage, let model = controller.wantedModel {
            LabeledContent {
                if let progress = controller.downloads[model.id] {
                    ProgressView(value: progress).frame(width: 110)
                } else if controller.downloadProblem != nil {
                    Button("Try Again") { controller.download(model) }
                } else {
                    Button("Download \(model.megabytes) MB") { controller.download(model) }
                }
            } label: {
                Text("\(language.label) needs another speech model. Until it’s ready, nothing changes.")
                if let problem = controller.downloadProblem { Text("The download didn’t work. \(problem)") }
            }
        }
    }
}

@MainActor func openSystemSettings(_ pane: String) { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:\(pane)")!) }
