import AppKit
import InputLink
import NaturalLanguage

/// Fits dictated text into the place where it goes. Speech models write every dictation like a sentence of its own: "Tomorrow."
/// In the middle of a sentence, that has to be "tomorrow", but "Monday", and in German "Termin".
/// The iPhone keyboard has the same rules, so changes belong in both.
enum Fit {
    /// What is known about a dictation besides its text. `language`: nil if the text around the cursor has to tell.
    struct Rule: Equatable { var names: [String] = [], language: String? }
    static func apply(_ text: String, _ rule: Rule, into around: Around?) -> String {
        guard let around else { return text }
        return apply(text, before: around.before, after: around.after, selected: around.selected, names: rule.names, language: rule.language)
    }
    /// `selected`: what is replaced. `names`: the user's own words, always written as they are.
    static func apply(_ text: String, before: String?, after: String?, selected: String? = nil, names: [String] = [], language: String? = nil, words: Words = .system) -> String {
        let before = before ?? "", after = after ?? "", selected = selected ?? "", goesOn = isInsideSentence(before)
        var text = withoutStop(text, names: names)
        // A list starts in a line of its own: "We need: |"
        if SpokenLists.begins(text) { return (before.last { $0.isNewline || !$0.isWhitespace }.map { !$0.isNewline } ?? false ? "\n" : "") + text }
        // A single word gets its full stop only if it replaces one: "[today.]"
        if selected.last == ".", after.first != ".", !needsStop(selected), isOneWord(text), text.last!.isLetter || text.last!.isNumber { text += "." }
        if hasSuperfluousStop(text, goesOn: goesOn, after: after, selected: selected) { text = String(text.dropLast()) }
        guard goesOn, let word = firstWord(of: text), !names.contains(where: { $0 == word || $0.hasPrefix(word + " ") }) else { return text }
        let line = String(before.suffix(160).split(whereSeparator: { ".!?…।\n".contains($0) }).last ?? ""), rest = String(text.dropFirst(word.count) + (text.last?.isWhitespace == false && after.first?.isLetter == true ? " " : "") + after.prefix(80).prefix { !".!?…।\n".contains($0) })
        let language = Translation.base(language ?? ChatLanguage.spoken(line + " " + word + rest, chosen: .auto) ?? "en"), small = lowered(word, language)
        return keepsCapital(word, small: small, line: line, rest: rest, selected: selected, language: language, words: words) ? text : small + text.dropFirst(word.count)
    }

    /// "OK", not "OK.". Speech models end everything they hear like a sentence. "Really?" and "Stop!" say something else without their mark, so they keep it.
    static func withoutStop(_ text: String, names: [String] = []) -> String {
        guard let stop = text.last, ".。．।".contains(stop), isOneWord(text), !needsStop(text), !names.contains(text) else { return text }
        return String(text.dropLast())
    }
    private static func isOneWord(_ text: String) -> Bool {
        guard text.contains(where: { $0.isLetter || $0.isNumber }), !text.contains(where: \.isWhitespace) else { return false }
        // No spaces between words: 明日行きます。
        guard text.unicodeScalars.contains(where: { 0x2E80...0x9FFF ~= $0.value || 0x0E00...0x0E7F ~= $0.value }) else { return !text.dropLast().contains { "!?…。！？".contains($0) } }
        var words = 0; text.enumerateSubstrings(in: text.startIndex..., options: [.byWords, .substringNotRequired]) { _, _, _, _ in words += 1 }
        return words == 1
    }

    /// The text before the cursor stops in the middle of a sentence. At the start of a line, after a full stop or a colon, a capital letter is right.
    static func isInsideSentence(_ before: String) -> Bool {
        guard let line = before.split(separator: "\n", omittingEmptySubsequences: false).last, let last = line.last(where: { !$0.isWhitespace }), line.contains(where: \.isLetter) || last.isNumber else { return false }
        return last.isLetter || last.isNumber || ",;،؛–—-&/+%€$£°)]’'".contains(last)
    }
    /// "the Meeting. on Thursday". A question or exclamation mark at the end of a sentence was meant, unless there is one already.
    static func hasSuperfluousStop(_ text: String, goesOn: Bool, after: String, selected: String) -> Bool {
        guard let stop = text.last, ".।!?؟".contains(stop), text.count > 1 else { return false }
        let next = after.prefix { !$0.isNewline }.first { !$0.isWhitespace }
        if let next, ".।!?…؟".contains(next) { return !needsStop(text) }
        guard !needsStop(text) else { return false }
        if let next, next.isLowercase || ",;:،؛".contains(next) { return true }
        guard ".।".contains(stop) else { return false }
        // What is replaced had no full stop, so the new text gets none either.
        let isOne = !text.dropLast().contains { ".।!?؟\n".contains($0) }
        guard let old = selected.last(where: { !$0.isWhitespace }), !".।!?…؟".contains(old), isOne else { return false }
        return next != nil || goesOn
    }
    /// "Well...", "p.m." and "etc." keep theirs, but not "SayPill.com."
    static func needsStop(_ text: String) -> Bool {
        let word = text.split(whereSeparator: \.isWhitespace).last.map { $0.dropLast() } ?? ""
        return word.isEmpty || word.hasSuffix(".") || word.contains(".") && word.split(separator: ".").allSatisfy { $0.count <= 2 } || ["etc", "usw", "bzw", "ca", "inkl", "evtl", "dr", "mr", "mrs", "inc", "nr"].contains(word.lowercased())
    }
    /// Nil unless the text starts with a word that has a capital letter only at the beginning. "USA", "iPhone" and "McDonald" stay.
    private static func firstWord(of text: String) -> String? {
        let word = text.prefix { $0.isLetter || "'’".contains($0) }
        guard let first = word.first, first.isUppercase else { return nil }
        let rest = word.drop { $0 != "'" && $0 != "’" }, stem = word.dropLast(rest.count)
        guard stem.dropFirst().allSatisfy({ !$0.isUppercase }) || stem.hasPrefix("IJ"), text.dropFirst(word.count).first.map({ !$0.isNumber && ($0 != "." || word.count > 1 || text.count == 2) }) ?? true else { return nil }
        return String(word)
    }
    private static func lowered(_ word: String, _ language: String) -> String {
        if language == "tr" { return word.prefix(1).lowercased(with: Locale(identifier: "tr")) + word.dropFirst() }  // İ and i, I and ı
        let n = word.hasPrefix("IJ") ? 2 : 1
        return word.prefix(n).lowercased() + word.dropFirst(n)
    }

    private static func keepsCapital(_ word: String, small: String, line: String, rest: String, selected: String, language: String, words: Words) -> Bool {
        if language == "en", word.split(whereSeparator: { "'’".contains($0) }).first == "I" { return true }  // I, I'm, I'll
        if words.names(language).contains(word) { return !(language == "en" && ["May", "March"].contains(word) && words.kind(line + small + rest, line.count, language) == .verb) }
        if words.knows(small, language) == false { return true }
        // One word for another: the same place in the sentence.
        let old = selected.trimmingCharacters(in: .whitespacesAndNewlines), slot: Bool? = old.contains(where: \.isWhitespace) || old.first?.isLetter != true ? nil : old.first!.isUppercase
        // Outside English, Apple takes many ordinary words for names. So there, only a name is replaced by a name: "paris" also means bets.
        guard language == "de" else {
            guard slot == true || slot == nil && language == "en" else { return false }
            return words.isName(line + word + rest, line.count, language) || slot == true && !words.names(language).contains(old) && [.noun, .none].contains(words.kind(line + word + rest, line.count, language))  // none: Apple's word types for this language aren't there
        }
        switch (words.kind(line + word + rest, line.count, language), words.kind(line + small + rest, line.count, language)) {
        case (.noun, .noun): return true
        case (.noun, .verb): return slot ?? isArticle(line)
        case (.noun, .adjective): return slot ?? (rest.first { !$0.isWhitespace }?.isUppercase != true)  // "das blaue Haus"
        case (.noun, .none): return slot ?? true
        case (.none, _): return slot ?? !smallGerman.contains(small)
        default: return false
        }
    }
    /// "Das Essen", "beim Laufen". Not "das", which is also "that": "das geht".
    private static func isArticle(_ line: String) -> Bool {
        line.split(whereSeparator: { !$0.isLetter }).last.map { ["dem", "des", "beim", "zum", "zur", "vom", "im", "am", "ins", "ans", "ein", "einen", "einem", "eines", "kein", "keinen", "keinem", "mein", "meinen", "dein", "deinen", "sein", "seinen", "unser", "unseren", "euer", "euren", "ihr", "ihren"].contains($0.lowercased()) } ?? false
    }
    /// For Macs where Apple's German word types aren't there yet.
    private static let smallGerman: Set<String> = ["ich", "du", "er", "sie", "es", "wir", "ihr", "man", "der", "die", "das", "den", "dem", "ein", "eine", "einen", "und", "oder", "aber", "weil", "dass", "wenn", "ob", "nicht", "auch", "noch", "schon", "sehr", "heute", "morgen", "gestern", "bald", "später", "dann", "danach", "hier", "dort", "mit", "von", "für", "auf", "in", "im", "am", "an", "bei", "beim", "zu", "zum", "zur", "nach", "vor", "aus", "um", "über", "unter", "ohne", "ist", "sind", "war", "hat", "haben", "habe", "kann", "können", "muss", "will", "möchte", "bitte", "danke", "ja", "nein", "vielleicht", "leider", "gerne", "mein", "dein", "sein", "unser", "wie", "was", "wer", "wo", "wann", "warum", "so", "nur", "wieder", "gut", "schnell", "gegen", "bis", "ab"]

    enum Kind: Sendable { case noun, verb, adjective, other, none }
    /// On a new Mac, the Turkish dictionary can be in the list before it's there. While it loads, it knows some words and not others.
    static func isTurkishHere(_ isRight: (String) -> Bool) -> Bool { ["bir", "ve", "iyi", "için", "çok", "değil", "ışık", "güzel"].allSatisfy(isRight) }
    /// What Apple's dictionaries know. Replaced in tests.
    struct Words: Sendable {
        /// Nil without a dictionary for the language.
        var knows: @Sendable (_ word: String, _ language: String) -> Bool?
        /// The word at this place in the sentence.
        var kind: @Sendable (_ sentence: String, _ offset: Int, _ language: String) -> Kind
        var isName: @Sendable (_ sentence: String, _ offset: Int, _ language: String) -> Bool
        /// Weekdays, months, languages and countries, as the language writes them: "Monday", but "lundi".
        var names: @Sendable (_ language: String) -> Set<String>

        static let system = Words(knows: { word, language in
            let all = NSSpellChecker.shared.availableLanguages
            guard let id = all.first(where: { $0 == language }) ?? all.first(where: { $0.hasPrefix(language + "_") }) else { return nil }
            func isRight(_ word: String) -> Bool { NSSpellChecker.shared.checkSpelling(of: word, startingAt: 0, language: id, wrap: false, inSpellDocumentWithTag: 0, wordCount: nil).location == NSNotFound }
            return language == "tr" && !isTurkishHere(isRight) ? nil : isRight(word)
        }, kind: { sentence, offset, language in
            switch tag(sentence, offset, .lexicalClass, language) { case .noun?: .noun; case .verb?: .verb; case .adjective?: .adjective; case nil, .otherWord?: .none; default: .other }
        }, isName: { sentence, offset, language in
            tag(sentence, offset, .nameType, language).map { [.personalName, .placeName, .organizationName].contains($0) } ?? false
        }, names: { language in
            let locale = Locale(identifier: language), dates = DateFormatter(); dates.locale = locale
            let days = (dates.weekdaySymbols ?? []) + (dates.monthSymbols ?? []) + (dates.standaloneMonthSymbols ?? [])
            let tongues = ["en", "de", "fr", "es", "it", "pt", "nl", "pl", "el", "ar", "ja", "zh", "ko", "vi", "ru", "uk", "tr", "sv", "da", "no", "fi", "cs", "hu", "ro", "hr", "bg", "he", "hi", "la"].compactMap { locale.localizedString(forLanguageCode: $0) }
            let countries = ["DE", "AT", "CH", "FR", "IT", "ES", "PT", "GB", "US", "NL", "BE", "PL", "GR", "TR", "RU", "UA", "CN", "JP", "KR", "IN", "BR", "MX", "CA", "AU", "SE", "NO", "DK", "FI", "IE", "CZ", "HU", "RO", "HR", "BG", "EG", "MA", "TH", "VN", "ID", "AR"].compactMap { locale.localizedString(forRegionCode: $0) }
            return Set((days + tongues + countries).filter { $0.first?.isUppercase == true })
        })
        private static func tag(_ sentence: String, _ offset: Int, _ scheme: NLTagScheme, _ language: String) -> NLTag? {
            guard offset < sentence.count else { return nil }
            let tagger = NLTagger(tagSchemes: [scheme]); tagger.string = sentence
            tagger.setLanguage(NLLanguage(rawValue: language), range: sentence.startIndex..<sentence.endIndex)
            return tagger.tag(at: sentence.index(sentence.startIndex, offsetBy: offset), unit: .word, scheme: scheme).0
        }
    }
}
