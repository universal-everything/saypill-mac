import AVFoundation
import AppKit
import Darwin
import FluidAudio
import SwiftUI
import ScreenCaptureKit
import WebKit

/// Used by the saypill-dev command only.
public enum DevTools {
    /// App plus Neural Engine memory, in MB.
    static func memory() -> Int {
        var info = rusage_info_v6()
        _ = withUnsafeMutablePointer(to: &info) { $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(getpid(), RUSAGE_INFO_V6, $0) } }
        return Int((info.ri_phys_footprint + info.ri_neural_footprint) / 1_048_576)
    }

    /// Transcribes a folder of clips through the same code path as the app, then checks that memory is released.
    public static func clips(_ folder: URL, model id: String) async throws {
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).filter { $0.pathExtension == "wav" }.sorted { $0.path < $1.path }
        let host = EngineHost(), model = SpeechModel.with(id: id), converter = AudioConverter()
        print("start: \(memory()) MB")
        var t = Date()
        try await host.prepare(model)
        print(String(format: "load: %.2f s, %d MB", Date().timeIntervalSince(t), memory()))
        var all: [Float] = []
        for file in files {
            let audio = try converter.resampleAudioFile(file)
            all += audio + [Float](repeating: 0, count: 8_000)
            t = Date()
            let text = try await host.transcribe(audio, with: model, language: .auto)
            print(String(format: "%4.0f ms  ", Date().timeIntervalSince(t) * 1000) + text)
        }
        while all.count < 75 * 16_000 { all += all }
        var pieces = 0, text = ""
        t = Date()
        while let cut = Segmenter.cutPoint(in: all) {
            text = TextRules.join(text, try await host.transcribe(Array(all.prefix(cut)), with: model, language: .auto)); all.removeFirst(cut); pieces += 1
        }
        text = TextRules.join(text, try await host.transcribe(all, with: model, language: .auto))
        print(String(format: "long dictation: %d pieces, %.2f s\n  %@", pieces + 1, Date().timeIntervalSince(t), text))
        print("in use: \(memory()) MB")
        await host.setIdleLimit(.seconds(1))
        try await Task.sleep(for: .seconds(3))
        print("after idle limit: loaded=\(await host.isLoaded), \(memory()) MB")
        t = Date()
        try await host.prepare(model)
        print(String(format: "reload: %.2f s, %d MB", Date().timeIntervalSince(t), memory()))
    }

    /// What becomes of short dictations: the language someone says first, as heard after 2 and 4 seconds and in the end, the translation, and emojis.
    public static func spoken(_ folder: URL, model id: String) async throws {
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).filter { $0.pathExtension == "wav" }.sorted { $0.path < $1.path }
        let host = EngineHost(), model = SpeechModel.with(id: id), translator = Languages.apple, all = Set(await translator?.targets() ?? []).union(SpokenCommand.targets)
        for file in files {
            let audio = try AudioConverter().resampleAudioFile(file)
            var early: [String] = []
            for seconds in [2, 4] where audio.count > seconds * 16_000 { early.append(SpokenCommand.find(in: try await host.transcribe(Array(audio.prefix(seconds * 16_000)), with: model, language: .auto), available: all, isBeginning: true)?.target ?? "-") }
            let heard = SpokenEmail.apply(to: Numbers.written(try await host.transcribe(audio, with: model, language: .auto)))
            func emojis(_ text: String) -> String { SpokenEmoji.apply(to: text, languages: [ChatLanguage.spoken(text, chosen: .auto) ?? "en", String(file.lastPathComponent.prefix(2))]) }
            var out = emojis(heard)
            if let command = SpokenCommand.find(in: heard, available: all), let source = SpokenCommand.source(of: command.rest, command, chosen: .auto), let translator {
                out = "[\(source) > \(command.target)] " + ((try? await ChatLanguage.translate(emojis(command.rest), from: source, to: command.target, with: translator, all: true)) ?? "can't translate: \(command.rest)")
            }
            print(file.deletingPathExtension().lastPathComponent, early.joined(separator: " "), "|", heard, "=>", out == heard ? "same" : out)
        }
    }

    /// Clicks an emoji every 0.4 seconds in each recording, through everything a dictation goes through, and compares where it lands with the times of the words.
    /// They come from name.json with {"words": [["See", 0.4, 0.6], …]} next to name.wav, or else from Parakeet.
    public static func places(_ folder: URL, model id: String) async throws {
        struct Truth: Decodable { let words: [Word]; struct Word: Decodable { let text: String, start: Double, end: Double; init(from d: Decoder) throws { var c = try d.unkeyedContainer(); text = try c.decode(String.self); start = try c.decode(Double.self); end = try c.decode(Double.self) } } }
        let host = EngineHost(), model = SpeechModel.with(id: id), files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).filter { $0.pathExtension == "wav" }.sorted { $0.path < $1.path }
        let sounds = try files.map { try AudioConverter().resampleAudioFile($0) }
        var truths: [[(text: String, start: Double, end: Double)]] = []
        if files.allSatisfy({ FileManager.default.fileExists(atPath: $0.deletingPathExtension().appendingPathExtension("json").path) }) == false {
            let manager = AsrManager(config: .default, models: try AsrModels.loadLocal(from: SpeechModel.with(id: "parakeet-ultra-coreml").folder, version: .ultra)), layers = await manager.decoderLayerCount
            for (file, sound) in zip(files, sounds) {
                if let data = try? Data(contentsOf: file.deletingPathExtension().appendingPathExtension("json")) { truths.append(try JSONDecoder().decode(Truth.self, from: data).words.map { ($0.text, $0.start, $0.end) }); continue }
                var state = TdtDecoderState.make(decoderLayers: layers), words: [(text: String, start: Double, end: Double)] = []
                for token in try await manager.transcribe(sound, decoderState: &state).tokenTimings ?? [] {
                    let isNew = token.token.first == " " || token.token.first == "▁", part = token.token.filter { $0 != " " && $0 != "▁" }
                    if isNew || words.isEmpty { words.append((part, token.startTime, token.endTime)) } else { words[words.count - 1].text += part; words[words.count - 1].end = token.endTime }
                }
                truths.append(words.filter { $0.text.contains { $0.isLetter || $0.isNumber } })
            }
        } else { truths = try files.map { try JSONDecoder().decode(Truth.self, from: Data(contentsOf: $0.deletingPathExtension().appendingPathExtension("json"))).words.map { ($0.text, $0.start, $0.end) } } }
        try await host.prepare(model)
        var all: [Int: Int] = [:], began = Date(), clicks = 0
        for ((file, sound), truth) in zip(zip(files, sounds), truths) {
            let words = await Transcript { audio, _ in try await host.transcribe(audio, with: model, language: .auto) }, times = Array(stride(from: 0.6, to: Double(sound.count) / 16_000, by: 0.4))
            for time in times { _ = await words.mark("🎉", at: Int(time * 16_000)) }
            await words.add(sound); await words.finish()
            let text = await words.text, heard = EmojiPlaces.words(text).map(\.text), spoken = truth.flatMap { word in EmojiPlaces.words(word.text).map { ($0.text, (word.start + word.end) / 2) } }
            let off = zip(await words.places, times).map { place, time in place.place - EmojiPlaces.moved(spoken.filter { $0.1 <= time - 0.05 }.count, from: spoken.map(\.0), to: heard) }
            off.forEach { all[$0, default: 0] += 1 }; clicks += off.count
            let middle = await words.places[times.count / 2]
            print("  \(file.deletingPathExtension().lastPathComponent): off by \(off.map(String.init).joined(separator: " "))\n     clicked after \(String(format: "%.1f", times[times.count / 2])) s: \(EmojiPlaces.put([middle], into: text))")
        }
        let near = all.filter { abs($0.key) <= 1 }.values.reduce(0, +)
        print("\(id): exact \(100 * all[0, default: 0] / clicks)%, exact or next to it \(100 * near / clicks)%, \(all.sorted { $0.key < $1.key }.map { "\($0.key): \($0.value)" }.joined(separator: ", ")), \(Int(Date().timeIntervalSince(began) * 1000) / clicks) ms for each click")
    }

    public static func sound() -> String { "microphones: \(MicrophoneInput.all.map { $0.name + " = " + $0.id }), used: \(MicrophoneInput.chosen ?? 0), of the Mac: \(MicrophoneInput.current ?? 0), own: \(MicrophoneInput.builtIn ?? 0), would interrupt: \(MicrophoneInput.current.map(MicrophoneInput.wouldInterrupt) ?? false), headphones: \(MicrophoneInput.current.map(MicrophoneInput.isSlow) ?? false), lid closed: \(MicrophoneInput.isLidClosed)" }

    /// One very long dictation, cut into pieces like in the app, compared with the text that was read out (name.wav and name.txt).
    public static func long(_ file: URL, model id: String) async throws {
        func words(_ s: String) -> [String] { s.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init) }
        let host = EngineHost(), model = SpeechModel.with(id: id)
        var audio = try AudioConverter().resampleAudioFile(file), text = "", times: [Double] = [], peak = 0
        let seconds = Double(audio.count) / 16_000
        try await host.prepare(model)
        while true {
            let cut = Segmenter.cutPoint(in: audio), t = Date()
            text = TextRules.join(text, try await host.transcribe(cut.map { Array(audio.prefix($0)) } ?? audio, with: model, language: .auto))
            times.append(Date().timeIntervalSince(t)); peak = max(peak, memory())
            guard let cut else { break }
            audio.removeFirst(cut)
        }
        let t = Date(), out = await TextLayout.format(text, for: .text), layout = Date().timeIntervalSince(t)
        let said = words(try String(contentsOf: file.deletingPathExtension().appendingPathExtension("txt"), encoding: .utf8)), got = words(text)
        let difference = got.difference(from: said), paragraphs = out.components(separatedBy: "\n\n")
        print(String(format: "%@ %@: %.1f min, %d pieces, slowest %.2f s, last %.2f s, peak %d MB", id, file.lastPathComponent, seconds / 60, times.count, times.max()!, times.last!, peak))
        print("  words said \(said.count), written \(got.count), missing or wrong \(difference.removals.count), added \(difference.insertions.count)")
        print(String(format: "  layout %.2f s, %d paragraphs, longest %d characters, words unchanged %@", layout, paragraphs.count, paragraphs.map(\.count).max()!, words(out) == got ? "yes" : "NO"))
        print("  examples", difference.prefix(24).map { if case .insert(_, let w, _) = $0 { return "+" + w } else if case .remove(_, let w, _) = $0 { return "-" + w } else { return "" } }.joined(separator: " "))
    }

    /// One dictation of several hours through the whole app, from the microphones to the text field, much faster than real time.
    /// The headphones go away and come back every few minutes. Every sentence in the recordings starts with its own number.
    @MainActor public static func hours(_ folder: URL, model id: String, translate: String?) async throws {
        final class Fake: Microphone { let id: AudioObjectID; var isCurrent: Bool { id == 2 }; func stop() {}; init(_ id: AudioObjectID) { self.id = id } }
        let lock = NSLock(); var open: [AudioObjectID: Microphones.Sound] = [:]
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).sorted { $0.path < $1.path }
        let audio = try files.filter { $0.pathExtension == "wav" }.flatMap { try AudioConverter().resampleAudioFile($0) }
        let said = try files.filter { $0.pathExtension == "txt" }.flatMap { try String(contentsOf: $0, encoding: .utf8).split(separator: "\n").map(String.init) }
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("saypill-hours-\(UUID())"); defer { try? FileManager.default.removeItem(at: home) }
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        let settings = Settings(store: UserDefaults(suiteName: "saypill-hours-\(UUID())")!, folder: home)
        settings.modelID = id; settings.translatesDictation = translate != nil
        let c = DictationController(settings: settings); var typed: String?
        c.micAllowed = true; c.insert = { text, _ in typed = text; return .inserted }
        c.microphones = Microphones(chosen: { 2 }, own: { 1 }, isSlow: { $0 == 2 }, open: { id, sound, _ in lock.withLock { open[id] = sound }; return Fake(id) })
        try await c.host.prepare(settings.model)
        if translate != nil { await c.languages.refresh(target: translate) }
        let start = Date(), hours = Double(audio.count) / 16_000 / 3600
        c.begin()
        while lock.withLock({ open.count }) < 2 { try await Task.sleep(for: .milliseconds(10)) }
        let format = AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1)!, step = 1600
        var n = 0, changes = 0, wasAway = false
        for at in stride(from: 0, to: audio.count - step, by: step) {
            let away = Int(Double(at) / 16_000) % 400 > 250; if away != wasAway { changes += 1; wasAway = away }
            for id in [AudioObjectID(1), 2] {
                let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(step))!; buffer.frameLength = AVAudioFrameCount(step)
                for i in 0..<step { buffer.floatChannelData![0][i] = id == 2 && away ? 0 : audio[at + i] + (i % 2 == 0 ? 0.0002 : -0.0002) }
                lock.withLock { open[id] }?(buffer)
            }
            n += 1; if n % 40 == 0 { try await Task.sleep(for: .milliseconds(10)) }
        }
        let spoken = Date().timeIntervalSince(start), peakWhile = memory()
        if let translate { c.choose(translate) }
        c.finish(); let stopped = Date()
        var pills: [String] = []
        while typed == nil, c.phase != .unwritten { let now = "\(c.phase)"; if pills.last != now { pills.append(now) }; try await Task.sleep(for: .milliseconds(20)) }
        print("pill: \(pills.joined(separator: " > ")) > \(c.phase == .idle ? "idle" : "translated")")
        let text = typed ?? "", numbers = Set(text.split { !$0.isNumber }.map(String.init))
        let compact = Set(text.replacingOccurrences(of: ",", with: "").replacingOccurrences(of: ".", with: " ").split { !$0.isNumber }.map(String.init)).union(numbers)
        let missing = said.compactMap { $0.split(separator: " ").dropFirst().first?.replacingOccurrences(of: ".", with: "") }.filter { !compact.contains($0) }
        print(String(format: "%.2f hours, %d sentences, headphones changed %d times", hours, said.count, changes))
        print(String(format: "spoken in %.0f s, text %.1f s after the end, %d MB", spoken, Date().timeIntervalSince(stopped), peakWhile))
        print("written: \(text.count) characters, \(text.split(separator: " ").count) words of \(said.joined(separator: " ").split(separator: " ").count), \(text.components(separatedBy: "\n\n").count) paragraphs")
        print("sentences missing by number: \(missing.count) \(missing.prefix(20).joined(separator: " "))")
        try text.write(to: folder.appendingPathComponent("written-\(id)\(translate ?? "").out"), atomically: true, encoding: .utf8)
        try await Task.sleep(for: .milliseconds(200))
        print("history \(settings.history.first?.text == text), left over: \(try FileManager.default.contentsOfDirectory(atPath: home.path).filter { $0.hasPrefix("unfinished") }.count)")
    }

    /// Reads clips and shows what the user's words (one per line) change in them. With a text file instead of a folder, it takes each line as a dictation.
    @MainActor public static func words(_ source: URL, list: URL, model id: String) async throws {
        let entries = try String(contentsOf: list, encoding: .utf8).split(separator: "\n").map(String.init)
        func show(_ name: String, _ text: String) {
            let t = Date(), out = WordList.apply(entries, to: text, judge: WordList.spelling(for: text))
            print(String(format: "%@ (%.0f ms)\n   %@\n   %@", name, Date().timeIntervalSince(t) * 1000, text, out == text ? "unchanged" : out))
        }
        if source.pathExtension == "txt" { for line in try String(contentsOf: source, encoding: .utf8).split(separator: "\n") { show("text", String(line)) }; return }
        let host = EngineHost(), model = SpeechModel.with(id: id)
        for file in try FileManager.default.contentsOfDirectory(at: source, includingPropertiesForKeys: nil).filter({ $0.pathExtension == "wav" }).sorted(by: { $0.path < $1.path }) {
            show(file.lastPathComponent, try await host.transcribe(try AudioConverter().resampleAudioFile(file), with: model, language: .auto))
        }
    }

    /// Shows which numbers become digits, in a text file with one dictation per line or in spoken clips.
    public static func numbers(_ source: URL, model id: String) async throws {
        func show(_ text: String) { let t = Date(), out = Numbers.apply(to: text, locale: .current); print(String(format: "text (%.0f ms)\n   %@\n   %@", Date().timeIntervalSince(t) * 1000, text, out == text ? "unchanged" : out)) }
        if source.pathExtension == "txt" { for line in try String(contentsOf: source, encoding: .utf8).split(separator: "\n") { show(String(line)) }; return }
        let host = EngineHost(), model = SpeechModel.with(id: id)
        for file in try FileManager.default.contentsOfDirectory(at: source, includingPropertiesForKeys: nil).filter({ $0.pathExtension == "wav" }).sorted(by: { $0.path < $1.path }) {
            show(try await host.transcribe(try AudioConverter().resampleAudioFile(file), with: model, language: .auto))
        }
    }

    /// Stop and Allow, like the buttons in Settings. Only inside a signed app that contains SayPill Input.
    @MainActor public static func stopAndAllow() async {
        print("allowed: \(InputSource.isAdded)")
        InputSource.remove(); print("after Stop: \(InputSource.isAdded)")
        let problem = await InputSource.add(); print("after Allow: \(InputSource.isAdded), problem: \(problem ?? "none")")
        try? await Task.sleep(for: .seconds(1))
    }

    /// Lays out each line of a file as an email and as a long dictation, with the real language model.
    public static func layout(_ file: URL) async throws {
        for line in try String(contentsOf: file, encoding: .utf8).split(separator: "\n").map(String.init) {
            for place in [Place.email, .text] {
                let t = Date(), out = await TextLayout.format(line, for: place)
                print("=== \(place), \(Int(Date().timeIntervalSince(t) * 1000)) ms\(out == line ? ", unchanged" : "\n" + out)\n")
            }
        }
    }

    /// Types through SayPill Input into whatever has the cursor. Only works inside a signed app that contains SayPill Input.
    @MainActor public static func type(_ text: String, times: [Double], log: URL) async throws {
        var lines = ["available \(InputSource.isAvailable), added \(InputSource.isAdded), all apps \(Permissions.allApps)"]
        InputSource.start()
        let start = Date()
        for time in times {
            try await Task.sleep(for: .seconds(max(0, time - 0.6 - Date().timeIntervalSince(start))))
            InputSource.wakeUp()
            try await Task.sleep(for: .milliseconds(600))
            let t = Date(), outcome = await InputSource.insert(text)
            lines.append("\(outcome.map { String(describing: $0) } ?? "no answer") after \(Int(Date().timeIntervalSince(t) * 1000)) ms")
        }
        try lines.joined(separator: "\n").write(to: log, atomically: true, encoding: .utf8)
    }

    /// Lends text to the real clipboard without pasting: nothing on this Mac should ask for it. Gives the clipboard back.
    @MainActor public static func clipboard() async throws {
        let loan = ClipboardLoan("SayPill clipboard test", on: .general)
        try await Task.sleep(for: .seconds(1.5))
        print("read without a paste: \(loan.wasRead), still ours: \(loan.isCurrent)")
        let task = Process(), pipe = Pipe()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/pbpaste"); task.standardOutput = pipe
        try task.run()
        while task.isRunning { try await Task.sleep(for: .milliseconds(20)) }
        let got = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        print("another app got the text: \(got == "SayPill clipboard test"), noticed: \(loan.wasRead)")
        loan.giveBack()
    }

    /// Where the tools look for the voice, so that they never touch the app's own folder.
    private static var voiceHost: VoiceHost { VoiceHost(root: URL(fileURLWithPath: ProcessInfo.processInfo.environment["VOICES"] ?? SpeechModel.root.path)) }

    /// Speaks each line of a file, saves it as a sound file, and checks with a speech model what can be understood.
    public static func say(to folder: URL, voice: String, _ file: URL) async throws {
        let host = voiceHost, ears = EngineHost(), t = Date()
        _ = try await host.prepare()
        print(String(format: "voice ready after %.2f s, %d MB", Date().timeIntervalSince(t), memory()))
        for (n, line) in try String(contentsOf: file, encoding: .utf8).split(separator: "\n").map(String.init).enumerated() {
            let t = Date(), language = Voice.language(of: line, after: nil) ?? "none"
            let sound = try await host.speak(line, language: language, voice: Voice(rawValue: voice) ?? .f1), took = Date().timeIntervalSince(t)
            let url = folder.appendingPathComponent("\(voice)-\(n + 1).wav")
            try VoicePlayer.wav(sound, rate: Int(VoiceHost.sampleRate)).write(to: url)
            let heard = try await ears.transcribe(try AudioConverter().resampleAudioFile(url), with: SpeechModel.with(id: "nano"), language: .auto)
            print(String(format: "%@ %.2f s for %.1f s of sound\n   %@\n   %@", language, took, Double(sound.count) / VoiceHost.sampleRate, line, heard))
        }
        print("in use: \(memory()) MB")
    }

    /// Which way of writing a number does the voice say best? Speaks each line of a table (language, kind, variant, what is right, text; with tabs between) and adds what the speech models hear.
    public static func aloud(_ table: URL, voice: String, natural: Bool) async throws {
        let voices = voiceHost, ears = EngineHost(), more = EngineHost(), nano = SpeechModel.with(id: "nano"), parakeet = SpeechModel.with(id: "parakeet-ultra-coreml"), small = SpeechModel.with(id: "tinyasr-tr-az")
        let onlyNano: Set = ["ar", "ja", "ko", "vi", "zh"], both: Set = ["en", "de", "fr", "es", "it", "pt", "nl", "pl", "el"]
        for line in try String(contentsOf: table, encoding: .utf8).split(separator: "\n").map(String.init) {
            let parts = line.components(separatedBy: "\t")
            guard parts.count >= 5, let language = SpokenLanguage(rawValue: parts[0]) else { continue }
            let text = parts[4], sound = try await voices.speak(text, language: parts[0], voice: Voice(rawValue: voice) ?? .f1, natural: natural), url = FileManager.default.temporaryDirectory.appendingPathComponent("aloud-\(getpid()).wav")
            try VoicePlayer.wav(sound, rate: Int(VoiceHost.sampleRate)).write(to: url)
            let audio = try AudioConverter().resampleAudioFile(url)
            var heard: [String] = []
            if onlyNano.contains(parts[0]) || both.contains(parts[0]) { heard.append(try await ears.transcribe(audio, with: nano, language: language)) }
            if parts[0] == "tr" { heard.append(try await more.transcribe(audio, with: small, language: language)) } else if !onlyNano.contains(parts[0]) { heard.append(try await more.transcribe(audio, with: parakeet, language: .auto)) }
            print((parts[0..<5] + [String(format: "%.2f", Double(sound.count) / VoiceHost.sampleRate)] + heard).joined(separator: "\t")); fflush(stdout)
        }
    }

    /// Two spoken languages can need two speech models. Says sentences in many languages and shows what each model makes of them, also of the first seconds alone.
    /// The file has a language and a sentence in each line: "ja 明日の会議は…"
    public static func ears(_ file: URL) async throws {
        let voices = voiceHost, first = EngineHost(), second = EngineHost(), nano = SpeechModel.with(id: "nano"), parakeet = SpeechModel.with(id: "parakeet-ultra-coreml")
        _ = try await voices.prepare(); try await first.prepare(nano); try await second.prepare(parakeet)
        print("both loaded: \(memory()) MB")
        var right = [0, 0]
        for line in try String(contentsOf: file, encoding: .utf8).split(separator: "\n").map(String.init) {
            let language = String(line.prefix(2)), text = String(line.dropFirst(3))
            for voice in [Voice.f1, .m2] {
                let sound = try await voices.speak(text, language: language, voice: voice), url = FileManager.default.temporaryDirectory.appendingPathComponent("ears.wav")
                try VoicePlayer.wav(sound, rate: Int(VoiceHost.sampleRate)).write(to: url)
                let audio = try AudioConverter().resampleAudioFile(url)
                var t = Date(); let start = try await first.transcribe(Array(audio.prefix(6 * 16_000)), with: nano, language: .auto), a = Date().timeIntervalSince(t)
                t = Date(); let other = try await second.transcribe(audio, with: parakeet, language: .auto), b = Date().timeIntervalSince(t)
                // As for someone who speaks this language, Japanese and Swedish.
                let choice = TwoEars([SpokenLanguage(rawValue: language)!, .ja, .sv])?.isFirst(start, other) ?? false, wanted = ["ar", "ja", "zh", "vi", "ko"].contains(language)
                right[0] += choice == wanted ? 1 : 0; right[1] += 1
                print(String(format: "%@ %@ %.1f s of sound, %.2f and %.2f s\n   %@\n   %@\n   %@", choice == wanted ? "✓" : "✗ WRONG", language, Double(audio.count) / 16_000, a, b, text, start, other))
            }
        }
        print("right: \(right[0]) of \(right[1]), \(memory()) MB")
    }

    /// Downloads one of the more natural voices if it isn't there, prepares it, and says each line of a file.
    public static func natural(to folder: URL, pack id: String, language: String, voice: String, _ file: URL) async throws {
        guard let pack = KokoroPack(rawValue: id) else { return }
        var t = Date(); func took() -> String { defer { t = Date() }; return String(format: "%.1f s", Date().timeIntervalSince(t)) }
        let host = VoiceHost()
        if !pack.model.isInstalled { try await ModelDownloader.download(pack.model) { _ in }; print("downloaded in \(took())"); await host.natural.prepare(pack); print("prepared in \(took()), \(memory()) MB") }
        print("active: \(pack.isActive)")
        for (n, line) in try String(contentsOf: file, encoding: .utf8).split(separator: "\n").map(String.init).enumerated() {
            t = Date(); let sound = try await host.speak(line, language: language, voice: Voice(rawValue: voice) ?? .f1), time = took()
            let loud = sound.filter { abs($0) > 0.01 }, level = 20 * log10((loud.reduce(0) { $0 + $1 * $1 } / Float(max(1, loud.count))).squareRoot())
            print(String(format: "%d: %@ for %.1f s, %d MB, %.1f dB", n + 1, time, Double(sound.count) / VoiceHost.sampleRate, memory(), level), KokoroText.prepared(Voice.spoken(line, language: language), language: language))
            try VoicePlayer.wav(sound, rate: Int(VoiceHost.sampleRate)).write(to: folder.appendingPathComponent("\(language)-\(voice)-\(String(format: "%02d", n + 1)).wav"))
        }
        await host.unload(); try await Task.sleep(for: .seconds(1)); print("freed: \(memory()) MB")
    }

    /// How the sound of each sentence ends: how loud the last moments are compared to its loudest one, and how much silence there is around it.
    public static func ends(_ list: URL, speeds: [Double] = [1]) async throws {
        let host = voiceHost, lines = try String(contentsOf: list, encoding: .utf8).split(separator: "\n").map(String.init)
        let rate = VoiceHost.sampleRate, step = Int(rate / 100)
        var cut = 0, all = 0, tails: [Int] = [], heads: [Int] = []
        for line in lines { for voice in [Voice.f1, .f4, .m1, .m3] { for speed in speeds {
            let language = Voice.language(of: line, after: nil) ?? "en"
            let sound = try await host.speak(line, language: language, voice: voice, speed: speed)
            let level = stride(from: 0, to: sound.count - step, by: step).map { i in 10 * log10(sound[i..<i + step].reduce(0) { $0 + $1 * $1 } / Float(step) + 1e-12) }
            let top = level.max() ?? 0, tail = level.reversed().prefix { $0 < top - 35 }.count * 10, head = level.prefix { $0 < top - 35 }.count * 10
            all += 1; if tail < 20 { cut += 1; if cut <= 12 { print("  cut: \(voice.rawValue) \(speed) \(language), last 10 ms \(Int(level.last! - top)) dB: …\(line.suffix(34))") } }
            tails.append(tail); heads.append(head)
        } } }
        tails.sort(); heads.sort()
        print("\(cut) of \(all) end without fading out. Silence at the end: \(tails[0])–\(tails.last!) ms, half below \(tails[all / 2]). At the start: half below \(heads[all / 2]) ms")
    }

    /// Compares settings of the voice by how its sentences end.
    public static func compare(_ list: URL, voice: String) async throws {
        let host = voiceHost, lines = try String(contentsOf: list, encoding: .utf8).split(separator: "\n").map(String.init)
        for (speed, steps) in [(1.0, 16)] {
            var drops: [Int] = [], length = 0.0
            for line in lines { for _ in 0..<3 {
                let sound = try await host.speak(line, language: "de", voice: Voice(rawValue: voice) ?? .f1, speed: speed, steps: steps)
                drops.append(VoiceHost.fading(sound)); length += Double(sound.count) / VoiceHost.sampleRate
            } }
            drops.sort()
            print(String(format: "speed %.2f, %2d steps: drops in %3d ms (half), %3d–%3d, %.1f s", speed, steps, drops[drops.count / 2], drops[drops.count / 10], drops[drops.count * 9 / 10], length / 3))
        }
    }

    /// Looks closely at how the voice ends each line of a file: how fast the sound drops, how the pitch moves in the last half second, and what the speech model understands. Three takes each, because the voice sounds a little different every time.
    public static func endings(_ list: URL, voice: String, takes: Int = 3) async throws {
        let host = voiceHost, ears = EngineHost(), rate = Int(VoiceHost.sampleRate), step = rate / 100
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("saypill-ending.wav")
        defer { try? FileManager.default.removeItem(at: file) }
        for line in try String(contentsOf: list, encoding: .utf8).split(separator: "\n").map(String.init) {
            print(line)
            for _ in 0..<takes {
                let sound = try await host.speak(line, language: "de", voice: Voice(rawValue: voice) ?? .f1)
                let level = stride(from: 0, to: sound.count - step, by: step).map { i in Double(10 * log10(sound[i..<i + step].reduce(0) { $0 + $1 * $1 } / Float(step) + 1e-12)) }
                let top = level.max() ?? 0, loud = level.lastIndex { $0 > top - 12 } ?? 0, quiet = level.indices.first { $0 > loud && level[$0] < top - 38 } ?? level.count
                var pitch: [String] = []
                for back in stride(from: 48, through: 0, by: -6) {
                    let start = (loud - back) * step, n = rate / 25
                    guard start >= 0, start + n + rate / 90 < sound.count else { pitch.append("-"); continue }
                    var best = 0.0, lag = 0
                    for l in stride(from: rate / 400, to: rate / 90, by: 2) {
                        var a = 0.0, b = 0.0, c = 0.0
                        for i in stride(from: start, to: start + n, by: 3) { let x = Double(sound[i]), y = Double(sound[i + l]); a += x * y; b += x * x; c += y * y }
                        let r = a / (sqrt(b * c) + 1e-9)
                        if r > best + 0.02 { best = r; lag = l }
                    }
                    pitch.append(best > 0.6 ? String(rate / lag) : "-")
                }
                try VoicePlayer.wav(sound + VoiceHost.silence(0.4), rate: rate).write(to: file)
                let heard = try await ears.transcribe(try AudioConverter().resampleAudioFile(file), with: SpeechModel.with(id: "nano"), language: .auto)
                print(String(format: "   %.2f s, drops in %3d ms, pitch %@  | %@", Double(sound.count) / Double(rate), (quiet - loud) * 10, pitch.joined(separator: " "), String(heard.suffix(60))))
            }
        }
    }

    /// How long each part of the start takes and how much memory it keeps, three readings with a pause between them.
    @MainActor public static func start(_ page: URL) async throws {
        let source = PageText(scrolls: false), host = voiceHost
        try await source.open(page)
        print("before: \(memory()) MB")
        for pause in [0.0, 2, 20] {
            try await Task.sleep(for: .seconds(pause))
            var t = Date()
            func lap(_ name: String) { print(String(format: "  %@ %.2f s, %d MB", name, Date().timeIntervalSince(t), memory())); t = Date() }
            print("after a pause of \(Int(pause)) s")
            _ = try await source.look(); lap("text recognition")
            _ = try await host.prepare(); lap("voice model")
            _ = try await host.speak("A short heading", language: "en", voice: .f1); lap("short sentence")
            _ = try await host.speak("This is a much longer sentence, which goes on for quite a while and needs the larger part of the model, so that we see it too, because it takes far more time to say.", language: "en", voice: .f1); lap("long sentence")
        }
        try await Task.sleep(for: .seconds(5)); print("resting: \(memory()) MB")
    }

    /// Reads a web page the way the app reads a window, but silently, and compares it with the text of the page.
    @MainActor public static func read(_ page: URL, at point: CGPoint, scrolls: Bool, translateTo: String? = nil) async throws {
        let words = ReadingWords(dictionary: (ProcessInfo.processInfo.environment["WORDS"] ?? "").split(separator: ",").map(String.init))
        let source = PageText(scrolls: scrolls)
        source.words = words.known
        try await source.open(page)
        // With REAL=1 every passage takes as long as it would aloud, so the gaps between them are real too.
        var seconds = 0.0, sounds = 0, t = Date(), last = Date(), gaps: [Double] = []
        let reader = ReadAloud(host: voiceHost, play: { samples, _ in seconds += Double(samples.count) / VoiceHost.sampleRate; sounds += 1; if sounds == 1 { print(String(format: "first sound after %.2f s", Date().timeIntervalSince(t))) }
            let length = Double(samples.count) / VoiceHost.sampleRate / 1.05, end = Date().addingTimeInterval(ProcessInfo.processInfo.environment["REAL"] == nil ? 0.3 : length)
            if sounds > 1 { gaps.append(Date().timeIntervalSince(last)); if gaps.last! > 0.1 { print(String(format: "    pause of %.2f s", gaps.last!)) } }
            try await Task.sleep(until: .now + .seconds(end.timeIntervalSinceNow)); last = Date() })
        var problem = ""
        reader.onMissing = { problem = "missing: \($0)" }
        if translateTo != nil { reader.onSpoken = { print("    \($1):", $0) } }
        let translation = translateTo.flatMap { to in Languages.apple.map { Translation(target: to, translator: $0) } }
        reader.onProblem = { problem = $0 }
        reader.onPiece = { print($0.endsParagraph ? "¶" : " ", $0.text) }
        t = Date()
        reader.start(source, at: point, voice: .f1, speed: 1.05, words: words, translation: translation)
        await reader.finished()
        print(String(format: "%d passages, %.0f s of sound, made in %.1f s %@", sounds, seconds, Date().timeIntervalSince(t), problem))
        if let longest = gaps.max() { print(String(format: "longest gap %.2f s, %d of %d over 0.1 s", longest, gaps.filter { $0 > 0.1 }.count, gaps.count)) }
    }

    /// Translates a list of texts, and says how long it took and how much memory stays in use afterwards.
    public static func translate(_ model: URL, _ list: URL, _ out: URL) async throws {
        var rows = try JSONSerialization.jsonObject(with: Data(contentsOf: list)) as? [[String: Any]] ?? []
        func memory() -> String {
            var info = task_vm_info_data_t(), size = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / 4)
            _ = withUnsafeMutablePointer(to: &info) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(size)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &size) } }
            return "\(info.resident_size / 1_000_000) MB, \(info.phys_footprint / 1_000_000) MB of its own"
        }
        print("before: \(memory())")
        let host = TranslationHost(lingers: .milliseconds(100)) { try IndexModel(file: model) }, began = Date()
        if ProcessInfo.processInfo.environment["QUIT"] == "loading" { Task { await host.hold("dev") }; try await Task.sleep(for: .milliseconds(60)); exit(0) }
        await host.hold("dev")
        if ProcessInfo.processInfo.environment["QUIT"] == "loaded" { exit(0) }
        if ProcessInfo.processInfo.environment["QUIT"] == "translating" { Task { if (try? await host.translate(String(repeating: "The weather was nice and we went for a walk. ", count: 60), from: "英语", to: "德语")) != nil { print("not stopped") } }; try await Task.sleep(for: .milliseconds(700)); exit(0) }
        print("loaded in \(Int(Date().timeIntervalSince(began) * 1000)) ms: \(memory())")
        var failed = 0
        for i in rows.indices {
            guard let text = rows[i]["text"] as? String, let from = (rows[i]["src"] as? String).flatMap(BetterTranslation.name), let to = (rows[i]["tgt"] as? String).flatMap(BetterTranslation.name) else { continue }
            let started = Date()
            do { rows[i]["hyp"] = try await host.translate(SpokenTimes.digits(text, language: rows[i]["src"] as? String ?? ""), from: from, to: to) } catch { rows[i]["hyp"] = ""; failed += 1; print("failed: \(error) with \(text.count) letters") }
            rows[i]["sec"] = Date().timeIntervalSince(started)
        }
        print("\(rows.count) texts, \(failed) failed: \(memory())")
        await host.release("dev"); try await Task.sleep(for: .seconds(1))
        print("freed: \(memory())")
        try JSONSerialization.data(withJSONObject: ["name": "app", "out": rows] as [String: Any]).write(to: out)
    }

    /// Shows the settings page for a while, to see how macOS asks for a language. Nothing is downloaded unless someone agrees. With  -smallTranslator YES  it's like on a Mac without Apple Intelligence.
    @MainActor public static func download(_ from: String, to: String, seconds: Double = 12) async {
        let name = "saypill-download", store = UserDefaults(suiteName: name)!; defer { store.removePersistentDomain(forName: name) }
        let settings = Settings(store: store, folder: FileManager.default.temporaryDirectory), controller = DictationController(settings: settings)
        settings.readAloud = true; settings.translateTo = to; controller.languages.want(from)
        let window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(controller: controller, page: .reading)))
        window.title = "SayPill"; window.isReleasedWhenClosed = false; window.orderFront(nil)
        try? await Task.sleep(for: .seconds(1.5))
        print("missing: \(controller.languages.missing)")
        controller.languages.asking = from
        for _ in 0..<Int(seconds) {
            try? await Task.sleep(for: .seconds(1))
            print("asking: \(controller.languages.asking ?? "-"), sheet: \(window.attachedSheet.map { "\(Swift.type(of: $0)) \($0.frame.size)" } ?? "none"), windows: \(NSApp.windows.map(\.windowNumber))")
        }
        window.close()
    }

    /// Looks at the real window under a point, or under the mouse. Shows only numbers, never the text.
    @MainActor public static func window(at point: CGPoint?) async throws {
        guard let window = WindowText(under: point ?? WindowText.mouse) else { print("no window there"); return }
        for _ in 0..<3 {
            let t = Date(), (lines, height) = try await window.look(), took = Date().timeIntervalSince(t)
            var path = ReadingPath(lines, at: window.point)
            print(String(format: "%.2f s, %d lines, height %.0f, %d passages from here", took, lines.count, height, path?.take(height: height, final: true).count ?? -1))
        }
    }

    /// Opens a web page in a real window, reads it silently, scrolls it like a person and compares the line with where the page really is. Films only these two windows.
    @MainActor public static func follow(_ page: URL, at point: CGPoint, film: URL?, seconds: Double) async throws {
        NSApplication.shared.setActivationPolicy(.accessory)
        let web = WKWebView(frame: NSRect(x: 0, y: 0, width: 900, height: 640)), window = NSWindow(contentRect: NSRect(x: 120, y: 120, width: 900, height: 640), styleMask: [.titled], backing: .buffered, defer: false)
        // The window lies behind others, and the page would stop drawing there.
        let keep = NSSelectorFromString("_setWindowOcclusionDetectionEnabled:")
        if web.responds(to: keep), let method = web.method(for: keep) { unsafeBitCast(method, to: (@convention(c) (NSObject, Selector, Bool) -> Void).self)(web, keep, false) }
        window.isReleasedWhenClosed = false; window.contentView = web; window.title = "SayPill test"
        // Stays there if someone changes to another desktop meanwhile.
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        if let size = ProcessInfo.processInfo.environment["SIZE"]?.split(separator: "x").compactMap({ Double($0) }), size.count == 2 { window.setContentSize(NSSize(width: size[0], height: size[1])) }
        window.orderBack(nil)  // people go on working meanwhile, so it must never be in their way
        // Outside the screen, except for two points at its edge, so that nobody is disturbed. Films need it in sight.
        if film == nil, let screen = NSScreen.main { window.ignoresMouseEvents = true; window.setFrameOrigin(NSPoint(x: screen.frame.maxX - 2, y: screen.frame.minY - window.frame.height + 2)) }
        if ProcessInfo.processInfo.environment["STRIP"] != nil {  // like an app in full screen, with a part that sticks out at the top
            let strip = NSWindow(contentRect: NSRect(x: window.frame.minX + 10, y: window.frame.maxY - 6, width: window.frame.width - 10, height: 32), styleMask: [.borderless], backing: .buffered, defer: false)
            strip.isReleasedWhenClosed = false; strip.ignoresMouseEvents = true; strip.backgroundColor = .darkGray; window.addChildWindow(strip, ordered: .above)
        }
        web.loadFileURL(page, allowingReadAccessTo: page.deletingLastPathComponent())
        try await Task.sleep(for: .seconds(1))
        if let start = ProcessInfo.processInfo.environment["START"] { _ = try? await web.evaluateJavaScript("window.scrollBy(0, \(start)); 1"); try await Task.sleep(for: .milliseconds(300)) }
        var source = TestWindow(web: web, window: window, point: point)
        let host = voiceHost; _ = try await host.prepare(); await WindowText.prepare(); await host.warmUp()
        var began = Date()
        var starts = { 0.0 }
        let reader = ReadAloud(host: host, play: { samples, speed in
            began = Date().addingTimeInterval(-starts() / speed)
            while Date().timeIntervalSince(began) * speed < Double(samples.count) / VoiceHost.sampleRate { try await Task.sleep(for: .milliseconds(10)) }
        })
        starts = { reader.player.begin }
        source.place = { Double(reader.line.place ?? -1) / window.frame.height }
        reader.line.time = { reader.hears ? Date().timeIntervalSince(began) * 1.05 : 0 }
        reader.player.onSeek = { began = Date().addingTimeInterval(-$0 / 1.05) }
        var problems = 0; reader.onProblem = { print("problem:", $0); problems += 1 }
        var pieces: [String] = []
        reader.onPiece = { pieces.append($0.text); print("         next: \($0.text.prefix(40)), \(Int($0.top))") }
        ReadingLine.isTalking = ProcessInfo.processInfo.environment["TALK"] != nil
        reader.start(source, at: CGPoint(x: point.x, y: point.y + window.frame.height - web.frame.height), voice: .f1, speed: 1.05)
        for _ in 0..<200 where reader.state != .reading { try await Task.sleep(for: .milliseconds(50)) }
        var stream: SCStream?
        if let film, #available(macOS 15, *), let panel = reader.line.panel {
            try await Task.sleep(for: .milliseconds(100))
            let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
            let mine = content.windows.filter { [CGWindowID(window.windowNumber), CGWindowID(panel.windowNumber)].contains($0.windowID) }
            print("filming \(mine.count) windows")
            let display = content.displays.first { $0.frame.intersects(mine[0].frame) }!, setup = SCStreamConfiguration()
            setup.sourceRect = mine[0].frame.offsetBy(dx: -display.frame.minX, dy: -display.frame.minY)
            setup.width = Int(mine[0].frame.width) * 2; setup.height = Int(mine[0].frame.height) * 2; setup.minimumFrameInterval = CMTime(value: 1, timescale: 60); setup.showsCursor = false
            let output = SCRecordingOutputConfiguration(); output.outputURL = film
            let filming = Filming()
            stream = SCStream(filter: SCContentFilter(display: display, including: mine), configuration: setup, delegate: nil)
            try stream!.addRecordingOutput(SCRecordingOutput(configuration: output, delegate: filming)); try await stream!.startCapture()
        }
        func place() async -> Double { (try? await web.evaluateJavaScript("window.scrollY")) as? Double ?? 0 }
        var offset = 0, lost = false, updates = 0
        reader.line.onFollow = { offset = $0.offset; lost = $0.isLost; updates += 1 }
        let first = Date(), used = cpu()
        // The highest place of the word that is heard, and how long it was out of sight.
        var highest = 1.0, gone = 0.0
        let guarding = Task { while !Task.isCancelled { try? await Task.sleep(for: .milliseconds(50)); if reader.state == .reading, reader.hears, let place = reader.line.place { let part = Double(place) / window.frame.height; highest = min(highest, part); if part < 0.05 || part > 1 { gone += 0.05 } } } }
        func check(_ name: String) async { try? await Task.sleep(for: .milliseconds(350)); let real = await place(); print(String(format: "%5.1f s  %@: page %.0f, line %d%@", Date().timeIntervalSince(first), name, real, offset, lost || offset > 5000 ? ", hidden" : abs(real - Double(offset)) > 1.5 ? "  <-- WRONG" : "")) }
        func scroll(_ by: Double, _ time: Double, _ name: String) async {
            var worst = 0.0, done = 0.0, sum = 0.0, n = 0.0; let start = Date()
            while done < abs(by) {
                let t = min(1, Date().timeIntervalSince(start) / time), to = abs(by) * t * t * (3 - 2 * t)
                let part = Int(to) - Int(done); if part != 0 { _ = try? await web.evaluateJavaScript("window.scrollBy(0, \(part * (by < 0 ? -1 : 1))); 1") }; done = to
                let behind = abs(await place() - Double(offset)); worst = max(worst, behind); sum += behind; n += 1
                try? await Task.sleep(for: .milliseconds(8)); if t == 1 { break }
            }
            print(String(format: "         behind while moving: %.0f points on average, %.0f at most", sum / n, worst))
            await check(name)
        }
        await check("start")
        if let jumps = ProcessInfo.processInfo.environment["JUMPS"] {
            // + and - are the arrow keys, a point waits a second, p pauses or goes on. Every sentence has a number, so it's easy to see where it goes.
            func number() -> Int { reader.saying.flatMap { $0.text.components(separatedBy: "since ").dropFirst().first.flatMap { Int($0.prefix { $0.isNumber }) } } ?? -1 }
            func state(_ name: String) async {
                let now = number(), at = reader.line.time(), real = (try? await web.evaluateJavaScript("(()=>{const w=document.createTreeWalker(document.body,4);let t;while(t=w.nextNode()){const i=t.data.indexOf('since \(now)');if(i>=0){const g=document.createRange();g.setStart(t,i);g.setEnd(t,i+6);return g.getBoundingClientRect().bottom}}return -1})()")) as? Double ?? -1
                let place = Double(reader.line.place ?? -1) - Double(window.frame.height - web.frame.height), isFine = reader.line.isShown && place >= real - 30 && place < real + 60 && place > 0 && place < web.frame.height
                print(String(format: "%5.1f s  %@: sentence %d at %.1f s, there %.0f, line %.0f, page %.0f, %@%@", Date().timeIntervalSince(first), name, now, at, real, place, await Self.place(web), reader.line.isShown ? "shown" : "HIDDEN " + reader.line.reason, isFine ? "" : "  <-- LOOK"))
            }
            for key in jumps {
                switch key { case "+": reader.skip(10); case "-": reader.skip(-10); case "p": reader.togglePause(); case ".": try await Task.sleep(for: .seconds(1)); await state("  ·"); continue; default: continue }
                print("KEY \(key)")
            }
        }
        if ProcessInfo.processInfo.environment["CALM"] == nil {
        try await Task.sleep(for: .seconds(3)); await scroll(150, 0.8, "slowly down")
        try await Task.sleep(for: .seconds(2)); await scroll(-120, 0.4, "quickly up")
        try await Task.sleep(for: .seconds(2)); await scroll(420, 0.25, "very quickly down"); await scroll(-420, 0.6, "back")
        let home = window.frame.origin; window.setFrameOrigin(NSPoint(x: home.x - 1, y: home.y + 1)); try await Task.sleep(for: .milliseconds(200)); print("window moved, line follows: \(reader.line.panel?.frame == window.frame)")
        window.setFrameOrigin(home)
        _ = try? await web.evaluateJavaScript("window.scrollBy(0, 900); 1"); await check("jump far away"); try await Task.sleep(for: .seconds(1)); await check("later")
        _ = try? await web.evaluateJavaScript("window.scrollBy(0, -900); 1"); await check("jump back"); try await Task.sleep(for: .seconds(1)); await check("later")
        }
        if ProcessInfo.processInfo.environment["BACK"] != nil {
            // The person scrolls on until the line is gone, and back again: slowly, quickly, and in one jump.
            let way = ProcessInfo.processInfo.environment["BACK"] == "up" ? -1.0 : 1  // "up" needs START
            for (by, time) in [(700.0 * way, 1.5), (1500 * way, 0.4), (1500 * way, 0.02)] {
                try await Task.sleep(for: .seconds(1.5)); let start = await place(); print("line shown before: \(reader.line.isShown)")
                await scroll(by, time, "on"); try await Task.sleep(for: .seconds(1.5)); print("line shown there: \(reader.line.isShown)")
                await scroll(start - (await place()), time < 0.1 ? 1.5 : time, "back"); try await Task.sleep(for: .seconds(1)); await check("later")
                var shown = 0; for _ in 0..<20 { if reader.line.isShown { shown += 1 }; try await Task.sleep(for: .milliseconds(50)) }
                print("LINE SHOWN AGAIN: \(shown) of 20")
            }
        }
        if ProcessInfo.processInfo.environment["WOBBLE"] != nil {
            // Reads on while the person scrolls a little up and down. Every sentence on the page has a number, so the page itself can tell where it really is.
            var rest = 0, missing = 0, wrong = 0, reasons: [String: Int] = [:], turn = 0, seed = UInt64(ProcessInfo.processInfo.environment["WOBBLE"]!) ?? 1
            func random(_ range: ClosedRange<Double>) -> Double { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return range.lowerBound + Double(seed >> 40) / Double(1 << 24) * (range.upperBound - range.lowerBound) }
            let bar = window.frame.height - web.frame.height
            func truth(_ text: String) async -> [Double] {
                let numbers = text.components(separatedBy: "since ").dropFirst().map { String($0.prefix { $0.isNumber }) }.filter { !$0.isEmpty }
                return (try? await web.evaluateJavaScript("(()=>{let r=[];for(const n of \(numbers)){const w=document.createTreeWalker(document.body,4);let t;while(t=w.nextNode()){const i=t.data.indexOf('since '+n);if(i>=0){const g=document.createRange();g.setStart(t,i+6);g.setEnd(t,i+6+n.length);const b=g.getBoundingClientRect(),v=window.visualViewport;if(v.scale<1.01)r.push(b.bottom*\(web.pageZoom));else if(b.left>v.offsetLeft&&b.right<v.offsetLeft+v.width)r.push((b.bottom-v.offsetTop)*v.scale*\(web.pageZoom));break}}}return r})()")) as? [Double] ?? []
            }
            let home = await place()
            while Date().timeIntervalSince(first) < seconds, reader.state != .stopped {
                turn += 1
                let bursts = Int(random(1...5))
                for burst in 0..<bursts {
                    // Around the word that is read, so that it stays in sight.
                    let word = Double(reader.line.passage > 0 && reader.line.passage <= pieces.count ? (await truth(pieces[reader.line.passage - 1])).first ?? 300 : 300)
                    let isAway = burst < bursts - 1 && random(0...1) < 0.35  // some way off, and back
                    let by = isAway ? random(-1800...1800) : word - random(110...(web.frame.height - 160)), begin = Date(), time = random(0.12...0.6); var done = 0.0
                    while true { let t = min(1, Date().timeIntervalSince(begin) / time), part = Int(by * t) - Int(done); if part != 0 { _ = try? await web.evaluateJavaScript("window.scrollBy(0, \(part)); 1"); reader.personScrolled() }; done = by * t; if t == 1 { break }; try? await Task.sleep(for: .milliseconds(12)) }
                    try await Task.sleep(for: .milliseconds(Int(random(20...350))))
                }
                if let zooms = ProcessInfo.processInfo.environment["ZOOM"]?.split(separator: ",").map({ Double($0)! }) {
                    let zoom = zooms[turn % zooms.count]
                    if ProcessInfo.processInfo.environment["PINCH"] != nil {
                        // Two fingers on the trackpad: the page only gets bigger, its lines stay the same.
                        web.allowsMagnification = true
                        let from = Double(web.magnification)
                        for step in 1...12 { web.setMagnification(from + (zoom - from) * Double(step) / 12, centeredAt: CGPoint(x: point.x, y: 300)); try await Task.sleep(for: .milliseconds(30)) }
                    } else { web.pageZoom = zoom }
                    if zooms.contains(-1) { web.pageZoom = 1; window.setContentSize(NSSize(width: turn % 2 == 0 ? 1100 : 900, height: 760)) }
                    try await Task.sleep(for: .milliseconds(300))
                    let word = Double(reader.line.passage > 0 && reader.line.passage <= pieces.count ? (await truth(pieces[reader.line.passage - 1])).first ?? 300 : 300)
                    _ = try? await web.evaluateJavaScript("window.scrollBy(0, \(word - 300)); 1"); reader.personScrolled()
                    try await Task.sleep(for: .milliseconds(1500))
                }
                try await Task.sleep(for: .milliseconds(500))
                for _ in 0..<Int(random(8...30)) {
                    try await Task.sleep(for: .milliseconds(50))
                    let now = reader.line.passage
                    guard reader.state == .reading, reader.hears, now > 0, now <= pieces.count else { continue }
                    let real = await truth(pieces[now - 1])
                    guard !real.isEmpty, now == reader.line.passage, real.allSatisfy({ $0 > 80 && $0 < web.frame.height - 140 }) else { continue }
                    rest += 1
                    if !reader.line.isShown { missing += 1; reasons[reader.line.reason, default: 0] += 1 }
                    else if let place = reader.line.place, let low = real.min(), let high = real.max(), Double(place) - bar < low - 45 || Double(place) - bar > high + 45 {
                        // The page can be ahead of what is drawn. What people see decides.
                        let numbers = pieces[now - 1].components(separatedBy: "since ").dropFirst().map { String($0.prefix { $0.isNumber }) }
                        guard let (picture, size) = try? await source.capture(sharp: true), let lines = try? await source.lines(in: picture, size: size), now == reader.line.passage, let place = reader.line.place else { continue }
                        let seen = lines.filter { line in numbers.contains { line.text.contains("since " + $0) } }.map { Double($0.box.maxY) }
                        if let low = seen.min(), let high = seen.max(), Double(place) < low - 45 || Double(place) > high + 45 { wrong += 1; reasons["off by \(Int(Double(place) - high))", default: 0] += 1; print("         WRONG: \(pieces[now - 1]) \(seen) \(place)") }
                    }
                }
            }
            print("WOBBLE from \(Int(home)), \(turn) turns, \(pieces.count) passages: missing \(missing) of \(rest), wrong place \(wrong), \(reasons)")
        }
        if ProcessInfo.processInfo.environment["AGAINST"] != nil {
            // As soon as SayPill has scrolled, the person goes back up, twice.
            for _ in 0..<2 {
                var was = await place()
                for _ in 0..<600 { let now = await place(); if now > was + 20 { break }; was = now; try await Task.sleep(for: .milliseconds(100)) }
                try await Task.sleep(for: .milliseconds(3500)); await scroll(-260, 0.5, "the person goes back")
                let mine = await place()
                for _ in 0..<5 { try await Task.sleep(for: .seconds(1)); let now = await place(); print(String(format: "         one second later: page %.0f, word at %.0f %%%@", now, (reader.line.place ?? -1) / window.frame.height * 100, abs(now - mine) > 2 ? "  <-- moved" : "")) }
            }
        }
        while Date().timeIntervalSince(first) < seconds, reader.state != .stopped { try await Task.sleep(for: .seconds(2)); await check(String(format: "reading at %.0f %%", (reader.line.place ?? -1) / window.frame.height * 100)) }
        let took = Date().timeIntervalSince(first)
        guarding.cancel(); print(String(format: "highest place of the word: %.0f %% of the window, out of sight for %.1f s", highest * 100, gone))
        print(String(format: "%.0f pictures in a second, processor %.0f %% (voice included)", Double(updates) / took, (cpu() - used) / took * 100))
        try? await stream?.stopCapture(); try await Task.sleep(for: .milliseconds(500))
        reader.stop(); window.close()
    }
    @MainActor private static func place(_ web: WKWebView) async -> Double { (try? await web.evaluateJavaScript("window.scrollY")) as? Double ?? 0 }
    private static func cpu() -> Double { var r = rusage(); getrusage(RUSAGE_SELF, &r); return Double(r.ru_utime.tv_sec + r.ru_stime.tv_sec) + Double(r.ru_utime.tv_usec + r.ru_stime.tv_usec) / 1e6 }
    @available(macOS 15, *) private final class Filming: NSObject, SCRecordingOutputDelegate { func recordingOutput(_ output: SCRecordingOutput, didFailWithError error: any Error) { print("film:", error.localizedDescription) } }
    /// Pictures of the first two seconds of reading, 30 in a second, from a window outside the screen. DARK=1, STILL=1 for less motion. SKIP=1.5,-3 skips ahead after 1.5 s and back after 3.
    @MainActor public static func readingStart(_ folder: URL) async throws {
        NSApplication.shared.setActivationPolicy(.accessory)
        let environment = ProcessInfo.processInfo.environment, isDark = environment["DARK"] != nil
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 300), styleMask: [.borderless], backing: .buffered, defer: false), text = NSTextView(frame: NSRect(x: 0, y: 0, width: 560, height: 300))
        text.string = "The library opens at nine on Monday. You can bring your books back to any desk, or put them in the box outside. If you need more time, call us before the last day.\n\nOn Thursday there is a reading for children in the big hall. It starts at four, and everybody is welcome."
        text.font = .systemFont(ofSize: 20); text.textContainerInset = NSSize(width: 24, height: 24); text.backgroundColor = isDark ? .black : .white; text.textColor = isDark ? .white : .black
        window.isReleasedWhenClosed = false; window.contentView = text; window.ignoresMouseEvents = true
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        if let screen = NSScreen.main { window.setFrameOrigin(NSPoint(x: screen.frame.maxX - 2, y: screen.frame.minY - 298)) }
        window.orderBack(nil)
        try await Task.sleep(for: .milliseconds(500))
        func picture(of view: NSView) -> NSBitmapImageRep {
            let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1120, pixelsHigh: 600, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
            image.size = NSSize(width: 560, height: 300); view.cacheDisplay(in: view.bounds, to: image); return image
        }
        struct Page: FollowedSource {
            let id: CGWindowID, picture: CGImage
            func capture(sharp: Bool) async throws -> (picture: CGImage, size: CGSize) { (picture, CGSize(width: 560, height: 300)) }
            func lines(in picture: CGImage, size: CGSize) async throws -> [ScreenLine] { try await WindowText.lines(in: picture, size: size) }
            func look() async throws -> (lines: [ScreenLine], height: CGFloat) { let (picture, size) = try await capture(sharp: true); return (try await lines(in: picture, size: size), size.height) }
            func scroll(by points: CGFloat, until stopped: () -> Bool) async -> Bool { false }
        }
        let host = voiceHost; _ = try await host.prepare()
        await WindowText.prepare()
        let page = picture(of: text).cgImage!
        let before = Date(); print("lines:", try await WindowText.lines(in: page, size: CGSize(width: 560, height: 300)).count, "in", Date().timeIntervalSince(before))
        try NSBitmapImageRep(cgImage: page).representation(using: .png, properties: [:])!.write(to: folder.deletingLastPathComponent().appendingPathComponent("page.png"))
        var heard: Date?, said: Date?
        let reader = ReadAloud(host: host, play: { samples, _ in said = Date(); defer { said = nil }; try await Task.sleep(for: .seconds(Double(samples.count) / VoiceHost.sampleRate)) })
        reader.onChange = { print("state:", $0); if $0 == .reading, heard == nil { heard = Date() } }
        reader.onPiece = { print("piece:", $0.text.prefix(40)) }
        reader.line.time = { said.map { Date().timeIntervalSince($0) } ?? 0 }
        var skips = (environment["SKIP"] ?? "").split(separator: ",").compactMap { Double($0) }, over = (skips.last.map(abs) ?? 0) + (skips.isEmpty ? 1.2 : 3)
        reader.onProblem = { print("problem:", $0) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let began = Date(), point = skips.isEmpty ? CGPoint(x: 260, y: 90) : CGPoint(x: 160, y: 40)
        reader.start(Page(id: CGWindowID(window.windowNumber), picture: page), at: point, voice: .f1, speed: 1.05)
        if environment["STILL"] != nil { reader.line.start(Page(id: CGWindowID(window.windowNumber), picture: page), at: point, reduceMotion: true) }
        print("panel after \(Int(Date().timeIntervalSince(began) * 1000)) ms, visible \(reader.line.panel?.isVisible == true)")
        var shots: [(Int, CGImage)] = [], end = began.addingTimeInterval(8)
        while Date() < end {
            if let heard { end = heard.addingTimeInterval(over); if let next = skips.first, Date().timeIntervalSince(heard) > abs(next) { skips.removeFirst(); print("skips after \(Int(Date().timeIntervalSince(began) * 1000)) ms"); reader.skip(next < 0 ? -10 : 10) } }
            if let layer = reader.line.panel?.contentView?.layer, let context = CGContext(data: nil, width: 1120, height: 600, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
                context.draw(page, in: CGRect(x: 0, y: 0, width: 1120, height: 600)); context.scaleBy(x: 2, y: 2); layer.render(in: context)
                shots.append((Int(Date().timeIntervalSince(began) * 1000), context.makeImage()!))
            }
            try await Task.sleep(for: .milliseconds(30))
        }
        print("voice after \(heard.map { Int($0.timeIntervalSince(began) * 1000) } ?? -1) ms, longest gap \(zip(shots, shots.dropFirst()).map { $1.0 - $0.0 }.max() ?? 0) ms, \(shots.count) pictures")
        reader.stop(); window.close()
        for (time, shot) in shots { try NSBitmapImageRep(cgImage: shot).representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent(String(format: "%05d.png", time))) }
    }
    @MainActor private struct TestWindow: FollowedSource {
        let web: WKWebView, id: CGWindowID, camera: WindowCamera
        var place: () async -> Double = { 0 }
        init(web: WKWebView, window: NSWindow, point: CGPoint) { self.web = web; id = CGWindowID(window.windowNumber); camera = WindowCamera(id) }
        func capture(sharp: Bool) async throws -> (picture: CGImage, size: CGSize) { try await camera.capture(sharp: sharp) }
        func finish() { camera.finish() }
        func lines(in picture: CGImage, size: CGSize) async throws -> [ScreenLine] { try await WindowText.lines(in: picture, size: size) }
        func look() async throws -> (lines: [ScreenLine], height: CGFloat) { let (p, s) = try await capture(sharp: true); return (try await lines(in: p, size: s), s.height) }
        func scroll(by points: CGFloat, until stopped: () -> Bool) async -> Bool { print("         SayPill scrolls \(Int(points)), the text was at \(Int((await place()) * 100)) % of the window"); await WindowText.glide(points, until: stopped) { part in _ = try? await web.evaluateJavaScript("window.scrollBy(0, \(part)); 1") }; return true }
    }

    @MainActor private final class PageText: NSObject, TextSource, WKNavigationDelegate {
        private let web = WKWebView(frame: NSRect(x: 0, y: 0, width: 1200, height: 800)), scrolls: Bool
        private var loaded: CheckedContinuation<Void, Never>?
        var words: [String] = []
        init(scrolls: Bool) { self.scrolls = scrolls }
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { loaded?.resume(); loaded = nil }
        func open(_ page: URL) async throws {
            web.navigationDelegate = self
            await withCheckedContinuation { loaded = $0; web.loadFileURL(page, allowingReadAccessTo: page.deletingLastPathComponent()) }
            try await Task.sleep(for: .milliseconds(800))
        }
        func picture() async throws -> CGImage { try await web.takeSnapshot(configuration: nil).cgImage(forProposedRect: nil, context: nil, hints: nil)! }
        func look() async throws -> (lines: [ScreenLine], height: CGFloat) {
            let picture = try await web.takeSnapshot(configuration: nil).cgImage(forProposedRect: nil, context: nil, hints: nil)!
            return (try await WindowText.lines(in: picture, size: web.bounds.size, words: words), web.bounds.height)
        }
        private func place() async -> Double { (try? await web.evaluateJavaScript("window.scrollY")) as? Double ?? 0 }
        func scroll(by points: CGFloat, until stopped: () -> Bool) async -> Bool {
            guard scrolls else { return false }
            var parts = 0
            let start = Date(), before = await place()
            await WindowText.glide(points) { part in parts += 1; _ = try? await web.evaluateJavaScript("window.scrollBy(0, \(part)); 1") }
            print(String(format: "    scrolled %.0f of 800 points in %.1f s, %d parts", await place() - before, Date().timeIntervalSince(start), parts))
            return scrolls
        }
    }

    /// Prints each clip's waveform as text, one character per 0.1 s.
    public static func waveforms(_ folder: URL) throws {
        let marks = Array(" .:-=+*#%@"), converter = AudioConverter()
        for file in try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).filter({ $0.pathExtension == "wav" }).sorted(by: { $0.path < $1.path }) {
            let audio = try converter.resampleAudioFile(file)
            var scale = LevelScale()
            let line = stride(from: 0, to: audio.count - 1600, by: 1600).map { marks[min(9, Int(scale.level(Array(audio[$0..<($0 + 1600)])) * 10))] }
            print(file.lastPathComponent.padding(toLength: 20, withPad: " ", startingAt: 0), "|" + String(line) + "|")
        }
    }

    /// Every picture of the short films in the setup, 20 for a second.
    @MainActor public static func demos(to folder: URL, only: [String] = []) throws {
        func save(_ view: some View, _ place: URL, _ n: Int) throws {
            let renderer = ImageRenderer(content: view); renderer.scale = 2
            guard let picture = renderer.cgImage else { return }
            try NSBitmapImageRep(cgImage: picture).representation(using: .png, properties: [:])!.write(to: place.appendingPathComponent(String(format: "%04d.png", n)))
        }
        for name in ["welcome"] + Clip.allCases.map(\.rawValue) where only.isEmpty || only.contains(name) {
            let place = folder.appendingPathComponent(name), clip = Clip(rawValue: name)
            try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
            for n in 0..<Int((clip?.length ?? WelcomeScene.length) * 20) {
                if let clip { try save(FilmScene(clip: clip, t: Double(n) / 20), place, n) } else { try save(WelcomeScene(t: Double(n) / 20), place, n) }
            }
        }
    }

    /// Films one page of the real setup while it plays, outside the screen. The microphone stays off.
    @MainActor public static func film(step number: Int, seconds: Double, to file: URL) async throws {
        let name = "saypill-film-\(UUID())", store = UserDefaults(suiteName: name)!, temp = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        defer { store.removePersistentDomain(forName: name); try? FileManager.default.removeItem(at: temp) }
        InputSource.isAvailable = true; NSApplication.shared.appearance = NSAppearance(named: .aqua)
        let step = SetupModel.Step(rawValue: number)!, controller = DictationController(settings: Settings(store: store, folder: temp)), setup = SetupModel(controller: controller, from: step)
        controller.micAllowed = false; controller.keysAllowed = false; controller.inputAdded = false; controller.fullAccess = false; controller.fnUse = .nothing
        let host = NSHostingView(rootView: SetupView(setup: setup)), window = NSWindow(contentRect: CGRect(origin: CGPoint(x: -9000, y: -9000), size: SetupView.size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false; window.contentView = host; window.orderBack(nil); defer { window.orderOut(nil) }
        controller.watching = false
        let size = CGSize(width: SetupView.size.width * 2, height: SetupView.size.height * 2), writer = try AVAssetWriter(outputURL: file, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: size.width, AVVideoHeightKey: size.height, AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 6_000_000]])
        input.expectsMediaDataInRealTime = true
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: size.width, kCVPixelBufferHeightKey as String: size.height])
        writer.add(input); writer.startWriting(); writer.startSession(atSourceTime: .zero)
        let start = Date(); var n = 0
        while case let now = Date().timeIntervalSince(start), now < seconds {
            if step == .permissions { controller.micAllowed = now > 0.8; controller.keysAllowed = now > 1.6; controller.inputAdded = now > 2.4 }
            if step == .languages { controller.downloads = [controller.settings.model.id: min(1, now / seconds * 1.1)] }
            if step == .microphone { setup.hear(now < 0.6 ? 0.02 : Float(0.25 + 0.7 * abs(sin(now * 7) * sin(now * 2.3)))) }
            if step == .practice { controller.practiced = [] }
            var buffer: CVPixelBuffer?
            if input.isReadyForMoreMediaData, let pool = adaptor.pixelBufferPool, CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer) == kCVReturnSuccess, let buffer {
                let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
                image.size = SetupView.size; host.cacheDisplay(in: host.bounds, to: image)
                CVPixelBufferLockBaseAddress(buffer, [])
                CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)?.draw(image.cgImage!, in: CGRect(origin: .zero, size: size))
                CVPixelBufferUnlockBaseAddress(buffer, [])
                if adaptor.append(buffer, withPresentationTime: CMTime(seconds: now, preferredTimescale: 600)) { n += 1 }
            }
            try await Task.sleep(for: .milliseconds(12))
        }
        input.markAsFinished(); await writer.finishWriting()
        print(step, n, "pictures in", seconds, "s", writer.status == .completed ? "ok" : "failed: \(String(describing: writer.error))")
    }

    /// Sample chats as web pages: which language is found, and what a dictation becomes in it.
    @MainActor public static func samples(_ folder: URL, say: String) async throws {
        let warm = Date(); await WindowText.prepare(); print(String(format: "prepared in %.1f s", Date().timeIntervalSince(warm)))
        for file in try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).filter({ $0.pathExtension == "html" }).sorted(by: { $0.path < $1.path }) {
            let page = PageText(scrolls: false)
            try await page.open(file)
            let picture = try await page.picture(), size = CGSize(width: 1200, height: 800), start = Date()
            let lines = try await WindowText.lines(in: picture, size: size), columns = ChatLanguage.columns(of: picture, size: size)
            let caret = file.lastPathComponent.contains("caret") ? CGPoint(x: 760, y: 420) : nil
            let found = ChatLanguage.find(in: lines, columns: columns, size: size, caret: caret), looked = Date().timeIntervalSince(start)
            var text = "-"
            if let found, let translator = Languages.apple, let own = ChatLanguage.spoken(say, chosen: .auto), Translation.base(own) != Translation.base(found) {
                let state = await translator.state(from: own, to: found)
                text = state == .ready ? (try? await ChatLanguage.translate(say, from: own, to: found, with: translator)) ?? "failed" : "\(state)"
            }
            print(file.deletingPathExtension().lastPathComponent.padding(toLength: 18, withPad: " ", startingAt: 0), found ?? "nil", String(format: "%.0f ms, with translation %.0f ms", looked * 1000, Date().timeIntervalSince(start) * 1000), columns.map { "\(Int($0.lowerBound))-\(Int($0.upperBound))" }, text.debugDescription)
        }
    }

    /// Only in this tool's own cache, never in SayPill's.
    @MainActor public static func repair() async throws {
        let cache = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("saypill-dev/com.apple.e5rt.e5bundlecache")
        func timed(_ name: String, _ work: () async -> Bool) async { let start = Date(), works = await work(); print(name, works ? "works" : "FAILS", String(format: "%.1f s", Date().timeIntervalSince(start))) }
        await timed("at first") { await WindowText.prepare(repairs: false) }
        let files = FileManager.default.enumerator(at: cache, includingPropertiesForKeys: [.isRegularFileKey])?.compactMap { $0 as? URL }.filter { (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true } ?? []
        for file in files { try FileManager.default.removeItem(at: file) }
        print("removed", files.count, "files")
        await timed("without the repair") { await WindowText.prepare(repairs: false) }
        await timed("with the repair") { await WindowText.prepare() }
        await timed("afterwards") { await WindowText.prepare(repairs: false) }
    }

    /// Which language the open windows are in. Prints the app, the language and the time, never what is there.
    @MainActor public static func chats() async throws {
        await WindowText.prepare()
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            guard let window = ChatWindow(of: app) else { continue }
            let start = Date(), found = await window.language(caret: nil)
            print((app.localizedName ?? "?").padding(toLength: 20, withPad: " ", startingAt: 0), found ?? "not clear", "\(Int(Date().timeIntervalSince(start) * 1000)) ms")
        }
    }

    @MainActor public static func render(to folder: URL) throws {
        let name = "saypill-render", store = UserDefaults(suiteName: name)!, temp = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
        defer { store.removePersistentDomain(forName: name); try? FileManager.default.removeItem(at: temp) }
        let settings = Settings(store: store, folder: temp), controller = DictationController(settings: settings)
        settings.history = [HistoryEntry(date: Date(), text: "Sounds good, let’s do it tomorrow morning.")]
        for v in [0.1, 0.3, 0.7, 0.9, 0.5, 0.2, 0.4, 0.8, 1, 0.6, 0.3, 0.5, 0.2, 0.1] as [Float] { controller.meter.push(v) }
        let phases: [(String, DictationController.Phase)] = [("idle", .idle), ("hold", .recording(handsFree: false)), ("handsfree", .recording(handsFree: true)),
            ("working", .working), ("preparing", .preparing), ("message", .message(String(localized: "SayPill doesn’t type into password fields"))),
            ("missing", .message(String(localized: "Missing language: \(Translation.name("tr")). Download it in Settings."))), ("paste", .pasteYourself(String(localized: "Couldn’t type here. Click a text field and paste:"))), ("perhaps", .pasteYourself(String(localized: "Text didn’t arrive? Click a text field and paste:"))), ("allow", .pasteYourself(String(localized: "SayPill can’t type yet. Paste it yourself:"))),
            ("read1", .reading(.preparing)), ("read2", .reading(.reading)), ("paused", .reading(.paused)), ("read3", .reading(.waitingForScroll))]
        NSApplication.shared.appearance = NSAppearance(named: .aqua)
        let sheet = VStack(spacing: 14) {
            ForEach(phases, id: \.0) { item in
                let c = { () -> DictationController in let c = DictationController(settings: settings); if case .pasteYourself = item.1 { c.show(item.1, seconds: 7) } else { c.phase = item.1 }; controller.meter.levels.forEach(c.meter.push); return c }()
                BarView(controller: c)
            }
        }.padding(24).background(LinearGradient(colors: [.white, .blue.opacity(0.5)], startPoint: .leading, endPoint: .trailing))
        try save(sheet, folder.appendingPathComponent("bar.png"))
        // Dictations that come out in another language.
        let start = Output(recent: ["es"], usual: ["en", "de", "ja"], available: ["es", "en", "de", "ja"])
        func output(_ change: (inout Output) -> Void) -> Output { var o = start; change(&o); return o }
        let hold = DictationController.Phase.recording(handsFree: false), free = DictationController.Phase.recording(handsFree: true)
        let outputs: [(DictationController.Phase, Output)] = [(hold, output { $0.name(true) }), (hold, start), (hold, output { $0.find("de") }), (hold, output { $0.find("de"); $0.name(false) }), (hold, output { $0.isOver = true }), (hold, output { $0.toggle() }), (hold, output { $0.find("de"); $0.toggle() }), (hold, output { $0.find("de"); $0.choose(nil) }),
            (free, output { $0.find("de") }), (free, output { $0.find("de"); $0.name(false) }), (free, output { $0.find("ja"); $0.move(1); $0.move(1) }), (.translated("de", own: false), Output()), (.translated("de", own: false, open: true), Output()), (.translated("de", own: true), Output()), (.translated("de", own: true, open: true), Output())]
        try save(VStack(spacing: 14) {
            ForEach(outputs.indices, id: \.self) { n in
                BarView(controller: { () -> DictationController in let c = DictationController(settings: settings); c.phase = outputs[n].0; c.output = outputs[n].1; controller.meter.levels.forEach(c.meter.push); return c }())
            }
        }.padding(24).background(LinearGradient(colors: [.white, .blue.opacity(0.5)], startPoint: .leading, endPoint: .trailing)), folder.appendingPathComponent("translate.png"))
        // Emojis below the pill, waiting in it, and all of them.
        let withEmojis: [(DictationController.Phase, Output)] = [(hold, Output()), (hold, { var o = Output(); o.waiting = ["🎉"]; return o }()), (free, { var o = Output(); o.waiting = ["🎉", "❤️"]; return o }()), (free, { var o = Output(); o.waiting = ["🎉", "❤️", "👍🏽", "🔥", "😂"]; return o }()),
            (free, output { $0.find("de"); $0.name(false); $0.waiting = ["❤️"] }), (hold, output { $0.find("de"); $0.toggle(); $0.waiting = ["❤️"] })]
        try save(VStack(spacing: 14) {
            ForEach(withEmojis.indices, id: \.self) { n in BarView(controller: { () -> DictationController in let c = DictationController(settings: settings); c.phase = withEmojis[n].0; c.output = withEmojis[n].1; controller.meter.levels.forEach(c.meter.push); return c }()) }
        }.padding(24).background(LinearGradient(colors: [.white, .blue.opacity(0.5)], startPoint: .leading, endPoint: .trailing)), folder.appendingPathComponent("emojis.png"))
        // After three taps: only emojis.
        try save(VStack(spacing: 14) {
            ForEach([0, 3, -1], id: \.self) { n in BarView(controller: { () -> DictationController in let c = DictationController(settings: settings); c.openEmojis(); if n < 0 { c.pick(settings.emojis.shown[0]) } else { for _ in 0..<n { c.moveEmoji(1) } }; return c }()) }
        }.padding(24).background(LinearGradient(colors: [.white, .blue.opacity(0.5)], startPoint: .leading, endPoint: .trailing)), folder.appendingPathComponent("onlyemojis.png"))
        // A clicked emoji on its way up.
        try save(HStack(spacing: 10) {
            ForEach([0.0, 0.08, 0.2, 0.4, 0.6, 0.8], id: \.self) { t in
                BarView(controller: { () -> DictationController in let c = DictationController(settings: settings); c.phase = hold; controller.meter.levels.forEach(c.meter.push); if t > 0 { c.output.waiting = ["❤️"] }; return c }()).fixedSize().overlay(alignment: .bottomLeading) {
                    let look = RisingEmoji.look(t)
                    Text(verbatim: "❤️").font(.system(size: 18 * 1.6)).fixedSize().scaleEffect(look.scale / 1.6).opacity(look.opacity).position(x: (BarView.size(for: hold).width - EmojiRow.width) / 2 + EmojiRow.first + EmojiRow.place * 1.5, y: 44 + EmojiRow.height / 2 - look.up)
                }
            }
        }.padding(24).padding(.top, 40).background(LinearGradient(colors: [.white, .blue.opacity(0.5)], startPoint: .leading, endPoint: .trailing)), folder.appendingPathComponent("rising.png"))
        // A list only draws itself in a window. This one is never shown.
        let picker = NSHostingView(rootView: EmojiPicker(controller: controller).padding(24).background(.white)), hidden = NSWindow(contentRect: NSRect(x: 0, y: 0, width: EmojiPicker.size.width + 48, height: EmojiPicker.size.height + 48), styleMask: .borderless, backing: .buffered, defer: false)
        hidden.contentView = picker; picker.layoutSubtreeIfNeeded(); RunLoop.main.run(until: Date().addingTimeInterval(0.6))
        if let image = picker.bitmapImageRepForCachingDisplay(in: picker.bounds) { picker.cacheDisplay(in: picker.bounds, to: image); try image.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent("picker.png")) }
        // Nothing is heard, and a dictation that couldn't be written.
        let deaf = { () -> Output in var o = Output(); o.isDeaf = true; return o }(), both = output { $0.isDeaf = true; $0.find("de"); $0.name(false) }
        let trouble: [(DictationController.Phase, Output)] = [(hold, deaf), (free, deaf), (hold, both), (free, both), (.unwritten, Output()), (.screenNotAllowed, Output()), (.preparing, Output()), (.patience(BarView.preparing), Output()), (.patience(String(localized: "Translating. This can take a minute.")), Output()), (.patience(String(localized: "Translating. This can take a few minutes.")), Output()), (.message(String(localized: "A part couldn’t be written: \(Transcript.gap)")), Output())]
        try save(VStack(spacing: 14) {
            ForEach(trouble.indices, id: \.self) { n in BarView(controller: { () -> DictationController in let c = DictationController(settings: settings); c.phase = trouble[n].0; c.output = trouble[n].1; return c }()) }
        }.padding(24).background(LinearGradient(colors: [.white, .blue.opacity(0.5)], startPoint: .leading, endPoint: .trailing)), folder.appendingPathComponent("trouble.png"))
        // Reading: translated at first, later, under the mouse, with the row, switched off, in the right language already, and paused.
        let reads = { (to: String?, isOn: Bool, change: (inout Output) -> Void) -> Output in var o = Output(reading: ReadingTranslation(from: "es", to: to, isOn: isOn, canStop: true), recent: [], usual: ["en", "de", "fr"], available: ["en", "de", "fr", "es"]); change(&o); return o }
        let tags: [(ReadingState, Output)] = [(.reading, reads("de", true) { $0.name(true) }), (.reading, reads("de", true) { _ in }), (.reading, reads("de", true) { $0.isOver = true }), (.reading, reads("de", true) { $0.toggleRow() }), (.reading, reads("de", true) { $0.toggle() }), (.reading, reads(nil, false) { $0.name(true) }), (.paused, reads("de", true) { _ in })]
        try save(VStack(spacing: 14) {
            ForEach(tags.indices, id: \.self) { n in
                BarView(controller: { () -> DictationController in let c = DictationController(settings: settings); controller.meter.levels.forEach(c.meter.push); return c }(), stage: BarStage(.reading(tags[n].0), tags[n].1), openSettings: {})
            }
        }.padding(24).background(LinearGradient(colors: [.white, .blue.opacity(0.5)], startPoint: .leading, endPoint: .trailing)), folder.appendingPathComponent("reading-tag.png"))
        let jumps: [(ReadingState, Output, Bool)] = [(.reading, reads("de", true) { _ in }, false), (.reading, reads("de", true) { _ in }, true), (.reading, Output(), false), (.waitingForScroll, Output(), true), (.reading, reads("de", true) { $0.toggleRow() }, false)]
        for (name, direction) in [("jumps", LayoutDirection.leftToRight), ("jumps-rtl", .rightToLeft)] {
            try save(VStack(spacing: 14) {
                ForEach(jumps.indices, id: \.self) { n in
                    BarView(controller: { () -> DictationController in let c = DictationController(settings: settings); controller.meter.levels.forEach(c.meter.push); return c }(), stage: { () -> BarStage in let s = BarStage(.reading(jumps[n].0), jumps[n].1); s.jump = Jump(isBack: jumps[n].2, at: .distantPast); return s }(), openSettings: {})
                }
            }.environment(\.layoutDirection, direction).padding(24).background(LinearGradient(colors: [.white, .blue.opacity(0.5)], startPoint: .leading, endPoint: .trailing)), folder.appendingPathComponent("\(name).png"))
        }
        // No voice here speaks the language of the text: the row, what it offers, and a language without any voice.
        var chinese = Output(reading: ReadingTranslation(from: "zh", to: "en", isOn: true, canStop: false), recent: [], usual: ["de", "pt"], available: ["en", "de", "pt"]); chinese.toggleRow()
        let voices = [chinese] + [MissingVoice.download("zh"), .loading("zh"), .failed("zh"), .none("th"), .big("hu"), .loadingBig("hu"), .failedBig("hu")].map { var o = chinese; o.offer($0); return o }
        try save(VStack(spacing: 18) {
            ForEach(voices.indices, id: \.self) { n in
                BarView(controller: { () -> DictationController in let c = DictationController(settings: settings); controller.meter.levels.forEach(c.meter.push); c.downloads[KokoroPack.chinese.id] = 0.45; c.downloads[BetterTranslation.model.id] = 0.12; return c }(), stage: BarStage(.reading(.reading), voices[n]), openSettings: {})
            }
        }.padding(24).background(LinearGradient(colors: [.white, .blue.opacity(0.5)], startPoint: .leading, endPoint: .trailing)), folder.appendingPathComponent("voice-offer.png"))
        let idle = HStack(spacing: 0) {
            ForEach([Color.white, Color(white: 0.5), Color(white: 0.12), .black, .blue], id: \.self) { BarView(controller: DictationController(settings: settings)).padding(14).background($0) }
        }
        try save(idle, folder.appendingPathComponent("idle.png"))
        InputSource.isAvailable = true
        controller.micAllowed = true; controller.keysAllowed = false; controller.inputAdded = false; controller.fullAccess = false
        let updates = Updates(info: ["SUFeedURL": "", "SUPublicEDKey": ""], start: false)
        VersionNews.all = VersionNews.read((try? String(contentsOfFile: "WHATS_NEW.md", encoding: .utf8)) ?? "")
        for page in SettingsView.Page.allCases { try save(SettingsView(controller: controller, updates: updates, page: page), folder.appendingPathComponent("settings-\(page.rawValue).png")) }
        try save(WhatsNewList(all: VersionNews.all, current: VersionNews.all.first?.version ?? "").padding(24).frame(width: 520), folder.appendingPathComponent("whats-new.png"))
        // The languages: one, two with a model on its way, and a failed download.
        try save(VStack(spacing: 0) {
            ForEach(0..<3) { n in
                Form { LanguagesPage(controller: { let c = DictationController(settings: settings); c.isHere = { $0.id == "nano" }; if n > 0 { c.speak([.de, .hu]) }; if n == 1 { c.downloads[SpeechModel.all[1].id] = 0.4 }; if n == 2 { c.downloadProblem = String(localized: "The speech model is missing") }; return c }()) }
                    .formStyle(.grouped).frame(width: 580, height: 620)
            }
        }, folder.appendingPathComponent("spoken-language.png"))
        Film.standsStill = true
        settings.recognizesChat = true; controller.screenAllowed = false
        try save(SetupView(setup: SetupModel(controller: controller, from: .translation)), folder.appendingPathComponent("setup-translation-on.png"))
        settings.translatesDictation = true; controller.missingPair = LanguagePair(from: "en", to: "ja")
        try save(Form { DictationTranslation(controller: controller) }.formStyle(.grouped).frame(width: 560, height: 470), folder.appendingPathComponent("settings-translation.png"))
        settings.recognizesChat = false; controller.missingPair = nil
        for step in SetupModel.Step.allCases {
            let setup = SetupModel(controller: controller, from: step)
            if step == .microphone { setup.heard = true; for v in [0.1, 0.4, 0.8, 0.5, 0.2, 0.6, 0.9, 0.4, 0.2] as [Float] { setup.meter.push(v) } }
            if step == .practice { controller.practiced = [.hold] }
            try save(SetupView(setup: setup), folder.appendingPathComponent("setup-\(step.rawValue + 1).png"))
        }
        controller.askedForKeys = true; controller.downloadProblem = "The Internet connection appears to be offline."
        for step in [SetupModel.Step.permissions, .languages, .practice] { try save(SetupView(setup: SetupModel(controller: controller, from: step)), folder.appendingPathComponent("setup-\(step.rawValue + 1)-problem.png")) }
        controller.allowedAfterRestart = [.keys, .screen]; controller.keysAllowed = false
        try save(SetupView(setup: SetupModel(controller: controller, from: .permissions)).onAppear { controller.keysAllowed = false }, folder.appendingPathComponent("setup-3-reopen.png"))
        controller.allowedAfterRestart = []
        settings.history = [("A holnapi vonat hatkor indul Budapestre.", "Der Zug morgen fährt um sechs nach Budapest."), ("Can you book the train to Budapest for Friday?", nil), ("Thanks, see you tonight 🍷", nil), ("The café opens at nine.", nil)].map { HistoryEntry(date: .now, text: $0.0, original: $0.1) }
        for (name, search) in [("", ""), ("-found", "budapest"), ("-nothing", "xyz")] { try save(SettingsView(controller: controller, updates: updates, page: .history, isPicture: true, search: search), folder.appendingPathComponent("history\(name).png")) }
        // Translated later, on its way, a missing language, a big download, and one that didn't work.
        let usualLanguages = controller.languages; controller.languages = Languages(translator: Waiting())
        settings.history = [("Der Zug morgen fährt um sechs nach Budapest.", nil, "hu", "A holnapi vonat hatkor indul Budapestre."), ("A holnapi vonat hatkor indul Budapestre.", "Der Zug morgen fährt um sechs nach Budapest.", "en", "The train tomorrow leaves for Budapest at six."),
            ("Thanks, see you tonight 🍷", nil, "", ""), ("Can you book the train to Budapest for Friday?", nil, "", ""), ("The café opens at nine.", nil, "", ""), ("The new office is on the third floor.", nil, "", "")].map { HistoryEntry(date: .now, text: $0.0, original: $0.1, language: $0.1 == nil ? nil : "hu", later: $0.3.isEmpty ? nil : .init(language: $0.2, text: $0.3)) }
        for (n, language) in [(2, "de"), (3, "ja"), (4, "el"), (5, "fr")] { controller.later.translate(settings.history[n], into: language) }
        try save(SettingsView(controller: controller, updates: updates, page: .history, isPicture: true), folder.appendingPathComponent("history-translated.png"))
        for entry in settings.history { controller.later.stop(entry.id) }
        controller.languages = usualLanguages; settings.recentLanguages = []
        settings.history = []
        // All models: some are here, one is on its way, one is switched off, and a new Mac with almost none.
        controller.languages = Languages(translator: Waiting()); let (hadHere, hadProblem) = (controller.isHere, controller.downloadProblem); controller.downloadProblem = nil
        controller.isHere = { ["nano", BetterTranslation.model.id, Voice.model.id, "kokoro-en"].contains($0.id) }; controller.downloads = ["kokoro-ja": 0.35]; settings.naturalVoices = ["kokoro-en"]; settings.readAloud = true
        try save(Form { ModelsPage(controller: controller) }.formStyle(.grouped).frame(width: 580, height: 1500), folder.appendingPathComponent("models-some.png"))
        controller.isHere = { $0.id == "parakeet-ultra-coreml" }; controller.downloads = [BetterTranslation.model.id: 0.6]; settings.naturalVoices = []; settings.readAloud = false
        try save(Form { ModelsPage(controller: controller) }.formStyle(.grouped).frame(width: 580, height: 1500), folder.appendingPathComponent("models-few.png"))
        controller.isHere = hadHere; controller.downloads = [:]; controller.downloadProblem = hadProblem; controller.languages = usualLanguages
        // As in a build that needs access to all apps, and in dark.
        InputSource.isAvailable = false; try save(SetupView(setup: SetupModel(controller: controller, from: .permissions)), folder.appendingPathComponent("setup-access.png")); InputSource.isAvailable = true
        NSApplication.shared.appearance = NSAppearance(named: .darkAqua)
        for step in SetupModel.Step.allCases { try save(SetupView(setup: SetupModel(controller: controller, from: step)), folder.appendingPathComponent("setup-dark-\(step.rawValue + 1).png")) }
        try save(Form { Section { ExtendedAccess(controller: controller, open: true); MissingInList() } }.formStyle(.grouped).frame(width: 560, height: 900), folder.appendingPathComponent("access-dark.png"))
        NSApplication.shared.appearance = NSAppearance(named: .aqua)
        settings.readAloud = true
        controller.keysAllowed = true; controller.inputAdded = true
        try save(SettingsView(controller: controller, updates: updates, page: .general).onAppear { controller.keysAllowed = true; controller.inputAdded = true; controller.micAllowed = true }, folder.appendingPathComponent("settings-ready.png"))
        try save(SettingsView(controller: controller, updates: updates, page: .reading), folder.appendingPathComponent("reading-on.png"))
        // The whole page, with what is below the edge of the window, and the rules for the voices.
        try save(Form { ReadAloudSections(controller: controller) }.formStyle(.grouped).frame(width: 640, height: 1250), folder.appendingPathComponent("reading-all.png"))
        // Another main key, and the longest pair.
        for key in [TriggerKey.rightCommand, .rightOption, .rightControl] {
            settings.trigger = key
            try save(Form { DictationPage(controller: controller) { _ in } }.formStyle(.grouped).frame(width: 640, height: 760), folder.appendingPathComponent("key-\(key.rawValue)-dictation.png"))
            try save(Form { ReadAloudSections(controller: controller) }.formStyle(.grouped).frame(width: 640, height: 760), folder.appendingPathComponent("key-\(key.rawValue)-reading.png"))
            for step in [SetupModel.Step.practice, .reading] { try save(SetupView(setup: SetupModel(controller: controller, from: step)), folder.appendingPathComponent("key-\(key.rawValue)-setup-\(step.rawValue + 1).png")) }
        }
        settings.trigger = .fn
        // A new Mac: the voices are on their way, the permission is missing, and then the download fails.
        controller.screenAllowed = false; controller.downloads[Voice.model.id] = 0.45
        try save(SettingsView(controller: controller, updates: updates, page: .reading).onAppear { controller.screenAllowed = false }, folder.appendingPathComponent("reading-new.png"))
        try save(SetupView(setup: SetupModel(controller: controller, from: .reading)).onAppear { controller.screenAllowed = false }, folder.appendingPathComponent("setup-7-new.png"))
        controller.downloads[settings.modelID] = 0.45; let problem = controller.downloadProblem; controller.downloadProblem = nil
        try save(SetupView(setup: SetupModel(controller: controller, from: .languages)), folder.appendingPathComponent("setup-2-new.png"))
        controller.downloads = [:]; controller.downloadProblem = problem
        try save(LicenceText(text: Credit.voiceRules) {}, folder.appendingPathComponent("voice-rules.png"))
        try save(Form { Section("App") { AppLanguagePicker(controller: controller) } }.formStyle(.grouped).frame(width: 560, height: 160), folder.appendingPathComponent("language.png"))
        try save(Form { Section { ExtendedAccess(controller: controller, open: true); MissingInList() } }.formStyle(.grouped).frame(width: 560, height: 900), folder.appendingPathComponent("access.png"))
        settings.voice = .m3
        try save(SettingsView(controller: controller, updates: updates, page: .reading), folder.appendingPathComponent("reading-male.png"))
        settings.voice = .f1
        try save(SetupView(setup: SetupModel(controller: controller, from: .reading)), folder.appendingPathComponent("setup-5-on.png"))
        // Translation: off, on, with a missing language, and on a Mac that is too old for it.
        struct Pretend: Translator {
            let missing: Set<String>
            func targets() async -> Set<String> { ["ar", "de", "en", "es", "fr", "it", "ja", "ko", "nl", "pl", "pt", "tr", "uk", "vi", "zh"] }
            func state(from: String, to: String) async -> LanguageState { missing.contains(from) ? .missing : .ready }
            func translate(_ text: String, from: String, to: String) async throws -> String { text }
        }
        let here = Translation.base(Bundle.main.preferredLocalizations.first ?? "en")
        for (name, target, translator) in [("off", nil, Pretend(missing: [])), ("on", here, Pretend(missing: [])), ("missing", here, Pretend(missing: ["tr", "ja", "zh"])), ("old", nil, nil)] as [(String, String?, Pretend?)] {
            settings.translateTo = target
            controller.languages = Languages(translator: translator)
            if name == "missing" { controller.languages.want("tr") }
            let page = Form { ReadAloudSections(controller: controller) }.formStyle(.grouped).downloadsLanguages(controller.languages, target: target)
            try save(page.frame(width: 560, height: 900), folder.appendingPathComponent("translate-\(name).png"))
        }
        settings.translateTo = here; controller.languages = Languages(translator: Pretend(missing: []))
        try save(SetupView(setup: SetupModel(controller: controller, from: .reading)), folder.appendingPathComponent("setup-5-translate.png"))
        try save(icon, folder.appendingPathComponent("icon.png"))
    }

    /// Every language is in another state.
    private struct Waiting: Translator {
        func targets() async -> Set<String> { ["de", "en", "fr", "ja"] }
        func state(from: String, to: String) async -> LanguageState { ["ja": .missing, "el": .big, "fr": .impossible][to] ?? .ready }
        func translate(_ text: String, from: String, to: String) async throws -> String { try await Task.sleep(for: .seconds(60)); return text }
    }

    @MainActor private static func save(_ view: some View, _ url: URL) throws {
        let host = NSHostingView(rootView: view)
        host.frame = CGRect(origin: .zero, size: host.fittingSize)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false; window.contentView = host; window.backgroundColor = .clear; window.isOpaque = false
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))
        let image = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
        host.cacheDisplay(in: host.bounds, to: image)
        try image.representation(using: .png, properties: [:])!.write(to: url)
    }

    @MainActor private static var icon: some View {
        let heights: [CGFloat] = [70, 150, 250, 180, 310, 210, 120, 60]
        return ZStack {
            RoundedRectangle(cornerRadius: 92, style: .continuous).fill(LinearGradient(colors: [Color(white: 0.24), Color(white: 0.06)], startPoint: .top, endPoint: .bottom))
                .frame(width: 412, height: 412)
            HStack(spacing: 16) { ForEach(heights.indices, id: \.self) { i in Capsule().fill(.white).frame(width: 22, height: heights[i] * 0.8) } }
        }.frame(width: 512, height: 512)
    }
}
