import NaturalLanguage
import SwiftUI
import Translation

/// Whether this Mac can translate from one language into another right now.
/// `big`: only the bigger model can, and it isn't here yet.
enum LanguageState: Sendable { case ready, missing, big, impossible }

/// Translates on this Mac. Behind a protocol, so that another translator could take Apple's place, and for tests.
protocol Translator: Sendable {
    /// Languages it can translate into, such as "de".
    func targets() async -> Set<String>
    func state(from: String, to: String) async -> LanguageState
    /// Languages that only a bigger download brings.
    func needsBig() async -> Set<String>
    func translate(_ text: String, from: String, to: String) async throws -> String
    /// Someone is about to translate, so get ready, and stay so until they let go.
    func hold(_ user: String) async
    func release(_ user: String) async
}
extension Translator {
    func hold(_ user: String) async {}
    func needsBig() async -> Set<String> { [] }
    func release(_ user: String) async {}
}

/// Apple's translator. With Apple Intelligence it needs no downloads, but we have to ask for that model: by default SayPill gets the smaller ones. Without it, Apple falls back to its smaller models by itself, and each language is downloaded once.
/// From macOS 26 on, because before that it only worked inside a window.
@available(macOS 26, *) actor AppleTranslator: Translator {
    /// Only for trying out, on a Mac with Apple Intelligence, what others see.
    private let small: Bool
    private var sessions: [String: TranslationSession] = [:]
    init(small: Bool = false) { self.small = small }

    private var availability: LanguageAvailability {
        if #available(macOS 26.4, *) { return LanguageAvailability(preferredStrategy: small ? .lowLatency : .highFidelity) }
        return LanguageAvailability()
    }
    func targets() async -> Set<String> { Set(await availability.supportedLanguages.compactMap { $0.languageCode?.identifier }) }
    func state(from: String, to: String) async -> LanguageState {
        switch await availability.status(from: .init(identifier: from), to: .init(identifier: to)) {
        case .installed: return .ready
        case .supported: return .missing
        default: return .impossible
        }
    }
    func translate(_ text: String, from: String, to: String) async throws -> String {
        let pair = "\(from) \(to)", source = Locale.Language(identifier: from), target = Locale.Language(identifier: to)
        let session: TranslationSession
        if let known = sessions[pair] { session = known }
        else if #available(macOS 26.4, *) { session = TranslationSession(installedSource: source, target: target, preferredStrategy: small ? .lowLatency : .highFidelity) }
        else { session = TranslationSession(installedSource: source, target: target) }
        sessions[pair] = session
        do { return try await session.translate(text).targetText } catch { sessions[pair] = nil; throw error }  // a failed session may stay broken
    }
}

/// What to do with a passage.
enum ReadingPlan: Equatable {
    case original(String), translate(from: String), missing(String), cannotSpeak

    /// `state` is about translating from `found` into `target`. `declined`: the person already knows that the language is missing.
    static func make(found: String, target: String, state: LanguageState, declined: Bool = false) -> ReadingPlan {
        let code = Translation.base(found), original = Voice.speaks(code) ? ReadingPlan.original(code) : .cannotSpeak
        if code == target { return original }
        switch state {
        case .ready: return .translate(from: found)
        case .missing: return declined ? original : .missing(found)
        case .big, .impossible: return original
        }
    }
}

/// How one reading is translated.
struct Translation: Sendable {
    /// The languages the person has chosen for the Mac. `Locale.preferredLanguages` has only one as soon as SayPill itself is set to a language.
    static var ownLanguages: [String] {
        CFPreferencesCopyValue("AppleLanguages" as CFString, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? [String] ?? Locale.preferredLanguages
    }
    /// The user's own language: the one they chose for SayPill, or else the first one of the Mac.
    static func home(app: AppLanguage = AppLanguage(), own: [String] = ownLanguages) -> String? { (app.chosen ?? own.first).map(base) }
    /// Nil: read everything in the original, but the person can choose a language while they listen.
    var target: String?
    let translator: any Translator
    /// Languages whose download was offered already. They are read in the original.
    var declined: Set<String> = []

    /// A language is missing on this Mac.
    struct Missing: Error, Equatable { let language: String }

    /// "zh-Hans" becomes "zh".
    static func base(_ language: String) -> String { String(language.prefix { $0 != "-" }) }

    /// The language of a passage. Short ones are easy to mistake, so they follow the passage before, unless they use other letters, or else what comes after them.
    static func language(of text: String, after previous: String?, before rest: String = "") -> String {
        if let previous, text.count < 60, isLatin(text) == latin.contains(base(previous)) { return previous }
        func find(_ text: String) -> String? {
            let recognizer = NLLanguageRecognizer()
            recognizer.processString(text)
            guard let found = recognizer.dominantLanguage, recognizer.languageHypotheses(withMaximum: 1)[found] ?? 0 > 0.6 else { return nil }
            return found.rawValue
        }
        if let unknown = unknownToApple(text) { return unknown }
        if text.count < 60, isLatin(text), !rest.isEmpty, isLatin(rest), let found = find(text + " " + rest.prefix(300)) { return found }
        return find(text) ?? previous.flatMap { isLatin(text) == latin.contains(base($0)) ? $0 : nil } ?? "en"
    }
    /// Apple's recognition doesn't know these languages and is sure that Estonian is Finnish and Serbian is Bulgarian. The translation would then be pure invention. Their letters give them away.
    static func unknownToApple(_ text: String) -> String? {
        let text = text.lowercased()
        for (language, letters) in [("et", "õ"), ("lt", "ėįų"), ("lv", "ķļņģēī"), ("mt", "ħġċ"), ("sr", "ђћ")] {
            let count = text.filter { letters.contains($0) }.count
            if language == "et" ? count > 0 && NLLanguageRecognizer.dominantLanguage(for: text) == .finnish : count > 1 { return language }  // Portuguese has õ too
        }
        return nil
    }
    static func isLatin(_ text: String) -> Bool {
        let letters = text.unicodeScalars.filter(\.properties.isAlphabetic)
        return letters.filter { $0.value < 0x250 || 0x1E00...0x1EFF ~= $0.value }.count * 2 > letters.count
    }
    private static let latin: Set<String> = ["ca", "cs", "da", "de", "en", "es", "et", "fi", "fr", "hr", "hu", "id", "is", "it", "lt", "lv", "ms", "mt", "nb", "nl", "pl", "pt", "ro", "sk", "sl", "sv", "tr", "vi"]

    /// Chinese and Japanese have no spaces, but joining the lines of the screen puts one between them.
    static func joined(_ text: String) -> String {
        let letter = "[\\p{Han}\\p{Hiragana}\\p{Katakana}ー、。，！？「」『』（）]"
        return text.replacingOccurrences(of: "(?<=\(letter)) (?=\(letter))", with: "", options: .regularExpression)
    }

    /// In the language SayPill is shown in.
    static func name(_ language: String) -> String {
        let here = Locale(identifier: Bundle.main.preferredLocalizations.first ?? "en"), code = base(language)
        let name = here.localizedString(forLanguageCode: code) ?? code
        return name.prefix(1).uppercased(with: here) + name.dropFirst()
    }
}

/// What this Mac can translate, for the settings.
@MainActor final class Languages: ObservableObject {
    /// Languages that can be chosen: Apple can translate into them and the voices speak them.
    @Published private(set) var targets: [String] = []
    /// Languages that a dictation can come out in. The voices don't matter there.
    @Published private(set) var writable: [String] = []
    /// Not on this Mac yet.
    @Published private(set) var missing: [String] = []
    /// Only the bigger model knows these, and it has to be downloaded first.
    @Published private(set) var needsBig: Set<String> = []
    /// A text in one of these was waiting to be read.
    @Published private(set) var wanted: Set<String> = []
    /// The language that macOS is being asked to download.
    @Published var asking: String?
    let translator: (any Translator)?

    init(translator: (any Translator)? = Languages.apple) { self.translator = translator }
    nonisolated static var apple: (any Translator)? { if #available(macOS 26, *) { return ChosenTranslator(apple: AppleTranslator(small: UserDefaults.standard.bool(forKey: "smallTranslator")), better: TranslationHost.shared) }; return nil }

    func refresh(target: String?) async {
        guard let translator else { return }
        let all = await translator.targets(), order = { (a: String, b: String) in Translation.name(a).localizedStandardCompare(Translation.name(b)) == .orderedAscending }
        let speakable = all.filter(Voice.speaks).sorted(by: order)
        if targets != speakable { targets = speakable }
        let sorted = all.sorted(by: order)
        if writable != sorted { writable = sorted }
        let big = await translator.needsBig()
        if needsBig != big { needsBig = big }
        var absent: [String] = []
        if let target { for language in all where language != target { if await translator.state(from: language, to: target) == .missing { absent.append(language) } } }
        guard !Task.isCancelled else { return }
        absent.sort(by: order)
        if missing != absent { missing = absent }
        wanted = wanted.filter { absent.contains(Translation.base($0)) }
    }
    func want(_ language: String) { wanted.insert(language); let code = Translation.base(language); if !missing.contains(code) { missing.append(code) } }
    /// Someone just chose this language. macOS downloads one only after asking, so it asks right away for the one people need most: their own other language, or English. The others follow when a text needs them.
    func askForUsual(target: String?, own: [String] = Translation.ownLanguages) async {
        guard let target else { return }
        await refresh(target: target)
        if asking == nil { asking = (own.map(Translation.base) + ["en"]).first { $0 != target && missing.contains($0) } }
    }
    /// The user's own languages first, because most people want one of them.
    func suggested(_ preferred: [String] = Translation.ownLanguages) -> [String] {
        preferred.map(Translation.base).reduce(into: []) { if targets.contains($1), !$0.contains($1) { $0.append($1) } }
    }
}

extension View {
    /// macOS asks for permission to download a language in a window of its own, and it needs one of our windows for that.
    @ViewBuilder func downloadsLanguages(_ languages: Languages, target: String?) -> some View {
        if #available(macOS 26, *) { modifier(LanguageDownload(languages: languages, target: target)) } else { self }
    }
}

@available(macOS 26, *) private struct LanguageDownload: ViewModifier {
    @ObservedObject var languages: Languages
    let target: String?
    @State private var request: TranslationSession.Configuration?

    func body(content: Content) -> some View {
        content
            .onChange(of: languages.asking) { _, language in
                guard let language, let target else { request = nil; return }
                request = .init(source: .init(identifier: language), target: .init(identifier: target))
                if #available(macOS 26.4, *) { request?.preferredStrategy = UserDefaults.standard.bool(forKey: "smallTranslator") ? .lowLatency : .highFidelity }
            }
            .translationTask(request) { session in
                try? await session.prepareTranslation()  // it also ends when the person says no
                languages.asking = nil
                await languages.refresh(target: target)
            }
            .task(id: target) {
                await languages.refresh(target: target)
                // macOS goes on downloading in the background and doesn't say when it's done.
                while !languages.missing.isEmpty, (try? await Task.sleep(for: .seconds(5))) != nil { await languages.refresh(target: target) }
            }
    }
}
