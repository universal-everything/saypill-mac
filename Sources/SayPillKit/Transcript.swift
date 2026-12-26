import Foundation
import os

/// The words of one dictation. It can last for hours, so it is written piece by piece while someone is still talking.
/// The sound of a piece stays in memory until it is written. One piece that doesn't work never takes the others with it.
@MainActor
final class Transcript {
    /// `fresh`: the last try didn't work, so start the speech model again first.
    typealias Recognizer = @Sendable (_ audio: [Float], _ fresh: Bool) async throws -> String
    /// Stands where words are missing, so that nobody sends a text without noticing.
    static let gap = "[…]"

    private var pieces: [(audio: [Float], text: String?)] = []
    private var work = Task<Void, Never> {}
    private var isCancelled = false
    private let recognize: Recognizer
    /// Something new was written.
    var onText: (String) -> Void = { _ in }
    private static let log = Logger(subsystem: "io.universaleverything.saypill", category: "dictation")

    init(_ recognize: @escaping Recognizer) { self.recognize = recognize }

    /// Pieces are written in order, one after the other.
    func add(_ audio: [Float]) {
        var start = 0
        while start < audio.count {  // never more at once than the speech model takes
            let rest = Array(audio[start..<min(start + Segmenter.limit, audio.count)]), length = Segmenter.cutPoint(in: rest) ?? rest.count
            pieces.append((Array(rest.prefix(length)), nil))
            start += length
            let i = pieces.count - 1, before = work
            work = Task { await before.value; await write(i) }
        }
    }

    private func write(_ i: Int) async {
        for fresh in [false, true] where !isCancelled && pieces[i].text == nil {
            do {
                let text = try await recognize(pieces[i].audio, fresh)
                guard !isCancelled else { return }
                pieces[i] = ([], text)
                if !text.isEmpty { onText(self.text) }
            } catch { Self.log.error("piece \(i + 1) of \(self.pieces.count) failed, new start: \(fresh): \((error as NSError).domain, privacy: .public) \((error as NSError).code)") }
        }
    }

    /// Waits for everything, and tries again what didn't work before.
    func finish() async {
        await work.value
        for i in pieces.indices where pieces[i].text == nil { await write(i) }
    }
    func cancel() { isCancelled = true; work.cancel(); pieces = [] }

    var hasGaps: Bool { pieces.contains { $0.text == nil } }
    /// Nothing could be written, although there is sound.
    var isLost: Bool { hasGaps && !pieces.contains { $0.text?.isEmpty == false } }
    var text: String { pieces.map { $0.text ?? Self.gap }.reduce("", TextRules.join) }
}

/// Nil if it takes longer. macOS sometimes never answers, and nobody should wait forever for their words.
func within<T: Sendable>(_ seconds: Double, _ work: @escaping @Sendable () async throws -> T) async throws -> T? {
    let once = OSAllocatedUnfairLock(initialState: false)
    return try await withCheckedThrowingContinuation { done in
        @Sendable func answer(_ result: Result<T?, Error>) { if once.withLock({ let first = !$0; $0 = true; return first }) { done.resume(with: result) } }
        let task = Task { do { answer(.success(try await work())) } catch { answer(.failure(error)) } }
        Task { try? await Task.sleep(for: .seconds(seconds)); answer(.success(nil)); task.cancel() }
    }
}
