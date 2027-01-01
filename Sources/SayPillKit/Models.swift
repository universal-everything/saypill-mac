import CryptoKit
import FluidAudio
import Foundation
import os

public enum SpokenLanguage: String, CaseIterable, Identifiable, Sendable {
    case auto, en, de, fr, es, it, pt, nl, pl, el, ar, ja, zh, vi, ko
    case bg, hr, cs, da, et, fi, hu, lv, lt, mt, ro, ru, sk, sl, sv, uk
    /// Only TinyASR knows these.
    case fa, hi, id_ = "id", nb, sr, th, tr
    public var id: String { rawValue }
    /// In the language SayPill is shown in, with a capital letter even where names of languages have none.
    public var label: String {
        if self == .auto { return String(localized: "Automatic") }
        let here = Locale(identifier: Bundle.main.preferredLocalizations.first ?? "en"), name = here.localizedString(forLanguageCode: rawValue) ?? rawValue
        return name.prefix(1).uppercased(with: here) + name.dropFirst()
    }
}

/// The one thing a speech model has to do.
public protocol SpeechEngine: Sendable {
    func transcribe(_ samples: [Float], language: SpokenLanguage) async throws -> String
    /// `own`: names and words of the user. Only Nano can listen for them.
    /// `guess`: the language of a short sound, if nobody has said it. Only Nano can use it.
    func transcribe(_ samples: [Float], language: SpokenLanguage, own: SecondListen.Own, guess: ExpectedLanguage.Guess?) async throws -> String
}
extension SpeechEngine {
    public func transcribe(_ samples: [Float], language: SpokenLanguage, own: SecondListen.Own, guess: ExpectedLanguage.Guess?) async throws -> String { try await transcribe(samples, language: language) }
}

/// To add a model, add an entry to `all`. If FluidAudio already runs it, that is usually the only change.
public struct SpeechModel: Identifiable, Sendable {
    public let id: String, name: String, note: LocalizedStringResource
    /// Where the model comes from on Hugging Face, and the exact version of it.
    let repo: String, revision: String, subfolder: String
    /// Every file with its size and fingerprint, see ModelFiles.swift.
    let contents: [ModelFile]
    public let megabytes: Int
    /// Named in Settings, as the licences ask for.
    var credit: LocalizedStringResource = ""
    var languages: [SpokenLanguage] = [.en, .de]
    /// Is there a copy on GitHub, in case Hugging Face doesn’t answer?
    var hasCopy = true
    /// The last step of a download, in the folder with the checked files.
    var finish: @Sendable (URL) throws -> Void = { _ in }
    let load: @Sendable (URL) async throws -> SpeechEngine

    /// The big ones, for many languages. The small ones are in SmallModels.swift.
    public static let all: [SpeechModel] = [
        SpeechModel(id: "nano", name: "Cohere Transcribe 2.0 Nano", note: "Best for most people. Leaves out “um” and “uh”. 14 languages.",
                    repo: "FluidInference/cohere-transcribe-2.0-nano-coreml", revision: "e7abe35295a4d6e7cea3d8c81655f7223f10b31f", subfolder: "q8/", contents: ModelFile.nano,
                    megabytes: 454, credit: "By Cohere, Apache 2.0. Core ML version by FluidInference.",
                    languages: sorted([.en, .de, .fr, .es, .it, .pt, .nl, .pl, .el, .ar, .ja, .zh, .vi, .ko]), load: { try await NanoEngine(folder: $0) }),
        SpeechModel(id: "parakeet-ultra-coreml", name: "Parakeet Ultra", note: "Faster, and understands 25 languages. A bigger download.",
                    repo: "FluidInference/parakeet-ultra-coreml", revision: "95eaa59a39d4394f047a4dc5cce480388a60d1b6", subfolder: "", contents: ModelFile.parakeetUltra,
                    megabytes: 632, credit: "By Moondream, based on NVIDIA Parakeet, CC BY 4.0. Core ML version by FluidInference.",
                    languages: sorted([.en, .de, .fr, .es, .it, .pt, .nl, .pl, .el, .bg, .hr, .cs, .da, .et, .fi, .hu, .lv, .lt, .mt, .ro, .ru, .sk, .sl, .sv, .uk]), load: { try await ParakeetEngine(folder: $0) }),
    ]
    private static func sorted(_ list: [SpokenLanguage]) -> [SpokenLanguage] { list.sorted { $0.label.localizedCompare($1.label) == .orderedAscending } }
    /// The one to start with: the first that knows every language of this person that any model knows, or else at least their first one. Whoever has a model keeps it.
    static func first(for own: [String] = Translation.ownLanguages, installed: [String] = all.filter(\.isInstalled).map(\.id)) -> SpeechModel {
        if let here = all.first(where: { installed.contains($0.id) }) { return here }
        return LanguagePlan.main(LanguagePlan.speech(for: LanguagePlan.spoken(own: own)))
    }
    /// Everything that can be dictated, whichever model it needs.
    static var allLanguages: [SpokenLanguage] { sorted(SpokenLanguage.allCases.filter { l in everything.contains { $0.languages.contains(l) } }) }
    /// "Arabic, Chinese, Dutch …"
    var languageNames: String { languages.map(\.label).formatted(.list(type: .and, width: .narrow).locale(Locale(identifier: Bundle.main.preferredLocalizations.first ?? "en"))) }
    /// What to know before choosing it. Someone whose language is missing has to see that first.
    func about(in language: String = Bundle.main.preferredLocalizations.first ?? "en") -> LocalizedStringResource {
        guard let mine = SpokenLanguage(rawValue: String(language.prefix(2))), !languages.contains(mine) else { return note }
        return languages.count == 14 ? "Doesn’t know your language. 14 other languages." : "Doesn’t know your language. 25 other languages."
    }
    static var everything: [SpeechModel] { all + SmallModels.all }
    public static func with(id: String) -> SpeechModel { everything.first { $0.id == id } ?? all[0] }

    public static var root: URL { AppFolder.url.appendingPathComponent("Models", isDirectory: true) }
    public var folder: URL { Self.root.appendingPathComponent(id, isDirectory: true) }
    var files: Set<String> { Set(contents.filter { !$0.isTemporary }.map { String(($0.path.hasSuffix(".gz") ? $0.path.dropLast(3) : $0.path[...]).prefix { $0 != "/" }) }) }
    public var isInstalled: Bool { files.allSatisfy { FileManager.default.fileExists(atPath: folder.appendingPathComponent($0).path) } }
}

public enum AppFolder {
    public static let url: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("SayPill", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base
    }()
}

struct NanoEngine: SpeechEngine {
    private let models: CoherePipeline.LoadedModels
    private let pipeline = CoherePipeline(), again: SecondListen
    init(folder: URL, patience: Double = SecondListen.patience) async throws {
        let loaded = try await CoherePipeline.loadModels(encoderDir: folder, decoderDir: folder, vocabDir: folder, model: .transcribe2Nano, wordTimestamps: false)
        models = SecondListen.remembering(loaded); again = SecondListen(models, patience: patience)
    }
    /// Nano may not know the language expected. If that is only the first one chosen, the next one will do.
    private static func first(_ guess: ExpectedLanguage.Guess) -> CohereAsrConfig.Language? { ([guess.language] + (guess.isSure ? [] : guess.others)).lazy.compactMap(CohereAsrConfig.Language.init).first }
    func transcribe(_ samples: [Float], language: SpokenLanguage) async throws -> String { try await transcribe(samples, language: language, own: .init()) }
    func transcribe(_ samples: [Float], language: SpokenLanguage, own: SecondListen.Own, guess: ExpectedLanguage.Guess? = nil) async throws -> String {
        let expected = language == .auto && again.canCompare ? guess.flatMap(Self.first) : nil
        let memory = own.words.isEmpty && expected == nil ? nil : SecondListen.Decoder.Memory(adds: expected != nil), said = expected ?? CohereAsrConfig.Language(rawValue: language.rawValue)
        let result = try await SecondListen.Decoder.$memory.withValue(memory) { try await pipeline.transcribeLong(audio: samples, models: models, language: said, transcriptMode: .clean, skipSilentWindows: true) }
        // More than 35 seconds would be several texts put together. The recorder cuts before that.
        guard let memory, samples.count <= Int(CohereAsrConfig.maxAudioSeconds) * 16_000, let prompt = try? models.model.promptSequence(language: said, mode: .clean) else { return result.text }
        let changes = await again.check(result.text, tokens: result.tokenIds, prompt: prompt, memory: memory, own: own)
        if let guess, let expected {
            let other = again.other(than: guess, heard: expected, prompt: prompt, memory: memory)
            guess.said = other == nil ? expected.rawValue : other?.language?.rawValue
            if let other { return try await transcribe(samples, language: other.language.flatMap { SpokenLanguage(rawValue: $0.rawValue) } ?? .auto, own: own) }
        }
        return SecondListen.written(changes, in: result.text)
    }
}

struct ParakeetEngine: SpeechEngine {
    private let manager: AsrManager
    private let layers: Int
    init(folder: URL) async throws {
        manager = AsrManager(config: .default, models: try AsrModels.loadLocal(from: folder, version: .ultra))
        layers = await manager.decoderLayerCount
    }
    func transcribe(_ samples: [Float], language: SpokenLanguage) async throws -> String {
        var state = TdtDecoderState.make(decoderLayers: layers)
        let padded = samples + [Float](repeating: 0, count: max(0, 20_000 - samples.count))  // very short clips are rejected otherwise
        let text = try await manager.transcribe(padded, decoderState: &state, language: Language(rawValue: language.rawValue)).text
        return language == .pt ? text : TextRules.removeFillers(text)  // "um" is a Portuguese word
    }
}

/// Holds at most one loaded model and drops it after a while without use.
public actor EngineHost {
    private var loaded: (id: String, engine: SpeechEngine)?
    private var loading: (id: String, task: Task<SpeechEngine, Error>)?
    private var busy = 0, round = 0
    private var idleTimer: Task<Void, Never>?
    private var idleLimit: Duration?

    public init() {}
    public var isLoaded: Bool { loaded != nil }

    public func setIdleLimit(_ limit: Duration?) { idleLimit = limit; restartTimer() }

    @discardableResult
    public func prepare(_ model: SpeechModel) async throws -> SpeechEngine {
        defer { restartTimer() }
        if let loaded, loaded.id == model.id { return loaded.engine }
        if let loading, loading.id == model.id { return try await loading.task.value }
        loaded = nil
        ModelHub.offlineMode = true  // the library may otherwise download its own copy while loading
        let task = Task { try await model.load(model.folder) }
        loading = (model.id, task)
        do {
            let engine = try await task.value
            if loading?.id == model.id { loaded = (model.id, engine); loading = nil }
            return engine
        } catch {
            if loading?.id == model.id { loading = nil }
            throw error
        }
    }

    public func transcribe(_ samples: [Float], with model: SpeechModel, language: SpokenLanguage, own: SecondListen.Own = .init(), guess: ExpectedLanguage.Guess? = nil) async throws -> String {
        guard samples.count > 4_000, !Segmenter.isSilent(samples) else { return "" }
        busy += 1
        let mine = round
        defer { if mine == round { busy -= 1 }; restartTimer() }
        return try await prepare(model).transcribe(samples, language: language, own: own, guess: guess)
    }

    /// Something went wrong with it, so it is loaded again. One that never answers doesn't count any more, or the new one would stay in memory forever.
    func startAgain() { loaded = nil; loading = nil; busy = 0; round += 1 }

    public func unload() { if busy == 0 { loaded = nil } }

    private func restartTimer() {
        idleTimer?.cancel()
        guard let idleLimit else { return }
        idleTimer = Task {
            do { try await Task.sleep(for: idleLimit) } catch { return }
            unload()
        }
    }
}

/// One file of a speech model. The fingerprint (SHA-256) is part of SayPill, so a file that was changed anywhere on the way is refused.
struct ModelFile: Sendable {
    let path: String, size: Int64, sha256: String
    /// Version and place in the repository, if they are not the model’s own.
    var source: String?
    /// Only needed until the last step of the download.
    var isTemporary: Bool { source != nil && path.hasPrefix("voices/") }
}

/// Downloads a model from Hugging Face, or from SayPill's own copy on GitHub if that doesn't work, and checks every file before using it.
/// Hugging Face comes first because it was about six times faster (December 2026).
public enum ModelDownloader {
    struct Failure: LocalizedError { let errorDescription: String? }
    typealias Source = @Sendable (SpeechModel, ModelFile) -> URL

    /// A release with only the models. Its files can't be changed later; a new model needs a new release.
    static let gitHub: Source = { model, file in
        URL(string: "https://github.com/universal-everything/saypill-mac/releases/download/models-1/\(assetName(model.id, file.path))")!
    }
    static let huggingFace: Source = { model, file in
        URL(string: "https://huggingface.co/\(model.repo)/resolve/\(file.source ?? "\(model.revision)/\(model.subfolder)\(file.path)")")!
    }
    /// Files in a release have no folders.
    static func assetName(_ id: String, _ path: String) -> String { "\(id)--" + path.replacingOccurrences(of: "/", with: "--") }

    /// Where the files of a download are until all of them are here. They stay when it stops, so that it can go on later.
    static func unfinished(_ model: SpeechModel) -> URL { SpeechModel.root.appendingPathComponent(".\(model.id)-download", isDirectory: true) }
    /// Nobody has gone on with these for a week.
    static func removeOldUnfinished(in root: URL = SpeechModel.root, now: Date = Date(), except used: Set<String> = []) {
        let all = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        for one in all where one.lastPathComponent.hasPrefix(".") && one.lastPathComponent.hasSuffix("-download") && !used.contains(String(one.lastPathComponent.dropFirst().dropLast(9))) {
            if let used = try? one.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate, now.timeIntervalSince(used) > 7 * 86_400 { try? FileManager.default.removeItem(at: one) }
        }
    }

    /// `everywhere`: also over a mobile hotspot and in Low Data Mode.
    static func download(_ model: SpeechModel, from sources: [Source] = [huggingFace, gitHub], everywhere: Bool = true, progress: @escaping @Sendable (Double) -> Void) async throws {
        let fm = FileManager.default, temp = unfinished(model), total = Double(max(model.contents.reduce(0) { $0 + $1.size }, 1))
        var done: Int64 = 0, sources = model.hasCopy ? sources : Array(sources.prefix(1))
        let progress = inSteps(progress)
        do {
            for file in model.contents {
                let target = temp.appendingPathComponent(file.path), before = done
                try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                while true {
                    do {
                        try await fetch(sources[0](model, file), to: target, file, everywhere) { progress((Double(before) + $0 * Double(file.size)) / total) }
                        break
                    } catch {
                        guard sources.count > 1, !Task.isCancelled, !isFull(error) else { throw error }
                        sources.removeFirst()  // the next one also gets the remaining files
                    }
                }
                done += file.size
                try? fm.setAttributes([.modificationDate: Date()], ofItemAtPath: temp.path)
            }
        } catch {
            if !hasFiles(temp) { try? fm.removeItem(at: temp) }
            throw error
        }
        do { try model.finish(temp) } catch { try? fm.removeItem(at: temp); throw error }
        try? fm.removeItem(at: model.folder)
        try fm.moveItem(at: temp, to: model.folder)
    }
    /// The disk is full, so another source doesn't help.
    static func isFull(_ error: Error) -> Bool {
        let error = error as NSError
        if error.domain == NSCocoaErrorDomain && error.code == NSFileWriteOutOfSpaceError || error.domain == NSPOSIXErrorDomain && error.code == Int(ENOSPC) || error.domain == NSURLErrorDomain && error.code == NSURLErrorCannotWriteToFile { return true }
        return (error.userInfo[NSUnderlyingErrorKey] as? Error).map(isFull) ?? false
    }
    /// Reports only what someone can see. macOS says it many times a second, and each time every window would be drawn again.
    static func inSteps(_ report: @escaping @Sendable (Double) -> Void) -> @Sendable (Double) -> Void {
        let last = OSAllocatedUnfairLock(initialState: -1.0)
        return { value in if last.withLock({ old in let isNew = value >= old + 0.002 || value < old || value >= 1 && old < 1; if isNew { old = value }; return isNew }) { report(value) } }
    }
    /// Bytes that are here already, from a download that stopped.
    static func already(_ model: SpeechModel) -> Int64 {
        let all = FileManager.default.enumerator(at: unfinished(model), includingPropertiesForKeys: [.fileSizeKey])
        var bytes: Int64 = 0
        while let one = all?.nextObject() as? URL { bytes += Int64((try? one.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
        return bytes
    }
    private static func hasFiles(_ folder: URL) -> Bool {
        let all = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.isRegularFileKey])
        while let one = all?.nextObject() as? URL { if (try? one.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true { return true } }
        return false
    }

    /// Big files come in pieces. After a stop, only the piece it was at is lost.
    static let piece: Int64 = 32 << 20
    private static func fetch(_ url: URL, to target: URL, _ file: ModelFile, _ everywhere: Bool, report: @escaping @Sendable (Double) -> Void) async throws {
        let fm = FileManager.default, part = target.appendingPathExtension("part")
        if fm.fileExists(atPath: target.path) {
            if (try? verify(target, file)) != nil { return report(1) }
            try fm.removeItem(at: target)
        }
        func here() -> Int64 { ((try? fm.attributesOfItem(atPath: part.path))?[.size] as? NSNumber)?.int64Value ?? 0 }
        if here() >= max(file.size, 1) { try? fm.removeItem(at: part) }
        repeat {
            try Task.checkCancellation()
            let start = here(), isWhole = file.size <= piece, end = min(start + piece, file.size)
            var request = URLRequest(url: url)
            request.allowsExpensiveNetworkAccess = everywhere; request.allowsConstrainedNetworkAccess = everywhere
            if !isWhole { request.setValue("bytes=\(start)-\(end - 1)", forHTTPHeaderField: "Range") }
            let size = Double(max(file.size, 1)), watcher = Watcher { report(isWhole ? $0 : (Double(start) + $0 * Double(end - start)) / size) }
            let (temporary, response) = try await URLSession.shared.download(for: request, delegate: watcher)
            defer { try? fm.removeItem(at: temporary) }
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            switch code {
            case 200:  // the whole file, also if only a piece was asked for
                try? fm.removeItem(at: part)
                try fm.moveItem(at: temporary, to: part)
                if here() < file.size { try fm.removeItem(at: part); throw Failure(errorDescription: String(localized: "A downloaded file is damaged.")) }
            case 206:
                let new = try Data(contentsOf: temporary, options: .alwaysMapped)
                guard Int64(new.count) == end - start else { throw Failure(errorDescription: String(localized: "A downloaded file is damaged.")) }
                if start == 0 { try? fm.removeItem(at: part); try fm.moveItem(at: temporary, to: part) }
                else { let handle = try FileHandle(forWritingTo: part); defer { try? handle.close() }; try handle.seekToEnd(); try handle.write(contentsOf: new) }
            default: throw Failure(errorDescription: String(localized: "The server answered with code \(String(code))."))
            }
        } while here() < file.size
        do { try verify(part, file) } catch { try? fm.removeItem(at: part); throw error }
        try fm.moveItem(at: part, to: target)
    }

    static func verify(_ url: URL, _ file: ModelFile) throws {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hash = SHA256(), size: Int64 = 0
        // Each part goes out of memory before the next one comes. Otherwise a big file would be in memory as a whole.
        while try autoreleasepool(invoking: {
            guard let chunk = try handle.read(upToCount: 4 << 20), !chunk.isEmpty else { return false }
            hash.update(data: chunk); size += Int64(chunk.count)
            return true
        }) {}
        let hex = hash.finalize().map { String(format: "%02x", $0) }.joined()
        guard size == file.size, hex == file.sha256 else { throw Failure(errorDescription: String(localized: "A downloaded file is damaged.")) }
    }

    private final class Watcher: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
        let report: @Sendable (Double) -> Void
        private var observation: NSKeyValueObservation?
        init(report: @escaping @Sendable (Double) -> Void) { self.report = report }
        func urlSession(_ session: URLSession, didCreateTask task: URLSessionTask) {
            observation = task.progress.observe(\.fractionCompleted) { [report] p, _ in report(p.fractionCompleted) }
        }
    }
}
