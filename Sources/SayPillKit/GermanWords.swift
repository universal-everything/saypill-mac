import NaturalLanguage
import Network
import os

/// Apple's word types for German: only they tell "Termin" from "vergisst", see `Fit`. Not every Mac has them.
/// If they're missing when someone dictates in German, macOS gets them from Apple. The dictation is not part of that.
@MainActor final class GermanWords {
    /// Replaced in tests.
    var areHere: () -> Bool = { NLTagger.availableTagSchemes(for: .word, language: .german).contains(.lexicalClass) }
    var request: () async -> Void = {
        let log = Logger(subsystem: "io.universaleverything.saypill", category: "words")
        guard await isGoodConnection() else { return log.info("German word types: later, not on this connection") }
        do {
            let result = try await NLTagger.requestAssets(for: .german, tagScheme: .lexicalClass)
            log.info("German word types: \(result == .available ? "available" : "not available", privacy: .public)")
        } catch { log.info("German word types: \(error.localizedDescription, privacy: .public)") }
    }
    private var next = Date.distantPast

    /// After every dictation. Asks at most once an hour, so that a Mac without internet gets another chance.
    func need(for language: String?, now: Date = Date()) {
        guard language.map(Translation.base) == "de", now >= next else { return }
        guard !areHere() else { next = .distantFuture; return }
        next = now + 3600
        Task { await request() }
    }

    /// More than 100 MB: not over a phone's hotspot or in Low Data Mode.
    nonisolated private static func isGoodConnection() async -> Bool {
        for await path in NWPathMonitor() { return path.status == .satisfied && !path.isExpensive && !path.isConstrained }
        return false
    }
}
