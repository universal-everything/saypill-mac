import Foundation

/// What someone's languages need. People only say which languages they speak and want to translate into, and never have to know that there are models.
enum LanguagePlan {
    /// The speech models for these languages: the one in use if it knows them all, or the first that does, or both together. The first one is for the language that was named first.
    /// For some languages, a small one is better or the only one. `off`: small ones the person doesn't want.
    static func speech(for spoken: [SpokenLanguage], now: SpeechModel? = nil, off: Set<String> = []) -> [SpeechModel] {
        let small = SmallModels.packs(for: spoken, off: off), rest = spoken.filter { one in !small.contains { $0.languages.contains(one) } }
        guard !small.isEmpty else { return big(for: spoken, now: now) }
        if rest.isEmpty { return small }
        return small.contains { $0.languages.contains(spoken[0]) } ? small + big(for: rest, now: now) : big(for: rest, now: now) + small
    }
    /// The one of these that is chosen in the settings. The others come along where they are needed.
    static func main(_ models: [SpeechModel]) -> SpeechModel { let big = models.filter { !$0.isSmall }; return big.count > 1 ? big[0] : big.first ?? models[0] }
    private static func big(for spoken: [SpokenLanguage], now: SpeechModel?) -> [SpeechModel] {
        let all = SpeechModel.all
        func knows(_ model: SpeechModel) -> Bool { spoken.allSatisfy(model.languages.contains) }
        if let now, knows(now) { return [now] }
        if let one = all.first(where: knows) { return [one] }
        let first = all.first { $0.languages.contains(spoken[0]) } ?? all[0]
        return [first] + all.filter { $0.id != first.id }
    }
    /// The more natural voices for these languages, such as "en".
    static func naturalVoices(for languages: [String]) -> [KokoroPack] {
        KokoroPack.isPossible ? KokoroPack.allCases.filter { !Set($0.languages).isDisjoint(with: languages.map(Translation.base)) } : []
    }
    /// The languages of this Mac that can be dictated. Shown until the person has chosen their own.
    static func spoken(own: [String] = Translation.ownLanguages) -> [SpokenLanguage] {
        own.compactMap { let base = Translation.base($0); return SpokenLanguage(rawValue: ["no", "nn"].contains(base) ? "nb" : base) }.reduce(into: []) { if $1 != .auto, !$0.contains($1) { $0.append($1) } }
    }
    /// Enough space for a download, and for the Mac to go on working. Nil if there is, or else how many bytes are missing.
    static func missingSpace(for megabytes: Int, already: Int64 = 0, free: Int64? = (try? AppFolder.url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?.volumeAvailableCapacityForImportantUsage) -> Int64? {
        guard let free, free > 0 else { return nil }
        let needed = max(0, Int64(megabytes) * 1_000_000 - already) + 3_000_000_000
        return free < needed ? needed - free : nil
    }
}

/// How long a download still takes, from how fast it was until now.
struct DownloadPace {
    private let began = Date()
    private var first: (at: Date, done: Double)?
    private(set) var left: Double?
    mutating func note(_ done: Double, at now: Date = Date()) {
        guard let first else { if done > 0 { first = (now, done) }; return }
        let seconds = now.timeIntervalSince(first.at), part = done - first.done
        left = seconds > 4 && part > 0.002 ? (1 - done) * seconds / part : nil
    }
    /// "about 5 min", or nil as long as nobody can know.
    static func text(_ seconds: Double?, locale: Locale = Locale(identifier: Bundle.main.preferredLocalizations.first ?? "en")) -> String? {
        seconds.map { Measurement(value: max(1, ($0 / 60).rounded(.up)), unit: UnitDuration.minutes).formatted(.measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(0))).locale(locale)) }
    }
}
