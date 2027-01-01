import Foundation
import ServiceManagement

public struct HistoryEntry: Codable, Identifiable, Sendable {
    public var id = UUID(); public var date: Date; public var text: String
    /// The words as they were spoken, if `text` is a translation.
    public var original: String?
    /// The language of `text`, if it is a translation.
    public var language: String?
    /// Translated later, in the history.
    public var later: Later?
    public struct Later: Codable, Equatable, Sendable { public var language: String, text: String }
}

@MainActor
public final class Settings: ObservableObject {
    private let store: UserDefaults
    private let historyFile: URL
    private let read: (URL) throws -> Data
    /// macOS blocks these files while the Mac is locked. Until the history has been read, nothing may replace it.
    private(set) var isUnread = false
    /// Words from an earlier start that couldn't be read yet.
    private var leftOver: [URL]?

    @Published public var trigger: TriggerKey { didSet { store.set(trigger.rawValue, forKey: "trigger") } }
    @Published public var language: SpokenLanguage { didSet { store.set(language.rawValue, forKey: "language") } }
    /// The languages this person speaks, the first one named first. Before they choose, the ones of their Mac. `language` is what the speech model is told: one of them, or automatic.
    @Published public var spoken: [SpokenLanguage] { didSet { store.set(spoken.map(\.rawValue), forKey: "spoken") } }
    /// The languages they often translate into, such as "es".
    @Published public var writesIn: [String] { didSet { store.set(writesIn, forKey: "writesIn") } }
    /// The person has said which languages they speak.
    var hasChosenLanguages: Bool { store.object(forKey: "spoken") != nil }
    /// A speech model for one of the languages isn't here yet. See DictationController.settle.
    var waitsForSpeech: Bool { get { store.bool(forKey: "waitsForSpeech") } set { store.set(newValue, forKey: "waitsForSpeech") } }
    /// More natural voices and the bigger translator, on their way without a click. They go on after a restart.
    var waitingFor: [String] { get { store.stringArray(forKey: "waitingFor") ?? [] } set { store.set(newValue, forKey: "waitingFor") } }
    @Published public var modelID: String {
        didSet {
            store.set(modelID, forKey: "model")
            if !model.languages.contains(language) { language = .auto }
        }
    }
    /// Small speech models the person doesn't want, because they chose a big one for that language.
    var smallOff: Set<String> { get { Set(store.stringArray(forKey: "smallOff") ?? []) } set { store.set(newValue.sorted(), forKey: "smallOff") } }
    /// Older versions had no small ones. Whoever speaks one of their languages gets it once by itself.
    var knowsSmall: Bool { get { store.bool(forKey: "knowsSmall") } set { store.set(newValue, forKey: "knowsSmall") } }
    @Published public var showBar: Bool { didSet { store.set(showBar, forKey: "showBar") } }
    /// Paragraphs, greeting and sign-off on their own lines.
    /// "Heart emoji" becomes an emoji.
    @Published public var writesEmojis: Bool { didSet { store.set(writesEmojis, forKey: "writesEmojis") } }
    /// The emojis used last.
    let emojis: Emojis
    /// "200K" instead of "200,000".
    @Published public var shortNumbers: Bool { didSet { store.set(shortNumbers, forKey: "shortNumbers") } }
    /// "First, …, second, …" and "bullet point" become lists.
    @Published public var makesLists: Bool { didSet { store.set(makesLists, forKey: "makesLists") } }
    @Published public var formatting: Bool { didSet { store.set(formatting, forKey: "formatting") } }
    @Published public var sounds: Bool { didSet { store.set(sounds, forKey: "sounds") } }
    /// Minutes without dictation before the model leaves memory. 0 keeps it loaded.
    @Published public var idleMinutes: Int { didSet { store.set(idleMinutes, forKey: "idleMinutes") } }
    @Published public var corrections: [Correction] { didSet { store.set(try? JSONEncoder().encode(corrections), forKey: "corrections") } }
    /// What the speech model listens for.
    var own: SecondListen.Own { .init(words: dictionary, keep: corrections.map(\.heard)) }
    /// Names and other words, spelled the way the user wants them. See WordList.
    static let address = "SayPill.com"
    @Published public var dictionary: [String] { didSet { store.set(dictionary, forKey: "dictionary") } }
    @Published public var keepHistory: Bool { didSet { store.set(keepHistory, forKey: "keepHistory"); if !keepHistory { history = [] } } }
    @Published public var history: [HistoryEntry] { didSet { saveHistory() } }

    /// How far the first-start setup got.
    public enum SetupState: String { case new, started, done }
    @Published public var setup: SetupState { didSet { store.set(setup.rawValue, forKey: "setup") } }

    /// Scrolls on by itself when a text is longer than the window. Only works with extended access.
    @Published public var scrolls: Bool { didSet { store.set(scrolls, forKey: "scrolls") } }
    /// Reading the screen. The setup turns it on when people get to that page, and there they can turn it off again. Before that, it's off.
    @Published public var readAloud: Bool { didSet { store.set(readAloud, forKey: "readAloud") } }
    /// What goes with the main key. The choice stays stored, for people who go back to another main key.
    var readWith: ReadKey { readKey.fitting(trigger) }
    @Published public var readKey: ReadKey { didSet { store.set(readKey.rawValue, forKey: "readKey") } }
    @Published public var voice: Voice { didSet { store.set(voice.rawValue, forKey: "voice") } }
    /// The language that Read Screen translates into, such as "de". Nil means it reads everything in the original.
    @Published public var translateTo: String? { didSet { store.set(translateTo, forKey: "translateTo"); if translateTo != oldValue { readInOriginal = [] } } }
    /// Languages in which the user switched the translation off while something was read. It stays off for them until they switch it on again.
    var readInOriginal: Set<String> { get { Set(store.stringArray(forKey: "readInOriginal") ?? []) } set { store.set(newValue.sorted(), forKey: "readInOriginal") } }
    /// Dictations can come out in another language. On from the start: without a choice, nothing changes.
    @Published public var translatesDictation: Bool { didSet { store.set(translatesDictation, forKey: "translatesDictation"); if translatesDictation, !oldValue { notTranslated = [] } } }
    /// Translate with the model from `BetterTranslation` instead of Apple's, once it is there.
    @Published public var betterTranslation: Bool { didSet { store.set(betterTranslation, forKey: BetterTranslation.key) } }
    /// Languages of chats in which the user switched translation off. It stays off there until they switch it on again.
    var notTranslated: Set<String> { get { Set(store.stringArray(forKey: "notTranslated") ?? []) } set { store.set(newValue.sorted(), forKey: "notTranslated") } }
    /// Looks at the window for the language of the chat. Off until someone turns it on, in the setup or the settings. Without it, people choose with Shift.
    @Published public var recognizesChat: Bool { didSet { store.set(recognizesChat, forKey: "recognizesChat") } }
    /// Languages chosen for dictations, the newest first.
    @Published public var recentLanguages: [String] { didSet { store.set(recentLanguages, forKey: "recentLanguages") } }
    /// Which of the more natural voices are in use, see `KokoroPack`.
    @Published var naturalVoices: Set<String> { didSet { store.set(naturalVoices.sorted(), forKey: KokoroPack.key) } }
    /// The natural voice for each language.
    @Published var naturalVoice: [String: String] { didSet { store.set(naturalVoice, forKey: KokoroPack.voiceKey) } }
    /// A language to translate into was chosen before, or "Off".
    var hasDecidedOnTarget: Bool { store.object(forKey: "translateTo") != nil || store.bool(forKey: "readsOriginals") }
    /// Texts in other languages are read in this one. The languages the person speaks stay as they are.
    func readIn(_ target: String?) {
        store.set(target == nil, forKey: "readsOriginals")
        translateTo = target
        if hasChosenLanguages { readInOriginal = Set(spoken.map(\.rawValue)).subtracting([target].compactMap { $0 }) }
    }
    /// Reading was turned on or off before, by the setup or by the person.
    var hasDecidedOnReading: Bool { store.object(forKey: "readAloud") != nil }
    /// The microphone to dictate with. Nil is the one macOS uses.
    @Published var microphone: MicrophoneChoice? { didSet { store.set(microphone.map { [$0.id, $0.name] }, forKey: MicrophoneChoice.key) } }
    @Published public var voiceSpeed: Double { didSet { store.set(voiceSpeed, forKey: "voiceSpeed") } }

    /// The user chose access to all apps for apps like Spark. Without this, it is left over from an older version.
    @Published var extendedAccess: Bool { didSet { store.set(extendedAccess, forKey: "extendedAccess") } }
    /// Chosen to read in, as soon as the bigger model is here.
    var waitsForBig: String? { get { store.string(forKey: "waitsForBig") } set { store.set(newValue, forKey: "waitsForBig") } }
    /// Where the setup is, as long as its window is open.
    var setupStep: SetupModel.Step? {
        get { store.string(forKey: "setupStep").flatMap { name in SetupModel.Step.allCases.first { "\($0)" == name } } }
        set { store.set(newValue.map { "\($0)" }, forKey: "setupStep") }
    }
    /// Someone went to System Settings from this page. If SayPill starts again soon, it comes back there.
    func leave(_ page: SettingsView.Page, now: Date = .now) { store.set(page.rawValue, forKey: "leftPage"); store.set(now, forKey: "leftAt") }
    func comeBack(now: Date = .now) -> SettingsView.Page? {
        defer { store.removeObject(forKey: "leftPage"); store.removeObject(forKey: "leftAt") }
        guard let at = store.object(forKey: "leftAt") as? Date, (0..<900).contains(now.timeIntervalSince(at)) else { return nil }
        return store.string(forKey: "leftPage").flatMap(SettingsView.Page.init)
    }
    /// SayPill starts again from its settings, so they open again too.
    var openSettingsOnce: Bool { get { store.bool(forKey: "openSettingsOnce") } set { store.set(newValue, forKey: "openSettingsOnce") } }
    /// The version whose news the menu no longer has to announce.
    var seenNews: String? { get { store.string(forKey: "seenNews") } set { store.set(newValue, forKey: "seenNews") } }
    /// The settings opened once by themselves to show that the old access can go. It stays available there.
    var sawOldAccess: Bool { get { store.bool(forKey: "keptOldAccess") } set { store.set(newValue, forKey: "keptOldAccess") } }

    public init(store: UserDefaults = .standard, folder: URL = AppFolder.url, memory: UInt64 = ProcessInfo.processInfo.physicalMemory, read: @escaping (URL) throws -> Data = { try Data(contentsOf: $0) }) {
        self.read = read
        self.store = store
        emojis = Emojis(store: store)
        historyFile = folder.appendingPathComponent("history.json")
        store.register(defaults: ["showBar": true, "sounds": false, "idleMinutes": memory <= 8 << 30 ? 1 : 5, "keepHistory": true, "formatting": true, "voiceSpeed": 1.05])
        let saved = store.string(forKey: "setup") ?? ""
        setup = saved == "switching" ? .done : SetupState(rawValue: saved) ?? .new  // 0.2 had a separate window for that
        readAloud = store.bool(forKey: "readAloud")
        scrolls = store.object(forKey: "scrolls") as? Bool ?? true
        readKey = ReadKey(rawValue: store.string(forKey: "readKey") ?? "") ?? .control
        voice = Voice(rawValue: store.string(forKey: "voice") ?? "") ?? .f1
        translateTo = store.string(forKey: "translateTo")
        voiceSpeed = store.double(forKey: "voiceSpeed")
        naturalVoice = store.dictionary(forKey: KokoroPack.voiceKey) as? [String: String] ?? [:]
        microphone = MicrophoneChoice.saved(in: store)
        naturalVoices = Set(store.stringArray(forKey: KokoroPack.key) ?? [])
        betterTranslation = store.bool(forKey: BetterTranslation.key)
        translatesDictation = store.object(forKey: "translatesDictation") as? Bool ?? true
        recognizesChat = store.object(forKey: "recognizesChat") as? Bool ?? store.bool(forKey: "translatesDictation")  // in 1.0.10, one switch turned on both
        recentLanguages = store.stringArray(forKey: "recentLanguages") ?? []
        extendedAccess = store.bool(forKey: "extendedAccess")
        trigger = TriggerKey(rawValue: store.string(forKey: "trigger") ?? "") ?? .fn
        language = SpokenLanguage(rawValue: store.string(forKey: "language") ?? "") ?? .auto
        // Up to 2.0, people chose one language or "Automatic", and one could wait for its model.
        let waiting = store.string(forKey: "waitingLanguage").flatMap(SpokenLanguage.init), old = SpokenLanguage(rawValue: store.string(forKey: "language") ?? "") ?? .auto
        spoken = store.stringArray(forKey: "spoken").map { $0.compactMap(SpokenLanguage.init) } ?? (waiting ?? (old == .auto ? nil : old)).map { [$0] } ?? LanguagePlan.spoken()
        if waiting != nil { store.removeObject(forKey: "waitingLanguage"); store.set(true, forKey: "waitsForSpeech") }
        writesIn = store.stringArray(forKey: "writesIn") ?? []
        modelID = store.string(forKey: "model").map { SpeechModel.with(id: $0).id } ?? SpeechModel.first().id
        showBar = store.bool(forKey: "showBar")
        formatting = store.bool(forKey: "formatting")
        makesLists = store.object(forKey: "makesLists") as? Bool ?? true
        shortNumbers = store.object(forKey: "shortNumbers") as? Bool ?? true
        writesEmojis = store.object(forKey: "writesEmojis") as? Bool ?? true
        sounds = store.bool(forKey: "sounds")
        idleMinutes = store.integer(forKey: "idleMinutes")
        corrections = store.data(forKey: "corrections").flatMap { try? JSONDecoder().decode([Correction].self, from: $0) }
            ?? []
        var words = store.stringArray(forKey: "dictionary") ?? []
        // People tell others about SayPill. Only once, so that it stays away if someone removes it.
        if !store.bool(forKey: "knowsSayPill") {
            store.set(true, forKey: "knowsSayPill")
            if !words.contains(where: { $0.caseInsensitiveCompare(Self.address) == .orderedSame }) { words.append(Self.address); store.set(words, forKey: "dictionary") }
        }
        dictionary = words
        keepHistory = store.bool(forKey: "keepHistory")
        history = []
        if let old = entries(in: historyFile) { if !old.isEmpty { history = old } } else { isUnread = true }  // setting it to nothing would delete the files
        if store.object(forKey: "spoken") == nil, waiting != nil || old != .auto { store.set(spoken.map(\.rawValue), forKey: "spoken") }  // or it would be forgotten once nothing waits any more
        // Another language for the Mac or another download must not change it later.
        if model.isInstalled, store.string(forKey: "model") == nil { store.set(modelID, forKey: "model") }
    }

    public var model: SpeechModel { SpeechModel.with(id: modelID) }
    var idleLimit: Duration? { idleMinutes == 0 ? nil : .seconds(idleMinutes * 60) }

    func remember(_ text: String, original: String? = nil, language: String? = nil) {
        guard keepHistory else { return }
        history = Array(([HistoryEntry(date: Date(), text: text, original: original, language: language)] + history).prefix(200))
    }

    /// A translation from the history. Nothing happens if the dictation was deleted meanwhile.
    func keep(_ translation: String, in language: String, for id: UUID) {
        if let place = history.firstIndex(where: { $0.id == id }) { history[place].later = .init(language: Translation.base(language), text: translation) }
    }

    /// The words of a dictation that isn't finished yet. If SayPill or the Mac stops in the middle, they are in the history afterwards.
    func keepUnfinished(_ text: String, of id: UUID) {
        guard keepHistory else { return }
        write([HistoryEntry(id: id, date: Date(), text: text)], to: unfinished(id))
    }
    func forgetUnfinished(_ id: UUID) { try? FileManager.default.removeItem(at: unfinished(id)) }
    private func unfinished(_ id: UUID) -> URL { historyFile.deletingLastPathComponent().appendingPathComponent("unfinished-\(id).json") }
    func recoverUnfinished() {
        let files = leftOver ?? ((try? FileManager.default.contentsOfDirectory(at: historyFile.deletingLastPathComponent(), includingPropertiesForKeys: nil)) ?? []).filter { $0.lastPathComponent.hasPrefix("unfinished-") }
        let found = files.map { ($0, entries(in: $0)) }, words = found.compactMap(\.1).flatMap { $0 }
        if keepHistory, !words.isEmpty { history = Self.together(words, history) }
        // What can't be read stays where it is, for the next time.
        for (file, words) in found where words != nil { try? FileManager.default.removeItem(at: file) }
        leftOver = found.filter { $0.1 == nil }.map(\.0)
    }
    /// After the Mac was unlocked: everything that macOS blocked before.
    func catchUp() {
        if leftOver?.isEmpty == false { recoverUnfinished() }
        if !history.isEmpty { saveHistory() } else if isUnread, let old = entries(in: historyFile) { isUnread = false; history = old }
    }

    /// Nil if the file is there and macOS doesn't let us read it.
    private func entries(in file: URL) -> [HistoryEntry]? {
        guard let data = try? read(file) else { return FileManager.default.fileExists(atPath: file.path) ? nil : [] }
        if let all = try? JSONDecoder().decode([HistoryEntry].self, from: data) { return all }
        // Nobody can read it, but the next dictation must not overwrite it either.
        if file == historyFile { try? FileManager.default.removeItem(at: damagedHistory); try? FileManager.default.moveItem(at: file, to: damagedHistory) }
        return []
    }
    private static func together(_ new: [HistoryEntry], _ old: [HistoryEntry]) -> [HistoryEntry] {
        var known = Set<UUID>()
        return Array((new + old).filter { known.insert($0.id).inserted }.sorted { $0.date > $1.date }.prefix(200))
    }

    private var damagedHistory: URL { historyFile.deletingLastPathComponent().appendingPathComponent("history-damaged.json") }
    private func saveHistory() {
        if history.isEmpty { isUnread = false; for file in [historyFile, damagedHistory] { try? FileManager.default.removeItem(at: file) }; return }  // deleted by the user
        if isUnread {
            guard let old = entries(in: historyFile) else { return }  // saved after the Mac was unlocked
            isUnread = false
            history = Self.together(history, old)
            return write(history, to: historyFile)
        }
        write(history, to: historyFile)
    }
    private func write(_ entries: [HistoryEntry], to file: URL) {
        // Encrypted while the Mac is locked, but new files can still be written then, for example when the screen locks during a long dictation.
        try? JSONEncoder().encode(entries).write(to: file, options: [.atomic, .completeFileProtectionUnlessOpen])
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        var file = file, values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? file.setResourceValues(values)
    }

    /// Asking macOS takes about 20 ms, too long for every redraw of a window. It asks again when SayPill comes to the front.
    private var knownLogin: Bool?
    func checkLogin() { objectWillChange.send(); knownLogin = nil }
    var openAtLogin: Bool {
        get {
            if let knownLogin { return knownLogin }
            // Still waiting for the Applications folder: it will be on, so the setup already shows it that way.
            let now = store.bool(forKey: "loginPending") || SMAppService.mainApp.status == .enabled
            knownLogin = now
            return now
        }
        set {
            checkLogin()
            store.set(false, forKey: "loginPending")  // the user has decided
            if newValue { try? SMAppService.mainApp.register() } else { try? SMAppService.mainApp.unregister() }
        }
    }

    /// A new installation opens at login by itself, once: whoever turns it off keeps it off, and an update changes nothing.
    /// It waits until SayPill is in an Applications folder. macOS would otherwise remember the disk image or the downloads folder.
    func openAtLoginOnce(isNew: Bool, app: URL = Bundle.main.bundleURL, register: () -> Bool = Settings.registerAtLogin) {
        if isNew, store.object(forKey: "loginPending") == nil { store.set(true, forKey: "loginPending") }
        guard store.bool(forKey: "loginPending"), Self.isInstalled(app) else { return }
        checkLogin()
        if register() { store.set(false, forKey: "loginPending") }  // otherwise again at the next start
    }
    static func isInstalled(_ app: URL) -> Bool {
        let folder = app.resolvingSymlinksInPath().deletingLastPathComponent().path
        return [URL(fileURLWithPath: "/Applications"), FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications")]
            .contains { folder == $0.path || folder.hasPrefix($0.path + "/") }
    }
    /// If the user switched SayPill off in System Settings, macOS keeps it off. That counts as done.
    private nonisolated static func registerAtLogin() -> Bool {
        try? SMAppService.mainApp.register()
        return [.enabled, .requiresApproval].contains(SMAppService.mainApp.status)
    }
}
