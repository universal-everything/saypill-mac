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

    private var pieces: [(audio: [Float], text: String?, start: Int)] = []
    /// Samples of all pieces.
    private var length = 0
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
            pieces.append((Array(rest.prefix(length)), nil, self.length))
            start += length; self.length += length
            let i = pieces.count - 1, before = work
            work = Task { await before.value; await write(i) }
        }
    }

    private func write(_ i: Int) async {
        for fresh in [false, true] where !isCancelled && pieces[i].text == nil {
            do {
                let audio = pieces[i].audio, text = try await recognize(audio, fresh)
                guard !isCancelled else { return }
                pieces[i] = ([], text, pieces[i].start)
                if !text.isEmpty { onText(self.text) }
                await place(in: i, audio, text)  // the words are safe before that
            } catch { Self.log.error("piece \(i + 1) of \(self.pieces.count) failed, new start: \(fresh): \((error as NSError).domain, privacy: .public) \((error as NSError).code)") }
        }
    }

    /// Waits for everything, and tries again what didn't work before.
    func finish() async {
        await work.value
        for i in pieces.indices where pieces[i].text == nil { await write(i) }
    }
    func cancel() { isCancelled = true; work.cancel(); pieces = [] }

    // MARK: Emojis

    /// An emoji that was clicked while someone talked. `at`: the sample that was recorded at that moment.
    struct Mark {
        let id = UUID()
        let emoji: String
        let at: Int
        /// What was heard up to the click, and where that sound begins.
        var heard: (text: String, from: Int)? = nil
        /// The piece it belongs to, and how many words of it were said before.
        var piece: Int? = nil
        var words = 0
    }
    private(set) var marks: [Mark] = []
    func mark(_ emoji: String, at sample: Int) -> UUID { marks.append(Mark(emoji: emoji, at: sample)); return marks.last!.id }
    func remove(_ id: UUID) { marks.removeAll { $0.id == id } }
    private func change(_ id: UUID, _ change: (inout Mark) -> Void) { if let i = marks.firstIndex(where: { $0.id == id }) { change(&marks[i]) } }

    /// What was said up to the click, while the user is still talking, so that nobody has to wait for it later. `from`: where this sound begins.
    func listen(for id: UUID, to audio: [Float], from start: Int) async {
        let before = work
        work = Task {
            await before.value
            guard !isCancelled, marks.contains(where: { $0.id == id && $0.heard == nil && $0.piece == nil }), let text = try? await recognize(audio, false) else { return }
            change(id) { $0.heard = (text, start) }
        }
        await work.value
    }
    /// Nobody waits long for the place of an emoji.
    private func hear(_ audio: [Float]) async -> String? { (try? await within(5, { [recognize] in try await recognize(audio, false) })) ?? nil }
    private func place(in i: Int, _ audio: [Float], _ text: String) async {
        let start = pieces[i].start, mine = marks.filter { $0.piece == nil && $0.at >= start && $0.at < start + audio.count }
        guard !mine.isEmpty else { return }
        let all = EmojiPlaces.words(text).map(\.text)
        for mark in mine {
            let cut = EmojiPlaces.cut(audio, near: mark.at - start)
            let share = EmojiPlaces.share(audio, before: cut)
            var words = Int((share * Double(all.count)).rounded())  // only if listening doesn't work
            var before = mark.heard.flatMap { $0.from == start ? $0.text : nil }
            if before == nil, !all.isEmpty { before = await hear(Array(audio.prefix(cut))) }
            if let before, !all.isEmpty {
                let after = await hear(Array(audio.dropFirst(cut)))
                words = EmojiPlaces.count(before: EmojiPlaces.words(before).map(\.text), after: after.map { EmojiPlaces.words($0).map(\.text) }, of: all, share: share)
            }
            guard !isCancelled else { return }
            change(mark.id) { $0.piece = i; $0.words = words }
        }
    }
    /// The emojis with the number of words before them in `text`. Clicked after the last sound, they are at the end.
    var places: [(emoji: String, place: Int)] {
        guard !marks.isEmpty else { return [] }
        var before = [0]
        for piece in pieces { before.append(before.last! + EmojiPlaces.words(piece.text ?? Self.gap).count) }
        return marks.map { mark in (mark.emoji, mark.piece.map { before[$0] + mark.words } ?? before.last!) }
    }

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
