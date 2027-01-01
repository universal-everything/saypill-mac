import Combine
import AVFoundation
import CoreAudio
import os
import Testing
import InputLink
@testable import SayPillKit

/// Two microphones that hear the same person. Each sound says when it was spoken: 0.1 plus a thousandth per second, and below zero from the headphones.
/// So a recording shows exactly which moments are missing.
private final class Room: @unchecked Sendable {
    enum State { case sound, silence, nothing }
    final class Fake: Microphone { let id: AudioObjectID; unowned let room: Room; var stopped = false
        init(_ id: AudioObjectID, _ room: Room) { self.id = id; self.room = room }
        var isCurrent: Bool { room.current == id }
        func stop() { stopped = true; room.lock.withLock { room.open.removeAll { $0.fake === self }; room.stops.append(id) } } }
    static let own: AudioObjectID = 1, headphones: AudioObjectID = 2, desk: AudioObjectID = 3
    let lock = NSLock()
    var open: [(fake: Fake, sound: Microphones.Sound)] = [], changes: [AudioObjectID: () -> Void] = [:], opened: [AudioObjectID] = [], stops: [AudioObjectID] = []
    var current: AudioObjectID? = headphones, hasOwn = true, music = false, steps = 0
    var states: [AudioObjectID: State] = [:]
    let step = 0.02
    var time: Double { Double(steps) * step }

    lazy var recorder = AudioRecorder(microphones)
    var microphones: Microphones { Microphones(chosen: { self.current }, own: { self.hasOwn ? Self.own : nil }, isSlow: { $0 == Self.headphones }, spares: { self.music && $0 == Self.headphones }, open: { id, sound, change in
        let fake = Fake(id, self)  // the same one can be open twice for a moment
        self.lock.withLock { self.open.append((fake, sound)); self.changes[id] = change; self.opened.append(id) }
        return fake
    }) }
    /// Two seconds of words, then a short pause.
    static func speaks(_ step: Int) -> Bool { step % 120 < 100 }

    func start(waitFor id: AudioObjectID) async throws {
        try await recorder.start()
        for _ in 0..<200 where lock.withLock({ !open.contains { $0.fake.id == id } }) { try await Task.sleep(for: .milliseconds(5)) }
    }
    /// Sound from a file, in the same small parts.
    func play(_ samples: [Float]) async {
        for start in stride(from: 0, to: samples.count, by: 320) {
            let part = samples[start..<min(start + 320, samples.count)], buffer = AVAudioPCMBuffer(pcmFormat: AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1)!, frameCapacity: 320)!
            buffer.frameLength = AVAudioFrameCount(part.count); for (i, v) in part.enumerated() { buffer.floatChannelData![0][i] = v }
            for (_, sound) in lock.withLock({ open }) { sound(buffer) }
        }
        await settle()
    }
    /// `real`: as slowly as in reality, for everything that watches the clock. It keeps to the clock, because on a slow Mac every short pause takes much longer.
    func talk(_ seconds: Double, real: Bool = false) async {
        let clock = ContinuousClock(), began = clock.now
        for i in 1...max(1, Int((seconds / step).rounded())) where seconds >= step {
            for (fake, sound) in lock.withLock({ open }) {
                let id = fake.id
                let state = states[id] ?? .sound
                guard state != .nothing else { continue }
                let format = AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1)!, n = Int(16_000 * step)
                let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(n))!
                buffer.frameLength = AVAudioFrameCount(n)
                let loud = Self.speaks(steps) ? Float(0.1 + time / 1000) : 0.0005
                for i in 0..<n { buffer.floatChannelData![0][i] = state == .silence ? 0 : id == Self.headphones ? -loud : loud }
                sound(buffer)
            }
            steps += 1
            if real { try? await clock.sleep(until: began + .seconds(Double(i) * step), tolerance: .zero) }
        }
        await settle()
    }
    func settle() async { try? await Task.sleep(for: .milliseconds(30)) }
    /// The moments with speech that nobody finds in the recording, in seconds.
    func missing(_ audio: [Float], from: Double = 0) -> [Double] {
        let heard = Set(audio.filter { abs($0) > 0.05 }.map { Int(((Double(abs($0)) - 0.1) * 1000 / step).rounded()) })
        return (Int(from / step)..<steps).filter { Self.speaks($0) && !heard.contains($0) }.map { Double($0) * step }
    }
    func stop() async -> [Float] { await recorder.stop(); return recorder.take { $0.count } ?? [] }
}

/// Nobody may lose a dictation, whatever the microphones do.
@Suite(.serialized) struct RecorderTests {  // they need a lot of the processor
    /// 26 December 2026: an iPhone took the AirPods over after 14 seconds, and the rest of the dictation was silence.
    @Test(arguments: [Room.State.silence, .nothing]) fileprivate func anotherDeviceTakesTheHeadphones(_ state: Room.State) async throws {
        for after in [1.0, 13.3, 40] {
            let room = Room()
            try await room.start(waitFor: Room.headphones)
            await room.talk(after)
            room.states[Room.headphones] = state
            await room.talk(49)
            let audio = await room.stop(), missing = room.missing(audio)
            #expect(missing.isEmpty, "\(state) after \(after) s: \(missing.count) moments, first \(missing.first ?? 0)")
            #expect(Double(audio.count) / 16_000 < room.time + 1.5, "hardly anything twice")
        }
    }
    @Test func theHeadphonesComeBackAndGoAgain() async throws {
        let room = Room()
        try await room.start(waitFor: Room.headphones)
        for _ in 0..<4 {
            room.states[Room.headphones] = .sound; await room.talk(12.7)
            #expect(room.lock.withLock { room.open.count } == 2, "the Mac's own one never stops")
            room.states[Room.headphones] = .silence; await room.talk(7.9)
        }
        let audio = await room.stop()
        #expect(room.missing(audio).isEmpty, "\(room.missing(audio).prefix(5))")
        #expect(audio.contains { $0 < -0.05 } && audio.contains { $0 > 0.05 }, "both were used")
        #expect(room.stops.sorted() == [Room.own, Room.headphones], "both are off afterwards")
    }
    @Test func aClosedMacUsesTheHeadphonesAlone() async throws {
        let room = Room(); room.states[Room.own] = .silence
        try await room.start(waitFor: Room.headphones)
        await room.talk(20)
        let audio = await room.stop()
        #expect(room.missing(audio).isEmpty)
    }
    /// The Mac is closed, and the headphones need more than two seconds.
    @Test func slowHeadphonesAreNotInterrupted() async throws {
        let room = Room(); room.states = [Room.own: .silence, Room.headphones: .nothing]
        try await room.start(waitFor: Room.headphones)
        let began = Date(); while Date().timeIntervalSince(began) < 2.3 { await room.talk(0.02, real: true) }
        #expect(room.lock.withLock { room.opened.filter { $0 == Room.headphones }.count } == 1)
        room.states[Room.headphones] = .sound; let ready = room.time
        await room.talk(3)
        let audio = await room.stop()
        #expect(room.missing(audio, from: ready + 0.1).isEmpty)
    }
    /// Opening the microphone of the headphones would stop the music for a second.
    @Test func musicOnTheHeadphonesPlaysOn() async throws {
        let room = Room(); room.music = true
        try await room.start(waitFor: Room.own)
        await room.talk(2, real: true); await room.talk(60)
        let audio = await room.stop()
        #expect(room.missing(audio).isEmpty && room.opened == [Room.own] && room.stops == [Room.own], "\(room.missing(audio).prefix(5)), \(room.opened)")
        room.music = false; try await room.start(waitFor: Room.headphones); await room.talk(5); _ = await room.stop()
        #expect(room.opened == [Room.own, Room.own, Room.headphones], "without music as always")
    }
    /// Words are worth more than music: if the Mac's own microphone hears nothing, the headphones have to help.
    @Test(arguments: [Room.State.silence, .nothing]) fileprivate func wordsComeBeforeMusic(_ state: Room.State) async throws {
        let room = Room(); room.music = true; room.states[Room.own] = state
        try await room.start(waitFor: Room.own)
        await room.talk(1.5, real: true); #expect(room.opened.contains(Room.headphones)); let ready = room.time
        await room.talk(20); let audio = await room.stop()
        #expect(room.missing(audio, from: ready).isEmpty, "\(room.missing(audio, from: ready).prefix(5))")
    }
    @Test func headphonesAreTwoDevices() {
        #expect(MicrophoneInput.headset("AA-BB:input") == MicrophoneInput.headset("AA-BB:output") && MicrophoneInput.headset("AA-BB:input") != MicrophoneInput.headset("AA-CC:output"))
    }
    @Test func aMicrophoneOnTheDeskIsUsedAtOnce() async throws {
        let room = Room(); room.current = Room.desk; room.states[Room.own] = .sound
        try await room.start(waitFor: Room.desk)
        await room.talk(8)
        room.states[Room.desk] = .silence; await room.talk(8)  // its mute button
        room.states[Room.desk] = .sound; await room.talk(8)
        let audio = await room.stop()
        #expect(room.missing(audio).isEmpty, "\(room.missing(audio).prefix(5))")
    }
    /// Unplugged: macOS chooses the next one, sometimes only after a moment.
    @Test func anotherMicrophoneInTheMiddle() async throws {
        let room = Room()
        try await room.start(waitFor: Room.headphones)
        await room.talk(10)
        room.current = nil; room.states[Room.headphones] = .nothing; room.changes[Room.headphones]?(); await room.settle()
        await room.talk(0.5, real: true)
        room.current = Room.own
        await room.talk(1, real: true)
        await room.talk(10)
        let audio = await room.stop()
        #expect(room.missing(audio).isEmpty, "\(room.missing(audio).prefix(5))")
    }
    /// Nobody hears anything: the pill has to say so, and SayPill keeps trying.
    @Test(arguments: [Room.State.silence, .nothing]) fileprivate func saysThatThereIsNoSound(_ state: Room.State) async throws {
        let room = Room(); room.hasOwn = false
        let log = NSMutableArray()
        room.recorder.onDeaf = { log.add($0) }
        try await room.start(waitFor: Room.headphones)
        await room.talk(1, real: true)
        #expect(log.count == 0)
        room.states[Room.headphones] = state
        await room.talk(4, real: true)
        #expect(log as? [Bool] == [true])
        #expect(room.lock.withLock { room.opened.count } >= 2, "opened again")
        room.states[Room.headphones] = .sound
        let back = room.time
        await room.talk(1.5, real: true)
        #expect(log as? [Bool] == [true, false])
        let audio = await room.stop()
        #expect(room.missing(audio, from: back + 0.1).isEmpty)
    }
    /// Three and a half hours of talking. Nobody should wait for the layout of what is already written.
    @Test func laysOutHoursOfTextQuickly() async {
        let one = ["My older sister opened the window on a cold morning, and then everybody went home and talked about it for a while.", "It cost twenty five euros.", "By the way, Anna called.", "The young doctor repaired the roof with great pleasure."]
        let text = (0..<3600).map { one[$0 % 4] }.joined(separator: " "), start = Date()
        let numbers = SpokenEmail.apply(to: Numbers.written(text, keep: ["SayPill"], locale: Locale(identifier: "en_US")), keep: ["SayPill"])
        let a = Date(); let words = WordList.apply(["SayPill", "Universal Everything"], to: numbers, judge: { _ in .unknown })
        let b = Date(); let out = await TextLayout.format(words, for: .text) { _ in nil }
        let end = Date(), whole = [a.timeIntervalSince(start), b.timeIntervalSince(a), end.timeIntervalSince(b)]
        #expect(whole.reduce(0, +) < 20, "numbers, words, layout: \(whole)")
        #expect(out.components(separatedBy: "Anna called").count == 901)
    }
    @Test func aRoomWithoutAnyMicrophone() async {
        let room = Room(); room.current = nil
        await #expect(throws: RecorderError.self) { try await room.recorder.start() }
    }
    /// Ten people stop at any time, also before the headphones are open.
    @Test func nothingStaysOn() async throws {
        for i in 0..<10 {
            let room = Room()
            try await room.recorder.start()
            await room.talk(Double(i) * 0.06, real: i % 2 == 0)
            _ = await room.stop()
            try await Task.sleep(for: .milliseconds(50))
            #expect(room.lock.withLock { room.open.isEmpty }, "a microphone is still on")
        }
    }
}

/// A microphone that macOS opens or closes slowly, or not at all.
private final class Slow: Microphone, @unchecked Sendable {
    let lock = NSLock(), gate = DispatchSemaphore(value: 0)
    var refuses = 0, asked = 0, hangs = false, closesLate = false, isOpen = false
    var isCurrent: Bool { true }
    func stop() { if lock.withLock({ closesLate }) { _ = gate.wait(timeout: .now() + 60) }; lock.withLock { isOpen = false } }
    var microphones: Microphones { Microphones(chosen: { 1 }, own: { 1 }, isSlow: { _ in false }, spares: { _ in false }, open: { _, _, _ in
        let refused = self.lock.withLock { self.asked += 1; self.refuses -= 1; return self.refuses >= 0 }
        if refused { throw CocoaError(.featureUnsupported) }
        if self.hangs { self.gate.wait() }
        self.lock.withLock { self.isOpen = true }
        return self
    }) }
}
@Suite struct SlowMicrophoneTests {
    @Test func aBusyMicrophoneGetsThreeTries() async throws {
        let slow = Slow(), recorder = AudioRecorder(slow.microphones); slow.refuses = 2
        try await recorder.start(); #expect(slow.asked >= 3)  // more on a busy Mac: without any sound, it is opened again after a while
        await recorder.stop()
        let never = Slow(), other = AudioRecorder(never.microphones); never.refuses = 9
        await #expect(throws: CocoaError.self) { try await other.start() }
        #expect(never.asked == 3)
    }
    /// The text comes at once, the headphones close later.
    @Test func nobodyWaitsForAMicrophoneThatCloses() async throws {
        let slow = Slow(), recorder = AudioRecorder(slow.microphones); recorder.patience = 120
        try await recorder.start()
        slow.lock.withLock { slow.closesLate = true }
        await recorder.stop()
        #expect(slow.lock.withLock { slow.isOpen }, "it waited until the microphone was closed")
        slow.lock.withLock { slow.closesLate = false }; slow.gate.signal()
        for _ in 0..<6000 where slow.lock.withLock({ slow.isOpen }) { try await Task.sleep(for: .milliseconds(10)) }
        #expect(!slow.lock.withLock { slow.isOpen })
    }
    @Test func aMicrophoneThatNeverAnswersStopsNobody() async throws {
        let slow = Slow(), recorder = AudioRecorder(slow.microphones), deaf = OSAllocatedUnfairLock(initialState: [Bool]()); slow.hangs = true; recorder.patience = 0.2
        recorder.onDeaf = { now in deaf.withLock { $0.append(now) } }
        recorder.start { _ in }
        for _ in 0..<6000 where deaf.withLock({ $0.isEmpty }) { try await Task.sleep(for: .milliseconds(10)) }
        #expect(deaf.withLock { $0 } == [true], "the pill says so")
        await recorder.stop()  // returns
        slow.gate.signal()  // macOS answers after all
        await recorder.stop()
        for _ in 0..<6000 where slow.lock.withLock({ slow.isOpen }) { try await Task.sleep(for: .milliseconds(10)) }
        #expect(!slow.lock.withLock { slow.isOpen }, "no microphone stays on")
    }
}

/// A speech model that breaks in every way.
private actor Broken {
    var calls = 0, fresh = 0
    let works: @Sendable (Int, Bool) -> Bool
    init(_ works: @escaping @Sendable (Int, Bool) -> Bool) { self.works = works }
    func write(_ audio: [Float], _ fresh: Bool) throws -> String {
        calls += 1; if fresh { self.fresh += 1 }
        guard works(calls, fresh) else { throw CocoaError(.featureUnsupported) }
        return "W\(Int((audio.first ?? 0) * 1000 + 0.5))."
    }
}

@Suite @MainActor struct LongDictationTests {
    private func piece(_ n: Int) -> [Float] { [Float](repeating: Float(n) / 1000, count: 20_000) }
    private func transcript(_ works: @escaping @Sendable (Int, Bool) -> Bool) -> (Transcript, Broken) { let model = Broken(works); return (Transcript { try await model.write($0, $1) }, model) }

    @Test func onePieceThatFailsTakesNothingWithIt() async {
        let (words, model) = transcript { call, fresh in call != 3 || fresh }
        for n in 1...5 { words.add(piece(n)) }
        await words.finish()
        #expect(words.text == "W1. W2. W3. W4. W5." && !words.hasGaps)
        #expect(await model.fresh == 1, "the model starts again")
    }
    @Test func triesAgainAtTheEnd() async {
        let (words, _) = transcript { call, _ in !(3...4).contains(call) }  // fails twice, and works later
        for n in 1...5 { words.add(piece(n)) }
        await words.finish()
        #expect(words.text == "W1. W2. W3. W4. W5.")
    }
    @Test func aGapIsVisible() async {
        let words = Transcript { audio, _ in if audio[0] > 0.0025, audio[0] < 0.0035 { throw CocoaError(.featureUnsupported) }; return "Word." }
        for n in 1...4 { words.add(piece(n)) }
        await words.finish()
        #expect(words.text == "Word. Word. […] Word." && words.hasGaps && !words.isLost)
    }
    @Test func aLongRestIsCutIntoPieces() async {
        let lengths = NSMutableArray(), words = Transcript { audio, _ in lengths.add(audio.count); return "a" }
        words.add([Float](repeating: 0.1, count: 200 * 16_000)); await words.finish()
        let all = lengths as! [Int]
        #expect(all.reduce(0, +) == 200 * 16_000 && all.max()! <= Segmenter.limit)
    }
    @Test func doesNotWaitForever() async throws {
        #expect(try await within(0.1) { try? await Task.sleep(for: .seconds(5)); return 1 } == nil)
        #expect(try await within(5) { 1 } == 1)
        await #expect(throws: CocoaError.self) { _ = try await within(5) { () -> Int in throw CocoaError(.featureUnsupported) } }
    }
    /// macOS blocks the files while the Mac is locked. SayPill may start then, after an update for example.
    @Test func aLockedMacLosesNothing() throws {
        let name = "saypill-locked-\(UUID())", store = UserDefaults(suiteName: name)!, folder = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        defer { store.removePersistentDomain(forName: name); try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        func entry(_ text: String, _ ago: Double) -> HistoryEntry { HistoryEntry(date: Date().addingTimeInterval(-ago), text: text) }
        let file = folder.appendingPathComponent("history.json"), rest = folder.appendingPathComponent("unfinished-\(UUID()).json")
        try JSONEncoder().encode([entry("B", 20), entry("A", 30)]).write(to: file); try JSONEncoder().encode([entry("C", 10)]).write(to: rest)
        let before = try Data(contentsOf: file)
        var locked = true
        func start() -> Settings { Settings(store: store, folder: folder, read: { if locked { throw CocoaError(.fileReadNoPermission) }; return try Data(contentsOf: $0) }) }
        let s = start(); s.recoverUnfinished(); #expect(s.history.isEmpty && s.isUnread)
        s.remember("D"); s.catchUp(); #expect(s.history.map(\.text) == ["D"])
        #expect(try Data(contentsOf: file) == before && FileManager.default.fileExists(atPath: rest.path), "nothing replaced, nothing deleted")
        let now = UUID(); s.keepUnfinished("Talking", of: now)
        locked = false; s.catchUp(); #expect(s.history.map(\.text) == ["D", "C", "B", "A"] && !s.isUnread && !FileManager.default.fileExists(atPath: rest.path))
        #expect(FileManager.default.fileExists(atPath: folder.appendingPathComponent("unfinished-\(now).json").path), "the dictation that is running stays")
        s.catchUp(); #expect(s.history.count == 4)
        locked = true; let quiet = start(); #expect(quiet.history.isEmpty); locked = false; quiet.catchUp(); #expect(quiet.history.isEmpty == false && !quiet.isUnread, "also without a new dictation")
        locked = true; let gone = start(); gone.keepHistory = false; locked = false; gone.catchUp(); #expect(gone.history.isEmpty && !FileManager.default.fileExists(atPath: file.path), "switched off means deleted")
    }
    @Test func wordsSurviveACrash() throws {
        let name = "saypill-crash-\(UUID())", store = UserDefaults(suiteName: name)!, folder = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        defer { store.removePersistentDomain(forName: name); try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let settings = Settings(store: store, folder: folder), id = UUID(), other = UUID()
        settings.keepUnfinished("One.", of: id); settings.keepUnfinished("One. Two.", of: id); settings.keepUnfinished("Done", of: other); settings.forgetUnfinished(other)
        let next = Settings(store: store, folder: folder)
        next.recoverUnfinished(); #expect(next.history.map(\.text) == ["One. Two."])
        next.recoverUnfinished(); #expect(next.history.count == 1)
        next.keepHistory = false; next.keepUnfinished("Secret", of: id)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.hasPrefix("unfinished") }.isEmpty, "nothing is kept without a history")
    }

    /// The whole way through the app, with its own microphones, model and text field.
    private func app(_ room: Room, _ recognizer: Transcript.Recognizer? = nil) -> (DictationController, NSMutableArray)? {
        let settings = Settings(store: UserDefaults(suiteName: "saypill-flow-\(UUID())")!, folder: FileManager.default.temporaryDirectory.appendingPathComponent("saypill-flow-\(UUID())"))
        guard settings.model.isInstalled else { return nil }  // not on every Mac
        settings.translatesDictation = false
        let c = DictationController(settings: settings), typed = NSMutableArray()
        c.micAllowed = true; c.insert = { text, _ in typed.add(text); return .inserted }; c.microphones = room.microphones
        if let recognizer { c.recognizer = { _, _ in recognizer } }
        return (c, typed)
    }
    private func until(_ done: () -> Bool) async { for _ in 0..<400 where !done() { try? await Task.sleep(for: .milliseconds(10)) } }

    /// "Haus" alone becomes "House" for someone who only speaks English. After a German dictation in the same app, or in a German sentence, it doesn't.
    @Test func aWordKeepsTheLanguage() async throws {
        let room = Room(); guard SecondListenTests.isHere, let (c, typed) = app(room), c.settings.model.id == "nano" else { return }
        c.settings.spoken = [.en, .de]
        var around: Around?, front = "mail"; c.lookAround = { around }; c.appInFront = { front }
        func say(_ sound: [Float]) async -> String {
            let n = typed.count
            c.begin(); await until { !room.lock.withLock { room.open.isEmpty } }; await room.play(sound); c.finish()
            for _ in 0..<30 where typed.count == n { await until { typed.count > n } }
            await until { c.phase == .idle }; return typed.count > n ? (typed.lastObject as! String).filter(\.isLetter) : ""
        }
        func clip(_ name: String) throws -> [Float] { try SecondListenTests.read(Bundle.module.url(forResource: name, withExtension: "wav", subdirectory: "Clips")!.path) }
        #expect(try await say(clip("haus")) == "Haus", "German is one of the chosen languages")
        c.settings.spoken = [.en]; front = "chat"; #expect(try await say(clip("haus")) == "House"); c.settings.spoken = [.en, .de]; front = "mail"
        around = Around(before: "Wir treffen uns morgen vor dem "); #expect(try await say(clip("haus")) == "Haus")
        around = nil; #expect(try await say(clip("haus")) == "Haus", "the one before was German")
        front = "notes"; c.settings.spoken = [.en]; #expect(try await say(clip("haus")) == "House", "another app"); c.settings.spoken = [.en, .de]
        around = Around(before: "Wir treffen uns morgen vor dem "); #expect(try await say(clip("very much")) == "Verymuch", "a real change of language")
    }
    /// The field is in the language of the chat then, not in the one that is spoken.
    @Test func theFieldTellsTheLanguageUnlessItIsTranslated() async throws {
        let c = DictationController(settings: Settings(store: UserDefaults(suiteName: "saypill-flow-\(UUID())")!, folder: FileManager.default.temporaryDirectory.appendingPathComponent("saypill-flow-\(UUID())")))
        for (translates, last, expected) in [(false, "en", "es"), (true, "en", "en"), (true, nil, nil)] as [(Bool, String?, String?)] {
            let one = DictationController.Session(AudioRecorder(Room().microphones), Transcript { _, _ in "" }, .auto), hints = DictationController.Hints(last: last, field: Task { "es" })
            one.output = Output(recent: ["es"], usual: [], available: ["es", "en"], home: "en"); if translates { one.output.find("es") }
            one.hints = hints; hints.session = one; await c.settle(hints, patience: 60)  // hundreds of tests run at the same time
            #expect(hints.expected.now == expected, "translates: \(translates)")
        }
        let hangs = DictationController.Hints(last: "de", field: Task { try? await Task.sleep(for: .seconds(30)); return "es" }), start = Date()
        await c.settle(hangs); #expect(hangs.expected.now == "de" && Date().timeIntervalSince(start) < 10, "an app that doesn't answer")
    }
    /// Someone quits SayPill or restarts the Mac while they talk.
    @Test func quittingWritesTheWordsFirst() async throws {
        let room = Room()
        guard let (c, typed) = app(room, { _, _ in try await Task.sleep(for: .milliseconds(300)); return "Hello Anna." }) else { return }
        #expect(!c.isDictating)
        c.begin(); await until { !room.lock.withLock { room.open.isEmpty } }
        await room.talk(1); #expect(c.isDictating)
        await c.finishBeforeQuitting(atMost: 120)
        #expect(typed.count == 1 && c.settings.history.first?.text == typed.firstObject as? String && !c.isDictating)
    }
    @Test func quittingNeverWaitsForever() async throws {
        let room = Room()
        guard let (c, _) = app(room, { _, _ in try await Task.sleep(for: .seconds(600)); return "" }) else { return }
        c.begin(); await until { !room.lock.withLock { room.open.isEmpty } }
        await room.talk(1)
        let begin = Date(); await c.finishBeforeQuitting(atMost: 0.5)
        #expect(Date().timeIntervalSince(begin) < 300, "not as long as the writing takes")
    }
    /// The microphone is asked before anything is drawn or looked up.
    @Test func theMicrophoneComesFirst() async throws {
        let room = Room()
        guard let (c, _) = app(room) else { return }
        c.begin()
        for _ in 0..<3000 where room.lock.withLock({ room.opened.isEmpty }) { usleep(10_000) }  // the main thread does nothing else meanwhile
        #expect(!room.lock.withLock { room.opened.isEmpty })
        c.cancelClicked()
    }

    @Test func aFailedDictationCanBeTriedAgain() async throws {
        let model = Broken { call, _ in call > 4 }, room = Room()
        guard let (c, typed) = app(room, { try await model.write($0, $1) }) else { return }
        c.begin(); await until { !room.lock.withLock { room.open.isEmpty } }
        await room.talk(3); c.finish()
        await until { c.phase == .unwritten }
        #expect(c.phase == .unwritten && typed.count == 0)
        c.begin(); #expect(c.phase == .recording(handsFree: false)); await room.settle(); c.cancelClicked()  // the offer comes back
        await until { c.phase == .unwritten }; #expect(c.phase == .unwritten)
        c.tryAgain()
        await until { typed.count == 1 }
        #expect(typed.count == 1 && (typed[0] as! String).hasPrefix("W"))
        await until { c.phase == .idle }; #expect(c.phase == .idle)
    }
    /// Hears one word every half second, from how loud the made-up sound is.
    nonisolated private static let sentence = "We can meet there soon after lunch or later but then we go".split(separator: " ").map(String.init)
    nonisolated private static func hear(_ audio: [Float]) -> String {
        var out: [String] = []
        for sample in stride(from: 0, to: audio.count, by: 320) {
            let time = (Double(abs(audio[sample])) - 0.1) * 1000, n = Int(time / 0.5)
            if time >= 0, time.truncatingRemainder(dividingBy: 0.5) > 0.2, sentence.indices.contains(n), out.last != sentence[n] { out.append(sentence[n]) }
        }
        return out.isEmpty ? "" : out.joined(separator: " ") + "."
    }
    @Test func clickedEmojisComeWhereYouWere() async throws {
        let room = Room(); room.current = Room.desk
        guard let (c, typed) = app(room, { audio, _ in Self.hear(audio) }) else { return }
        c.begin(); await until { !room.lock.withLock { room.open.isEmpty } }
        var risen: [String] = []; let watch = c.risen.sink { risen.append($0.emoji) }; defer { watch.cancel() }
        await room.talk(1.0); c.pick("🎉", from: .zero); #expect(risen == ["🎉"])
        #expect(c.output.waiting == ["🎉"] && typed.count == 0)
        await room.talk(1.0); c.pick("🔥"); c.takeEmojiBack(); #expect(c.output.waiting == ["🎉"], "a click in the pill takes it back")
        await room.talk(0.6); c.pick("❤️"); c.pick("❤️"); await room.talk(2.0, real: true); c.finish()
        await until { typed.count == 1 }
        #expect(typed as? [String] == ["We can 🎉 meet there ❤️❤️ soon after lunch or later."], "\(typed)")
        #expect(c.settings.history.first?.text == typed[0] as? String)
    }
    /// Fn + Tab or a click on the keyboard, in the middle of a dictation: every word is written first, then the bar opens.
    @Test func switchingToEmojisLosesNoWords() async throws {
        let room = Room(); room.current = Room.desk
        guard let (c, typed) = app(room, { audio, _ in Self.hear(audio) }) else { return }
        c.begin(); await until { !room.lock.withLock { room.open.isEmpty } }
        await room.talk(3.0, real: true); c.handle(.emojis); #expect(c.phase != .emojis, "the words come first")
        await until { c.phase == .emojis }
        #expect(c.phase == .emojis && typed.count == 1 && (typed.firstObject as? String)?.hasPrefix("We can meet there") == true && c.settings.history.count == 1, "\(typed)")
        c.handle(.takeEmoji); await until { typed.count == 2 }; #expect(typed.lastObject as? String == c.settings.emojis.shown[0]); c.closeEmojis()
        // Nothing was said: the bar is there at once, and no note comes.
        room.states = [Room.desk: .silence, Room.own: .silence]
        c.begin(); await until { !room.lock.withLock { room.open.isEmpty } }
        c.switchToEmojis(); #expect(c.phase == .emojis && c.session == nil); try await Task.sleep(for: .milliseconds(400)); #expect(c.phase == .emojis && typed.count == 2)
        c.closeEmojis()
        // Only a noise: no note that nothing was heard.
        room.states = [:]; guard let (d, noise) = app(room, { _, _ in "" }) else { return }
        d.begin(); await until { !room.lock.withLock { room.open.isEmpty } }
        await room.talk(0.5); d.switchToEmojis(); await until { d.phase == .emojis }; #expect(d.phase == .emojis && noise.count == 0); d.closeEmojis()
    }
    @Test func emojisWithoutTalkingComeAtOnce() async throws {
        let room = Room(); room.current = Room.desk; room.states = [Room.desk: .silence, Room.own: .silence]
        guard let (c, typed) = app(room, { audio, _ in Self.hear(audio) }) else { return }
        c.begin(); await until { !room.lock.withLock { room.open.isEmpty } }
        await room.talk(0.5); c.pick("❤️"); c.pick("🎉"); await until { typed.count == 2 }
        #expect(typed as? [String] == ["❤️", "🎉"] && c.output.waiting.isEmpty && c.phase == .recording(handsFree: false), "\(typed), \(c.output.waiting), \(c.phase)")
        c.finish(); await until { c.phase == .idle }; try await Task.sleep(for: .milliseconds(300))
        #expect(typed.count == 2 && c.phase == .idle && c.settings.history.isEmpty, "nothing more is written, and no note comes")
        // Only a noise, and no words: it doesn't wait for the end either.
        room.states = [:]; guard let (d, noise) = app(room, { _, _ in "" }) else { return }
        d.begin(); await until { !room.lock.withLock { room.open.isEmpty } }
        await room.talk(0.5); d.pick("👍"); await until { noise.count == 1 }
        #expect(noise as? [String] == ["👍"] && d.output.waiting.isEmpty); d.cancelClicked()
        // Without any dictation, from the window with all emojis.
        d.pick("🚀"); await until { noise.count == 2 }; #expect(noise[1] as? String == "🚀" && d.phase == .idle)
        // Nowhere to write: it waits, and the note comes at the end.
        d.insert = { _, _ in .nowhereToPaste }; room.states = [Room.desk: .silence, Room.own: .silence]
        d.begin(); await until { !room.lock.withLock { room.open.isEmpty } }
        d.pick("👍"); await until { d.output.waiting == ["👍"] }; #expect(d.output.waiting == ["👍"])
        d.finish(); await until { if case .pasteYourself = d.phase { true } else { false } }
        #expect({ if case .pasteYourself = d.phase { true } else { false } }()); d.dismissNotice()
        // Perhaps written, perhaps not: the note comes, and it doesn't wait, or it could be there twice.
        for (outcome, noted) in [(Inserter.Outcome.perhapsLost, true), (.unsure, false)] {
            var tries = 0; d.insert = { _, _ in tries += 1; return outcome }
            d.pick("🚀"); await until { tries == 1 }; try await Task.sleep(for: .milliseconds(100))
            #expect((d.phase != .idle) == noted && tries == 1, "\(outcome): \(d.phase)"); d.dismissNotice()
        }
    }
    @Test func thePillSaysThatThereIsNoSound() async throws {
        let room = Room(); room.states = [Room.own: .silence, Room.headphones: .silence]
        guard let (c, _) = app(room, { _, _ in "" }) else { return }
        c.begin(); for _ in 0..<100 where !c.output.isDeaf { await room.talk(0.1, real: true) }
        #expect(c.output.isDeaf)
        let deaf = BarView.pillSize(for: c.phase, output: c.output); #expect(deaf.width >= 190 && deaf.height == 44)
        room.states = [:]; for _ in 0..<100 where c.output.isDeaf { await room.talk(0.1, real: true) }
        #expect(!c.output.isDeaf); c.cancelClicked()
    }
    /// The first start can take up to 40 seconds. The pill says so, also to someone who has dictated meanwhile.
    @Test func aSlowStartSaysSo() async throws {
        struct Silent: SpeechEngine { func transcribe(_ samples: [Float], language: SpokenLanguage) async throws -> String { "" } }
        let name = "saypill-start-\(UUID())", store = UserDefaults(suiteName: name)!, folder = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { store.removePersistentDomain(forName: name); try? FileManager.default.removeItem(at: folder) }
        let c = DictationController(settings: Settings(store: store, folder: folder)), (goes, go) = AsyncStream.makeStream(of: Void.self)
        if c.settings.model.isInstalled { try await c.prepare(c.settings.model) }  // the real one, if there is one here
        let slow = SpeechModel(id: "slow", name: "Slow", note: "", repo: "", revision: "", subfolder: "", contents: [], megabytes: 0, load: { _ in for await _ in goes { break }; return Silent() })
        let start = Task { try await c.prepare(slow) }
        try await Task.sleep(for: .milliseconds(200)); #expect(c.phase == .idle, "a quick start says nothing")
        for _ in 0..<500 where c.phase == .idle { try await Task.sleep(for: .milliseconds(20)) }; #expect(c.phase == .preparing)
        c.phase = .working; let second = Task { try await c.prepare(slow) }  // someone has dictated
        for _ in 0..<500 where c.phase == .working { try await Task.sleep(for: .milliseconds(20)) }; #expect(c.phase == .patience(BarView.preparing))
        go.yield(); try await start.value; try await second.value; #expect(c.phase == .working, "it is ready, and the words are being written")
        c.phase = .idle; try await c.prepare(slow); try await Task.sleep(for: .milliseconds(1300)); #expect(c.phase == .idle, "nothing is left over")
    }
    @Test func longTranslationsSaySo() {
        func note(_ letters: Int) -> String? { DictationController.patience(String(repeating: "a", count: letters)) }
        #expect(note(300) == nil && note(1_900) == nil, "nobody has to read anything for a few seconds")
        #expect(note(5_000)?.contains("minute.") == true && note(25_000)?.contains("minutes.") == true)
    }
    @Test func aSlipOnTheKeyboardDoesNotEndALongDictation() {
        var m = HotkeyMachine(); _ = m.trigger(down: true, at: 10)
        #expect(m.key(4, down: true, at: 40).actions.isEmpty && m.state != .idle)
        #expect(m.trigger(down: false, at: 60) == [.finish])
        var short = HotkeyMachine(); _ = short.trigger(down: true, at: 10); #expect(short.key(123, down: true, at: 11).actions == [.cancel])
        var esc = HotkeyMachine(); _ = esc.trigger(down: true, at: 10); #expect(esc.key(HotkeyMachine.escape, down: true, at: 40).actions == [.cancel])
    }
}

@Suite struct MicrophoneChoiceTests {
    let mac = MicrophoneChoice(id: "mac", name: "MacBook"), pods = MicrophoneChoice(id: "pods", name: "AirPods")
    @MainActor @Test func theMenuShowsWhatIsChosen() {
        let menu = AppDelegate.microphoneItems([mac, pods], current: "AirPods", chosen: nil)
        #expect(menu.items.filter { !$0.isSeparatorItem }.map(\.title) == ["Automatic (AirPods)", "MacBook", "AirPods"] && menu.items[0].state == .on)
        let away = AppDelegate.microphoneItems([mac], current: nil, chosen: pods)
        #expect(away.items.filter { !$0.isSeparatorItem }.map(\.title) == ["Automatic", "MacBook", "AirPods (not connected)"] && away.items.filter { $0.state == .on }.map(\.title) == ["AirPods (not connected)"])
    }
    @MainActor @Test func theChoiceIsRemembered() {
        let store = UserDefaults(suiteName: "saypill-tests-mic")!; defer { store.removePersistentDomain(forName: "saypill-tests-mic") }
        let settings = Settings(store: store, folder: FileManager.default.temporaryDirectory); #expect(settings.microphone == nil)
        settings.microphone = pods; #expect(MicrophoneChoice.saved(in: store) == pods)
        settings.microphone = nil; #expect(MicrophoneChoice.saved(in: store) == nil)
    }
    @Test func listsNoHiddenMicrophones() { #expect(MicrophoneInput.all.allSatisfy { !$0.name.isEmpty && !$0.id.hasPrefix("CADefaultDevice") } && Set(MicrophoneInput.all.map(\.id)).count == MicrophoneInput.all.count) }
}
