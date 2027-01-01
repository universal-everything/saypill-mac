import AppKit
import AVFoundation
import Combine
import InputLink
import os
import Network
import SwiftUI

/// Waveform data, kept apart so 20 updates a second only redraw the bar.
@MainActor
public final class LevelMeter: ObservableObject {
    @Published public var levels = [Float](repeating: 0, count: 14)
    func push(_ v: Float) { levels = levels.dropFirst() + [v] }
    func clear() { levels = levels.map { _ in 0 } }
    public init() {}
}

@MainActor
public final class DictationController: ObservableObject {
    public enum Phase: Equatable { case idle, recording(handsFree: Bool), working, preparing, message(String), pasteYourself(String), reading(ReadingState)
        /// A dictation couldn't be written. Its sound is still there, until the user has decided.
        case unwritten
        /// Screen Recording is off. One click opens the right page.
        case screenNotAllowed
        /// Still working, and it takes long enough to say so.
        case patience(String)
        /// A dictation came out in another language. `own`: the user's own words are there now.
        /// `open`: the mouse is on the pill, so it says what a click does. Otherwise it is small and covers nothing.
        case translated(String, own: Bool, open: Bool = false)
        /// Three taps: no dictation, only the bar with emojis.
        case emojis
    }

    @Published public internal(set) var phase = Phase.idle
    /// The language of the current dictation, and what else can be chosen.
    @Published var output = Output()
    /// A dictation couldn't be translated because this Mac lacks a language.
    @Published var missingPair: LanguagePair?
    @Published var downloads: [String: Double] = [:]
    @Published var downloadProblem: String?
    @Published var voicesProblem: String?
    /// Gets what SayPill needs without a click. Only set while SayPill really runs, so previews and tests download nothing. True: say so if it doesn't work.
    var loads: ((SpeechModel, Bool) -> Void)?
    private var loading: [String: Task<Void, Never>] = [:]
    /// How fast each download goes.
    @Published private(set) var pace: [String: DownloadPace] = [:]
    /// Has the first of two speech models, for people whose languages no single one knows. See TwoEars.
    private let secondHost = EngineHost()
    /// Has a small speech model next to the big one.
    private let smallHost = EngineHost()
    private var listening: Listening { Listening(settings.model, settings.language, settings.spoken, off: settings.smallOff, isHere: isHere) }
    var isHere: (SpeechModel) -> Bool = { $0.isInstalled }
    /// Allow was clicked for the dictation key since SayPill started.
    @Published var askedForKeys = false
    let asking = Asking()
    /// Allowed in System Settings, but this running SayPill doesn't get it before it starts again.
    @Published var allowedAfterRestart: Set<Right> = []
    private var isLooking = false
    /// Someone goes to System Settings from here, and macOS may start SayPill again there. So it has to come back to the same page.
    var willLeave: () -> Void = {}
    enum Style: Hashable { case hold, handsFree, emojis, lists }
    /// Ways of dictating that have worked since the app started. Setup ticks them off.
    @Published var practiced: Set<Style> = []
    @Published var micAllowed = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
    @Published var keysAllowed = Permissions.keys
    @Published var inputAdded = InputSource.isAdded
    /// Access to all apps: from a version before 0.2, or in a build without a certificate.
    @Published var fullAccess = Permissions.allApps
    var appsAllowed: Bool { inputAdded || fullAccess }
    var allAllowed: Bool { micAllowed && appsAllowed && (keysAllowed || fullAccess) }
    /// Still allowed from an older version, but no longer needed.
    var hasOldAccess: Bool { InputSource.isAvailable && fullAccess && !settings.extendedAccess }
    /// Screen Recording, only for reading the screen.
    @Published var screenAllowed = Permissions.screen
    /// Everything that reading the screen needs is there.
    var canRead: Bool { settings.readAloud && screenAllowed && Voice.model.isInstalled }
    /// Only tests put another one here.
    var reader = ReadAloud()
    /// What the reading pill says about the translation. Nil if nothing is translated.
    var languages = Languages()
    private(set) lazy var later = HistoryTranslation(controller: self)
    /// Shows the Read Screen page, or the setup if it is open.
    var showReading: () -> Void = {}
    var showTranslation: () -> Void = {}
    var showLanguages: () -> Void = {}
    /// macOS didn't let SayPill give up its old access, so it has to be done by hand.
    @Published var removeByHand = false
    @Published var inputProblem: String?
    /// The Allow button was clicked a while ago and nothing was allowed. Perhaps macOS didn't ask.
    @Published var askedInVain = false
    @Published var fnUse = FnKey.use
    /// Fn also does something in macOS, and SayPill can't prevent that.
    var fnClashes: Bool { settings.trigger == .fn && !fullAccess && fnUse != .nothing }
    private var askedForApps = false
    public let meter = LevelMeter()
    public let settings: Settings
    let host = EngineHost()

    /// One dictation, from key press to pasted text.
    final class Session {
        let recorder: AudioRecorder, words: Transcript, language: SpokenLanguage, id = UUID()
        var style = Style.hold
        var hints: Hints?
        /// Looks for the language of the chat.
        var chat: Task<Void, Never>?
        var isLooking = false
        /// How often the beginning was listened to, and the language the user said there.
        var looks = 0, said: String?
        /// The first seconds, to hear whether there was a pause after "In Spanish".
        var beginning: [Float] = []
        @MainActor func add(_ piece: [Float]) { if beginning.isEmpty { beginning = Array(piece.prefix(10 * 16_000)) }; words.add(piece) }
        /// Tenths of a second in which something was as loud as a voice.
        var loud = 0
        /// The bar with emojis comes after it.
        var thenEmojis = false
        /// Emojis were placed at the cursor, because nobody talked.
        var hasPlaced = false
        /// Its language, once the user has stopped talking. Until then it is in the controller, where the pill sees it.
        var output = Output()
        init(_ recorder: AudioRecorder, _ words: Transcript, _ language: SpokenLanguage) { self.recorder = recorder; self.words = words; self.language = language }
    }
    private(set) var session: Session?
    private var hotkey: HotkeyMonitor?
    /// Never logs what was said.
    private let log = Logger(subsystem: "io.universaleverything.saypill", category: "dictation")
    private var ticker: Timer?
    private let network = NWPathMonitor()
    /// From here on, someone who turns something on is here and wants it.
    private var isActive = false
    private var permissionTimer: Timer?
    private var bag = Set<AnyCancellable>()

    /// Tests have their own.
    var home: () -> String? = { Translation.home() }
    var microphones = Microphones(), insert: (String, Fit.Rule) async -> Inserter.Outcome = { await Inserter.insert($0, $1) }
    var recognizer: (SpeechModel, SpokenLanguage) -> Transcript.Recognizer = { _, _ in { _, _ in "" } }
    var lookAround: () async -> Around? = { await Inserter.lookAround() }
    var appInFront: () -> String? = { NSWorkspace.shared.frontmostApplication?.bundleIdentifier }
    /// The language of the last dictation, and the app it was for.
    private var lastSpoken: ExpectedLanguage.Last?
    /// What is known about the language of a dictation before anyone has listened to it.
    @MainActor final class Hints {
        let expected = ExpectedLanguage(), last: String?, field: Task<String?, Never>
        weak var session: Session?
        init(last: String? = nil, field: Task<String?, Never> = Task { nil }) { self.last = last; self.field = field }
    }
    /// Of the dictation that begins.
    private var hints = Hints()
    private func hint() -> Hints {
        Hints(last: lastSpoken?.language(in: appInFront()), field: Task { [lookAround, settings] in await lookAround().flatMap { ExpectedLanguage.language(before: $0.before, selected: $0.selected, after: $0.after, among: settings.spoken.map(\.rawValue)) } })
    }
    /// While something is translated, the field has the language of the chat, not the one the user speaks.
    func settle(_ hints: Hints, patience: Double = 0.5) async {
        // An app that never answers doesn't keep anyone waiting.
        let asked = hints.field, field = (try? await within(patience) { await asked.value }) ?? nil, one = hints.session, output = one === session ? output : one?.output
        hints.expected.begin(with: (one?.isLooking == true || output?.chosen != nil ? nil : field) ?? hints.last)
    }
    /// Nil in previews and tests.
    var germanWords: GermanWords?
    /// Dictations that couldn't be written.
    private var unwritten: [Session] = []

    public init(settings: Settings) {
        self.settings = settings
        recognizer = { [weak self, host, secondHost, smallHost] model, language in
            let listening = Listening(model, language, settings.spoken, off: settings.smallOff), own = settings.own, hints = self?.hints ?? Hints(), expected = hints.expected
            return { audio, fresh in
                if fresh { await host.startAgain(); await secondHost.startAgain(); await smallHost.startAgain() }
                // A piece usually takes less than a second, but loading the model can take a while.
                if audio.count < ExpectedLanguage.short { await self?.settle(hints) }
                let guess = language == .auto ? expected.guess(samples: audio.count, spoken: listening.spoken.map(\.rawValue)) : nil
                guard let text = try await within(120, { try await Self.hear(audio, listening, host, secondHost, smallHost, own: own, guess: guess) }) else { throw CocoaError(.userCancelled) }
                expected.heard(text, guess, spoken: listening.spoken.map(\.rawValue))
                return text
            }
        }
        // All emojis close with the recording.
        $phase.sink { [weak self] in if case .recording = $0 { return }; if $0 == .emojis { return }; if self?.picksEmojis == true { self?.picksEmojis = false } }.store(in: &bag)
        // The offer to try again comes back after everything else.
        $phase.filter { $0 == .idle }.receive(on: DispatchQueue.main).sink { [weak self] _ in
            if let self, !self.unwritten.isEmpty, self.phase == .idle { self.show(.unwritten, seconds: 86_400) }
        }.store(in: &bag)
    }

    /// A small model writes the languages it is there for. If it fails and the big one knows the language too, that one writes.
    /// With `ears`, both models listen, and the one that understands it writes it. If the first one fails, the second still writes: no dictation gets lost.
    nonisolated static func hear(_ audio: [Float], _ listening: Listening, _ host: EngineHost, _ second: EngineHost, _ small: EngineHost, own: SecondListen.Own = .init(), guess: ExpectedLanguage.Guess? = nil) async throws -> String {
        let model = listening.model, language = listening.language
        if let (pack, said) = listening.small(for: audio, guess: guess) {
            do { return try await (pack.id == model.id ? host : small).transcribe(audio, with: pack, language: said) } catch { guard model.languages.contains(said), !model.isSmall else { throw error } }
        }
        guard let ears = listening.ears else { return try await host.transcribe(audio, with: model, language: language, own: own, guess: guess) }
        async let early = try? second.transcribe(Array(audio.prefix(TwoEars.seconds * 16_000)), with: TwoEars.first, language: .auto)
        let whole = try await host.transcribe(audio, with: model, language: .auto)
        guard let start = await early, ears.isFirst(start, whole), let text = try? await second.transcribe(audio, with: TwoEars.first, language: ears.language, own: own), !text.isEmpty else { return whole }
        return text
    }

    /// Connects to the keyboard and warms up the model. Not used by previews and tests.
    func activate() {
        loads = { [weak self] model, says in if let pack = KokoroPack(rawValue: model.id) { self?.download(pack, quietly: !says) } else { self?.download(model, quietly: !says) } }
        germanWords = GermanWords()
        settings.recoverUnfinished()
        // Two signs that the Mac was unlocked, in case macOS sends only one. Doing it twice changes nothing.
        NotificationCenter.default.publisher(for: .NSApplicationProtectedDataDidBecomeAvailable).map { _ in }
            .merge(with: DistributedNotificationCenter.default().publisher(for: Notification.Name("com.apple.screenIsUnlocked")).delay(for: .seconds(2), scheduler: DispatchQueue.main).map { _ in })
            .receive(on: DispatchQueue.main).sink { [weak settings] in MainActor.assumeIsolated { settings?.catchUp() } }.store(in: &bag)
        let monitor = HotkeyMonitor(trigger: settings.trigger)
        monitor.onAction = { [weak self] in self?.handle($0) }
        monitor.onRead = { [weak self] in switch $0 { case .stop: self?.reader.stop(); case .pause: self?.reader.togglePause(); case .toggle: self?.toggleReading(); case .translate: self?.handle(.toggleTranslation); case .back: self?.reader.skip(-ReadAloud.skipSeconds); case .forward: self?.reader.skip(ReadAloud.skipSeconds) } }
        hotkey = monitor
        followReader()
        settings.$readAloud.sink { [weak self] on in self?.hotkey?.setReading(allowed: on); if on { self?.warmUpVoice(); self?.loadVoices(natural: self?.isActive == true); if let self { Task { await self.languages.refresh(target: self.settings.translateTo) } } } else { self?.reader.stop(); self?.dropNatural(); self?.unloadVoice(); self?.stopLoading(Voice.model) } }.store(in: &bag)
        settings.$readKey.combineLatest(settings.$trigger).sink { [weak self] in self?.hotkey?.setReading(key: $0.fitting($1)) }.store(in: &bag)
        settings.$translatesDictation.combineLatest(settings.$recognizesChat).sink { [weak self] on, looks in
            guard let self else { return }
            let on = on && self.languages.translator != nil
            self.hotkey?.setTranslating(allowed: on)
            guard on else { return }
            Task { await self.languages.refresh(target: self.settings.translateTo) }
            if looks, self.screenAllowed { Task { await WindowText.prepare() } }
        }.store(in: &bag)
        // The better translator loads while the user is still talking.
        $output.map { $0.chosen != nil }.removeDuplicates().sink { [weak self] in if $0, let self, let session = self.session { self.translatorUse.hold(self.languages.translator, for: session.id.uuidString) } }.store(in: &bag)
        settings.$betterTranslation.dropFirst().receive(on: DispatchQueue.main).sink { [weak self] _ in self?.translatorChanged() }.store(in: &bag)
        $output.map(\.takesKeys).removeDuplicates().sink { [weak self] in self?.hotkey?.setChoosing($0); if $0 { self?.picksEmojis = false } }.store(in: &bag)
        $phase.map { $0 == .emojis }.removeDuplicates().sink { [weak self] in self?.hotkey?.setPicking($0) }.store(in: &bag)
        $phase.map { $0 == .recording(handsFree: false) }.removeDuplicates().sink { [weak self] in self?.hotkey?.setTabbing($0) }.store(in: &bag)
        settings.$trigger.dropFirst().sink { [weak self] in self?.cancel(); self?.closeEmojis(); self?.hotkey?.setTrigger($0) }.store(in: &bag)
        settings.$idleMinutes.sink { [host, secondHost, smallHost] m in Task { for one in [host, secondHost, smallHost] { await one.setIdleLimit(m == 0 ? nil : .seconds(m * 60)) } } }.store(in: &bag)
        network.start(queue: .main)
        let pressure = DispatchSource.makeMemoryPressureSource(eventMask: .critical, queue: .main)
        pressure.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.giveMemoryBack() } }
        pressure.resume(); self.pressure = pressure
        isOnPhone = { [network] in network.currentPath.isExpensive || network.currentPath.isConstrained }
        isActive = true
        goOnWaiting()
        settings.$modelID.removeDuplicates().sink { [weak self] id in self?.warmUp(SpeechModel.with(id: id)) }.store(in: &bag)
        refreshPermissions()
        permissionTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { if let self, !self.allAllowed || self.watching || self.hotkey?.isRunning == false { self.refreshPermissions() }; self?.lookAgain() }
        }
        permissionTimer?.tolerance = 0.5
    }
    private var pressure: DispatchSourceMemoryPressure?
    /// The Mac runs out of memory. The speech models come back by themselves with the next dictation.
    func giveMemoryBack() {
        guard !isDictating else { return }
        log.notice("gives its memory back")
        Task { [host, secondHost, smallHost] in for one in [host, secondHost, smallHost] { await one.unload() } }
    }
    /// Asks a new process, because macOS may not tell this one.
    private func lookAgain() {
        guard watching, !isLooking, asking.asked.contains(where: { !$0.isAllowed }) else { return }
        isLooking = true
        Task {
            let new = await Right.allowedAfterRestart().filter { !$0.isAllowed }
            if new != allowedAfterRestart { allowedAfterRestart = new; log.info("allowed after a restart: \(new.map(\.rawValue), privacy: .public)") }
            try? await Task.sleep(for: .seconds(2)); isLooking = false
        }
    }
    private func ask(for right: Right) {
        willLeave()
        Task { if await asking.ask(for: right) { allowedAfterRestart.insert(right) }; refreshPermissions() }
    }

    /// The settings window is open, so keep its permission list current.
    var watching = false

    func refreshPermissions() {
        let mic = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized, added = InputSource.isAdded, keys = Permissions.keys, full = Permissions.allApps
        if let hotkey, keys || full, !hotkey.isRunning || full != fullAccess { log.info("key listener started: \(hotkey.start(full: full)), full: \(full)") }
        if let hotkey, !keys, !full, hotkey.isRunning { hotkey.stop(); log.info("key listener stopped") }
        if full != fullAccess { fullAccess = full; if !full { removeByHand = false } }
        let use = FnKey.use
        if use != fnUse { fnUse = use }
        let screen = Permissions.screen
        if screen != screenAllowed { screenAllowed = screen }
        if mic != micAllowed { micAllowed = mic }
        if keys != keysAllowed { keysAllowed = keys; log.info("may listen: \(keys)") }
        if added != inputAdded { inputAdded = added; log.info("can type: \(added)") }
    }

    private func warmUp(_ model: SpeechModel) {
        guard model.isInstalled else { return }
        Task { do { try await prepare(model) } catch { show(String(localized: "Couldn’t load \(model.name)")) } }
    }
    /// The very first load of a model compiles it for the Neural Engine, which can take 15-40 s. After a second, the pill says so, also to someone who has dictated meanwhile.
    func prepare(_ model: SpeechModel) async throws {
        let id = UUID()
        let notice = Task {
            try await Task.sleep(for: .seconds(1)); try Task.checkCancellation()
            starting.insert(id)
            if phase == .idle { phase = .preparing } else if phase == .working { phase = waiting }
        }
        defer {
            notice.cancel(); starting.remove(id)
            if starting.isEmpty { if phase == .preparing { phase = .idle } else if phase == .patience(BarView.preparing) { phase = .working } }
        }
        try await host.prepare(model)
        let listening = listening
        if listening.ears != nil { _ = try? await secondHost.prepare(TwoEars.first) }
        if let pack = listening.small.values.first(where: { $0.id != model.id }) { _ = try? await smallHost.prepare(pack) }
    }
    private var starting: Set<UUID> = []
    /// While a dictation is being written.
    private var waiting: Phase { starting.isEmpty ? .working : .patience(BarView.preparing) }

    let translatorUse = TranslatorUse()
    /// With the better translator, no language is missing.
    private func translatorChanged() {
        Task {
            await languages.refresh(target: settings.translateTo)
            if let pair = missingPair, await languages.translator?.state(from: pair.from, to: pair.to) == .ready { missingPair = nil }
        }
    }
    func removeBetterTranslation() {
        settings.betterTranslation = false
        try? FileManager.default.removeItem(at: BetterTranslation.model.folder)
        objectWillChange.send(); translatorChanged()
    }

    // MARK: Reading the screen

    /// Gets everything ready in the background, when SayPill starts or as soon as the voices are there.
    private func warmUpVoice() {
        Task { [voices = reader.host] in
            await WindowText.prepare()
            if Voice.model.isInstalled { await voices.warmUp() }
            // After an update. Dictating comes first, so it waits until everything else is ready.
            guard KokoroPack.allCases.contains(where: { $0.isActive && !self.isPrepared($0) }), (try? await Task.sleep(for: .seconds(20))) != nil else { return }
            for pack in KokoroPack.allCases where pack.isActive && !self.isPrepared(pack) {
                while self.session != nil || self.isWorking || self.reader.state != .stopped { try? await Task.sleep(for: .seconds(5)) }
                await self.prepare(pack)
            }
        }
    }
    private func isPrepared(_ pack: KokoroPack) -> Bool { (UserDefaults.standard.stringArray(forKey: KokoroPack.preparedKey) ?? []).contains(pack.preparation) }
    private func prepare(_ pack: KokoroPack) async {
        guard preparing.insert(pack.id).inserted else { return }
        await reader.host.natural.prepare(pack)
        preparing.remove(pack.id)
        let others = (UserDefaults.standard.stringArray(forKey: KokoroPack.preparedKey) ?? []).filter { !$0.hasPrefix(pack.rawValue + " ") }
        UserDefaults.standard.set(others + [pack.preparation], forKey: KokoroPack.preparedKey)
    }
    /// Reading needs one download. It also reads in the person's own languages, so if the default voices don't speak one of them, those for it come too.
    static func voicesNeeded(own: [String] = Translation.ownLanguages, natural: Bool = KokoroPack.isPossible) -> [SpeechModel] {
        let silent = own.map(Translation.base).filter { !Voice.speaksByDefault($0) }
        return [Voice.model] + (natural ? KokoroPack.allCases.filter { !Set($0.languages).isDisjoint(with: silent) }.map(\.model) : [])
    }
    func loadVoices(says: Bool = false, natural: Bool = true) { for model in Self.voicesNeeded(natural: natural && KokoroPack.isPossible) where !isHere(model) && downloads[model.id] == nil { loads?(model, says) } }
    /// The setup asks for the languages first. Nothing changes for someone who has a model already.
    func loadSpeechModel() { if !isHere(settings.model) { settle() } }
    private func unloadVoice() { Task { [voices = reader.host] in await voices.unload() } }

    func toggleReading() {
        if reader.state != .stopped { reader.stop(); return }
        guard session == nil, !isWorking else { return }
        guard screenAllowed else { show(.screenNotAllowed, seconds: Self.pasteNoteSeconds); return }
        guard Voice.model.isInstalled else { loadVoices(says: true); show(String(localized: "The voices are still downloading")); return }
        guard var window = WindowText(under: WindowText.mouse) else { show(String(localized: "There’s no text here")); return }
        let words = ReadingWords(dictionary: settings.dictionary, corrections: settings.corrections)
        window.words = words.known; window.scrolls = settings.scrolls
        ScreenRefusal.shared.forget()
        reader.start(window, at: window.point, voice: settings.voice, speed: settings.voiceSpeed, words: words, translation: translation, originals: settings.readInOriginal)
    }
    private var translation: Translation? {
        guard let translator = languages.translator else { return nil }
        return Translation(target: settings.translateTo, translator: translator, declined: languages.wanted)
    }
    func followReader() {
        reader.onChange = { [weak self] state in
            guard let self else { return }
            self.hotkey?.setReading(active: state != .stopped); self.hotkey?.setReading(skips: state == .reading || state == .waitingForScroll)
            self.hotkey?.setReading(pauses: state == .preparing || state == .reading || state == .paused)  // where the person has to scroll, the space bar may do that
            if state == .waitingForScroll { self.output.close() }  // the arrow keys may be needed for that
            if state == .preparing, self.session == nil { self.output = Output(); self.beforeReading = nil }  // nothing is left from the last dictation
            if state == .stopped { self.jumpTimer?.cancel(); self.jump = nil }
            if state != .stopped { self.phase = .reading(state) } else if case .reading = self.phase { self.phase = .idle }
            self.readTicker?.invalidate(); self.readTicker = nil
            self.meter.clear()
            guard state == .reading else { return }
            self.readTicker = Timer.scheduledTimer(withTimeInterval: 0.07, repeats: true) { [weak self] _ in MainActor.assumeIsolated { if let self { self.meter.push(self.reader.player.level) } } }
        }
        reader.onTranslation = { [weak self] new in
            guard let self else { return }
            self.hotkey?.setReading(translates: new != nil)
            guard self.session == nil else { return }
            if new == nil { self.output = Output() } else { self.showReadingLanguage() }
        }
        reader.onSkip = { [weak self] seconds in
            guard let self else { return }
            jump = Jump(isBack: seconds < 0)
            jumpTimer?.cancel()
            jumpTimer = Task { try? await Task.sleep(for: .seconds(JumpBubble.seconds)); if !Task.isCancelled { self.jump = nil } }
        }
        reader.onProblem = { [weak self] in self?.show($0) }
        reader.onNotAllowed = { [weak self] in self?.show(.screenNotAllowed, seconds: Self.pasteNoteSeconds) }
        reader.onNeedsVoice = { [weak self] language in self?.show(VoiceOffer.text(.download(language)), seconds: 8); self?.showReading() }
        reader.onMissing = { [weak self] language in
            guard let self else { return }
            self.languages.want(language)
            self.show(String(localized: "Missing language: \(Translation.name(language)). Download it in Settings."), seconds: 8)
            self.showTranslation()
        }
        reader.onNeedsBig = { [weak self] language in
            // Once, and then only if someone asks for it: the text can be read as it is.
            guard let self, self.offeredBig.insert(language).inserted else { return }
            Task { try? await Task.sleep(for: .milliseconds(300)); if self.isReading { self.offerBig(language) } }
        }
    }
    // MARK: Languages that need the bigger translation model
    private var offeredBig: Set<String> = []
    /// Chosen in the pill while the model was missing. A text is read in it as soon as it's there. Nil: the language of the text was the problem.
    @Published private(set) var waitsForBig: String? { didSet { settings.waitsForBig = waitsForBig } }
    @Published private(set) var bigProblem = false
    /// Chosen in the settings. A language that needs the big download counts once that is here.
    func readIn(_ target: String?) {
        waitsForBig = nil
        if let target, languages.needsBig.contains(target) { waitsForBig = target; return loadBig() }
        settings.readIn(target)
        Task { await languages.askForUsual(target: target) }
    }
    private func offerBig(_ language: String) {
        if downloads[BetterTranslation.model.id] != nil { output.offer(.loadingBig(language)) } else { output.offer(.big(language)); offeredVoice = Date() }
        closeRowSoon()
    }
    /// The person knows how big it is, because it says so next to the language.
    func loadBig(for language: String, chosen: Bool) {
        waitsForBig = chosen ? language : nil
        rowTimer?.cancel(); isOverRow = false
        output.offer(.loadingBig(language))
        if session != nil { closeRowSoon() }  // the dictation doesn't wait for it
        loadBig()
    }
    func loadBig() {
        guard !isHere(BetterTranslation.model), downloads[BetterTranslation.model.id] == nil else { return }
        bigProblem = false
        overPhone = isOnPhone()  // they press the button there, so they want it
        if !settings.waitingFor.contains(BetterTranslation.model.id) { settings.waitingFor.append(BetterTranslation.model.id) }
        loads?(BetterTranslation.model, false)
    }
    /// The big download may go over a mobile hotspot, because someone started it there. If it goes on by itself, it waits for a better network.
    private var overPhone = false
    var isOnPhone: () -> Bool = { false }
    func stopBig() {
        retry?.cancel()
        if !isHere(BetterTranslation.model) { settings.betterTranslation = false }  // or it would be on when a language brings the model later
        waitsForBig = nil
        settings.waitingFor.removeAll { $0 == BetterTranslation.model.id }
        stopLoading(BetterTranslation.model)
        if output.offer?.isBig == true { output.close() }
    }
    func bigArrived() async {
        await languages.refresh(target: settings.translateTo)
        let wanted = waitsForBig; waitsForBig = nil
        if output.offer?.isBig == true { output.close() }
        if let wanted {
            if isReading { output.choose(wanted); nameForAMoment(); readInChosen() } else { settings.readIn(wanted) }
        } else { reader.translatorArrived() }
        later.bigArrived()
    }
    func bigFailed() {
        bigProblem = true
        overPhone = false
        if case .loadingBig(let language) = output.offer { output.offer(.failedBig(language)); offeredVoice = Date(); closeRowSoon() }
    }
    private var readTicker: Timer?, jumpTimer: Task<Void, Never>?
    /// The pill shows where the last jump went.
    @Published private(set) var jump: Jump?
    private var isReading: Bool { session == nil && reader.shown != nil }
    /// The languages in the menu at the end of the row. Reading needs a voice for them too.
    var offered: [String] { isReading ? languages.targets : languages.writable }
    /// The menu, in three parts: the ones the person has chosen, all others, and those that need the big download first.
    static func parts(_ offered: [String], mine: [String], needsBig: Set<String>) -> (mine: [String], others: [String], big: [String]) {
        let now = offered.filter { !needsBig.contains($0) }
        return (now.filter(mine.contains), now.filter { !mine.contains($0) }, offered.filter(needsBig.contains))
    }
    /// The person's own choice comes first. A language that needs a download is only in the menu.
    var usualLanguages: [String] { settings.writesIn + (settings.spoken.map(\.rawValue) + Translation.ownLanguages.map(Translation.base) + ["en", "es", "fr", "de"]) }
    /// The settings before the person chose something in the pill. "Don't translate" goes back to them if the text was fine as it was.
    private var beforeReading: (target: String?, originals: Set<String>)?
    /// Waits until the person has stopped stepping through the languages.
    private var readingChoice: Task<Void, Never>?
    var stepSeconds = 0.6
    /// What the row says now counts for the settings as well, so it's the same next time.
    private func readInChosen(after seconds: Double = 0) {
        guard let from = reader.shown.map({ Translation.base($0.from) }) else { return }
        let language = output.chosen
        readingChoice?.cancel(); readingChoice = nil
        let needed = language == nil ? output.needsVoice : nil
        func take() { if let needed { if isReading { offerVoice(for: needed) } } else { read(from, in: language) } }  // it still counts if the reading has ended by then
        guard seconds > 0 else { return take() }
        readingChoice = Task { try? await Task.sleep(for: .seconds(seconds)); if !Task.isCancelled { readingChoice = nil; take() } }
    }
    /// The voice for "Don't translate" isn't there. The translation goes on, and nothing is downloaded before the person says so.
    private func offerVoice(for language: String) {
        guard let pack = KokoroPack.with(language), KokoroPack.isPossible else { output.offer(.none(language)); return closeRowSoon() }
        if downloads[pack.id] != nil || preparing.contains(pack.id) { waitsForVoice = language; output.offer(.loading(language)) } else { output.offer(.download(language)); offeredVoice = Date() }
        closeRowSoon()
    }
    private var offeredVoice = Date.distantPast
    /// As soon as the voice for this language is there, texts in it are read in the original.
    private var waitsForVoice: String?
    var getsVoice: (DictationController, KokoroPack) -> Void = { $0.download($1) }
    func loadVoice() {
        if let offer = output.offer, offer.isBig { if offer.canLoad { loadBig(for: offer.language, chosen: waitsForBig == offer.language) }; return }
        guard let language = output.needsVoice, output.offer?.canLoad == true, let pack = KokoroPack.with(language) else { return }
        waitsForVoice = language; rowTimer?.cancel(); isOverRow = false
        output.offer(.loading(language)); getsVoice(self, pack)
    }
    func voiceArrived(_ pack: KokoroPack) {
        guard let language = waitsForVoice, pack.languages.contains(language) else { return }
        waitsForVoice = nil
        guard reader.shown.map({ Translation.base($0.from) }) == language else { settings.readInOriginal.insert(language); return }
        if isReading { output.close() }
        read(language, in: nil)
    }
    func voiceFailed(_ pack: KokoroPack) {
        guard let language = waitsForVoice, pack.languages.contains(language) else { return }
        waitsForVoice = nil
        if output.offer?.isLoading == true { output.offer(.failed(language)); offeredVoice = Date(); closeRowSoon() }
    }
    private func read(_ from: String, in language: String?) {
        let before = beforeReading ?? (settings.translateTo, settings.readInOriginal)
        beforeReading = before
        if let language {
            if settings.translateTo != language { waitsForVoice = nil; settings.translateTo = language }
            settings.readInOriginal.remove(from)
        } else if before.target == nil || before.target == from {
            if settings.translateTo != before.target { settings.translateTo = before.target }
            settings.readInOriginal = before.originals
        } else { settings.readInOriginal.insert(from) }
        reader.change(target: settings.translateTo, originals: settings.readInOriginal)
        showReadingLanguage()
    }
    private func showReadingLanguage() {
        guard isReading, readingChoice == nil, let now = reader.shown else { return }  // not while the person is choosing
        let before = output
        output.follow(Output(reading: now, recent: settings.recentLanguages, usual: usualLanguages, available: Set(languages.targets).subtracting(languages.needsBig)))
        if output.chosen != before.chosen || !before.isOn { output.name(true); nameForAMoment() }
    }
    /// A short example, so that people can choose a voice.
    func tryVoice() {
        guard session == nil, Voice.model.isInstalled else { return }
        let here = String((Bundle.main.preferredLocalizations.first ?? "en").prefix(2)), known = Voice.speaksByDefault(here)
        reader.sample(known ? String(localized: "This is how I sound when I read to you.") : "This is how I sound when I read to you.", language: known ? here : "en", voice: settings.voice, speed: settings.voiceSpeed, natural: false)
    }
    /// With more voices, SayPill can read and translate into more languages.
    func use(_ pack: KokoroPack, _ on: Bool) {
        if on { settings.naturalVoices.insert(pack.id) } else { settings.naturalVoices.remove(pack.id) }
        Task { await languages.refresh(target: settings.translateTo) }
    }
    func download(_ pack: KokoroPack, quietly: Bool = false) {
        for language in pack.languages where settings.naturalVoice[language] == KokoroPack.usual { settings.naturalVoice[language] = nil }
        use(pack, true); download(pack.model, quietly: quietly)
    }
    /// One of the voices made for this language, or `KokoroPack.usual`. Says something right away.
    func choose(_ voice: String, for language: String) {
        guard let pack = KokoroPack.with(language) else { return }
        if voice != KokoroPack.usual, !pack.isActive {  // switched off in an older version: the other languages stay as they are
            for other in pack.languages { settings.naturalVoice[other] = KokoroPack.usual }
            use(pack, true)
        }
        settings.naturalVoice[language] = voice
        tryVoice(for: language)
    }
    func remove(_ pack: KokoroPack) {
        reader.stop()
        try? FileManager.default.removeItem(at: pack.model.folder)
        use(pack, false)
        Task { [voices = reader.host] in await voices.natural.free() }
    }
    /// Someone can also have chosen the default voice for all of its languages.
    func isOn(_ pack: KokoroPack) -> Bool { settings.naturalVoices.contains(pack.id) && pack.languages.contains { settings.naturalVoice[$0] != KokoroPack.usual } }
    /// Without a download, for the ones that are here. Off: the default voice reads these languages.
    func turn(_ pack: KokoroPack, _ on: Bool) {
        if on { for language in pack.languages where settings.naturalVoice[language] == KokoroPack.usual { settings.naturalVoice[language] = nil } }
        use(pack, on)
    }
    /// Read Screen can't do without them. As long as it is on, SayPill would download them again.
    func removeVoices() {
        reader.stop()
        settings.readAloud = false
        try? FileManager.default.removeItem(at: Voice.model.folder)
        objectWillChange.send()
    }
    /// The voice that reads this language, whichever it is.
    func tryVoice(for language: String) {
        guard session == nil, Voice.model.isInstalled else { return }
        let samples = ["en": "This is how I sound when I read to you.", "es": "Así sueno cuando te leo.", "fr": "Voici ma voix quand je te fais la lecture.", "ja": "文章を読み上げるときは、こんな声です。", "zh": "我为你朗读时，就是这样的声音。"]
        reader.sample(samples[language] ?? "", language: language, voice: settings.voice, speed: settings.voiceSpeed, natural: true)
    }
    @Published private(set) var preparing: Set<String> = []
    func askForScreen() {
        // Turned off meanwhile, but this running SayPill still thinks it is allowed.
        if screenAllowed { Permissions.askForScreen(); openSystemSettings(Right.screen.pane) } else { ask(for: .screen) }
    }
    func stopScreen() { giveUp("ScreenCapture", page: "Privacy_ScreenCapture") { self.screenAllowed } }

    func barClicked() { hotkey?.click() }
    func cancelClicked() { hotkey?.reset(); cancel() }

    func handle(_ action: HotkeyMachine.Action) {
        log.info("key action: \(String(describing: action), privacy: .public)")
        switch action {
        case .begin: begin()
        case .lock: if let session { session.style = .handsFree; phase = .recording(handsFree: true) }
        case .finish: finish()
        case .cancel: cancel()
        case .toggleTranslation: change { $0.toggle() }
        case .nextLanguage: change(after: stepSeconds) { $0.move(1) }
        case .previousLanguage: change(after: stepSeconds) { $0.move(-1) }
        case .takeLanguage: takeLanguage()
        case .emojis: switchToEmojis()
        case .nextEmoji: moveEmoji(1)
        case .previousEmoji: moveEmoji(-1)
        case .takeEmoji: takeEmoji()
        case .takeEmojiSoon: letGo = ProcessInfo.processInfo.systemUptime; mouseBefore = mouse(); if phase == .emojis { closeEmojisSoon() }
        case .closeEmojis: closeEmojis()
        }
    }

    // MARK: The language it comes out in

    /// The cursor is in the box to try a translation. SayPill never looks at its own windows, so the page says which language is there.
    func practice(in language: String?) { practiceBox = language; if language != nil { practiceSaid = nil } }
    private var practiceBox: String?
    /// The box keeps its cursor when someone goes on to another app, but a mail they dictate there has nothing to do with it.
    var isInFront: () -> Bool = { NSApp?.isActive == true && NSApp.keyWindow != nil }
    var practiceChat: String? { isInFront() ? practiceBox : nil }
    @Published private(set) var practiceSaid: String?
    private func startOutput(of new: Session) {
        output = Output()
        let practiceChat = practiceChat
        guard settings.translatesDictation, languages.translator != nil else { InputSource.wakeUp(); return }
        output = Output(recent: settings.recentLanguages, usual: usualLanguages, available: Set(languages.writable).subtracting(languages.needsBig), home: home(), off: practiceChat == nil ? settings.notTranslated : [])
        output.name(true); nameForAMoment()
        if let practiceChat { InputSource.wakeUp(); return output.find(practiceChat) }
        guard output.isOn, settings.recognizesChat, screenAllowed else { InputSource.wakeUp(); return }
        new.isLooking = true
        new.chat = Task { [weak self, weak new] in
            defer { new?.isLooking = false }
            // Asking for all windows takes 10 ms, so the pill comes first.
            guard let window = ChatWindow() else { InputSource.wakeUp(); return }
            let began = Date(), caret = await InputSource.wake()
            guard let found = await window.language(caret: caret), let self, let new, !Task.isCancelled else { return }
            // Only the language and the time, never what was there.
            self.log.info("chat in \(found, privacy: .public) after \(Int(Date().timeIntervalSince(began) * 1000)) ms, cursor known: \(caret != nil)")
            guard self.languages.writable.contains(Translation.base(found)) else { return }
            // Nobody asked for it, so SayPill says it once and doesn't change anything.
            if self.languages.needsBig.contains(Translation.base(found)) { if new === self.session, self.offeredBig.insert(Translation.base(found)).inserted { self.offerBig(Translation.base(found)) }; return }
            self.found(found, for: new)
        }
    }
    /// The language of the chat is known, perhaps only after the dictation has ended.
    func found(_ language: String, for one: Session) {
        if one === session { output.find(language); nameForAMoment(); remember(output) } else { one.output.find(language); remember(one.output) }
    }
    private func remember(_ output: Output) {
        guard practiceChat == nil, let isOff = output.isSwitchedOff, let language = output.found.map(Translation.base) else { return }
        if isOff { settings.notTranslated.insert(language) } else { settings.notTranslated.remove(language) }
    }
    /// "In Spanish, …": the pill shows the language while the user is still talking. What counts in the end is the finished text.
    private func listenForLanguage(in one: Session) {
        guard output.isOn, !output.isOffByHand, one.said == nil, one.looks < Self.looks.count, languages.translator != nil else { return }
        var start: [Float] = []
        _ = one.recorder.take { start = $0.count >= Int(Self.looks[one.looks] * 16_000) ? $0 : []; return nil }
        guard !start.isEmpty else { return }
        one.looks += 1
        let listening = Listening(settings.model, one.language, settings.spoken, off: settings.smallOff), available = Set(languages.writable.map(Translation.base))
        Task { [host, secondHost, smallHost] in
            @MainActor func listen(_ part: [Float]) async -> String? { one === session ? try? await Self.hear(part, listening, host, secondHost, smallHost) : nil }
            guard let text = await listen(start) else { return }
            // Listens again only if it begins like an order, but without a comma.
            let alone = await SpokenCommand.alone(in: text, start, available: available, hear: listen)
            guard one === session, let command = SpokenCommand.find(in: text, available: available, isBeginning: true, alone: alone), output.isOn, !output.isOffByHand else { return }
            one.said = command.target
            output.say(command.target); nameForAMoment()
        }
    }
    /// Seconds after which the beginning is long enough. The second time is for people who start slowly.
    private static let looks = [2.0, 4.0]
    /// What the user said at the start, unless they changed it by hand after that.
    func command(in text: String, for done: Session) async -> SpokenCommand? {
        guard done.output.isOn, !done.output.isOffByHand, done.said == nil || done.output.isSpoken else { return nil }
        let available = Set(languages.writable.map(Translation.base)), listening = Listening(settings.model, done.language, settings.spoken, off: settings.smallOff), start = done.beginning
        // Rarely needed: only if the text begins like an order, but without a comma.
        let alone = try? await within(5) { [host, secondHost, smallHost] in await SpokenCommand.alone(in: text, start, available: available) { try? await Self.hear($0, listening, host, secondHost, smallHost) } }
        return SpokenCommand.find(in: text, available: available, alone: alone ?? nil)
    }
    func choose(_ language: String?) {
        guard session != nil || isReading else { return }
        if language == nil, session == nil, let needed = output.needsVoice { readingChoice?.cancel(); readingChoice = nil; return offerVoice(for: needed) }
        if let language, languages.needsBig.contains(Translation.base(language)) { readingChoice?.cancel(); readingChoice = nil; return loadBig(for: language, chosen: session == nil) }
        output.choose(language); nameForAMoment()
        if session != nil { remember(output) } else { readInChosen() }
    }
    /// The language is right, so the row goes away and the arrow keys are free again.
    func takeLanguage() {
        guard output.isOpen else { return }
        if let offer = output.offer {  // a second Return right after the first one isn't meant for the download
            if offer.canLoad { if Date().timeIntervalSince(offeredVoice) > 0.5 { loadVoice() } } else if !offer.isLoading { rowTimer?.cancel(); output.close() }
            return
        }
        if readingChoice != nil || output.chosen == nil && output.needsVoice != nil { readInChosen() }
        if output.offer != nil { return }
        rowTimer?.cancel(); output.close(); isOverRow = false; output.name(true); nameForAMoment()
    }
    func toggleLanguages() { output.toggleRow(); closeRowSoon() }
    /// `after`: a text that is read starts anew with every change, so it waits this long for the next step.
    private func change(after seconds: Double = 0, _ change: (inout Output) -> Void) {
        guard session != nil || isReading else { return }
        change(&output)
        if session != nil { remember(output) } else { readInChosen(after: seconds) }
        closeRowSoon()
    }
    /// The mouse is on the Shift key in the pill. A slip next to it doesn't count.
    func pointer(overKey inside: Bool) {
        keyTimer?.cancel()
        if inside { output.isOver = true } else { keyTimer = Task { try? await Task.sleep(for: .milliseconds(200)); if !Task.isCancelled { output.isOver = false } } }
    }
    private var keyTimer: Task<Void, Never>?
    static let nameSeconds = 2.5
    var rowSeconds = 5.0
    private var nameTimer: Task<Void, Never>?, rowTimer: Task<Void, Never>?
    /// People read it once. After that, the Shift key alone is enough, and it is blue while SayPill translates.
    private func nameForAMoment() {
        nameTimer?.cancel()
        nameTimer = Task { try? await Task.sleep(for: .seconds(Self.nameSeconds)); if !Task.isCancelled { output.name(false) } }
    }
    var isOverRow = false { didSet { if oldValue, !isOverRow, output.isOpen { closeRowSoon() } } }
    /// Starts anew with every key and click. Shift can't close the row, so it always goes by itself.
    /// Not while the mouse moves on it, because someone is about to click. One that only rests where the row opened doesn't count.
    private func closeRowSoon() {
        rowTimer?.cancel()
        guard output.isOpen, output.offer?.isLoading != true || session != nil else { return }  // a download stays in sight, but not in the way of a dictation
        rowTimer = Task {
            var before: CGPoint, now = mouse(), isBusy = true
            while isBusy {
                before = now
                try? await Task.sleep(for: .seconds(rowSeconds))
                if Task.isCancelled { return }
                now = mouse()
                isBusy = isOverRow && now != before || RunLoop.main.currentMode == .eventTracking  // the menu with all languages is open
            }
            output.close()
        }
    }

    /// Short dictations can be over before the chat was recognized. It gets a moment more, unless the user has chosen.
    private func wantedLanguage(of done: Session) async -> String? {
        let limit = Date().addingTimeInterval(1)
        while done.isLooking, done.output.needsChat, Date() < limit { try? await Task.sleep(for: .milliseconds(25)) }
        done.chat?.cancel()
        return done.output.chosen
    }

    enum Translated: Equatable { case no, yes(String, language: String), missing(LanguagePair), big(String), failed }
    private func translated(_ text: String, for done: Session) async -> Translated {
        guard let target = await wantedLanguage(of: done), let translator = languages.translator, !text.isEmpty,
              ChatLanguage.pieces(text, into: target).contains(where: \.isForeign),
              let source = ChatLanguage.spoken(text, chosen: done.language), Translation.base(source) != Translation.base(target) else {
            if settings.translatesDictation { log.info("not translated: \(ChatLanguage.spoken(text, chosen: done.language) ?? "?", privacy: .public) into \(done.output.chosen ?? "nothing", privacy: .public)") }
            return .no
        }
        if done.output.isDecided, practiceChat == nil { settings.recentLanguages = Array(Output.unique([target] + settings.recentLanguages).prefix(Output.most)) }
        return await translate(text, from: source, to: target, with: translator)
    }
    /// The user said which language they want. Nil if it was only a sentence that sounds like it.
    private func translated(_ rest: String, as command: SpokenCommand, for done: Session) async -> (text: String, other: Translated)? {
        guard let translator = languages.translator else { return nil }
        var output = done.output
        output.say(command.target)
        let target = output.chosen ?? command.target
        guard let source = SpokenCommand.source(of: rest, command, chosen: done.language), Translation.base(source) != command.target else {
            // "Auf Deutsch, …" in German: the user doesn't want a translation, where there would be one, or asked for it. Otherwise it is just a sentence.
            if command.isOrder { done.chat?.cancel(); return (rest, .no) }
            let usual = await wantedLanguage(of: done), before = done.said == nil ? usual : done.output.found
            return before.map(Translation.base) ?? command.target != command.target ? (rest, .no) : nil
        }
        done.chat?.cancel()
        settings.recentLanguages = Array(Output.unique([target] + settings.recentLanguages).prefix(Output.most))
        return (rest, await translate(rest, from: source, to: target, with: translator, all: true))
    }
    private func translate(_ text: String, from source: String, to target: String, with translator: any Translator, all: Bool = false) async -> Translated {
        let state = await translator.state(from: source, to: target)
        log.info("translating \(source, privacy: .public) into \(target, privacy: .public): \(String(describing: state), privacy: .public)")
        switch state {
        case .ready: break
        case .missing: return .missing(LanguagePair(from: source, to: target))
        case .big: return .big(BetterTranslation.extra.contains(Translation.base(target)) ? target : source)
        case .impossible: return .failed
        }
        if let note = Self.patience(text), isWorking { phase = .patience(note) }
        do {
            // Longer texts take longer. Without an answer, the user gets their own words.
            guard let words = try await within(20 + Double(text.count) / 50, { try await ChatLanguage.translate(text, from: source, to: target, with: translator, all: all) }) else { log.error("no translation in time"); return .failed }
            return .yes(words, language: target)
        } catch {
            log.error("translation failed: \((error as NSError).domain, privacy: .public) \((error as NSError).code)")
            return .failed
        }
    }

    private var isWorking: Bool { if case .patience = phase { true } else { phase == .working } }
    /// Apple translates about 250 letters in a second, one text after the other, so several at once aren't faster. Nil if that is over soon.
    static func patience(_ text: String) -> String? {
        switch Double(text.count) / 250 {
        case ..<8: nil
        case ..<70: String(localized: "Translating. This can take a minute.")
        default: String(localized: "Translating. This can take a few minutes.")
        }
    }

    /// What was inserted last, to change between the translation and the user's own words.
    private var swap: (own: String, translation: String, place: InputSource.Inserted?)?
    static let translatedOpenSeconds = 4.0
    /// After that, the resting pill is back, or nothing if it is hidden. It counts from the last time the mouse moved on the pill.
    var translatedSeconds = 10.0
    private var usedPill = Date.distantPast
    /// Tests put it where they need it, because people use the mouse meanwhile.
    var mouse: () -> CGPoint = { NSEvent.mouseLocation }
    private var isOverPill = false, mouseBefore = CGPoint.zero, pillTimer: Task<Void, Never>?
    /// Small, at the place of the resting pill. It grows under the mouse.
    func showTranslated(_ language: String, own: Bool, open: Bool = false) {
        guard session == nil, reader.state == .stopped else { return }
        noticeCount += 1
        let mine = noticeCount
        mouseBefore = mouse(); usedPill = Date()
        phase = .translated(language, own: own, open: open)
        if open, !isOverPill { closePill(after: Self.translatedOpenSeconds) }
        Task {
            while noticeCount == mine, case .translated = phase {
                // Even if it is open: macOS doesn't always say that the mouse has left.
                if Date().timeIntervalSince(usedPill) > translatedSeconds { phase = .idle; return }
                try? await Task.sleep(for: .milliseconds(250))
            }
        }
    }
    /// The mouse has moved on the pill, or away from it.
    func pointer(over: Bool) {
        isOverPill = over
        if over, phase == .emojis {
            let now = mouse()
            if hypot(now.x - mouseBefore.x, now.y - mouseBefore.y) > 3 { letGo = nil }  // someone is choosing with the mouse
            closeEmojisSoon()
        }
        guard case .translated(let language, let own, let open) = phase else { return }
        guard over else { closePill(after: 0.4); return }
        pillTimer?.cancel()
        // After a click on Stop the mouse is still there, but nobody asked for anything.
        let now = mouse()
        guard hypot(now.x - mouseBefore.x, now.y - mouseBefore.y) > 3 else { return }
        usedPill = Date(); mouseBefore = now
        if !open { phase = .translated(language, own: own, open: true) }
    }
    func openPill() { if case .translated(let language, let own, false) = phase { phase = .translated(language, own: own, open: true); if !isOverPill { closePill(after: Self.translatedOpenSeconds) } } }
    private func closePill(after seconds: Double) {
        pillTimer?.cancel()
        pillTimer = Task {
            try? await Task.sleep(for: .seconds(seconds))
            if !Task.isCancelled, !isOverPill, case .translated(let language, let own, true) = phase { phase = .translated(language, own: own) }
        }
    }
    func swapWords() {
        guard case .translated(let language, let own, _) = phase, let now = swap else { return }
        let wanted = own ? now.translation : now.own
        Task {
            if let place = now.place, await InputSource.replace(place, with: wanted) {
                swap?.place = InputSource.last
                showTranslated(language, own: !own, open: true)
            } else {  // sent already, or the app doesn't allow it
                ClipboardLoan.keep(wanted)
                show(.pasteYourself(String(localized: "Couldn’t swap it here. Click a text field and paste:")), seconds: Self.pasteNoteSeconds)
            }
        }
    }

    func begin() {
        guard session == nil else { return }
        reader.stop()  // otherwise the microphone hears the voice
        guard micAllowed else {
            hotkey?.reset()
            show(String(localized: "Allow the microphone in Settings"))
            return
        }
        let model = settings.model
        guard model.isInstalled else { hotkey?.reset(); show(missingModelNote); return }
        hints = hint()
        let new = Session(AudioRecorder(microphones), Transcript(recognizer(model, settings.language)), settings.language)
        new.hints = hints; hints.session = new
        new.words.onText = { [settings, id = new.id] in settings.keepUnfinished($0, of: id) }
        session = new
        new.recorder.onLevel = { [weak self, weak new] v in
            DispatchQueue.main.async { MainActor.assumeIsolated { if let self, let new, self.session === new { self.meter.push(v); if v > 0.2 { new.loud += 1 } } } }
        }
        new.recorder.onDeaf = { [weak self, weak new] deaf in
            DispatchQueue.main.async { MainActor.assumeIsolated { if let self, self.session === new { self.output.isDeaf = deaf } } }
        }
        new.recorder.onInterrupted = { [weak self, weak new] in
            DispatchQueue.main.async { MainActor.assumeIsolated { if let self, let new, self.session === new { self.hotkey?.reset(); self.finish() } } }
        }
        // The microphone first, then the pill, then everything else: no word may be missing because something had to be drawn or looked up.
        new.recorder.start { [weak self, weak new] problem in
            guard let problem else { return }
            DispatchQueue.main.async { MainActor.assumeIsolated {
                guard let self, let new, self.session === new else { return }
                self.hotkey?.reset(); self.cancel(); self.show(problem.localizedDescription)
            } }
        }
        meter.clear()
        phase = .recording(handsFree: false)
        startOutput(of: new)
        settings.emojis.settle()
        if settings.sounds { NSSound(named: "Tink")?.play() }
        Task { try? await prepare(model) }  // loads while you are still talking
        ticker = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, let session = self.session else { return }
                self.hotkey?.checkPasswordEntry()
                self.listenForLanguage(in: session)
                while let piece = session.recorder.take(Segmenter.cutPoint) { session.add(piece) }
            }
        }
    }

    func finish() {
        guard let done = session else { return }
        done.output = output
        endSession()
        phase = waiting
        if settings.sounds { NSSound(named: "Pop")?.play() }
        writes += 1
        Task {
            defer { writes -= 1 }
            try? await Task.sleep(for: .milliseconds(150))  // people let go of the key on the last syllable
            await done.recorder.stop()
            if let rest = done.recorder.take({ $0.count }) { done.add(rest) }
            await write(done)
        }
    }

    /// Someone quits SayPill, or the Mac restarts, in the middle of a dictation. Its words are written first, but nobody waits forever.
    var isDictating: Bool { session != nil || writes > 0 }
    /// Dictations that are being written and inserted right now.
    private var writes = 0
    func finishBeforeQuitting(atMost seconds: Double = 15) async {
        hotkey?.reset(); finish()
        let end = Date().addingTimeInterval(seconds)
        while isDictating, Date() < end { try? await Task.sleep(for: .milliseconds(20)) }
    }

    private func write(_ done: Session) async {
        defer { translatorUse.release(languages.translator, for: done.id.uuidString) }
        await done.words.finish()
        await placing.value  // emojis that were clicked before come first
        guard !done.words.isLost else {
            unwritten.append(done)
            if isWorking { phase = .idle }  // now the pill offers to try again
            return
        }
        let raw = done.words.text
        let own = settings.dictionary + settings.corrections.map(\.heard)
        let fixed = TextRules.apply(settings.corrections, to: Numbers.written(raw, keep: own, short: settings.shortNumbers, alone: Inserter.isForMessages(), spoken: settings.spoken.map(\.rawValue)))
        let words = WordList.dictated(settings.dictionary, to: fixed)
        // After the dictionary, so that the name of a company is right already.
        let said = SpokenEmail.apply(to: words, keep: ownWords)
        let (text, other) = await worded(said, for: done)
        if isWorking { phase = .idle }
        if !raw.isEmpty { practiced.insert(done.style) }
        if !text.isEmpty || !done.hasPlaced && !done.thenEmojis { await deliver(text, other, done.language) }
        if !raw.isEmpty, let spoken = done.hints?.expected.lasting { lastSpoken = .init(spoken, place: appInFront()) }
        settings.forgetUnfinished(done.id)
        if done.words.hasGaps { show(String(localized: "A part couldn’t be written: \(Transcript.gap)"), seconds: 8) }
        done.words.cancel()
        if done.thenEmojis, session == nil { if case .translated = phase { openEmojis() } else if phase == .idle { openEmojis() } }
    }
    /// The user's own words, and what they become in another language.
    func worded(_ said: String, for done: Session) async -> (text: String, other: Translated) {
        if let command = await command(in: said, for: done), let result = await translated(withClicked(laidOut(command.rest, done.language, found: done.hints?.expected.now), of: done), as: command, for: done) {
            log.info("said the language: \(command.target, privacy: .public)")
            // Without a translation, the user gets every word they said.
            if case .no = result.other { return result }
            return (withClicked(await laidOut(said, done.language, found: done.hints?.expected.now), of: done), keepClicked(result.other, of: done))
        }
        // Said, as far as the first seconds told, but it was a sentence: as if nothing had happened.
        if done.output.isSpoken { done.output.unsay() }
        let text = withClicked(await laidOut(said, done.language, found: done.hints?.expected.now), of: done)
        return (text, keepClicked(await translated(text, for: done), of: done))
    }
    func tryAgain() {
        guard session == nil, !unwritten.isEmpty else { return }
        let all = unwritten
        unwritten = []; phase = waiting
        writes += 1
        Task { for one in all { if session == nil { phase = waiting }; await write(one) }; writes -= 1 }
    }
    func giveUpUnwritten() { unwritten.forEach { $0.words.cancel(); settings.forgetUnfinished($0.id) }; unwritten = []; phase = .idle }

    // MARK: Clicked emojis

    /// The window with all emojis is open.
    @Published var picksEmojis = false { didSet { if picksEmojis, !oldValue { letGo = nil; settings.emojis.settle(); output.close() } else if !picksEmojis, oldValue, phase == .emojis { closeEmojisSoon() } } }
    /// Emojis that were clicked while someone talked, to show that they go into what is being said.
    let risen = PassthroughSubject<Rising, Never>()
    /// Emojis on their way to the cursor, one after the other.
    private(set) var placing = Task<Void, Never> {}

    /// Someone clicked an emoji. While they talk, it waits for the text and comes where they were in the sentence. Otherwise it goes to the cursor right away.
    /// `from`: the middle of the clicked emoji on the screen.
    /// `atOnce`: it comes first in the bubble right away. Not if it was clicked there, or the next click would hit another one.
    func pick(_ emoji: String, from: CGPoint? = nil, atOnce: Bool = false) {
        if phase == .emojis { leaveBar(with: emoji, from: from, isInBar: !atOnce); return }
        settings.emojis.use(emoji)
        if atOnce { withAnimation(.smooth(duration: 0.3)) { settings.emojis.settle() } }
        guard let one = session else { place(emoji, for: nil); return }
        guard one.loud >= 2 || !one.words.text.isEmpty || !one.words.marks.isEmpty else { place(emoji, for: one); return }
        let id = one.words.mark(emoji, at: one.recorder.position)
        output.waiting.append(emoji)
        if let from { risen.send(Rising(emoji: emoji, from: from)) }
        Task {
            // The sound of this moment is still on its way.
            try? await Task.sleep(for: .milliseconds(250))
            guard one === session, let click = one.words.marks.first(where: { $0.id == id })?.at else { return }
            let (samples, from) = one.recorder.rest
            guard click >= from else { return }  // its piece was taken meanwhile
            await one.words.listen(for: id, to: Array(samples.prefix(EmojiPlaces.cut(samples, near: click - from))), from: from)
            // It was only a noise, such as the click itself.
            guard one === session, one.words.text.isEmpty, let mark = one.words.marks.first(where: { $0.id == id }), mark.heard?.text.isEmpty == true, one.words.marks.first?.id == id else { return }
            one.words.remove(id); output.waiting = one.words.marks.map(\.emoji)
            place(emoji, for: one)
        }
    }
    /// One of the three in the small pill: it goes to the cursor and rises from there. The others keep their places while the mouse is there.
    func pickFromSmallPill(_ emoji: String, from: CGPoint?) {
        guard phase == .idle, session == nil else { return }
        if let from { risen.send(Rising(emoji: emoji, from: from, size: 14, grows: 1.8)) }
        settings.emojis.use(emoji)
        place(emoji, for: nil)
    }
    // MARK: Only emojis

    /// The one in the bar that Return writes.
    @Published private(set) var chosenEmoji: Int?
    /// The one that was written. The bar gets smaller around it. Nil if it closed for another reason.
    private(set) var takenEmoji: Int?
    /// Where one of them is on the screen.
    var spotInBar: (Int) -> CGPoint? = { _ in nil }
    private var emojiTimer: Task<Void, Never>?
    /// The bar goes by itself when nobody uses it.
    var emojiSeconds = 8.0
    /// Opened with the main key and Tab, and let go: the chosen one is written by itself. Every further key gives the same time again.
    var takeSeconds = 3.0
    /// When that was. Nil if the bar was opened in another way, or if someone took the mouse.
    private var letGo: TimeInterval?

    func openEmojis() {
        guard session == nil, reader.state == .stopped else { return }
        settings.emojis.settle()
        chosenEmoji = 0; takenEmoji = nil; phase = .emojis
        closeEmojisSoon()
    }
    /// From a dictation. What was said before is written first.
    func switchToEmojis() {
        // Letting go can arrive a moment before the Tab, because macOS hands them over in two ways.
        if let at = letGo, ProcessInfo.processInfo.systemUptime - at > 0.3 { letGo = nil }
        guard let one = session else { openEmojis(); return }
        hotkey?.reset()
        guard one.loud >= 2 || !one.words.text.isEmpty || !one.words.marks.isEmpty else { cancel(); openEmojis(); return }
        one.thenEmojis = true; finish()
    }
    func moveEmoji(_ step: Int) {
        guard phase == .emojis else { return }
        chosenEmoji = ((chosenEmoji ?? 0) + step + EmojiBar.count) % EmojiBar.count
        closeEmojisSoon()
    }
    func takeEmoji() {
        guard phase == .emojis, let n = chosenEmoji, settings.emojis.shown.indices.contains(n) else { return }
        pick(settings.emojis.shown[n])
    }
    /// It goes to the cursor, rises from where it was, and the bar is gone. `isInBar`: not from the window with all emojis.
    private func leaveBar(with emoji: String, from: CGPoint?, isInBar: Bool) {
        let n = isInBar ? settings.emojis.shown.prefix(EmojiBar.count).firstIndex(of: emoji) : nil
        if let spot = from ?? n.flatMap(spotInBar) { risen.send(Rising(emoji: emoji, from: spot, size: isInBar ? EmojiBar.chosenSize : 23, grows: 1.4)) }
        settings.emojis.use(emoji)
        takenEmoji = n; emojiTimer?.cancel(); phase = .idle; chosenEmoji = nil
        place(emoji, for: nil, fromBar: true)
    }
    func closeEmojis() { if phase == .emojis { emojiTimer?.cancel(); phase = .idle } }
    /// Starts anew with every key, click and movement of the mouse over the bar.
    private func closeEmojisSoon() {
        emojiTimer?.cancel()
        let takes = letGo != nil
        emojiTimer = Task {
            try? await Task.sleep(for: .seconds(takes ? takeSeconds : emojiSeconds))
            if !Task.isCancelled, !picksEmojis { if takes { takeEmoji() } else { closeEmojis() } }
        }
    }

    func takeEmojiBack() {
        guard let one = session, let last = one.words.marks.last else { return }
        one.words.remove(last.id); output.waiting = one.words.marks.map(\.emoji)
    }
    private func place(_ emoji: String, for one: Session?, fromBar: Bool = false) {
        one?.hasPlaced = true
        swap = nil
        if case .translated = phase { phase = .idle }
        placing = Task { [before = placing] in
            await before.value
            let outcome = await insert(emoji, .init())
            log.info("emoji: \(String(describing: outcome), privacy: .public)")
            if outcome == .inserted { if fromBar { practiced.insert(.emojis) }; return }
            // Nothing covers the pill while it listens. So the emoji waits, and the note comes at the end.
            if let one, one === session, outcome != .unsure, outcome != .perhapsLost { one.hasPlaced = false; _ = one.words.mark(emoji, at: one.recorder.position); output.waiting = one.words.marks.map(\.emoji); return }
            tell(outcome, emoji)
        }
    }
    /// The emojis that were clicked while the user talked, each where it belongs.
    private func withClicked(_ text: String, of done: Session) -> String {
        let marks = done.words.places
        guard !marks.isEmpty else { return text }
        let old = EmojiPlaces.words(done.words.text).map(\.text), new = EmojiPlaces.words(text).map(\.text)
        return EmojiPlaces.put(marks.map { ($0.emoji, EmojiPlaces.moved($0.place, from: old, to: new)) }, into: text)
    }

    private func keepClicked(_ translated: Translated, of done: Session) -> Translated {
        guard case .yes(let words, let language) = translated else { return translated }
        return .yes(EmojiPlaces.keep(done.words.marks.map(\.emoji), in: words), language: language)
    }

    /// The language of the text first, then those the user speaks. A few words aren't enough to be sure of one.
    private func spoken(_ text: String, _ language: SpokenLanguage) -> [String] { [ChatLanguage.spoken(text, chosen: language), home()].compactMap { $0 } }
    /// `found`: what the speech model heard. Two words, such as "kalp emoji", don't tell it by themselves.
    func withEmojis(_ text: String, _ language: SpokenLanguage, found: String?) -> String {
        guard settings.writesEmojis else { return text }
        let all = settings.spoken.map(\.rawValue), first = language == .auto ? ExpectedLanguage.language(of: text, found: found, among: all) : nil
        // Every further language takes time and memory, 3 MB for 8 of them, and a longer text tells its own.
        return SpokenEmoji.apply(to: text, languages: [first].compactMap { $0 } + (text.count < 200 ? all.prefix(8) : []) + spoken(text, language) + Translation.ownLanguages, keep: settings.dictionary)
    }
    var ownWords: [String] { settings.dictionary + settings.corrections.map(\.write) }
    private func laidOut(_ text: String, _ language: SpokenLanguage, found: String?) async -> String { Fit.withoutStop(await withLines(text, language, found: found), names: ownWords) }
    private func withLines(_ text: String, _ language: SpokenLanguage, found: String?) async -> String {
        let text = withEmojis(text, language, found: found)
        guard settings.formatting || settings.makesLists, !text.isEmpty else { return text }
        let place = Inserter.place(), started = Date()
        let formatted = await TextLayout.format(text, for: place, paragraphs: settings.formatting, lists: settings.makesLists, languages: settings.makesLists ? spoken(text, language) + settings.spoken.map(\.rawValue) + Translation.ownLanguages : [])
        if settings.makesLists, TextLayout.hasList(formatted), !TextLayout.hasList(text) { practiced.insert(.lists) }
        log.info("layout: \(String(describing: place), privacy: .public), \(Int(Date().timeIntervalSince(started) * 1000)) ms")
        return Inserter.place() == place ? formatted : text  // moved elsewhere meanwhile, maybe to a terminal
    }

    private func deliver(_ own: String, _ other: Translated, _ language: SpokenLanguage) async {
        var text = own, translation: String?
        let ownRule = Fit.Rule(names: ownWords, language: language == .auto ? nil : language.rawValue)
        var rule = ownRule
        if case .yes(let words, let target) = other { text = Fit.withoutStop(words, names: ownWords); translation = text; rule.language = target }
        guard !text.isEmpty else { if phase == .idle { show(String(localized: "Didn’t hear anything"), seconds: 1.5) }; return }
        settings.remember(text, original: translation == nil ? nil : own, language: translation == nil ? nil : rule.language)
        germanWords?.need(for: rule.language ?? ChatLanguage.spoken(text, chosen: .auto))
        swap = nil
        let outcome = await insert(text, rule)
        log.info("insert: \(String(describing: outcome), privacy: .public)")
        switch outcome {
        case .inserted, .unsure:
            if outcome == .unsure { ClipboardLoan.keep(text) }
            if case .missing(let pair) = other { missingPair = pair }
            switch other {
            case .no: break
            case .yes(_, let language):
                swap = (Fit.apply(own, ownRule, into: Inserter.around), Fit.apply(text, rule, into: Inserter.around), InputSource.last)
                if practiceChat != nil { practiceSaid = own }
                showTranslated(language, own: false)
            case .missing(let pair): show(String(localized: "Missing language: \(Translation.name(pair.unknown())). Download it in Settings."), seconds: 8)
            case .big(let language): show(String(localized: "\(Translation.name(language)) needs a \(BetterTranslation.size) download. You find it in Settings, under Translation."), seconds: 8)
            case .failed: show(String(localized: "Couldn’t translate this. Here are your own words."), seconds: 5)
            }
        default: tell(outcome, text)
        }
    }
    /// Why the text couldn't be written. It can be pasted for a while.
    private func tell(_ outcome: Inserter.Outcome, _ text: String) {
        switch outcome {
        case .inserted: break
        case .unsure: ClipboardLoan.keep(text)
        case .perhapsLost:
            ClipboardLoan.keep(text)
            show(.pasteYourself(String(localized: "Text didn’t arrive? Click a text field and paste:")), seconds: Self.pasteNoteSeconds)
        case .passwordField:
            ClipboardLoan.keep(text)  // some apps say they are a password field all the time
            show(String(localized: "SayPill doesn’t type into password fields"))
        case .notAllowed:
            ClipboardLoan.keep(text)
            show(.pasteYourself(String(localized: "SayPill can’t type yet. Paste it yourself:")), seconds: Self.pasteNoteSeconds)
            if !InputSource.isAvailable, !askedForApps { askForApps() }  // once per launch, not after every dictation
        case .nowhereToPaste:
            ClipboardLoan.keep(text)
            show(.pasteYourself(String(localized: "Couldn’t type here. Click a text field and paste:")), seconds: Self.pasteNoteSeconds)
        }
    }

    private func cancel() {
        guard let old = session else { return }
        endSession()
        phase = .idle
        old.words.cancel(); old.chat?.cancel(); settings.forgetUnfinished(old.id)
        translatorUse.release(languages.translator, for: old.id.uuidString)
        Task { await old.recorder.stop() }
    }

    private func endSession() { session = nil; nameTimer?.cancel(); rowTimer?.cancel(); isOverRow = false; keyTimer?.cancel(); output.isOver = false; output.close(); ticker?.invalidate(); ticker = nil }

    func show(_ message: String, seconds: Double = 4) { show(.message(message), seconds: seconds) }

    func show(_ notice: Phase, seconds: Double) {
        guard session == nil, reader.state == .stopped else { return }  // never cover a running recording or the stop button
        noticeEnds = Date().addingTimeInterval(seconds)
        phase = notice
        noticeCount += 1
        let mine = noticeCount
        Task {
            try? await Task.sleep(for: .seconds(seconds))
            if phase == notice, noticeCount == mine { phase = .idle }
        }
    }
    private var noticeCount = 0
    /// When the current note disappears by itself.
    private(set) var noticeEnds = Date.distantPast
    static let pasteNoteSeconds = 10.0
    func dismissNotice() { phase = .idle }
    func allowScreen() { dismissNotice(); askForScreen() }

    /// During the setup, its window has the button for this.
    var missingModelNote: String {
        if downloads[settings.model.id] != nil { return String(localized: "The speech model is still downloading") }
        loadSpeechModel()  // it was removed, or the download didn't work
        return String(localized: "The speech model is missing. SayPill gets it now.")
    }

    /// The person says which languages they speak, and the models follow. Whoever speaks Hungarian shouldn't have to know which model does.
    func speak(_ languages: [SpokenLanguage]) {
        let new = languages.filter { !settings.spoken.contains($0) }
        settings.spoken = languages; settings.smallOff = []
        downloadProblem = nil
        settle()
        if settings.readAloud, settings.setup != .new { loadNatural(for: new.map(\.rawValue)) }  // one that was removed stays away
    }
    /// Uses the right model for the languages, and gets what is missing. Until that is here, everything stays as it was.
    func settle() {
        let spoken = settings.spoken, needed = neededSpeech, here = needed.filter(isHere), big = needed.filter { !$0.isSmall }
        for model in SpeechModel.everything where downloads[model.id] != nil && !byHand.contains(model.id) && !needed.contains(where: { $0.id == model.id }) { stopLoading(model) }
        let main = big.count > 1 && big.allSatisfy(isHere) ? TwoEars.second : here.first { !$0.isSmall } ?? here.first ?? (isHere(settings.model) ? nil : needed[0])
        if let main, main.id != settings.modelID { settings.modelID = main.id }
        // One language alone counts only if the person said so.
        if settings.language != .auto, spoken != [settings.language] { settings.language = .auto }
        let missing = needed.first { !isHere($0) }
        settings.waitsForSpeech = missing != nil
        if let missing, downloads[missing.id] == nil { loads?(missing, false) }
    }
    /// Understands short sentences better, for people who only speak this one.
    func speakOnly(_ on: Bool) { settings.language = on && settings.spoken.count == 1 && settings.model.languages.contains(settings.spoken[0]) ? settings.spoken[0] : .auto }
    /// For the menu of the pill: only this language from now on, or all of them again.
    func listen(for language: SpokenLanguage) {
        guard language != .auto else { settings.language = .auto; return settle() }
        if listening.small[language] != nil { settings.language = language; return }  // the big one stays for the others
        guard let model = settings.model.languages.contains(language) ? settings.model : SpeechModel.all.first(where: { isHere($0) && $0.languages.contains(language) }) else { return }
        if model.id != settings.modelID { settings.modelID = model.id }
        settings.language = language
    }
    /// SayPill was closed before everything was here.
    func goOnWaiting() {
        if settings.waitsForSpeech || !settings.knowsSmall && !SmallModels.packs(for: settings.spoken).isEmpty { settle() }
        settings.knowsSmall = true
        waitsForBig = settings.waitsForBig
        if waitsForBig != nil, isHere(BetterTranslation.model) { Task { await bigArrived() } }
        loadNext()
        let used = Set(downloads.keys)
        Task.detached(priority: .utility) { ModelDownloader.removeOldUnfinished(except: used) }
    }
    func modelArrived(_ model: SpeechModel) {
        if settings.waitsForSpeech, SpeechModel.everything.contains(where: { $0.id == model.id }) { settle() }
        if settings.modelID == model.id || model.isSmall || listening.ears != nil { warmUp(settings.model) }
    }
    /// The speech models that are still on their way.
    var missingSpeech: [SpeechModel] { neededSpeech.filter { !isHere($0) } }
    private var neededSpeech: [SpeechModel] {
        let now = settings.model.isSmall ? SpeechModel.all.first(where: isHere) : isHere(settings.model) ? settings.model : nil
        return LanguagePlan.speech(for: settings.spoken, now: now, off: settings.smallOff)
    }

    /// What someone would translate from. They speak it, but not the target.
    private func source(for target: String) -> String? { (settings.spoken.map(\.rawValue) + [home()].compactMap { $0 }).first { $0 != target } }
    /// Translating into this one needs the bigger model, because Apple doesn't know it or the language they speak.
    func needsBig(for target: String) -> Bool { languages.needsBig.contains(target) || source(for: target).map(languages.needsBig.contains) == true }

    /// The languages to translate into. The bigger model comes along if one of them needs it.
    func write(in list: [String]) {
        let new = list.filter { !settings.writesIn.contains($0) }
        settings.writesIn = list
        guard let translator = languages.translator, !new.isEmpty else { return }
        Task {
            await languages.refresh(target: settings.translateTo)
            for language in new {
                guard let from = source(for: language) else { continue }
                switch await translator.state(from: from, to: language) {
                case .big: loadBig()
                case .missing: missingPair = LanguagePair(from: from, to: language)
                default: break
                }
            }
        }
    }

    /// From the list of models. Whatever the languages need, this one comes too.
    private var byHand: Set<String> = []
    func getSpeech(_ model: SpeechModel) { byHand.insert(model.id); loads?(model, true) }
    /// Two of them can be in use at the same time.
    func isInUse(_ model: SpeechModel) -> Bool {
        settings.modelID == model.id || model.id == TwoEars.first.id && listening.ears != nil || model.isSmall && listening.small.values.contains { $0.id == model.id }
    }
    /// Chosen by hand. It stays until the person changes their languages.
    func use(_ model: SpeechModel) {
        settings.waitsForSpeech = false
        if model.isSmall { settings.smallOff.remove(model.id); return settle() }
        settings.smallOff.formUnion(SmallModels.packs(for: settings.spoken.filter(model.languages.contains)).map(\.id))
        settings.modelID = model.id
    }
    func removeSpeech(_ model: SpeechModel) {
        guard !isInUse(model) else { return }
        try? FileManager.default.removeItem(at: model.folder)
        objectWillChange.send()
    }
    /// The person doesn't want it any more, so it doesn't go on after the next start either.
    func stopByHand(_ model: SpeechModel) {
        settings.waitingFor.removeAll { $0 == model.id }; byHand.remove(model.id)
        if let pack = KokoroPack(rawValue: model.id) { use(pack, false) }
        stopLoading(model)
    }
    func stopLoading(_ model: SpeechModel) {
        guard downloads[model.id] != nil else { return }
        loading[model.id]?.cancel(); downloads[model.id] = nil
    }
    func download(_ model: SpeechModel, quietly: Bool = false) {
        guard downloads[model.id] == nil else { return }
        downloads[model.id] = 0
        pace[model.id] = DownloadPace()
        if model.id == Voice.model.id { voicesProblem = nil } else { downloadProblem = nil }
        if let missing = LanguagePlan.missingSpace(for: model.megabytes, already: ModelDownloader.already(model)) { return failed(model, String(localized: "There isn’t enough space on this Mac. Free up \(missing.formatted(.byteCount(style: .file))) and try again."), quietly) }
        let before = loading[model.id]
        loading[model.id] = Task {
            await before?.value  // one that was stopped still tidies up its files
            do {
                try Task.checkCancellation()
                // Nobody asked for it, or it goes on by itself: it can wait for a better network.
                let isExtra = KokoroPack(rawValue: model.id) != nil && settings.waitingFor.contains(model.id) || model.id == BetterTranslation.model.id && !overPhone
                try await ModelDownloader.download(model, everywhere: !isExtra) { value in Task { @MainActor in if self.downloads[model.id] != nil { self.downloads[model.id] = value; self.pace[model.id]?.note(value) } } }
                downloads[model.id] = nil
                modelArrived(model)
                if model.id == Voice.model.id, settings.readAloud { warmUpVoice() }
                if let pack = KokoroPack(rawValue: model.id) {
                    await prepare(pack)
                    await languages.refresh(target: settings.translateTo)
                    voiceArrived(pack)
                }
                settings.waitingFor.removeAll { $0 == model.id }
                loadNext()
                if model.id == BetterTranslation.model.id {
                    translatorChanged(); await bigArrived()
                    // macOS prepares it once, for about six seconds. Better now than in the first dictation.
                    translatorUse.hold(languages.translator, for: "first"); translatorUse.release(languages.translator, for: "first")
                }
            } catch {
                guard !Task.isCancelled else { return }
                failed(model, error.localizedDescription, quietly)
                // Out of the Wi-Fi, or the Mac was asleep. What is here stays, so it can go on.
                if error is URLError { goOnLater(model) }
            }
        }
    }
    func goOnLater(_ model: SpeechModel) {
        if model.id == BetterTranslation.model.id { retry = Task { try? await Task.sleep(for: retrySeconds); if !Task.isCancelled { loadNext() } } }
        // Nobody can dictate without this one, so it doesn't wait for the next key press.
        guard model.id == settings.model.id else { return }
        modelRetry?.cancel()
        modelRetry = Task { try? await Task.sleep(for: retrySeconds); if !Task.isCancelled, model.id == settings.model.id, !isHere(model) { loads?(model, false) } }
    }
    var retrySeconds = Duration.seconds(60)
    private var retry: Task<Void, Never>?, modelRetry: Task<Void, Never>?
    private func failed(_ model: SpeechModel, _ problem: String, _ quietly: Bool) {
        downloads[model.id] = nil
        // Nobody asked for more natural voices, so nobody hears that they didn't come. SayPill tries again after its next start.
        if model.id == Voice.model.id { voicesProblem = problem } else if KokoroPack(rawValue: model.id) == nil || !settings.waitingFor.contains(model.id) { downloadProblem = problem }
        if let pack = KokoroPack(rawValue: model.id) { voiceFailed(pack) }
        if model.id == BetterTranslation.model.id { bigFailed() }
        if !quietly { show(problem) }
    }
    /// Nothing is read any more, so the voices that nobody asked for don't have to come.
    private func dropNatural() {
        for pack in KokoroPack.allCases where settings.waitingFor.contains(pack.id) { stopLoading(pack.model) }
        settings.waitingFor.removeAll { KokoroPack(rawValue: $0) != nil }
    }
    /// What nobody waits for comes last, one after the other.
    func loadNatural(for new: [String]? = nil) {
        for pack in LanguagePlan.naturalVoices(for: new ?? settings.spoken.map(\.rawValue) + [settings.translateTo].compactMap { $0 }) where !isHere(pack.model) && !settings.waitingFor.contains(pack.id) { settings.waitingFor.append(pack.id) }
        loadNext()
    }
    func loadNext() {
        guard downloads.isEmpty, let next = settings.waitingFor.first(where: { id in ([BetterTranslation.model] + KokoroPack.allCases.map(\.model)).contains { $0.id == id && !isHere($0) } }) else { return }
        loads?(KokoroPack(rawValue: next)?.model ?? BetterTranslation.model, false)
    }

    func askForMicrophone() {
        if AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined {
            Task { _ = await AVCaptureDevice.requestAccess(for: .audio); refreshPermissions() }
        } else { openSystemSettings("com.apple.preference.security?Privacy_Microphone") }
    }
    /// Adds SayPill Input. Builds that can't use it need access to all apps.
    func askToType() {
        guard InputSource.isAvailable else { askForAppsOrOpenSettings(); return }
        Task {
            inputProblem = await InputSource.add()
            for _ in 0..<8 where !InputSource.isAdded { try? await Task.sleep(for: .milliseconds(250)) }
            refreshPermissions()
            try? await Task.sleep(for: .seconds(15))
            if !InputSource.isAdded, inputProblem == nil { askedInVain = true }
        }
    }
    func stopTyping() { InputSource.remove(); refreshPermissions() }
    func askForKeys() { askedForKeys = true; ask(for: .keys) }
    func giveUpOldAccess() {
        Task {
            let removed = await Permissions.giveUp("Accessibility", "PostEvent")
            for _ in 0..<6 where Permissions.allApps { try? await Task.sleep(for: .milliseconds(250)) }
            refreshPermissions()
            log.info("old access gone: \(!self.fullAccess)")
            settings.extendedAccess = false
            guard fullAccess else { return }
            if removed { restart() } else { removeByHand = true; openSystemSettings("com.apple.preference.security?Privacy_Accessibility") }
        }
    }
    func restart() { willLeave(); settings.openSettingsOnce = true; startAgain() }
    /// For apps that take no text from SayPill Input: SayPill presses ⌘V there.
    func askForExtendedAccess() { settings.extendedAccess = true; askForAppsOrOpenSettings() }
    func stopMicrophone() { giveUp("Microphone", page: "Privacy_Microphone") { self.micAllowed } }
    func stopKeys() { giveUp("ListenEvent", page: "Privacy_ListenEvent") { self.keysAllowed } }
    /// macOS removes it at once, but tells a running SayPill only at its next start, and until then the key keeps working. So SayPill starts again, and its settings open because something is missing.
    /// If macOS doesn't let SayPill remove it, its own page opens, where the user can.
    private func giveUp(_ service: String, page: String, stillAllowed: @escaping () -> Bool) {
        Task {
            let removed = await Permissions.giveUp(service)
            for _ in 0..<6 { refreshPermissions(); if !stillAllowed() { break }; try? await Task.sleep(for: .milliseconds(250)) }
            log.info("\(service, privacy: .public) removed: \(removed), noticed: \(!stillAllowed())")
            guard stillAllowed() else { return }
            if removed { restart() } else { openSystemSettings("com.apple.preference.security?\(page)") }
        }
    }
    func askForApps() { askedForApps = true; Permissions.askForAllApps() }

    func askForAppsOrOpenSettings() { askedForApps = true; ask(for: .apps) }
}
