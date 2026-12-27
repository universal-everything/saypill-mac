import AppKit
import os

public enum ReadingState: Equatable, Sendable { case stopped, preparing, reading, paused, waitingForScroll }

/// Reads the text under the mouse aloud and goes on down the page until someone stops it.
@MainActor final class ReadAloud {
    var onChange: (ReadingState) -> Void = { _ in }
    var onProblem: (String) -> Void = { _ in }
    /// Screen Recording was turned off.
    var onNotAllowed: () -> Void = {}
    /// This language has to be downloaded before SayPill can translate it.
    var onMissing: (String) -> Void = { _ in }
    /// Whether the passage that can be heard now is translated. Nil at the end, and if this Mac can't translate.
    var onTranslation: (ReadingTranslation?) -> Void = { _ in }
    private(set) var shown: ReadingTranslation? { didSet { if shown != oldValue { onTranslation(shown) } } }
    /// For tests. `onPiece` gets the original text, `onSpoken` what the voice says.
    var onSpoken: (String, String) -> Void = { _, _ in }
    var onPiece: (ReadingPath.Piece) -> Void = { _ in }
    private(set) var state = ReadingState.stopped { didSet { if state != oldValue { onChange(state) } } }

    let host: VoiceHost
    let player = VoicePlayer()
    /// Shows on the page what is being read.
    let line = ReadingLine()
    private let play: @MainActor ([Float], Double) async throws -> Void
    private var task: Task<Void, Never>?
    /// Never logs what was read.
    private let log = Logger(subsystem: "io.universaleverything.saypill", category: "reading")

    /// `play` can be replaced in tests.
    init(host: VoiceHost = VoiceHost(), play: (@MainActor ([Float], Double) async throws -> Void)? = nil) {
        self.host = host
        let player = player
        line.time = { player.time }
        self.play = play ?? { try await player.play($0, speed: $1) }
    }

    func stop() { translatorUse.release(holding, for: "reading"); holding = nil; line.stop(); hand.stop(); task?.cancel(); task = nil; sounding?.cancel(); following?.cancel(); shown = nil; ahead?.cancel(); ahead = nil; paused = false; state = .stopped }
    /// Since the first passage that had to be translated.
    private var holding: (any Translator)?
    private let translatorUse = TranslatorUse()
    /// While it is paused, the page doesn't move either.
    private var paused = false
    func togglePause() {
        if state == .reading { paused = true; player.pause(); state = .paused } else if state == .paused { paused = false; player.resume(); state = .reading }
    }

    /// Goes on in another language, or in the original, from the beginning of the passage that is being read.
    func change(target: String?, originals: Set<String>) {
        guard let now = shown, state == .reading || state == .paused, target != translation?.target || originals != self.originals else { return }
        let from = Translation.base(now.from), to = target.flatMap { Translation.base($0) == from ? nil : $0 }
        if target != translation?.target { translation?.target = target; states = [:] }
        self.originals = originals
        shown = ReadingTranslation(from: now.from, to: to, isOn: to != nil && !(now.canStop && originals.contains(from)), canStop: now.canStop); switched = true
        log.info("reading in \(to ?? "the original", privacy: .public), on: \(self.shown?.isOn == true)")
        sounding?.cancel()
    }
    /// Languages that the person wants to hear as they are.
    private var originals: Set<String> = [], switched = false
    /// The passage that is being said, and the one that gets ready meanwhile.
    private var sounding: Task<Void, any Error>?, following: Task<[Float]?, any Error>?
    private var nextPiece: ReadingPath.Piece?, nextTranslation: ReadingTranslation?

    func start(_ source: any TextSource, at point: CGPoint, voice: Voice, speed: Double, words: ReadingWords = ReadingWords(), translation: Translation? = nil, originals: Set<String> = []) {
        stop()
        state = .preparing
        line.start(source); hand.start { [line] in line.panel?.frame }; person = nil; handSeen = .distantPast; settled = 0; isGuess = false; trouble = nil
        self.words = words; self.translation = translation; self.originals = originals; switched = false; nextPiece = nil
        task = Task {
            var problem: String?, missing: String?, refused = false
            do { try await read(source, at: point, voice: voice, speed: speed) } catch is CancellationError { return } catch let error as Translation.Missing { missing = error.language } catch is Permissions.ScreenNotAllowed { refused = true; log.error("reading failed: Screen Recording is off") } catch { problem = error.localizedDescription; log.error("reading failed: \(error.localizedDescription)") }
            guard !Task.isCancelled else { return }
            stop()
            if let problem { onProblem(problem) }
            if refused { onNotAllowed() }
            if let missing { onMissing(missing) }
        }
    }
    /// Says one sentence. Without `natural` it's always the default voice, also in a language that has its own.
    func sample(_ text: String, language: String, voice: Voice, speed: Double, natural: Bool) {
        stop()
        state = .preparing
        task = Task {
            let sound = try? await host.speak(text, language: language, voice: voice, natural: natural)
            guard !Task.isCancelled else { return }
            if let sound { state = .reading; try? await play(sound, speed) }
            if !Task.isCancelled { task = nil; state = .stopped }
        }
    }
    /// For tests.
    func finished() async { await task?.value }

    private func read(_ source: any TextSource, at point: CGPoint, voice: Voice, speed: Double) async throws {
        let started = Date()
        async let ready = host.prepare()
        let (lines, height) = try await line.look(source)
        guard var path = ReadingPath(lines, at: point, isWord: Self.isWord) else { throw ModelDownloader.Failure(errorDescription: String(localized: "There’s no text here")) }
        _ = try await ready
        waiting = path.take(height: height, final: false).map { placed($0, path.scrolled) }; ended = false; waits = false; language = nil; ahead = nil; states = [:]
        reading = waiting.first?.top; prepared = reading
        self.path = path

        var sound = try await next(source, voice)
        log.info("first sound after \(Int(Date().timeIntervalSince(started) * 1000)) ms")
        while let now = sound {
            while paused { try await Task.sleep(for: .milliseconds(50)) }  // paused between two passages
            state = .reading
            guard let piece = nextPiece else { return }
            nextPiece = nil
            if switched {  // between two passages
                switched = false; waiting.insert(piece, at: 0)
                sound = try await next(source, voice)
                continue
            }
            reading = prepared; shown = nextTranslation
            line.read(spots, seconds: Double(now.count) / VoiceHost.sampleRate - pause, pause: pause)
            // The next passage gets ready while this one is playing.
            let following = Task { try await next(source, voice) }, sounding = Task { try await play(now, speed) }
            self.following = following; self.sounding = sounding
            do { try await sounding.value } catch { if !switched || Task.isCancelled { following.cancel(); throw error } }
            try Task.checkCancellation()
            guard switched else { reading = nil; sound = try await following.value; continue }
            // The same passage again, in the other language.
            following.cancel(); _ = try? await following.value
            try Task.checkCancellation()
            switched = false
            waiting.insert(contentsOf: [piece, nextPiece].compactMap { $0 }, at: 0); nextPiece = nil
            line.again()
            sound = try await next(source, voice)
        }
    }

    // What the current reading knows. Only `read` and what it calls use this.
    private var path: ReadingPath!
    private var words = ReadingWords()
    private var waiting: [ReadingPath.Piece] = []
    /// `waits`: SayPill can't scroll here, so the person does.
    private var ended = false, waits = false, language: String?
    /// Where the passage begins that can be heard now, and the one that comes after it. Nil in a pause.
    private var reading: CGFloat?, prepared: CGFloat?
    /// Is a passage being said right now, not the pause after it?
    var hears: Bool { reading != nil }
    private var spots: [Spot] = [], pause = 0.3
    /// There is nothing left to say after this passage.
    private var needsMore = false
    private func placed(_ piece: ReadingPath.Piece, _ scrolled: CGFloat) -> ReadingPath.Piece { var new = piece; new.spots = line.placed(piece.spots, scrolled: scrolled); return new }
    private func take(height: CGFloat, final: Bool, visible: Bool = false) -> [ReadingPath.Piece] { path.take(height: height, final: final, visible: visible).map { placed($0, path.scrolled) } }
    private var translation: Translation?, states: [String: LanguageState] = [:]

    private func next(_ source: any TextSource, _ voice: Voice) async throws -> [Float]? {
        // Always knows where the word is, and looks further down the page in time, so that nobody has to wait.
        if !waits { lookAhead(source) }
        needsMore = waiting.isEmpty
        while waiting.isEmpty, !ended {
            lookAhead(source)
            try await Task.sleep(for: .milliseconds(20))
            if let trouble { throw trouble }
        }
        needsMore = false
        guard !waiting.isEmpty else { return nil }
        var piece = waiting.removeFirst()
        // In Japanese or Korean, a dozen letters are a whole sentence. Alone, the first one is translated and heard sooner.
        let soon = translation != nil && language == nil && piece.text.count > 11 && !Translation.isLatin(piece.text)
        while !soon, let next = waiting.first, let both = Self.together(piece, next) { piece = both; waiting.removeFirst() }
        nextPiece = piece
        piece.text = words.corrected(piece.text, judge: WordList.spelling(for: piece.text))
        prepared = piece.top; spots = piece.spots; pause = piece.endsParagraph ? 0.7 : 0.3
        onPiece(piece)
        let (text, spoken) = try await said(piece.text)
        onSpoken(text, spoken)
        let sound = try await host.speak(words.spoken(text), language: spoken, voice: voice)
        try Task.checkCancellation()
        return sound + VoiceHost.silence(pause)
    }

    /// What the voice says for a passage, and in which language. Only this is translated: where the text goes on is always decided by the original on the screen.
    private func said(_ text: String) async throws -> (text: String, language: String) {
        nextTranslation = nil
        let cannotSpeak = ModelDownloader.Failure(errorDescription: String(localized: "The voices don’t speak this language"))
        guard let translation, let target = translation.target else {
            guard let known = Voice.language(of: text, after: language) else { throw cannotSpeak }
            language = known
            if translation != nil { nextTranslation = ReadingTranslation(from: known, to: nil, isOn: false, canStop: true) }
            return (text, known)
        }
        let found = Translation.language(of: text, after: language, before: waiting.map(\.text).joined(separator: " "))
        language = found
        var state = LanguageState.impossible
        if Translation.base(found) != target {
            if let known = states[found] { state = known } else { state = await translation.translator.state(from: found, to: target); states[found] = state }
            try Task.checkCancellation()
        }
        let canStop = Voice.speaks(Translation.base(found))
        let original = ReadingTranslation(from: found, to: Translation.base(found) == target ? nil : target, isOn: false, canStop: canStop)
        if canStop, originals.contains(Translation.base(found)) {
            nextTranslation = original
            return (text, Translation.base(found))
        }
        let plan = ReadingPlan.make(found: found, target: target, state: state, declined: translation.declined.contains(found))
        switch plan {
        case .original(let code): nextTranslation = original; return (text, code)
        case .cannotSpeak: throw cannotSpeak
        case .missing(let language): throw Translation.Missing(language: language)
        case .translate(let from):
            if holding == nil { holding = translation.translator; translatorUse.hold(holding, for: "reading") }
            do {
                let new = try await translation.translator.translate(Translation.joined(text), from: from, to: target)
                try Task.checkCancellation()
                if new.contains(where: { $0.isLetter || $0.isNumber }) { nextTranslation = ReadingTranslation(from: found, to: target, canStop: canStop); return (new, target) }
            } catch {
                try Task.checkCancellation()
                log.error("translation failed: \((error as NSError).domain, privacy: .public) \((error as NSError).code)")  // the original is better than silence
            }
            guard case .original(let code) = ReadingPlan.make(found: found, target: target, state: .impossible) else { throw ModelDownloader.Failure(errorDescription: String(localized: "This text couldn’t be translated")) }
            nextTranslation = original
            return (text, code)
        }
    }

    /// Very short sentences sound cut off on their own, so they are spoken together with their neighbor, like a person would.
    nonisolated static func together(_ a: ReadingPath.Piece, _ b: ReadingPath.Piece) -> ReadingPath.Piece? {
        let short = min(a.text.count, b.text.count), all = a.text.count + b.text.count
        guard !a.endsParagraph, short < 25 ? all < 200 : short < 45 && all < 105 else { return nil }
        return ReadingPath.Piece(text: a.text + " " + b.text, endsParagraph: b.endsParagraph, top: a.top, spots: a.spots + b.spots)
    }

    private var ahead: Task<Void, Never>?, trouble: (any Error)?
    /// Where the page was when SayPill looked last. If it moves after that, it was the person.
    private var settled = 0
    private func lookAhead(_ source: any TextSource) {
        guard ahead == nil, !ended else { return }
        ahead = Task {
            defer { if !Task.isCancelled { ahead = nil } }
            do { repeat { try await more(source) } while !ended && !waits && !Task.isCancelled } catch { if !Task.isCancelled { trouble = error } }
        }
    }

    /// Scrolls on, or waits a moment for the person to scroll.
    private func more(_ source: any TextSource) async throws {
        var scrolls = 0
        while scrolls < 6 {  // a large picture can fill a whole screen
            var (lines, height) = try await line.look(source)
            if !isGuess, abs(line.offset - settled) > 30 { person = Date() }
            defer { settled = line.offset }
            if path.see(lines) == nil { path.jump() }  // the person may have scrolled meanwhile
            var seen = line.offset, step: CGFloat?, tookAll = false
            while step == nil {
                if needsMore, !tookAll, !paused, reading == nil || line.left < 2.5 {
                    // What is already to be seen comes first. Then nobody has to scroll or wait for it.
                    tookAll = true
                    let new = take(height: height, final: false, visible: true)
                    if !new.isEmpty { waiting += new; return }
                }
                switch decision(height) {
                case .by(let points): step = points; continue
                case .askThePerson: return try await waitForScroll(source)
                case .wait: try await Task.sleep(for: .milliseconds(100))
                }
                guard abs(line.offset - seen) > 30 else { continue }
                // The person has scrolled, in whatever way. Maybe there is new text already.
                if !isGuess { person = Date() }
                (lines, height) = try await line.look(source); seen = line.offset; settled = seen
                if path.see(lines) == nil { path.jump() }
                let new = take(height: height, final: false)
                if !new.isEmpty { waiting += new; return }
            }
            let before = hand.last, start = line.offset, old = lines
            person = nil
            hand.gliding = true; defer { hand.gliding = false }
            guard await source.scroll(by: step!, until: { [hand] in hand.last != before }) else { waits = true; return try await waitForScroll(source) }
            scrolls += 1
            var moved: CGFloat = 0, still = 0
            isGuess = false
            for _ in 0..<12 {  // pages glide, so look until it stands still
                try await Task.sleep(for: .milliseconds(120))
                (lines, height) = try await line.look(source)
                var d = path.see(lines) ?? .nan
                if d.isNaN {
                    isGuess = true  // no text from before is left, for example above a picture
                    d = abs(line.offset - start) > 2 ? max(step! - moved, 0) : 0
                    path.move(by: d)
                }
                moved += d
                still = abs(d) < 2 ? still + 1 : 0
                if still >= (moved > step! * 0.8 ? 1 : moved > 2 ? 2 : 4) || hand.last != before { break }
            }
            let stopped = hand.last != before
            // Only a menu is left of the old text, and it stays in place. But the picture shows that the page has moved.
            if moved < 2, abs(line.offset - start) > 2 { path.move(by: step!); path.stay(old, lines); moved = step!; isGuess = true }
            // Moved back meanwhile, for example with the keyboard.
            if !isGuess, line.offset >= start, CGFloat(line.offset - start) < step! / 2, moved > step! / 2 { person = Date() }
            if stopped { person = hand.last }
            hand.gliding = false
            if !isGuess, moved > step! * 1.3 { person = Date() }  // helped along
            ended = moved < 2 && !stopped
            log.info("scrolled \(Int(moved)) of \(Int(step!)) in \(Int(height)), stopped by hand: \(stopped)")
            let new = take(height: height, final: ended)
            waiting += new
            if ended || !new.isEmpty { return }
        }
        waiting += take(height: .infinity, final: true)
        ended = true
    }

    /// When the person scrolled. Nil if SayPill has scrolled since then.
    private var person: Date?
    /// There was no text to tell how far the page moved, for example over a large picture. Then a different place doesn't mean that the person scrolled; `hand` still notices them.
    private var isGuess = false
    private let hand = ScrollingHand()
    private func decision(_ height: CGFloat) -> ReadingPath.Scroll {
        if paused { return .wait }
        if let last = hand.last, last > person ?? .distantPast, last > handSeen { person = last; handSeen = last }
        let word = line.place ?? reading.map { $0 - path.scrolled } ?? path.lowest
        return ReadingPath.scroll(height: height, word: word, speaking: reading != nil, needsMore: needsMore, left: line.left, person: person.map { Date().timeIntervalSince($0) })
    }
    private var handSeen = Date.distantPast
    /// For checks.
    func personScrolled() { hand.scroll() }

    private func waitForScroll(_ source: any TextSource) async throws {
        var end: Date?
        while true {
            let (lines, height) = try await line.look(source)
            if path.see(lines) == nil { path.jump() }
            let new = take(height: height, final: true)
            waiting += new
            if !new.isEmpty { return }
            if player.isPlaying || paused || !waiting.isEmpty { try await Task.sleep(for: .milliseconds(200)); continue }  // the last passage is still being read
            state = .waitingForScroll
            if end == nil { end = Date().addingTimeInterval(Self.patience) }
            guard Date() < end! else { ended = true; return }
            try await Task.sleep(for: .milliseconds(400))
        }
    }
    static var patience = 8.0

    private static func isWord(_ text: String) -> Bool {
        let checker = NSSpellChecker.shared
        checker.automaticallyIdentifiesLanguages = true
        return checker.checkSpelling(of: text, startingAt: 0).location == NSNotFound
    }
}
