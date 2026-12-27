import Foundation
import os

/// macOS keeps the prepared parts of its text recognition in SayPill's cache, and may empty it at any time, for example if the disk is almost full.
/// From then on, the recognition fails in every program that already used it, until it starts again. A fresh process prepares the missing parts,
/// and after that it works here too. So SayPill starts itself a second time for a few seconds, only for that: without a window, and nobody sees it.
public enum TextRecognition {
    static let argument = "--prepare-text-recognition"
    private static let log = Logger(subsystem: "io.universaleverything.saypill", category: "recognition")

    /// Never comes back if this process is only here to prepare the recognition.
    public static func prepareIfAsked(_ arguments: [String] = CommandLine.arguments) {
        guard arguments.dropFirst().first == argument else { return }
        Task { @MainActor in exit(await WindowText.prepare(repairs: false) ? 0 : 1) }
        RunLoop.main.run()
    }

    /// While macOS still prepares the recognition, it can fail too, so it gets a second try before the repair.
    static func withRepair<T>(wait: Duration = .seconds(1), repair: () async -> Bool = { await TextRecognition.repair() }, _ attempt: () async throws -> T) async throws -> T {
        do { return try await attempt() } catch is CancellationError { throw CancellationError() } catch {}
        try await Task.sleep(for: wait)
        do { return try await attempt() } catch is CancellationError { throw CancellationError() } catch { log.error("failed: \(error.localizedDescription, privacy: .public)") }
        if await repair() {
            try Task.checkCancellation()
            do { return try await attempt() } catch is CancellationError { throw CancellationError() } catch { log.error("failed after the repair: \(error.localizedDescription, privacy: .public)") }
        }
        try Task.checkCancellation()
        throw ModelDownloader.Failure(errorDescription: String(localized: "SayPill can’t see this window right now"))
    }

    @MainActor private static var running: Task<Bool, Never>?
    @MainActor private static var last: (at: Date, done: Bool)?
    /// Several places may need it at the same time, but it only runs once, and at most once a minute.
    @MainActor static func repair() async -> Bool {
        if let running { return await running.value }
        if let last, Date().timeIntervalSince(last.at) < 60 { return last.done }
        guard let program = Bundle.main.executableURL else { return false }
        let start = Date(), task = Task { await run(program, [argument], seconds: 90) }
        running = task
        let done = await task.value
        running = nil; last = (Date(), done)
        log.info("prepared again: \(done), after \(Int(Date().timeIntervalSince(start) * 1000)) ms")
        return done
    }
    /// Whether the program ended well and in time.
    static func run(_ program: URL, _ arguments: [String], seconds: Double) async -> Bool {
        let process = Process()
        process.executableURL = program; process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice; process.standardError = FileHandle.nullDevice
        return await withCheckedContinuation { continuation in
            process.terminationHandler = { continuation.resume(returning: $0.terminationReason == .exit && $0.terminationStatus == 0) }
            do { try process.run() } catch { process.terminationHandler = nil; continuation.resume(returning: false); return }
            let id = process.processIdentifier
            DispatchQueue.global().asyncAfter(deadline: .now() + seconds) { if process.isRunning, process.processIdentifier == id { process.terminate() } }
        }
    }
}
