import AppKit
import AVFoundation
import Combine
import os
import SwiftUI

/// Waveform data, kept apart so 20 updates a second only redraw the bar.
@MainActor
public final class LevelMeter: ObservableObject {
    @Published public var levels = [Float](repeating: 0, count: 14)
    func push(_ v: Float) { levels.removeFirst(); levels.append(v) }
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
    }

    @Published public internal(set) var phase = Phase.idle
    /// The language of the current dictation, and what else can be chosen.
    @Published var output = Output()
    /// A dictation couldn't be translated because this Mac lacks a language.
    @Published var missingPair: LanguagePair?
    @Published var downloads: [String: Double] = [:]
    @Published var downloadProblem: String?
    /// Chosen, but the model for it isn't here yet. Until then, everything stays as it was.
    @Published private(set) var wantedLanguage: SpokenLanguage? { didSet { settings.waitingLanguage = wantedLanguage } }
    var isHere: (SpeechModel) -> Bool = { $0.isInstalled }
    /// Allow was clicked for the dictation key since SayPill started.
    @Published var askedForKeys = false
    enum Style: Hashable { case hold, handsFree }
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
    /// Shows the Read Screen page, or the setup if it is open.
    var showReading: () -> Void = {}
    var showGeneral: () -> Void = {}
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
        /// Looks for the language of the chat.
        var chat: Task<Void, Never>?
        var isLooking = false
        /// How often the beginning was listened to, and the language the user said there.
        var looks = 0, said: String?
        /// Tenths of a second in which something was as loud as a voice.
        var loud = 0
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
    private var permissionTimer: Timer?
    private var bag = Set<AnyCancellable>()

    /// Tests have their own.
    var home: () -> String? = { Translation.home() }
    var microphones = Microphones(), insert: (String, Fit.Rule) async -> Inserter.Outcome = { await Inserter.insert($0, $1) }
    var recognizer: (SpeechModel, SpokenLanguage) -> Transcript.Recognizer = { _, _ in { _, _ in "" } }
    /// Nil in previews and tests.
    var germanWords: GermanWords?
    /// Dictations that couldn't be written.
    private var unwritten: [Session] = []

    public init(settings: Settings) {
        self.settings = settings
        recognizer = { [host] model, language in
            { audio, fresh in
                if fresh { await host.startAgain() }
                // A piece usually takes less than a second, but loading the model can take a while.
                guard let text = try await within(120, { try await host.transcribe(audio, with: model, language: language) }) else { throw CocoaError(.userCancelled) }
                return text
            }
        }
        // All emojis close with the recording.
        $phase.sink { [weak self] in if case .recording = $0 { return }; if self?.picksEmojis == true { self?.picksEmojis = false } }.store(in: &bag)
        // The offer to try again comes back after everything else.
        $phase.filter { $0 == .idle }.receive(on: DispatchQueue.main).sink { [weak self] _ in
            if let self, !self.unwritten.isEmpty, self.phase == .idle { self.show(.unwritten, seconds: 86_400) }
        }.store(in: &bag)
    }

    /// Connects to the keyboard and warms up the model. Not used by previews and tests.
    func activate() {
        germanWords = GermanWords()
        settings.recoverUnfinished()
        // Two signs that the Mac was unlocked, in case macOS sends only one. Doing it twice changes nothing.
        NotificationCenter.default.publisher(for: .NSApplicationProtectedDataDidBecomeAvailable).map { _ in }
            .merge(with: DistributedNotificationCenter.default().publisher(for: Notification.Name("com.apple.screenIsUnlocked")).delay(for: .seconds(2), scheduler: DispatchQueue.main).map { _ in })
            .receive(on: DispatchQueue.main).sink { [weak settings] in MainActor.assumeIsolated { settings?.catchUp() } }.store(in: &bag)
        let monitor = HotkeyMonitor(trigger: settings.trigger)
        monitor.onAction = { [weak self] in self?.handle($0) }
        monitor.onRead = { [weak self] in switch $0 { case .stop: self?.reader.stop(); case .toggle: self?.toggleReading(); case .translate: self?.handle(.toggleTranslation); case .back: self?.reader.skip(-ReadAloud.skipSeconds); case .forward: self?.reader.skip(ReadAloud.skipSeconds) } }
        hotkey = monitor
        followReader()
        settings.$readAloud.sink { [weak self] on in self?.hotkey?.setReading(allowed: on); if on { self?.warmUpVoice(); if let self { Task { await self.languages.refresh(target: self.settings.translateTo) } } } else { self?.reader.stop(); self?.unloadVoice() } }.store(in: &bag)
        settings.$readKey.sink { [weak self] in self?.hotkey?.setReading(key: $0) }.store(in: &bag)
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
        settings.$trigger.dropFirst().sink { [weak self] in self?.cancel(); self?.hotkey?.setTrigger($0) }.store(in: &bag)
        settings.$idleMinutes.sink { [host] m in Task { await host.setIdleLimit(m == 0 ? nil : .seconds(m * 60)) } }.store(in: &bag)
        goOnWaiting()
        settings.$modelID.removeDuplicates().sink { [weak self] id in if id != self?.settings.modelID { self?.wantedLanguage = nil }; self?.warmUp(SpeechModel.with(id: id)) }.store(in: &bag)
        refreshPermissions()
        permissionTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { if let self, !self.allAllowed || self.watching || self.hotkey?.isRunning == false { self.refreshPermissions() } }
        }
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
        objectWillChange.send()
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
    private func unloadVoice() { Task { [voices = reader.host] in await voices.unload() } }

    func toggleReading() {
        if reader.state != .stopped { reader.stop(); return }
        guard session == nil, !isWorking else { return }
        guard screenAllowed else { show(.screenNotAllowed, seconds: Self.pasteNoteSeconds); return }
        guard Voice.model.isInstalled else { show(downloads[Voice.model.id] != nil ? String(localized: "The voices are still downloading") : String(localized: "Download the voices in Settings, under Read Screen")); return }
        guard var window = WindowText(under: WindowText.mouse) else { show(String(localized: "There’s no text here")); return }
        let words = ReadingWords(dictionary: settings.dictionary, corrections: settings.corrections)
        window.words = words.known; window.scrolls = settings.scrolls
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
            self.showReading()
        }
    }
    private var readTicker: Timer?, jumpTimer: Task<Void, Never>?
    /// The pill shows where the last jump went.
    @Published private(set) var jump: Jump?
    private var isReading: Bool { session == nil && reader.shown != nil }
    /// The languages in the menu at the end of the row. Reading needs a voice for them too.
    var offered: [String] { isReading ? languages.targets : languages.writable }
    private var usualLanguages: [String] { Translation.ownLanguages.map(Translation.base) + ["en", "es", "fr", "de"] }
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
        output.follow(Output(reading: now, recent: settings.recentLanguages, usual: usualLanguages, available: Set(languages.targets)))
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
    func download(_ pack: KokoroPack) {
        for language in pack.languages where settings.naturalVoice[language] == KokoroPack.usual { settings.naturalVoice[language] = nil }
        use(pack, true); download(pack.model)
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
    /// The voice that reads this language, whichever it is.
    func tryVoice(for language: String) {
        guard session == nil, Voice.model.isInstalled else { return }
        let samples = ["en": "This is how I sound when I read to you.", "es": "Así sueno cuando te leo.", "fr": "Voici ma voix quand je te fais la lecture.", "ja": "文章を読み上げるときは、こんな声です。", "zh": "我为你朗读时，就是这样的声音。"]
        reader.sample(samples[language] ?? "", language: language, voice: settings.voice, speed: settings.voiceSpeed, natural: true)
    }
    @Published private(set) var preparing: Set<String> = []
    func askForScreen() { Permissions.askForScreen(); refreshPermissions() }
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
        }
    }

    // MARK: The language it comes out in

    private func startOutput(of new: Session) {
        output = Output()
        guard settings.translatesDictation, languages.translator != nil else { InputSource.wakeUp(); return }
        output = Output(recent: settings.recentLanguages, usual: usualLanguages, available: Set(languages.writable), home: home(), off: settings.notTranslated)
        output.name(true); nameForAMoment()
        guard output.isOn, settings.recognizesChat, screenAllowed, let window = ChatWindow() else { InputSource.wakeUp(); return }
        new.isLooking = true
        new.chat = Task { [weak self, weak new] in
            defer { new?.isLooking = false }
            let began = Date(), caret = await InputSource.wake()
            guard let found = await window.language(caret: caret), let self, let new, !Task.isCancelled else { return }
            // Only the language and the time, never what was there.
            self.log.info("chat in \(found, privacy: .public) after \(Int(Date().timeIntervalSince(began) * 1000)) ms, cursor known: \(caret != nil)")
            guard self.languages.writable.contains(Translation.base(found)) else { return }
            self.found(found, for: new)
        }
    }
    /// The language of the chat is known, perhaps only after the dictation has ended.
    func found(_ language: String, for one: Session) {
        if one === session { output.find(language); nameForAMoment(); remember(output) } else { one.output.find(language); remember(one.output) }
    }
    private func remember(_ output: Output) {
        guard let isOff = output.isSwitchedOff, let language = output.found.map(Translation.base) else { return }
        if isOff { settings.notTranslated.insert(language) } else { settings.notTranslated.remove(language) }
    }
    /// "In Spanish, …": the pill shows the language while the user is still talking. What counts in the end is the finished text.
    private func listenForLanguage(in one: Session) {
        guard output.isOn, !output.isOffByHand, one.said == nil, one.looks < Self.looks.count, languages.translator != nil else { return }
        var start: [Float] = []
        _ = one.recorder.take { start = $0.count >= Int(Self.looks[one.looks] * 16_000) ? $0 : []; return nil }
        guard !start.isEmpty else { return }
        one.looks += 1
        let model = settings.model, available = Set(languages.writable.map(Translation.base))
        Task { [host] in
            guard let text = try? await host.transcribe(start, with: model, language: one.language), one === session,
                  let command = SpokenCommand.find(in: text, available: available, isBeginning: true), output.isOn, !output.isOffByHand else { return }
            one.said = command.target
            output.say(command.target); nameForAMoment()
        }
    }
    /// Seconds after which the beginning is long enough. The second time is for people who start slowly.
    private static let looks = [2.0, 4.0]
    /// What the user said at the start, unless they changed it by hand after that.
    func command(in text: String, for done: Session) -> SpokenCommand? {
        guard done.output.isOn, !done.output.isOffByHand, done.said == nil || done.output.isSpoken else { return nil }
        return SpokenCommand.find(in: text, available: Set(languages.writable.map(Translation.base)))
    }
    func choose(_ language: String?) {
        guard session != nil || isReading else { return }
        if language == nil, session == nil, let needed = output.needsVoice { readingChoice?.cancel(); readingChoice = nil; return offerVoice(for: needed) }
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
        guard output.isOpen, output.offer?.isLoading != true else { return }  // a download stays in sight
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

    enum Translated: Equatable { case no, yes(String, language: String), missing(LanguagePair), failed }
    private func translated(_ text: String, for done: Session) async -> Translated {
        guard let target = await wantedLanguage(of: done), let translator = languages.translator, !text.isEmpty,
              ChatLanguage.pieces(text, into: target).contains(where: \.isForeign),
              let source = ChatLanguage.spoken(text, chosen: done.language), Translation.base(source) != Translation.base(target) else {
            if settings.translatesDictation { log.info("not translated: \(ChatLanguage.spoken(text, chosen: done.language) ?? "?", privacy: .public) into \(done.output.chosen ?? "nothing", privacy: .public)") }
            return .no
        }
        if done.output.isDecided { settings.recentLanguages = Array(Output.unique([target] + settings.recentLanguages).prefix(Output.most)) }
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
        let new = Session(AudioRecorder(microphones), Transcript(recognizer(model, settings.language)), settings.language)
        new.words.onText = { [settings, id = new.id] in settings.keepUnfinished($0, of: id) }
        session = new
        startOutput(of: new)
        meter.clear()
        settings.emojis.settle()
        phase = .recording(handsFree: false)
        if settings.sounds { NSSound(named: "Tink")?.play() }
        new.recorder.onLevel = { [weak self, weak new] v in
            DispatchQueue.main.async { MainActor.assumeIsolated { if let self, let new, self.session === new { self.meter.push(v); if v > 0.2 { new.loud += 1 } } } }
        }
        new.recorder.onDeaf = { [weak self, weak new] deaf in
            DispatchQueue.main.async { MainActor.assumeIsolated { if let self, self.session === new { self.output.isDeaf = deaf } } }
        }
        new.recorder.onInterrupted = { [weak self, weak new] in
            DispatchQueue.main.async { MainActor.assumeIsolated { if let self, let new, self.session === new { self.hotkey?.reset(); self.finish() } } }
        }
        Task { try? await prepare(model) }  // loads while you are still talking
        Task {
            do { try await new.recorder.start() } catch {
                guard session === new else { return }
                hotkey?.reset(); cancel(); show(error.localizedDescription)
            }
        }
        ticker = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, let session = self.session else { return }
                self.hotkey?.checkPasswordEntry()
                self.listenForLanguage(in: session)
                while let piece = session.recorder.take(Segmenter.cutPoint) { session.words.add(piece) }
            }
        }
    }

    func finish() {
        guard let done = session else { return }
        done.output = output
        endSession()
        phase = waiting
        if settings.sounds { NSSound(named: "Pop")?.play() }
        Task {
            try? await Task.sleep(for: .milliseconds(150))  // people let go of the key on the last syllable
            await done.recorder.stop()
            if let rest = done.recorder.take({ $0.count }) { done.words.add(rest) }
            await write(done)
        }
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
        let fixed = TextRules.apply(settings.corrections, to: Numbers.written(raw, keep: own, short: settings.shortNumbers))
        let words = settings.dictionary.isEmpty ? fixed : WordList.apply(settings.dictionary, to: fixed, judge: WordList.spelling(for: fixed))
        // After the dictionary, so that the name of a company is right already.
        let said = SpokenEmail.apply(to: words, keep: ownWords)
        let (text, other) = await worded(said, for: done)
        if isWorking { phase = .idle }
        if !raw.isEmpty { practiced.insert(done.style) }
        if !text.isEmpty || !done.hasPlaced { await deliver(text, other, done.language) }
        settings.forgetUnfinished(done.id)
        if done.words.hasGaps { show(String(localized: "A part couldn’t be written: \(Transcript.gap)"), seconds: 8) }
        done.words.cancel()
    }
    /// The user's own words, and what they become in another language.
    func worded(_ said: String, for done: Session) async -> (text: String, other: Translated) {
        if let command = command(in: said, for: done), let result = await translated(withClicked(laidOut(command.rest, done.language), of: done), as: command, for: done) {
            log.info("said the language: \(command.target, privacy: .public)")
            // Without a translation, the user gets every word they said.
            if case .no = result.other { return result }
            return (withClicked(await laidOut(said, done.language), of: done), keepClicked(result.other, of: done))
        }
        // Said, as far as the first seconds told, but it was a sentence: as if nothing had happened.
        if done.output.isSpoken { done.output.unsay() }
        let text = withClicked(await laidOut(said, done.language), of: done)
        return (text, keepClicked(await translated(text, for: done), of: done))
    }
    func tryAgain() {
        guard session == nil, !unwritten.isEmpty else { return }
        let all = unwritten
        unwritten = []; phase = waiting
        Task { for one in all { if session == nil { phase = waiting }; await write(one) } }
    }
    func giveUpUnwritten() { unwritten.forEach { $0.words.cancel(); settings.forgetUnfinished($0.id) }; unwritten = []; phase = .idle }

    // MARK: Clicked emojis

    /// The window with all emojis is open.
    @Published var picksEmojis = false { didSet { if picksEmojis, !oldValue { settings.emojis.settle(); output.close() } } }
    /// Emojis that were clicked while someone talked, to show that they go into what is being said.
    let risen = PassthroughSubject<Rising, Never>()
    /// Emojis on their way to the cursor, one after the other.
    private(set) var placing = Task<Void, Never> {}

    /// Someone clicked an emoji. While they talk, it waits for the text and comes where they were in the sentence. Otherwise it goes to the cursor right away.
    /// `from`: the middle of the clicked emoji on the screen.
    /// `atOnce`: it comes first in the bubble right away. Not if it was clicked there, or the next click would hit another one.
    func pick(_ emoji: String, from: CGPoint? = nil, atOnce: Bool = false) {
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
    func takeEmojiBack() {
        guard let one = session, let last = one.words.marks.last else { return }
        one.words.remove(last.id); output.waiting = one.words.marks.map(\.emoji)
    }
    private func place(_ emoji: String, for one: Session?) {
        one?.hasPlaced = true
        swap = nil
        if case .translated = phase { phase = .idle }
        placing = Task { [before = placing] in
            await before.value
            let outcome = await insert(emoji, .init())
            log.info("emoji: \(String(describing: outcome), privacy: .public)")
            if outcome == .inserted { return }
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

    /// The languages the user speaks. A few words aren't enough to be sure of one.
    private func withEmojis(_ text: String, _ language: SpokenLanguage) -> String {
        guard settings.writesEmojis else { return text }
        let spoken = [ChatLanguage.spoken(text, chosen: language), home()].compactMap { $0 } + Translation.ownLanguages
        return SpokenEmoji.apply(to: text, languages: spoken, keep: settings.dictionary)
    }
    private var ownWords: [String] { settings.dictionary + settings.corrections.map(\.write) }
    private func laidOut(_ text: String, _ language: SpokenLanguage) async -> String { Fit.withoutStop(await withLines(text, language), names: ownWords) }
    private func withLines(_ text: String, _ language: SpokenLanguage) async -> String {
        let text = withEmojis(text, language)
        guard settings.formatting, !text.isEmpty else { return text }
        let place = Inserter.place(), started = Date()
        let formatted = await TextLayout.format(text, for: place)
        log.info("layout: \(String(describing: place), privacy: .public), \(Int(Date().timeIntervalSince(started) * 1000)) ms")
        return Inserter.place() == place ? formatted : text  // moved elsewhere meanwhile, maybe to a terminal
    }

    private func deliver(_ own: String, _ other: Translated, _ language: SpokenLanguage) async {
        var text = own, translation: String?
        let ownRule = Fit.Rule(names: ownWords, language: language == .auto ? nil : language.rawValue)
        var rule = ownRule
        if case .yes(let words, let target) = other { text = Fit.withoutStop(words, names: ownWords); translation = text; rule.language = target }
        guard !text.isEmpty else { if phase == .idle { show(String(localized: "Didn’t hear anything"), seconds: 1.5) }; return }
        settings.remember(text, original: translation == nil ? nil : own)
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
                showTranslated(language, own: false)
            case .missing(let pair): show(String(localized: "Missing language: \(Translation.name(pair.unknown())). Download it in Settings."), seconds: 8)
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
        return settings.setup == .done ? String(localized: "Download \(settings.model.name) in Settings") : String(localized: "The speech model is missing")
    }

    /// The user chooses the language, and the model follows. Whoever speaks Hungarian shouldn't have to know which model does.
    func speak(_ language: SpokenLanguage) {
        wantedLanguage = nil
        guard language != .auto, !settings.model.languages.contains(language) else { settings.language = language; return }
        let able = SpeechModel.all.filter { $0.languages.contains(language) }
        // Without any model yet, not even on its way, there is nothing to keep: the setup simply downloads the right one.
        guard let model = able.first(where: isHere) ?? (isHere(settings.model) || downloads[settings.modelID] != nil ? nil : able.first) else { downloadProblem = nil; wantedLanguage = language; return }
        settings.modelID = model.id; settings.language = language
    }
    /// SayPill was closed before the download was finished.
    func goOnWaiting() { if let waiting = settings.waitingLanguage { speak(waiting) } }
    func modelArrived(_ model: SpeechModel) {
        if let wantedLanguage, model.languages.contains(wantedLanguage) { speak(wantedLanguage) } else if settings.modelID == model.id { warmUp(model) }
    }
    var wantedModel: SpeechModel? { wantedLanguage.flatMap { l in SpeechModel.all.first { $0.languages.contains(l) } } }

    func download(_ model: SpeechModel) {
        guard downloads[model.id] == nil else { return }
        downloads[model.id] = 0
        downloadProblem = nil
        Task {
            do {
                try await ModelDownloader.download(model) { value in Task { @MainActor in if self.downloads[model.id] != nil { self.downloads[model.id] = value } } }
                downloads[model.id] = nil
                modelArrived(model)
                if model.id == Voice.model.id, settings.readAloud { warmUpVoice() }
                if let pack = KokoroPack(rawValue: model.id) {
                    await prepare(pack)
                    await languages.refresh(target: settings.translateTo)
                    voiceArrived(pack)
                }
                if model.id == BetterTranslation.model.id {
                    translatorChanged()
                    // macOS prepares it once, for about six seconds. Better now than in the first dictation.
                    translatorUse.hold(languages.translator, for: "first"); translatorUse.release(languages.translator, for: "first")
                }
            } catch {
                downloads[model.id] = nil
                downloadProblem = error.localizedDescription
                if let pack = KokoroPack(rawValue: model.id) { voiceFailed(pack) }
                show(error.localizedDescription)
            }
        }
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
    func askForKeys() { askedForKeys = true; Permissions.askForKeys(); refreshPermissions() }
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
    func restart() { settings.openSettingsOnce = true; startAgain() }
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

    /// For the Allow button. After a recent no, macOS ignores the question without a word, so open System Settings instead.
    func askForAppsOrOpenSettings() {
        askForApps()
        Task {
            for _ in 0..<6 {
                try? await Task.sleep(for: .milliseconds(250))
                if Permissions.allApps || Permissions.questionIsOpen { return }
            }
            log.info("macOS did not ask, opening System Settings")
            openSystemSettings("com.apple.preference.security?Privacy_Accessibility")
        }
    }
}
