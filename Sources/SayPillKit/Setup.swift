import AppKit
import AVFoundation
import os
import SwiftUI

/// First start: languages, permissions, microphone, and a try at everything.
@MainActor
public final class SetupModel: ObservableObject {
    public enum Step: Int, CaseIterable, Sendable { case welcome, languages, permissions, microphone, practice, translation, reading, ready }
    /// Translating needs macOS 26.
    static func steps(translates: Bool) -> [Step] { Step.allCases.filter { $0 != .translation || translates } }
    var steps: [Step] { Self.steps(translates: controller.languages.translator != nil) }

    /// Kept while the setup is open, because macOS starts SayPill again after some permissions. Then it goes on right there.
    @Published public internal(set) var step: Step { didSet { controller.settings.setupStep = step } }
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
        controller.settings.setupStep = self.step
        arrived()
    }
    /// Where the setup goes on after a restart in the middle of it.
    static func goOn(at step: Step?, allowed: Bool) -> Step? { step.map { !allowed && $0.rawValue > Step.permissions.rawValue ? .permissions : $0 } }
    /// What a page needs comes by itself. People only decide what nobody else can decide for them.
    private func arrived() {
        switch step {
        case .languages: if !controller.missingSpeech.isEmpty { controller.settle() }  // also a small one next to a big one that is here
        case .reading:
            if !controller.settings.hasDecidedOnReading { controller.settings.readAloud = true }
            readInOwnLanguage()
            controller.loadNatural()
        default: break
        }
    }

    /// Foreign texts are read in the first language someone speaks, unless they have chosen before, or it needs the big download.
    private func readInOwnLanguage() {
        let settings = controller.settings, languages = controller.languages
        guard !settings.hasDecidedOnTarget, let own = settings.spoken.first?.rawValue ?? controller.home() else { return }
        Task {
            await languages.refresh(target: nil)
            guard !settings.hasDecidedOnTarget, languages.targets.contains(own), !languages.needsBig.contains(own) else { return }
            settings.readIn(own)
            await languages.refresh(target: own)
            // macOS asks before it downloads a language, so the page only offers the most useful one.
            if own != "en", !settings.readInOriginal.contains("en"), languages.missing.contains("en") { languages.want("en") }
        }
    }

    /// Someone who quit halfway continues where something is missing.
    /// Reading the screen is only on if they got to that step, and macOS restarted SayPill there.
    static func firstOpen(allowed: Bool, installed: Bool, reading: Bool = false, translating: Bool = false) -> Step { !installed ? .languages : !allowed ? .permissions : reading ? .reading : translating ? .translation : .microphone }

    /// The model may still be downloading while the microphone is tested.
    static func canContinue(_ step: Step, allowed: Bool, installed: Bool, downloading: Bool) -> Bool {
        switch step {
        case .permissions: return allowed
        case .languages: return installed || downloading
        case .welcome, .microphone, .practice, .translation, .reading, .ready: return true
        }
    }
    var canContinue: Bool {
        let model = controller.settings.model
        return Self.canContinue(step, allowed: controller.allAllowed, installed: controller.isHere(model), downloading: controller.downloads[model.id] != nil)
    }

    func next() {
        guard canContinue else { return }
        if step == .languages { controller.settings.spoken = controller.settings.spoken }  // they saw them and went on, so these are theirs
        if let next = steps.first(where: { $0.rawValue > step.rawValue }) { step = next; arrived() } else { onFinish() }
    }
    func back() { if let previous = steps.last(where: { $0.rawValue < step.rawValue }) { step = previous; arrived() } }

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
    @State private var showPrivacy = false
    @State private var clip = Clip.hold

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
                case .languages: spoken
                case .microphone: microphone
                case .practice: practice
                case .translation: translation
                case .reading: reading.downloadsLanguages(controller.languages, target: settings.translateTo)
                case .ready: ready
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
        case .languages:
            let model = controller.missingSpeech.first ?? settings.model
            ModelStage(progress: controller.downloads[model.id], isInstalled: controller.isHere(model) && controller.downloads[model.id] == nil)
        case .microphone:
            Waveform(meter: setup.meter).scaleEffect(3).frame(width: 440, height: 124).background(Capsule().fill(.black.opacity(0.92)).shadow(color: LanguageTag.color.opacity(setup.heard ? 0.6 : 0.25), radius: 28, y: 10))
                .padding(.top, 14).frame(maxWidth: .infinity).frame(height: 300).background(StageBackground())
        case .practice:  // a bit smaller, so that a whole list fits into the box below
            Film(clips: Clip.dictation, clip: clips(Clip.dictation), talkKey: settings.trigger.label, isClear: true)
                .scaleEffect(0.83).frame(width: Self.size.width, height: FilmScene.size.height * 0.83).background(StageBackground())
        case .translation: Film(clips: Clip.translation, clip: clips(Clip.translation), talkKey: settings.trigger.label)
        case .reading: Film(clips: Clip.reading(translates: translates), clip: clips(Clip.reading(translates: translates)), talkKey: settings.trigger.label, readKey: settings.readWith.label)
        case .ready: ReadyStage()
        }
    }
    /// The page changes a moment before the clip does.
    private func clips(_ all: [Clip]) -> Binding<Clip> { Binding { all.contains(clip) ? clip : all[0] } set: { clip = $0 } }
    private func cards(_ all: [Clip]) -> some View { ClipCards(controller: controller, clips: all, clip: clips(all)).padding(.horizontal, 24).padding(.top, 8) }

    private var title: String {
        switch setup.step {
        case .welcome: return String(localized: "Welcome to SayPill")
        case .permissions: return String(localized: "Let SayPill listen and type")
        case .languages: return String(localized: "Your languages")
        case .microphone: return String(localized: "Say something")
        case .practice: return String(localized: "Try it")
        case .translation: return String(localized: "Should SayPill also translate for you?")
        case .reading: return String(localized: "SayPill also reads to you")
        case .ready: return String(localized: "You’re ready")
        }
    }
    private var subtitle: String {
        switch setup.step {
        case .welcome: return String(localized: "Talk, and SayPill types it into the app you’re using. Everything happens on this Mac. Your voice and your text never leave it.")
        case .permissions: return String(localized: "Your Mac asks you once for each of these.")
        case .languages: return String(localized: "SayPill downloads what it needs for them, just once. After that, it works without the internet.")
        case .microphone: return String(localized: "The bars should move when you talk and stay flat when you’re quiet.")
        case .practice: return String(localized: "Click into the box and dictate something. It works the same way in all your other apps.")
        case .translation: return String(localized: "If a chat is in another language, your words can come out in that language. You can also change this later in Settings.")
        case .reading: return String(localized: "Point at any text, and SayPill reads it aloud. If you don’t need this, turn it off here.")
        case .ready: return String(localized: "SayPill waits at the bottom of your screen and works in all your apps.")
        }
    }
    private var nextLabel: String {
        switch setup.step {
        case .welcome: return String(localized: "Get Started")
        case .microphone: return setup.heard ? String(localized: "Continue") : String(localized: "Skip")
        case .ready: return String(localized: "Done")
        default: return String(localized: "Continue")
        }
    }

    /// Big cards that scroll if they don't fit.
    private func page<V: View>(@ViewBuilder _ content: () -> V) -> some View {
        ScrollView { VStack(alignment: .leading, spacing: 10, content: content).padding(.horizontal, 24).padding(.vertical, 10) }.scrollBounceBehavior(.basedOnSize)
    }
    private var permissions: some View {
        let all = controller.neededPermissions, next = all.first { !$0.ok }?.id
        return page {
            if MoveToApplications.isNeeded { MoveToApplications().padding(.horizontal, 6) }
            ForEach(all) { one in
                PermissionCard(permission: one, isNext: one.id == next) {
                    switch one.id {
                    case .key: if controller.askedForKeys, !one.ok, !controller.allowedAfterRestart.contains(.keys) { MissingInList() }  // most Macs add SayPill by themselves
                    case .typing: if !one.ok { TypingProblem(controller: controller) }
                    case .allApps: if !one.ok { AccessSteps(controller: controller) }
                    default: EmptyView()
                    }
                }
            }
            if !InputSource.isAvailable { note("\(Self.accessHelp)") }
            if controller.fnClashes { FnHint(controller: controller).padding(.horizontal, 6) }
            Button("How SayPill Protects Your Privacy…") { showPrivacy = true }.buttonStyle(.link).frame(maxWidth: .infinity).padding(.top, 4)
        }
        .sheet(isPresented: $showPrivacy) {
            VStack(spacing: 0) {
                PrivacyView()
                Button("Done") { showPrivacy = false }.keyboardShortcut(.defaultAction).padding(14)
            }.frame(width: 500, height: 520)
        }
    }
    private var translation: some View {
        page {
            SwitchCard(icon: "character.bubble.fill", title: "Recognize the language of the chat", why: "When you start to dictate, SayPill looks at the messages in the window you’re writing in. If it isn’t sure about the language, it doesn’t translate.",
                       isOn: Binding { settings.recognizesChat && settings.translatesDictation } set: { if $0 { settings.translatesDictation = true }; settings.recognizesChat = $0 })
            if settings.recognizesChat, settings.translatesDictation { PermissionCard(permission: controller.screenPermission("Lets SayPill see the messages. It looks only once, when you start to dictate. The picture is never saved or sent."), isNext: true) }
            if settings.translatesDictation {
                if let pair = controller.missingPair { MissingPair(controller: controller, pair: pair).padding(.horizontal, 6) }
                card { TranslationPractice(controller: controller) }
            }
            cards(Clip.translation).padding(.horizontal, -24)
        }
    }
    private var reading: some View {
        page {
            SwitchCard(icon: "speaker.wave.2.fill", title: "Read my screen", why: "SayPill reads the text on your screen aloud, in any app.", isOn: $settings.readAloud)
            if settings.readAloud {
                PermissionCard(permission: controller.screenPermission("Lets SayPill see the text under your mouse. It looks only while it reads to you. The pictures are never saved or sent."), isNext: true)
                VoicesCard(controller: controller)
                if translates {
                    card { ReadingPractice(settings: settings) }
                    SetupCard(icon: "character.bubble.fill", title: Text("Translate to"), why: "SayPill reads texts in other languages to you in the language you choose. The translation happens on this Mac.", state: settings.translateTo == nil ? .later : .done) {
                        TranslationPicker(controller: controller).labelsHidden().fixedSize().controlSize(.large)
                    }
                    MissingLanguages(languages: controller.languages)
                }
            }
            if translates { cards(Clip.reading(translates: true)).padding(.horizontal, -24) }
        }
    }
    static var accessHelp: String {
        let use = String(localized: "SayPill uses this access only to notice the dictation key, see where your cursor is, paste your text there, and scroll when it reads to you.")
        if InputSource.isSigned { return use + " " + String(localized: "It can work with less access, but a bug in macOS 27.0 prevents that. Once you’ve updated macOS, you can switch in SayPill’s settings.") }
        if #available(macOS 27.3, *) { return String(localized: "The warning looks alarming because macOS lists everything an app with this access could do.") + " " + use }
        return use
    }

    private var spoken: some View {
        let missing = controller.missingSpeech, isLoading = missing.contains { controller.downloads[$0.id] != nil }, problem = isLoading || missing.isEmpty ? nil : controller.downloadProblem
        return page {
            SetupCard(icon: "bubble.left.fill", title: Text("Which languages do you speak?"), why: "SayPill listens for these and gets what it needs for them.", state: .next, control: { EmptyView() }, more: {
                VStack(alignment: .leading, spacing: 10) { LanguageChips(controller: controller, kind: .speak); OnlyThisLanguage(controller: controller).toggleStyle(.switch) }.padding(.leading, 52)
            })
            if translates {
                SetupCard(icon: "character.bubble.fill", title: Text("Which languages do you want to translate into?"), why: "As many as you like, or none. You can always choose another one later.", state: .later, control: { EmptyView() }, more: {
                    VStack(alignment: .leading, spacing: 10) { LanguageChips(controller: controller, kind: .write); BigDownload(controller: controller) }.padding(.leading, 52)
                })
            }
            if let problem, let model = missing.first {
                SetupCard(icon: "arrow.down", title: Text("The download didn’t work"), why: "\(problem)", state: .next) { Button("Try Again") { controller.download(model) }.buttonStyle(BigButton()) }
            } else if isLoading { note("You can continue while it downloads.").padding(.horizontal, 6) }
        }
    }
    private var ready: some View {
        page {
            sentence("mic.fill", "Hold `\(settings.trigger.label)`, talk, then let go", "Your words appear where your cursor is.")
            if translates, settings.translatesDictation { sentence("character.bubble.fill", "Tap `⇧ Shift` while you talk", "Your words come out in another language.") }
            if settings.readAloud { sentence("speaker.wave.2.fill", "Point at a text and press `\(settings.readWith.label)` + `\(settings.trigger.label)`", "SayPill reads it to you.") }
            card {
                VStack(alignment: .leading, spacing: 10) {
                    Toggle("Open SayPill when my Mac starts", isOn: Binding(get: { settings.openAtLogin }, set: { settings.openAtLogin = $0 }))
                    Label("You find everything else, and this help, behind this symbol at the top of your screen.", systemImage: "waveform").foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
    private func sentence(_ icon: String, _ how: LocalizedStringResource, _ what: LocalizedStringResource) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon).font(.system(size: 17, weight: .semibold)).foregroundStyle(.white).frame(width: 38, height: 38).background(Circle().fill(LanguageTag.color)).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) { keyText(how, size: 15).font(.system(size: 15, weight: .semibold)); Text(what).font(.system(size: 12)).foregroundStyle(.secondary) }.fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }.padding(14).background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.primary.opacity(0.05))).accessibilityElement(children: .combine)
    }
    private func card<V: View>(@ViewBuilder _ content: () -> V) -> some View {
        content().padding(14).frame(maxWidth: .infinity, alignment: .leading).background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.primary.opacity(0.05)))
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
            if !controller.isHere(settings.model), controller.downloads[settings.model.id] == nil { MissingModel(controller: controller) }
            if controller.fnClashes { FnHint(controller: controller) }
            PracticeBox(controller: controller, hint: "Hold `\(settings.trigger.label)` and say something", height: 120, least: 44, isFirst: true)
            MainKeyMenu(settings: settings)
        }.padding(.horizontal, 24)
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

/// The end of the setup.
struct ReadyStage: View {
    var body: some View {
        Image(systemName: "checkmark").font(.system(size: 50, weight: .bold)).foregroundStyle(.white).frame(width: 118, height: 118).background(Circle().fill(.green).shadow(color: .green.opacity(0.4), radius: 20, y: 8))
            .padding(.top, 18).frame(maxWidth: .infinity).frame(height: 210).background(StageBackground()).environment(\.colorScheme, .light).accessibilityHidden(true)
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
            if let progress, !isInstalled { Text(progress, format: .percent.precision(.fractionLength(0))).font(.system(size: 34, weight: .bold)).monospacedDigit().foregroundStyle(LanguageTag.color) }
            else { Image(systemName: isInstalled ? "checkmark" : "waveform").font(.system(size: 46, weight: .semibold)).foregroundStyle(isInstalled ? .green : LanguageTag.color).contentTransition(.symbolEffect(.replace)) }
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
    var canStop = false, onlyMissing = false
    var body: some View {
        ForEach(controller.neededPermissions.filter { $0.id != .microphone && !(onlyMissing && $0.ok) }) { one in
            PermissionRow(one, canStop: canStop)
            if one.id == .key, controller.askedForKeys, !one.ok, !controller.allowedAfterRestart.contains(.keys) { MissingInList() }  // most Macs add SayPill by themselves
            if one.id == .typing, !one.ok { TypingProblem(controller: controller) }
            if one.id == .allApps { AccessSteps(controller: controller) }
        }
    }
}
struct TypingProblem: View {
    @ObservedObject var controller: DictationController
    var body: some View {
        if let problem = controller.inputProblem { Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
        else if controller.askedInVain { Label { keyText("Did your Mac not ask? Some versions of macOS have a bug here. Update macOS in System Settings, under General, then click `Allow…` again.") } icon: { Image(systemName: "questionmark.circle") }.foregroundStyle(.orange) }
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
    let ok: Bool, ask: () -> Void, button: LocalizedStringResource
    var stop: (() -> Void)?
    init(_ permission: NeededPermission, canStop: Bool = true) {
        name = permission.name; why = permission.why; how = permission.how; ok = permission.ok; ask = permission.ask; button = permission.button; stop = canStop ? permission.stop : nil
    }
    var body: some View {
        LabeledContent {
            if ok {
                HStack(spacing: 10) {
                    Label("Allowed", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    if let stop { Button("Turn Off", action: stop).accessibilityLabel("Turn off: \(String(localized: name))") }
                }
            } else { Button(action: ask) { Text(button) }.buttonStyle(.borderedProminent) }
        } label: {
            Text(name)
            keyText(why, size: 11)
            if !ok, let how { keyText(how, size: 12).font(.callout).foregroundStyle(.primary) }
        }
    }
}

/// In the menu of the pill: all of the person's languages, or only one of them for now.
struct ListenPicker: View {
    @ObservedObject var controller: DictationController
    @ObservedObject var settings: Settings
    init(controller: DictationController) { self.controller = controller; settings = controller.settings }
    var body: some View {
        let ready = settings.spoken.filter { one in SpeechModel.everything.contains { controller.isHere($0) && $0.languages.contains(one) } }
        if ready.count > 1 || settings.language != .auto {
            Picker("Spoken language", selection: Binding { settings.language } set: { controller.listen(for: $0) }) {
                Text(SpokenLanguage.auto.label).tag(SpokenLanguage.auto)
                Divider()
                ForEach(ready + (ready.contains(settings.language) || settings.language == .auto ? [] : [settings.language])) { Text($0.label).tag($0) }
            }
        }
        Button(SettingsView.Page.languages.label + "…", action: controller.showLanguages)
    }
}

@MainActor func openSystemSettings(_ pane: String) { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:\(pane)")!) }
