import Accelerate
import CoreML
import FluidAudio
import Foundation

/// Nano listens again where a word sounds a bit like one of yours. "Cat is coming" may have been Kat, and only the sound can tell.
/// It goes back to that place, writes your word instead, and adds up how much less likely each piece is than its favorite. A small sum: that's what was said.
/// The text stays as it was everywhere else. Measured in December 2026 with 348 sentences: 82 of 100 names right instead of 74, and no ordinary sentence changed. The iPhone app has the same file.
public struct SecondListen: Sendable {
    /// Nobody waits longer than this for it, on old devices either.
    static let patience = 0.4
    /// Places in one piece of a recording. Those that sound most alike count.
    static let most = 30

    /// Nano's decoder. It leaves its last step where the check can find it.
    final class Decoder: MLModel, @unchecked Sendable {
        final class Memory: @unchecked Sendable {
            var input: MLFeatureProvider?, output: MLFeatureProvider?
            /// How likely the favorite was after each step. Only if `adds`: to compare languages.
            var likely: [Int: Double] = [:]; let adds: Bool
            init(adds: Bool = false) { self.adds = adds }
        }
        /// Two recordings at the same time each have their own.
        @TaskLocal static var memory: Memory?
        let real: MLModel
        init(_ real: MLModel) { self.real = real; super.init() }
        override var modelDescription: MLModelDescription { real.modelDescription }
        override var configuration: MLModelConfiguration { real.configuration }
        override func prediction(from input: MLFeatureProvider) throws -> MLFeatureProvider { keep(input, try real.prediction(from: input)) }
        override func prediction(from input: MLFeatureProvider, options: MLPredictionOptions) throws -> MLFeatureProvider { keep(input, try real.prediction(from: input, options: options)) }
        private func keep(_ input: MLFeatureProvider, _ output: MLFeatureProvider) -> MLFeatureProvider {
            if let memory = Self.memory {
                memory.input = input; memory.output = output
                if memory.adds, let step = input.featureValue(for: "position_id")?.multiArrayValue?[0].intValue, let all = output.featureValue(for: "logits")?.multiArrayValue { memory.likely[step] = SecondListen.favorite(MLShapedArray<Float>(converting: all).scalars).likely }
            }
            return output
        }
    }
    static func remembering(_ m: CoherePipeline.LoadedModels) -> CoherePipeline.LoadedModels {
        .init(encoder: m.encoder, decoder: Decoder(m.decoder), vocabulary: m.vocabulary, decoderVariant: m.decoderVariant, cacheLength: m.cacheLength, cacheDataType: m.cacheDataType, encoderComputeUnits: m.encoderComputeUnits,
              decoderComputeUnits: m.decoderComputeUnits, model: m.model, numDecoderLayers: m.numDecoderLayers, numKVHeads: m.numKVHeads, headDim: m.headDim, alignment: m.alignment, crossKV: m.crossKV)
    }

    /// What the user wrote into the settings: `words` to listen for, and `keep`, what shortcuts wait for. "Sirsha" with a shortcut to Saoirse never becomes Siobhan.
    public struct Own: Sendable {
        var words: [String] = [], keep: [String] = []
        public init() {}
        init(words: [String], keep: [String] = []) { self.words = words; self.keep = keep }
    }
    struct Change: Equatable { let range: Range<String.Index>, word: String }
    static func written(_ changes: [Change], in text: String) -> String { changes.reversed().reduce(into: text) { $0.replaceSubrange($1.range, with: $1.word) } }

    private let models: CoherePipeline.LoadedModels, endings: [Int], patience: Double
    init(_ models: CoherePipeline.LoadedModels, patience: Double = patience) {
        self.models = models; self.patience = patience
        endings = models.vocabulary.filter { $0.value.first.map { !$0.isLetter } ?? false }.map(\.key)
    }

    /// Where one of `words` was said and something else was written. `tokens`: all pieces of `text`, with `prompt` before them.
    func check(_ text: String, tokens: [Int], prompt: [Int], memory: Decoder.Memory, own: Own) async -> [Change] {
        let end = Date().addingTimeInterval(patience)
        guard !own.words.isEmpty, !tokens.isEmpty, prompt.count + tokens.count < models.cacheLength else { return [] }
        let places = await MainActor.run { OwnWords.maybes(own.words, in: text, keep: own.keep) }
        guard !places.isEmpty, let starts = starts(of: tokens, in: text), let run = try? Run(models, memory) else { return [] }
        let pieces = pieces(of: places.flatMap { Self.spellings($0) }), all = prompt + tokens
        var found: [(place: OwnWords.Maybe, score: Double)] = []
        // The last place first: what is written there may be lost once an earlier one was tried, see `Run`.
        for place in places.sorted(by: { $0.difference < $1.difference }).prefix(Self.most).sorted(by: { $0.range.lowerBound > $1.range.lowerBound }) {
            guard Date() < end, !Task.isCancelled else { break }
            guard let n = starts.firstIndex(of: place.range.lowerBound), let cost = try? run.cost(of: Self.spellings(place), at: prompt.count + n, after: all, pieces, endings, startsWithSpace: models.vocabulary[tokens[n]]?.hasPrefix("▁") == true, limit: place.limit, until: end) else { continue }
            found.append((place, Double(cost) / 12 + place.difference * 2))
        }
        var out: [Change] = []
        for f in found.sorted(by: { $0.score < $1.score }) where !out.contains(where: { $0.range.overlaps(f.place.range) }) { out.append(Change(range: f.place.range, word: f.place.term)) }
        return out.sorted { $0.range.lowerBound < $1.range.lowerBound }
    }

    // MARK: Languages

    /// Going back in time doesn't work with every decoder.
    var canCompare: Bool { models.decoderVariant.usesStaticSelfMask }
    /// Nil: none that the user has chosen, so Nano finds it out by itself.
    struct Other { let language: CohereAsrConfig.Language? }
    /// Another language that fits clearly better to what was just written in the expected one. The language is the last thing Nano is told, so it only has to go back to there.
    /// 0.5 was best, measured with 600 words: with less, the language changes for nothing, and with more, a real change goes unnoticed.
    static let lead = 0.5
    /// Without anything said before, the chosen languages are compared as equals: 70 of 84 single words right instead of 66 (January 2027, 11 languages). Any other language still needs the lead.
    func other(than guess: ExpectedLanguage.Guess, heard: CohereAsrConfig.Language, prompt: [Int], memory: Decoder.Memory) -> Other? {
        let end = Date().addingTimeInterval(patience), step = prompt.count - 1, steps = memory.likely.filter { $0.key >= step }
        guard !steps.isEmpty, let run = try? Run(models, memory) else { return nil }
        var best = steps.values.reduce(0, +) + (guess.isSure ? Self.lead : 0), found: Other?
        for language in guess.others.compactMap(CohereAsrConfig.Language.init).filter({ $0 != heard }) + [nil] {
            guard let token = try? models.model.promptSequence(language: language, mode: .clean).last, let sum = try? run.sum(from: token, at: step, atLeast: best + (language == nil && !guess.isSure ? Self.lead : 0), until: end) else { continue }
            best = sum; found = Other(language: language)
        }
        return found
    }
    /// The piece that is most likely next, and how likely it is.
    static func favorite(_ all: [Float]) -> (piece: Int, likely: Double) {
        guard let (best, top) = all.isEmpty ? nil : vDSP.indexOfMaximum(all) else { return (0, 0) }
        return (Int(best), -log(Double(vDSP.sum(vForce.exp(vDSP.add(-top, all))))))
    }

    /// "LUKSO" is easier to write as "Lukso". The text gets it as it is in the list.
    private static func spellings(_ place: OwnWords.Maybe) -> [String] {
        let low = place.term.lowercased(), all = [place.term, place.term.prefix(1).uppercased() + place.term.dropFirst().lowercased()] + (place.isOrdinary ? [] : [low])
        return Set(all).map { "▁" + $0.replacingOccurrences(of: " ", with: "▁") }
    }
    /// Where each piece begins that begins a word. Nil if the text isn't exactly its pieces.
    private func starts(of tokens: [Int], in text: String) -> [String.Index?]? {
        var at = text.startIndex, out: [String.Index?] = []
        for token in tokens {
            guard var piece = models.vocabulary[token].map({ $0[...] }) else { return nil }
            while piece.first == "▁" { piece.removeFirst(); if at > text.startIndex || text.first == " " { guard at < text.endIndex, text[at] == " " else { return piece.isEmpty && at == text.endIndex ? out : nil }; at = text.index(after: at) } }
            guard text[at...].hasPrefix(piece) else { return nil }
            out.append(piece.isEmpty ? nil : at); at = text.index(at, offsetBy: piece.count)
        }
        return out
    }
    /// Every piece that one of these could be written with.
    private func pieces(of spellings: [String]) -> [Character: [(id: Int, text: String)]] {
        var parts = Set<String>()
        for s in Set(spellings) { for i in s.indices { var j = i; while j < s.endIndex { j = s.index(after: j); parts.insert(String(s[i..<j])) } } }
        return models.vocabulary.reduce(into: [:]) { if parts.contains($1.value), let first = $1.value.first { $0[first, default: []].append(($1.key, $1.value)) } }
    }

    /// Nano's decoder from any earlier step on. What was written after that is only hidden, so going back costs nothing.
    /// It writes into the memory Nano just used, because a keyboard has no room for more. So a place can't be looked at again once an earlier one was tried.
    private final class Run {
        private let m: CoherePipeline.LoadedModels, model: MLModel, fixed: [String: MLFeatureValue], names: [String], mask: MLMultiArray, token: MLMultiArray, place: MLMultiArray
        /// The newest memory, and the one before, which is written next.
        private var now: [String: MLFeatureValue] = [:], next: [String: MLFeatureValue] = [:], lowest = Int.max
        private var first: (step: Int, likely: [Float])?
        init(_ m: CoherePipeline.LoadedModels, _ memory: Decoder.Memory) throws {
            guard let input = memory.input, let output = memory.output, m.decoderVariant.usesStaticSelfMask else { throw CocoaError(.featureUnsupported) }
            self.m = m; model = (m.decoder as? Decoder)?.real ?? m.decoder
            names = (0..<m.numDecoderLayers).flatMap { ["k_cache_\($0)", "v_cache_\($0)"] }
            mask = try MLMultiArray(shape: [1, 1, 1, NSNumber(value: m.cacheLength)], dataType: m.cacheDataType)
            token = try MLMultiArray(shape: [1, 1], dataType: .int32); place = try MLMultiArray(shape: [1, 1], dataType: .int32)
            var fixed: [String: MLFeatureValue] = ["attention_mask": .init(multiArray: mask), "input_id": .init(multiArray: token), "position_id": .init(multiArray: place)]
            for name in input.featureNames where fixed[name] == nil && !names.contains(name) { fixed[name] = input.featureValue(for: name) }
            self.fixed = fixed; now = try written(output)
            for name in names { guard let old = input.featureValue(for: name) else { throw CocoaError(.featureUnsupported) }; next[name] = old }
        }
        private func written(_ output: MLFeatureProvider) throws -> [String: MLFeatureValue] {
            try names.reduce(into: [:]) { guard let value = output.featureValue(for: $1 + "_out") else { throw CocoaError(.featureUnsupported) }; $0[$1] = value }
        }
        /// How likely each piece is after `id`.
        private func step(_ id: Int, at step: Int) throws -> [Float] {
            try autoreleasepool {
                for i in 0..<m.cacheLength { mask[i] = i <= step ? 0 : -10_000 }
                token[0] = NSNumber(value: id); place[0] = NSNumber(value: step)
                let options = MLPredictionOptions(); options.outputBackings = Dictionary(uniqueKeysWithValues: next.compactMap { name, value in value.multiArrayValue.map { (name + "_out", $0 as Any) } })
                let output = try model.prediction(from: MLDictionaryFeatureProvider(dictionary: fixed.merging(now) { a, _ in a }), options: options)
                guard let logits = output.featureValue(for: "logits")?.multiArrayValue else { throw CocoaError(.featureUnsupported) }
                (next, now) = (now, try written(output))
                return MLShapedArray<Float>(converting: logits).scalars
            }
        }
        /// How likely everything is that Nano writes after `token`. Nil as soon as it's clear that it isn't more than `least`.
        func sum(from token: Int, at start: Int, atLeast least: Double, until end: Date) throws -> Double? {
            guard start <= lowest else { return nil }
            lowest = start; first = nil
            var sum = 0.0, next = token
            for step in start..<m.cacheLength {
                guard Date() < end else { return nil }
                let new = SecondListen.favorite(try self.step(next, at: step))
                sum += new.likely; next = new.piece
                if sum <= least { return nil }
                if next == CohereAsrConfig.SpecialTokens.eosToken { return sum }
            }
            return nil
        }
        /// Nil: something else was said.
        func cost(of spellings: [String], at step: Int, after all: [Int], _ pieces: [Character: [(id: Int, text: String)]], _ endings: [Int], startsWithSpace: Bool, limit: Float, until end: Date) throws -> Float? {
            guard step <= lowest else { return nil }
            lowest = step
            if first?.step != step { first = (step, try self.step(all[step - 1], at: step - 1)) }
            var best: Float?
            for spelling in spellings {
                var rest = spelling[...], likely = first!.likely, at = step, cost: Float = 0
                if !startsWithSpace { rest.removeFirst() }
                while let letter = rest.first {
                    guard Date() < end, let piece = pieces[letter]?.filter({ rest.hasPrefix($0.text) }).max(by: { likely[$0.id] < likely[$1.id] }) else { cost = .infinity; break }
                    cost += likely.max()! - likely[piece.id]
                    if cost > min(limit, best ?? limit) { break }
                    likely = try self.step(piece.id, at: at); at += 1; rest.removeFirst(piece.text.count)
                }
                guard rest.isEmpty else { continue }
                cost += likely.max()! - (endings.lazy.map { likely[$0] }.max() ?? 0)  // and the word has to end there
                if cost <= min(limit, best ?? limit) { best = cost }
            }
            return best
        }
    }
}
