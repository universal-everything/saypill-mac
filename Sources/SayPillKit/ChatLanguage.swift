import AppKit
import NaturalLanguage

/// What the current dictation comes out as. No system calls, so it can be tested.
struct Output: Equatable {
    /// Languages to step through, such as "de". Nil means "don't translate". Empty while translation is off.
    private(set) var choices: [String?] = []
    private(set) var chosen: String?
    /// The language of the chat.
    private(set) var found: String?
    private var home: String?
    private var off: Set<String> = []
    /// What to remember for the next chat in this language: true if the user switched translation off here, false if on, nil if they did nothing.
    var isSwitchedOff: Bool? { isDecided && !isSpoken && found != nil && !isAtHome ? chosen == nil : nil }
    /// The chat is in the user's own language.
    var isAtHome: Bool { isHome(found) }
    private func isHome(_ language: String?) -> Bool { language.map(Translation.base) == home && home != nil }
    /// The row of languages above the pill.
    private(set) var isOpen = false
    /// The language of a text that no voice speaks, so it can't be read without a translation.
    private(set) var needsVoice: String?
    /// The row says so instead of showing the languages.
    private(set) var offer: MissingVoice?
    /// The language a text is translated into now, whatever the row shows.
    private var reads: String?
    /// The arrow keys, Tab and Return belong to the row. But the big download offers itself, perhaps while someone presses Return to send a message, so it only takes a click.
    var takesKeys: Bool { isOpen && offer?.isLoading != true && offer?.isBig != true }
    /// The language the user picked by name, with the arrow keys or the mouse.
    private var picked: String?
    /// The user has decided, so nothing may change it any more.
    private(set) var isDecided = false
    /// The user said the language: "In Spanish, …". Counts for this dictation only.
    private(set) var isSpoken = false
    /// Switched off by hand, so nothing the user says turns it on.
    var isOffByHand: Bool { isDecided && !isSpoken && chosen == nil }
    /// The pill shows the name of the language next to the Shift key, only for a moment.
    private(set) var isNamed = false
    /// No microphone gives any sound, so the pill says so.
    var isDeaf = false
    /// Emojis that were clicked while the user talked. They wait in the pill until the text is written.
    var waiting: [String] = []
    /// The mouse is on the Shift key in the pill, so it says which language is used.
    var isOver = false
    var showsName: Bool { (isNamed || isOver) && isOn && !isOpen }
    var isOn: Bool { !choices.isEmpty }
    static let most = 4

    init() {}
    /// `recent`: used last, the newest first. `usual`: fills up the row until there are enough. `home`: the user's own language. A chat in it needs no translation. `off`: in chats in these languages, the user switched translation off.
    init(recent: [String], usual: [String], available: Set<String>, home: String? = nil, off: Set<String> = []) {
        self.off = off
        self.home = home.map(Translation.base)
        guard !available.isEmpty else { return }
        choices = [nil] + Self.unique(recent + usual).filter { available.contains(Translation.base($0)) }.prefix(Self.most - 1).map(Optional.some)
    }
    /// For a text that is read aloud. Its own language is no choice.
    init(reading now: ReadingTranslation, recent: [String], usual: [String], available: Set<String>) {
        let from = Translation.base(now.from), all = [now.to].compactMap { $0 } + (recent + usual).map(Translation.base).filter(available.contains)
        home = from
        let others = Self.unique(all).filter { Translation.base($0) != from }.prefix(Self.most - 1).map(Optional.some)
        guard !others.isEmpty else { return }
        choices = [nil] + others
        chosen = now.isOn ? now.to : nil
        needsVoice = now.canStop ? nil : from; reads = chosen
    }
    /// The next passage. In the same language, the row stays as it is, so nothing moves under the mouse.
    mutating func follow(_ new: Output) {
        guard isOn, home == new.home, needsVoice == new.needsVoice, new.chosen == nil || choices.contains(new.chosen) else {
            let over = isOver; self = new; isOver = over; return
        }
        chosen = new.chosen; reads = new.reads
    }
    /// The language of the chat could still change what comes out.
    var needsChat: Bool { found == nil && (!isDecided || chosen != nil && picked == nil) }

    mutating func find(_ language: String) {
        found = language
        // At home nothing happens by itself, and Shift offers another language, so the row stays as it is.
        guard !isHome(language) else { return }
        let others = choices.compactMap { $0 }.filter { Translation.base($0) != Translation.base(language) }
        let kept = isDecided ? others.filter { $0 == chosen } + others.filter { $0 != chosen } : others
        choices = [language, nil] + kept.prefix(Self.most - 2).map(Optional.some)
        // Switched on with Shift before the chat was recognized: the language used last was only a guess.
        if !isDecided, off.contains(Translation.base(language)) { return }  // Shift still switches it on
        if !isDecided || chosen != nil && picked == nil { chosen = language; isNamed = !isOpen } else if let now = chosen, Translation.base(now) == Translation.base(language) { chosen = language }
    }
    /// One tap on Shift: translate or not. That is the only choice people usually need, so it never leads through other languages.
    /// The language is the one they picked, or else the one of the chat, or else the one used last.
    mutating func toggle() {
        guard isOn else { return }
        let others = choices.compactMap { $0 }
        if needsVoice != nil {  // it can't just be switched off, so the row comes first, and then what is missing
            if offer != nil { offer = nil } else if isOpen { chosen = chosen == nil ? reads : nil }
            isOpen = true; isNamed = false; return
        }
        chosen = chosen == nil ? picked ?? (isAtHome ? nil : found) ?? others.first { !isHome($0) } ?? others.first : nil
        isOpen = true; isDecided = true; isSpoken = false; isNamed = false
    }
    /// To the right or to the left in the row, and around at its ends.
    mutating func move(_ step: Int) {
        guard isOn else { return }
        if offer != nil { chosen = nil; offer = nil }  // goes on from "Don't translate"
        chosen = choices[((choices.firstIndex(of: chosen) ?? 0) + step + choices.count) % choices.count]
        if let chosen { picked = chosen }
        isOpen = true; isDecided = true; isSpoken = false; isNamed = false
    }
    mutating func choose(_ language: String?) {
        guard isOn else { return }
        if !choices.contains(language) { if choices.count >= Self.most { choices.removeLast() }; choices.append(language) }
        if let language { picked = language }
        chosen = language; isOpen = false; offer = nil; isDecided = true; isSpoken = false; isNamed = true
    }
    mutating func say(_ language: String) {
        guard isOn, !isOffByHand else { return }
        choose(choices.compactMap { $0 }.first { Translation.base($0) == language } ?? language)  // Chinese has two scripts
        isSpoken = true
    }
    mutating func unsay() { chosen = isAtHome || off.contains(found.map(Translation.base) ?? "") ? nil : found; picked = nil; isDecided = false; isSpoken = false }
    mutating func toggleRow() { if isOn { if offer != nil { offer = nil } else if isOpen { close() } else { isOpen = true }; isNamed = false } }
    mutating func close() { isOpen = false; offer = nil; if needsVoice != nil, chosen == nil { chosen = reads } }
    /// Says what is missing for "Don't translate". The translation goes on.
    mutating func offer(_ voice: MissingVoice) {
        if voice.isBig { offer = voice; isOpen = true; isNamed = false; return }
        guard needsVoice != nil else { return }; offer = voice; chosen = reads; isOpen = true; isNamed = false
    }
    mutating func name(_ on: Bool) { if isOn { isNamed = on && !isOpen } }

    static func unique(_ languages: [String]) -> [String] {
        languages.reduce(into: []) { all, new in if !all.contains(where: { Translation.base($0) == Translation.base(new) }) { all.append(new) } }
    }
}

/// Finds out which language a chat is in, from a picture of its window. Menus and side bars don't count: they are in the language of the app.
enum ChatLanguage {
    /// Nil if it isn't clear. `caret`: the cursor in the window, from the top left, if the app tells where it is.
    static func find(in lines: [ScreenLine], columns: [ClosedRange<CGFloat>], size: CGSize, caret: CGPoint? = nil) -> String? {
        let widest = columns.max { $0.upperBound - $0.lowerBound < $1.upperBound - $1.lowerBound } ?? 0...size.width
        let chat = caret.flatMap { caret in columns.first { $0.contains(caret.x) } } ?? widest
        let bottom = caret.map { $0.y - 14 } ?? size.height - 50
        func sentences(_ part: (CGRect) -> Bool) -> [ScreenLine] {
            lines.filter { line in
                let letters = line.text.filter(\.isLetter).count, words = line.text.split(separator: " ").count
                return chat.contains(line.box.midX) && line.box.minY > 60 && part(line.box) && (letters >= 5 && (words > 1 || letters > 11) || letters > 1 && !Translation.isLatin(line.text))
            }
        }
        var near = sentences { $0.maxY < bottom }.sorted { $0.box.minY > $1.box.minY }
        // An answer to an email stands above the old message.
        if near.count < 2, let caret { near += sentences { $0.minY > caret.y + 14 }.sorted { $0.box.minY < $1.box.minY } }
        // "Alex, today at 9:41 PM" is in the language of the app, and often longer than the message under it.
        let messages = near.filter { !isStamp($0.text) }, onlyStamps = messages.isEmpty
        near = Array((onlyStamps ? near : messages).prefix(30))
        // "Select a chat to start messaging", in the middle of an empty window.
        if near.count == 1, abs(near[0].box.midX - (chat.lowerBound + chat.upperBound) / 2) < 30, abs(near[0].box.midY - size.height / 2) < size.height * 0.1 { return nil }
        let text = Translation.joined(near.map(\.text).joined(separator: "\n"))
        guard text.filter(\.isLetter).count >= (Translation.isLatin(text) ? onlyStamps ? 24 : 12 : 4) else { return nil }
        if let unknown = Translation.unknownToApple(text) { return unknown }
        return vote(near.map(\.text))
    }

    /// Every line has a vote, so a message in another language doesn't change the language of the chat. Newer lines count more, because people can switch. The first line is the newest.
    static func vote(_ lines: [String]) -> String? {
        var votes: [NLLanguage: Double] = [:], all = 0.0
        for (n, line) in lines.enumerated() {
            let recognizer = NLLanguageRecognizer()
            recognizer.processString(line)
            // Characters of Chinese, Japanese and Korean say more than letters.
            let size = Double(min(line.filter(\.isLetter).count * (Translation.isLatin(line) ? 1 : 2), 25))  // a long message is still one message
            let weight = size * (1 - 0.7 * Double(n) / Double(lines.count))
            all += weight
            for (language, sure) in recognizer.languageHypotheses(withMaximum: 4) { votes[language, default: 0] += sure * weight }
        }
        guard let most = votes.max(by: { $0.value < $1.value }), most.value > all * 0.5 else { return nil }
        return most.key.rawValue
    }

    /// A name and a time. In many apps the time stands next to the message instead, but then there are more words, or no other lines at all.
    static func isStamp(_ line: String) -> Bool {
        guard Translation.isLatin(line), let time = line.range(of: "\\b\\d{1,2}[:.]\\d{2}\\b", options: .regularExpression) else { return false }
        return line.split(separator: " ").count <= 7 && !line[..<time.lowerBound].contains { ".!?".contains($0) }
    }

    /// Lines or changes of colour that run down the window split it into columns.
    static func columns(of picture: CGImage, size: CGSize) -> [ClosedRange<CGFloat>] {
        let w = Int(size.width), h = Int(size.height), all = [0...size.width]
        guard w > 200, h > 240, let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return all }
        context.interpolationQuality = .medium
        context.draw(picture, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let data = context.data?.assumingMemoryBound(to: UInt8.self) else { return all }
        let rows = Array(stride(from: 80, to: h - 80, by: 2))
        var edges = [0]
        for x in 3..<w - 3 {
            let changes = rows.count { y in
                let left = Int(data[y * w + x - 2]), here = Int(data[y * w + x]), right = Int(data[y * w + x + 2])
                return abs(left - right) >= 3 || abs(left - here) >= 3 && abs(right - here) >= 3
            }
            guard changes * 4 > rows.count * 3 else { continue }
            if x - edges.last! > 8 { edges.append(x) } else if edges.count > 1 { edges[edges.count - 1] = x }
        }
        edges.append(w)
        return zip(edges, edges.dropFirst()).map { CGFloat($0)...CGFloat($1) }
    }

    /// Places where a translation would only be in the way: code and your own documents.
    static func isChat(bundleID: String) -> Bool {
        let id = bundleID.lowercased()
        guard Place.classify(bundleID: bundleID, role: nil, windowTitle: nil) != .plain else { return false }
        return !["com.apple.notes", "com.apple.textedit", "com.apple.iwork", "com.apple.finder", "com.apple.systempreferences", "com.apple.freeform", "com.microsoft.word", "com.microsoft.excel", "com.microsoft.powerpoint", "com.microsoft.onenote", "md.obsidian", "notion.id", "net.shinyfrog.bear", "com.lukilabs.lukiapp"]
            .contains(where: id.hasPrefix)
    }

    /// The language of the dictation itself. Only if a short text could be several languages, the user's own ones are more likely. English is always possible.
    static func spoken(_ text: String, chosen: SpokenLanguage, own: [String] = Translation.ownLanguages) -> String? {
        if chosen != .auto { return chosen.rawValue }
        if let unknown = Translation.unknownToApple(text) { return unknown }
        func look(_ hints: [NLLanguage: Double]) -> (NLLanguage, Double)? {
            let recognizer = NLLanguageRecognizer()
            recognizer.languageHints = hints
            recognizer.processString(text)
            return recognizer.languageHypotheses(withMaximum: 1).first.map { ($0.key, $0.value) }
        }
        if let (found, sure) = look([:]), sure > 0.8 { return found.rawValue }
        let hints = (own + ["en"]).map { (NLLanguage($0.hasPrefix("zh") ? String($0.prefix(7)) : Translation.base($0)), 0.5) }
        return look(Dictionary(hints, uniquingKeysWith: { a, _ in a }))?.0.rawValue
    }

    /// Whether a text may already be in the language it should come out in. Then it must stay exactly as it is, because translating it again would change the user's words.
    /// Apple often takes a short text for another language, so a small chance is enough. Leaving a foreign word alone does less harm than changing the user's own words.
    /// Hints are strong: with only English as a hint, Apple takes even a long German text for English. So a longer text is what it looks like, and the language it looks like is a hint too.
    static func isAlready(_ text: String, in target: String, own: [String] = Translation.ownLanguages) -> Bool {
        let target = Translation.base(target)
        if let unknown = Translation.unknownToApple(text) { return unknown == target }
        func look(_ hints: [String]) -> [NLLanguage: Double] {
            let recognizer = NLLanguageRecognizer()
            recognizer.languageHints = Dictionary(hints.map { (NLLanguage($0 == "zh" ? "zh-Hans" : $0), 0.5) }, uniquingKeysWith: { a, _ in a })
            recognizer.processString(text)
            return recognizer.languageHypotheses(withMaximum: 12)
        }
        func share(_ all: [NLLanguage: Double]) -> Double { all.reduce(0) { $0 + (Translation.base($1.key.rawValue) == target ? $1.value : 0) } }
        let plain = look([]), letters = text.filter(\.isLetter).count
        if share(plain) >= 0.05 { return true }
        guard let (likely, sure) = plain.max(by: { $0.value < $1.value }) else { return true }
        if letters >= 20, sure > 0.9 { return false }
        let isPhrase = letters >= 12 && text.split(whereSeparator: \.isWhitespace).count >= 3
        return share(look(own.map(Translation.base) + ["en", target] + (isPhrase ? [likely.rawValue] : []))) >= 0.15
    }

    /// The text in pieces, and which of them need a translation. Together they are the whole text. Short sentences go with the one before.
    static func pieces(_ text: String, into target: String, own: [String] = Translation.ownLanguages) -> [(text: String, isForeign: Bool)] {
        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.string = text
        var ends = tokenizer.tokens(for: text.startIndex..<text.endIndex).map(\.upperBound)
        if ends.isEmpty { ends = [text.endIndex] } else { ends[ends.count - 1] = text.endIndex }
        let sentences = zip([text.startIndex] + ends, ends).map { String(text[$0..<$1]) }
        let clear = sentences.map { sentence -> Bool? in
            let letters = sentence.filter(\.isLetter).count
            return letters >= (Translation.isLatin(sentence) ? 20 : 8) ? !isAlready(sentence, in: target, own: own) : nil
        }
        var foreign = clear.compactMap { $0 }.first ?? !isAlready(text, in: target, own: own)
        return zip(sentences, clear).reduce(into: []) { all, next in
            foreign = next.1 ?? foreign
            if all.last?.isForeign == foreign { all[all.count - 1].text += next.0 } else { all.append((next.0, foreign)) }
        }
    }

    /// Paragraphs and line breaks stay where they are, and so do sentences that are in the right language already.
    static func translate(_ text: String, from: String, to: String, with translator: any Translator, own: [String] = Translation.ownLanguages, all: Bool = false) async throws -> String {
        var lines: [String] = []
        for line in text.components(separatedBy: "\n") {
            let (mark, line) = SpokenLists.split(line)  // "1. " and "• " stay
            var new = mark
            for piece in pieces(line, into: to, own: own) {
                guard all || piece.isForeign, piece.text.contains(where: \.isLetter) else { new += piece.text; continue }
                new += try await translator.translate(FullNumbers.write(piece.text, from: from), from: from, to: to).trimmingCharacters(in: .whitespacesAndNewlines) + piece.text.reversed().prefix(while: \.isWhitespace)
            }
            lines.append(new)
        }
        return lines.joined(separator: "\n")
    }
}

/// The window the user is writing in. Its picture is only in memory, and only until the text in it was recognized.
@MainActor struct ChatWindow {
    let id: CGWindowID, frame: CGRect

    /// The one in front, of the app in front.
    init?(of app: NSRunningApplication? = NSWorkspace.shared.frontmostApplication, windows: [[String: Any]]? = nil) {
        guard let app, app.processIdentifier != getpid() else { return nil }
        let all = windows ?? CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        for window in all where window[kCGWindowOwnerPID as String] as? pid_t == app.processIdentifier && window[kCGWindowLayer as String] as? Int == 0 {
            guard let bounds = window[kCGWindowBounds as String] as? NSDictionary, let frame = CGRect(dictionaryRepresentation: bounds), frame.width > 300, frame.height > 240,
                  let id = window[kCGWindowNumber as String] as? CGWindowID else { continue }
            guard ChatLanguage.isChat(bundleID: app.bundleIdentifier ?? "") else { return nil }
            self.id = id; self.frame = frame
            return
        }
        return nil
    }

    /// `caret` on the screen, from the top left.
    func language(caret: CGPoint?) async -> String? {
        guard let (picture, size) = try? await WindowCamera(id).capture(sharp: true) else { return nil }
        let inside = caret.flatMap { frame.contains($0) ? CGPoint(x: $0.x - frame.minX, y: $0.y - frame.minY) : nil }
        async let lines = WindowText.lines(in: picture, size: size)
        let columns = await Task.detached(priority: .userInitiated) { ChatLanguage.columns(of: picture, size: size) }.value
        guard let lines = try? await lines, !Task.isCancelled else { return nil }
        return ChatLanguage.find(in: lines, columns: columns, size: size, caret: inside)
    }
}

/// From the language that was spoken into the one it should come out in.
struct LanguagePair: Equatable {
    let from: String, to: String
    /// The one to name when something is missing: rarely the user's own.
    func unknown(_ own: [String] = Translation.ownLanguages) -> String {
        let own = own.map(Translation.base)
        return own.contains(Translation.base(to)) && !own.contains(Translation.base(from)) ? from : to
    }
}
