import AVFoundation
import CoreAudio
import os

enum RecorderError: LocalizedError {
    case noMicrophone
    var errorDescription: String? { String(localized: "No microphone found") }
}

/// A microphone that runs. Tests have their own.
protocol Microphone: AnyObject {
    /// Still the one to use.
    var isCurrent: Bool { get }
    func stop()
}
extension MicrophoneInput: Microphone {}
/// Where a recording gets its microphones from.
struct Microphones: @unchecked Sendable {
    typealias Sound = (AVAudioPCMBuffer) -> Void
    /// The one chosen in SayPill or macOS, and the Mac's own one.
    var chosen: () -> AudioObjectID? = { MicrophoneInput.chosen }
    var own: () -> AudioObjectID? = { MicrophoneInput.builtIn }
    var isSlow: (AudioObjectID) -> Bool = { MicrophoneInput.isSlow($0) }
    /// Opening this one would be heard as a gap in the music, and the Mac's own one can do the work.
    var spares: (AudioObjectID) -> Bool = { !MicrophoneInput.isLidClosed && MicrophoneInput.wouldInterrupt($0) }
    var open: (AudioObjectID, @escaping Sound, @escaping () -> Void) throws -> any Microphone = { try MicrophoneInput($0, onSound: $1, onChange: $2) }
}

/// Records the microphone chosen in SayPill or macOS as 16 kHz mono, in memory only. One instance per dictation.
/// It talks to the microphone directly. AVAudioEngine first joins it with the speakers, which takes about a second with AirPods.
///
/// The Mac's own microphone always records too, as a backup. Bluetooth headphones need up to two seconds until they are ready.
/// And when an iPhone takes over the AirPods in the middle of a dictation, macOS doesn't say so: they stay the chosen microphone and send nothing but silence.
/// Then the Mac's own microphone goes on, starting with the moment the others went silent.
/// While music plays on the headphones, only the Mac's own microphone records, because opening theirs interrupts the music. If it gives no sound, they are opened after all.
/// State is only touched on `queue`, apart from `samples`, which `lock` protects.
final class AudioRecorder: @unchecked Sendable {
    var onLevel: ((Float) -> Void)?
    /// There is no microphone any more.
    var onInterrupted: (() -> Void)?
    /// No microphone gives any sound, not even the noise of a quiet room. False once there is sound again.
    var onDeaf: ((Bool) -> Void)?

    private let queue = DispatchQueue(label: "audio", qos: .userInteractive)
    private let lock = NSLock()
    private var samples: [Float] = [], taken = 0
    private let microphones: Microphones
    private var chosen: Line?, backup: Line?
    private var handover = MicrophoneSwitch(), running = false, attempt = 0
    /// The last seconds of the backup, to fill in what the other one missed.
    private var recentBackup: [Float] = []
    static let memory = 3 * 16_000
    private var watch: DispatchSourceTimer?, restarted = Date.distantPast, isDeaf = false, isSparing = false
    private static let log = Logger(subsystem: "io.universaleverything.saypill", category: "microphone")
    private var changes: [String] = []  // which microphone from when, in ms, for the log
    private var asked = Date(), waited: Int?, total = 0, filled = 0
    private static let target = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false)!

    init(_ microphones: Microphones = Microphones()) { self.microphones = microphones }

    /// macOS sometimes never answers when a microphone is opened or closed. Nobody waits longer than this for it.
    var patience = 3.0
    private let late = OSAllocatedUnfairLock(initialState: false)

    /// Opens the microphone right away. `done` comes from another thread.
    func start(_ done: @escaping @Sendable (Error?) -> Void) {
        asked = Date()
        let answered = OSAllocatedUnfairLock(initialState: false)
        queue.async { [self] in
            let result = Result { try startNow() }
            answered.withLock { $0 = true }
            if late.withLock({ $0 }) { isDeaf = true }  // the pill said that there is no sound, so the first sound takes it back
            switch result { case .success: done(nil); case .failure(let error): done(error) }
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + patience) { [weak self] in
            guard let self, !answered.withLock({ $0 }) else { return }
            late.withLock { $0 = true }
            Self.log.error("the microphone doesn't answer"); onDeaf?(true)
        }
    }
    func start() async throws {
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, Error>) in start { if let error = $0 { done.resume(throwing: error) } else { done.resume() } } }
    }

    /// Everything that was said is there as soon as this returns. The microphones close after that, because headphones take their time.
    /// If macOS doesn't answer, what arrived so far has to do. The words that are written already must never wait for it.
    func stop() async {
        let once = OSAllocatedUnfairLock(initialState: false)
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            @Sendable func answer() -> Bool { let first = once.withLock { let first = !$0; $0 = true; return first }; if first { done.resume() }; return first }
            queue.async { self.stopNow { _ = answer() } }
            DispatchQueue.global().asyncAfter(deadline: .now() + patience) { if answer() { Self.log.error("the microphone doesn't stop") } }
        }
    }

    /// Removes and returns audio up to the cut the closure picks (nil leaves everything in place).
    func take(_ cut: ([Float]) -> Int?) -> [Float]? {
        lock.withLock {
            guard let n = cut(samples) else { return nil }
            let head = Array(samples.prefix(n))
            samples.removeFirst(head.count); taken += head.count
            return head
        }
    }
    /// How many samples were recorded until now, with those that were taken.
    var position: Int { lock.withLock { taken + samples.count } }
    /// What wasn't taken yet, and where it begins.
    var rest: (samples: [Float], from: Int) { lock.withLock { (samples, taken) } }

    // MARK: Opening the microphones

    private func startNow() throws {
        try openAll()
        running = true
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 0.25, repeating: 0.25)
        timer.setEventHandler { [weak self] in self?.look() }
        timer.resume(); watch = timer
    }

    private func openAll(sparing: Bool = true) throws {
        attempt += 1; isSparing = false
        guard let id = microphones.chosen() else { throw RecorderError.noMicrophone }
        let own = microphones.own()
        handover = MicrophoneSwitch(trusts: !microphones.isSlow(id))
        // If the Mac's own microphone is the chosen one now, a running backup only helps until it is ready.
        if let own, own != id, backup == nil { backup = try? open(own, isBackup: true) }
        guard backup != nil else { chosen = try openPatiently(id, isBackup: false); return }
        if sparing, microphones.spares(id) { isSparing = true; changes.append("own only \(Int(Date().timeIntervalSince(asked) * 1000))"); return }
        // Opening headphones takes half a second, and the sound that already arrives must not wait for it.
        let mine = attempt
        DispatchQueue.global(qos: .userInteractive).async { [self] in
            let new = try? openPatiently(id, isBackup: false)
            queue.async { [self] in
                guard running, attempt == mine else { new?.stop(); return }  // stopped or switched meanwhile
                chosen = new  // without it, the backup just goes on
                if let new, new.input?.isCurrent == false { changed() }
            }
        }
    }
    /// Another app may still be closing the microphone. That takes a moment, so it gets three tries.
    private func openPatiently(_ id: AudioObjectID, isBackup: Bool) throws -> Line {
        for _ in 0..<2 {
            if let line = try? open(id, isBackup: isBackup) { return line }
            Thread.sleep(forTimeInterval: 0.15)
        }
        return try open(id, isBackup: isBackup)
    }
    private func open(_ id: AudioObjectID, isBackup: Bool) throws -> Line {
        let line = Line(isBackup: isBackup)
        line.input = try microphones.open(id, { [weak self, weak line] buffer in
            guard let self, let line, let mono = Self.mono(buffer) else { return }  // a copy: the system reuses its buffer
            let format = "\(buffer.format.channelCount) channels, \(Int(buffer.format.sampleRate)) Hz"
            queue.async { self.process(mono, format, line) }
        }, { [weak self] in if !isBackup { self?.queue.async { self?.changed() } } })
        return line
    }

    /// The user chose another microphone, or it was unplugged. What was said so far is kept, and the backup goes on meanwhile.
    private func changed(tries: Int = 25) {
        guard running, chosen?.input?.isCurrent != true else { return }
        if chosen != nil, handover.usesChosen { useBackup() }
        chosen?.stop(); chosen = nil
        do { try openAll() } catch {
            // After unplugging, macOS needs a moment to choose the next microphone.
            guard tries > 0 else { onInterrupted?(); return }
            queue.asyncAfter(deadline: .now() + 0.2) { [weak self] in self?.changed(tries: tries - 1) }
        }
    }

    /// Four times a second: is there still sound?
    private func look() {
        guard running else { return }
        let now = Date()
        if let backup, now.timeIntervalSince(backup.lastBuffer) > 1, now.timeIntervalSince(restarted) > 2 {  // it broke off
            restarted = now
            backup.stop(); self.backup = nil
            if let own = microphones.own(), own != microphones.chosen() { self.backup = try? open(own, isBackup: true) }
        }
        let heard = [chosen?.lastSound, backup?.lastSound].compactMap { $0 }.max() ?? .distantPast, quiet = now.timeIntervalSince(max(heard, asked))
        if (quiet > 3) != isDeaf { isDeaf.toggle(); Self.log.notice("no sound at all: \(self.isDeaf)"); onDeaf?(isDeaf) }
        // Nobody hears anything, so nothing can get worse: open the chosen one again.
        // One that has worked and broke off needs that sooner than headphones that are still starting.
        let broken = chosen.map { $0.lastSound != .distantPast && now.timeIntervalSince($0.lastBuffer) > 1.5 } ?? false
        guard quiet > (isSparing ? 0.7 : broken ? 1.5 : 3), isSparing || now.timeIntervalSince(restarted) > 4 else { return }
        restarted = now
        chosen?.stop(); chosen = nil
        try? openAll(sparing: false)
    }

    /// `complete`: no more sound comes.
    private func stopNow(_ complete: () -> Void) {
        defer { complete() }
        guard running else { return }
        running = false
        watch?.cancel(); watch = nil
        append((handover.usesChosen || backup == nil ? chosen : backup)?.rest() ?? [])
        complete()
        // Only how loud it was and how long it took, never the sound. As a notice, so that it can still be read days later.
        let line = chosen ?? backup
        Self.log.notice("\(self.total / 16_000) s, \(line?.format ?? "", privacy: .public), noise \(Int(line?.scale.noise ?? 0)) dB, loudest \(Int(max(self.chosen?.loudest ?? -120, self.backup?.loudest ?? -120))) dB, first sound after \(self.waited ?? -1) ms, filled in \(self.filled / 16) ms\(self.changes.isEmpty ? "" : ", " + self.changes.suffix(20).joined(separator: ", "), privacy: .public)")
        chosen?.stop(); backup?.stop()
        chosen = nil; backup = nil; recentBackup = []
    }

    // MARK: Sound

    private func process(_ mono: AVAudioPCMBuffer, _ format: String, _ line: Line) {
        guard running, line === chosen || line === backup else { return }
        let new = line.hear(mono, format), before = handover.usesChosen
        guard backup != nil else { return use(new, of: line) }
        if line.isBackup {
            recentBackup += new.samples
            if recentBackup.count > Self.memory { recentBackup.removeFirst(recentBackup.count - Self.memory) }
            handover.own(decibels: new.decibels, seconds: new.seconds, talking: line.isTalking)
            if handover.usesChosen { return }
            if before { useBackup() } else { use(new, of: line) }  // what is filled in contains this sound
            for level in new.levels where handover.moves(level: level, seconds: 0.1) { note() }
        } else {
            handover.chosen(decibels: new.decibels, seconds: new.seconds)
            if handover.usesChosen { if !before { note() }; use(new, of: line) } else if before { useBackup() }
            // The Mac's own microphone is the chosen one now, so it doesn't need itself as a backup.
            if handover.isProven, handover.usesChosen, microphones.own() == microphones.chosen() { backup?.stop(); backup = nil }
        }
    }
    private func use(_ new: Line.Sound, of line: Line) {
        append(new.samples)
        if waited == nil, new.decibels > -90 { waited = Int(Date().timeIntervalSince(asked) * 1000) }
        for level in new.levels { onLevel?(level) }
    }
    /// The chosen microphone went silent a moment ago. The backup heard what was said since then.
    private func useBackup() {
        guard backup != nil else { return }
        let missing = min(Int((handover.missing + 0.2) * 16_000), recentBackup.count)  // sound from headphones arrives a little later
        append(Array(recentBackup.suffix(missing)))
        filled += missing
        handover.goBack(); note()
    }
    private func note() { changes.append((handover.usesChosen ? "chosen " : "own ") + "\(Int(Date().timeIntervalSince(asked) * 1000))") }
    private func append(_ new: [Float]) { total += new.count; lock.withLock { samples.append(contentsOf: new) } }

    /// Averages the channels that carry the voice. Microphone arrays report three or more, and during a call some can be almost silent and would only make the voice quieter.
    static func mono(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        let frames = Int(buffer.frameLength), channels = Int(buffer.format.channelCount)
        guard frames > 0, let input = buffer.floatChannelData,
              let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: buffer.format.sampleRate, channels: 1, interleaved: false),
              let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: buffer.frameLength) else { return nil }
        out.frameLength = buffer.frameLength
        let target = out.floatChannelData![0], interleaved = buffer.format.isInterleaved
        func sample(_ c: Int, _ i: Int) -> Float { interleaved ? input[0][i * channels + c] : input[c][i] }
        let power = (0..<channels).map { c in (0..<frames).reduce(Float(0)) { $0 + sample(c, $1) * sample(c, $1) } }, most = power.max() ?? 0
        let used = (0..<channels).filter { power[$0] >= most * 0.06 }  // at most 12 dB below the loudest
        for i in 0..<frames { target[i] = used.reduce(Float(0)) { $0 + sample($1, i) } / Float(used.count) }
        return out
    }

    /// One microphone, with everything that is needed to understand its sound.
    private final class Line {
        struct Sound { var samples: [Float], decibels: Float, seconds: Double, levels: [Float] }
        var input: (any Microphone)?
        let isBackup: Bool
        private(set) var scale = LevelScale(), loudest: Float = -120, format = "", lastBuffer = Date(), lastSound = Date.distantPast
        /// Somebody speaks, as far as this microphone can tell.
        private(set) var isTalking = false
        private var converter: AVAudioConverter?, recent: [Float] = [], steps = 0  // not yet in the waveform, and what already is
        init(isBackup: Bool) { self.isBackup = isBackup }
        func stop() { input?.stop(); input = nil }

        func hear(_ mono: AVAudioPCMBuffer, _ format: String) -> Sound {
            let raw = LevelScale.decibels(Array(UnsafeBufferPointer(start: mono.floatChannelData![0], count: Int(mono.frameLength))))
            self.format = format; lastBuffer = Date()
            if raw > -90 { lastSound = lastBuffer }
            var new = Sound(samples: [], decibels: raw, seconds: Double(mono.frameLength) / mono.format.sampleRate, levels: [])
            if let converter, converter.inputFormat != mono.format { new.samples = rest(); self.converter = nil }
            if converter == nil { converter = AVAudioConverter(from: mono.format, to: AudioRecorder.target) }
            guard let converter else { return new }
            let converted = Self.convert(mono, with: converter)
            new.samples += converted
            recent += converted  // the system delivers much shorter pieces than the waveform needs
            while recent.count >= LevelScale.step {
                let decibels = LevelScale.decibels(Array(recent.prefix(LevelScale.step)))
                recent.removeFirst(LevelScale.step)
                loudest = max(loudest, decibels)
                // macOS mutes the Mac's microphone for a moment after switching it on. That isn't how quiet the room is.
                let before = scale, level = scale.level(decibels: decibels)
                steps += 1
                if steps <= 4 { scale = before }
                isTalking = level > 0.05
                new.levels.append(level)
            }
            return new
        }
        /// The last few samples held by the resampler.
        func rest() -> [Float] { converter.map { Self.convert(nil, with: $0) } ?? [] }

        private static func convert(_ input: AVAudioPCMBuffer?, with converter: AVAudioConverter) -> [Float] {
            let ratio = 16_000 / converter.inputFormat.sampleRate
            let capacity = AVAudioFrameCount(Double(input?.frameLength ?? 4096) * ratio) + 1024
            guard let out = AVAudioPCMBuffer(pcmFormat: AudioRecorder.target, frameCapacity: capacity) else { return [] }
            var pending = input
            var error: NSError?
            converter.convert(to: out, error: &error) { _, status in
                if let next = pending { pending = nil; status.pointee = .haveData; return next }
                status.pointee = input == nil ? .endOfStream : .noDataNow
                return nil
            }
            guard error == nil, let data = out.floatChannelData else { return [] }
            return Array(UnsafeBufferPointer(start: data[0], count: Int(out.frameLength)))
        }
    }
}

/// Decides between the Mac's own microphone and the chosen one while both run.
/// Bluetooth headphones can send a bit of sound, then silence for more than a second, and only then really start.
/// That happens when a dictation begins about two seconds after the last one, just as macOS closes their connection.
/// They can also go silent at any time later, when another device takes them over.
struct MicrophoneSwitch {
    /// It is ready at once, so there is no reason to begin with the other one.
    private var trusts: Bool
    private(set) var usesChosen = false
    /// The chosen one was reliable for a while. From then on, a short silence alone is no reason to leave it.
    private(set) var isProven = false
    /// How long the chosen one has sent sound without a break, and how long it has been silent.
    private var steady = 0.0, silent = 0.0
    private var heardOwn = false, waited = 0.0, ownSinceChosen = 0.0, chosenSinceOwn = 0.0, zeros = 0.0, talking = false
    static let enough = 0.3, gap = 0.1, longest = 1.5, safe = 3.0, patience = 1.0

    init(trusts: Bool = false) { self.trusts = trusts }
    /// Seconds since the last sound of the chosen one.
    var missing: Double { zeros + ownSinceChosen }

    mutating func chosen(decibels: Float, seconds: Double) {
        chosenSinceOwn += seconds
        if decibels > -90 { silent = 0; zeros = 0; steady += seconds } else { zeros += max(seconds, ownSinceChosen); noSound(seconds) }
        ownSinceChosen = 0
        if steady >= Self.safe { isProven = true }
        // The Mac's own microphone gives nothing, for example because the Mac is closed. Then there is no reason to wait.
        if steady > 0, !heardOwn || trusts || chosenSinceOwn > Self.enough { usesChosen = true }
    }
    mutating func own(decibels: Float, seconds: Double, talking: Bool = false) {
        if decibels > -90 { heardOwn = true }
        self.talking = talking; chosenSinceOwn = 0
        ownSinceChosen += seconds
        if ownSinceChosen > Self.gap { noSound(seconds) }  // the chosen one doesn't even send silence
    }
    private mutating func noSound(_ seconds: Double) {
        silent += seconds
        guard silent >= Self.gap else { return }
        steady = 0; waited = 0
        if heardOwn, usesChosen, !isProven || talking || silent >= Self.patience { usesChosen = false }
    }
    /// The chosen one has to show again that it works.
    mutating func goBack() { usesChosen = false; isProven = false; trusts = false; steady = 0; waited = 0 }
    /// Moves to the chosen one at the next short pause, so no word is cut. Its sound arrives a little later, so nothing gets lost in between.
    mutating func moves(level: Float, seconds: Double) -> Bool {
        guard !usesChosen, steady >= Self.enough else { return false }
        waited += seconds
        usesChosen = level == 0 || waited >= Self.longest
        return usesChosen
    }
}

/// Turns loudness into 0...1 for the waveform. It learns the background noise, so a quiet moment looks quiet in any room.
struct LevelScale {
    private(set) var noise: Float = -50
    /// Voice has to rise this far above the noise to show, and fills the bar `range` dB above that.
    static let margin: Float = 6, range: Float = 24
    /// It gets the loudness of a tenth of a second at a time.
    static let step = 1600
    /// Shrinks while someone speaks softly or a call turns the microphone down, so that their voice fills the bar too.
    private var reach: Float = 18

    static func decibels(_ samples: [Float]) -> Float { 20 * log10(max(sqrt(samples.reduce(0) { $0 + $1 * $1 } / Float(max(samples.count, 1))), 1e-6)) }
    mutating func level(_ samples: [Float]) -> Float { level(decibels: Self.decibels(samples)) }

    mutating func level(decibels: Float) -> Float {
        guard decibels > -90 else { return 0 }  // the microphone is still starting
        // Pauses pull the estimate down quickly; talking only lifts it slowly.
        noise = decibels < noise ? noise + (decibels - noise) * 0.7 : min(noise + 0.02, decibels)
        noise = min(max(noise, -75), -38)
        let voice = decibels - noise - Self.margin
        if voice > 0 { reach = min(max(voice * 1.1, reach - 0.2, 9), Self.range) }
        return pow(max(0, min(1, voice / reach)), 1.2)
    }
}
