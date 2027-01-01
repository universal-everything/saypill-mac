import AppKit
import os
import SwiftUI
import Testing
@testable import SayPillKit

/// What keeps SayPill quick and in one piece: memory, downloads, the history and the pill.
@Suite @MainActor struct ReliableTests {
    private func folder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("saypill-reliable-\(UUID())")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }
    private func settings(_ folder: URL) -> SayPillKit.Settings { SayPillKit.Settings(store: UserDefaults(suiteName: folder.lastPathComponent)!, folder: folder) }
    private func remove(_ folder: URL) { try? FileManager.default.removeItem(at: folder); UserDefaults.standard.removePersistentDomain(forName: folder.lastPathComponent) }

    nonisolated private static func memory() -> Int {
        var info = task_vm_info_data_t(), count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        _ = withUnsafeMutablePointer(to: &info) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) } }
        return Int(info.phys_footprint) / 1_000_000
    }
    /// The translation model is a file of 2.1 GB. Other tests run at the same time and need memory too, so one good try of five is enough: a check that keeps the file in memory needs more than 1,200 MB every time.
    @Test func checkingABigFileNeedsLittleMemory() async throws {
        let folder = try folder(), file = folder.appendingPathComponent("big"), size: UInt64 = 1_500_000_000; defer { remove(folder) }
        FileManager.default.createFile(atPath: file.path, contents: nil)
        let handle = try FileHandle(forWritingTo: file); try handle.truncate(atOffset: size); try handle.close()
        var used: [Int] = []
        while used.count < 5, used.last ?? .max >= 900 {
            let before = Self.memory(), check = Task.detached { try? ModelDownloader.verify(file, ModelFile(path: "big", size: Int64(size), sha256: "")) }
            let most = Task.detached { var most = 0; while !Task.isCancelled { most = max(most, Self.memory()); try? await Task.sleep(for: .milliseconds(5)) }; return most }
            _ = await check.value; most.cancel(); used.append(await most.value - before)
        }
        #expect(used.last! < 900, "\(used) MB")
    }
    @Test func aDownloadReportsOnlyWhatCanBeSeen() {
        let seen = OSAllocatedUnfairLock(initialState: [Double]()), report = ModelDownloader.inSteps { value in seen.withLock { $0.append(value) } }
        for n in 0...100_000 { report(Double(n) / 100_000) }
        let all = seen.withLock { $0 }
        #expect(all.count <= 502 && all.first == 0 && all.last == 1)
        #expect(zip(all, all.dropFirst()).allSatisfy { $1 - $0 < 0.003 })
        report(0.4); #expect(seen.withLock { $0.last } == 0.4, "it began again")
    }
    @Test func aFullDiskIsNoReasonForAnotherSource() {
        let full = NSError(domain: NSPOSIXErrorDomain, code: Int(ENOSPC))
        #expect(ModelDownloader.isFull(full) && ModelDownloader.isFull(CocoaError(.fileWriteOutOfSpace)))
        #expect(ModelDownloader.isFull(URLError(.cannotWriteToFile)) && ModelDownloader.isFull(NSError(domain: "x", code: 1, userInfo: [NSUnderlyingErrorKey: full])))
        #expect(!ModelDownloader.isFull(URLError(.networkConnectionLost)) && !ModelDownloader.isFull(CocoaError(.fileNoSuchFile)))
    }
    @Test func aLostConnectionGoesOnByItself() async throws {
        let folder = try folder(); defer { remove(folder) }
        let c = DictationController(settings: settings(folder)), asked = NSMutableArray()
        c.isHere = { _ in false }; c.retrySeconds = .milliseconds(20); c.loads = { model, _ in asked.add(model.id) }
        c.goOnLater(c.settings.model)
        for _ in 0..<6000 where asked.count == 0 { try await Task.sleep(for: .milliseconds(10)) }
        #expect(asked as? [String] == [c.settings.model.id])
        c.goOnLater(SpeechModel.all.first { $0.id != c.settings.model.id }!); try await Task.sleep(for: .milliseconds(100)); #expect(asked.count == 1, "nobody needs the other one")
    }

    private struct Stuck: SpeechEngine { func transcribe(_ samples: [Float], language: SpokenLanguage) async throws -> String { try await Task.sleep(for: .seconds(60)); return "" } }
    private struct Quick: SpeechEngine { func transcribe(_ samples: [Float], language: SpokenLanguage) async throws -> String { "Hello" } }
    /// One that never answers must not keep its successor in memory.
    @Test func aModelThatHangsIsForgotten() async throws {
        let loads = OSAllocatedUnfairLock(initialState: 0), host = EngineHost(), sound = (0..<16_000).map { Float(sin(Double($0) / 10)) * 0.3 }
        let model = SpeechModel(id: "test", name: "", note: "", repo: "", revision: "", subfolder: "", contents: [], megabytes: 0, load: { _ in loads.withLock { $0 += 1; return $0 } == 1 ? Stuck() as SpeechEngine : Quick() })
        let stuck = Task { try await host.transcribe(sound, with: model, language: .en) }
        while await !host.isLoaded { try await Task.sleep(for: .milliseconds(5)) }
        await host.unload(); #expect(await host.isLoaded, "it is in use")
        await host.startAgain()
        #expect(try await host.transcribe(sound, with: model, language: .en) == "Hello")
        await host.unload(); #expect(await !host.isLoaded)
        stuck.cancel(); _ = await stuck.result
        let again = Task { try await host.transcribe(sound, with: model, language: .en) }; _ = try await again.value
        await host.unload(); #expect(await !host.isLoaded, "the old one doesn't count twice")
    }

    @Test func aDamagedHistoryIsKept() throws {
        let folder = try folder(), file = folder.appendingPathComponent("history.json"), copy = folder.appendingPathComponent("history-damaged.json"); defer { remove(folder) }
        let broken = Data("[{\"text\": \"Hel".utf8); try broken.write(to: file)
        let s = settings(folder); s.keepHistory = true
        #expect(s.history.isEmpty); s.remember("New")
        #expect(try Data(contentsOf: copy) == broken && s.history.count == 1)
        s.history = []; #expect(!FileManager.default.fileExists(atPath: copy.path), "deleting everything means everything")
    }
    /// Nobody should wait long for the names after hours of talking: four times the text takes about four times as long, on any Mac.
    @Test func longTextsAndTheDictionary() {
        let one = ["My older sister opened the window on a cold morning.", "It cost twenty five euros.", "By the way, Anna called.", "The young doctor repaired the roof with great pleasure."]
        func work(_ count: Int) -> Double {  // only what this thread does, without the other tests
            let text = (0..<count).map { one[$0 % 4] }.joined(separator: " "), begin = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
            #expect(WordList.apply(["SayPill", "Universal Everything"], to: text, judge: { _ in .common }) == text)
            return Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - begin)
        }
        let short = work(500), long = work(2000)
        #expect(long / short < 9, "\(long / short) times as long")
    }

    /// A Retina screen has the scale 2, others have 1.
    private final class Screen: NSWindow { var scale = 1.0; override var backingScaleFactor: CGFloat { scale } }
    private func picture(_ view: some View, scale: Int) -> NSBitmapImageRep {
        let host = NSHostingView(rootView: view.frame(width: 120, height: 40).background(.black)); host.frame = CGRect(x: 0, y: 0, width: 120, height: 40)
        let window = Screen(contentRect: CGRect(x: -9000, y: -9000, width: 120, height: 40), styleMask: .borderless, backing: .buffered, defer: false); window.isReleasedWhenClosed = false; window.scale = Double(scale)
        window.contentView = host; host.layoutSubtreeIfNeeded()
        let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 120 * scale, pixelsHigh: 40 * scale, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        image.size = host.bounds.size; host.cacheDisplay(in: host.bounds, to: image); window.contentView = nil
        return image
    }
    /// macOS moves the bars of the pill. They have to look the same as before, on every screen.
    /// SwiftUI rounds to whole pixels and the layers don't, so the ends of a bar may differ by one pixel together. A bar in the wrong place differs by more.
    @Test(arguments: [LayoutDirection.leftToRight, .rightToLeft], [1, 2]) func theVoiceBarsLookTheSame(_ direction: LayoutDirection, scale: Int) {
        let meter = LevelMeter(); meter.levels = (0..<14).map { Float($0 * 5 % 14) / 13 }
        let old = picture(Waveform(meter: meter).environment(\.layoutDirection, direction), scale: scale), new = picture(PillWave(meter: meter).environment(\.layoutDirection, direction), scale: scale)
        var white = 0.0, most = 0.0
        for x in 0..<old.pixelsWide {
            var off = 0.0
            for y in 0..<old.pixelsHigh {
                let a = old.colorAt(x: x, y: y)!.brightnessComponent, b = new.colorAt(x: x, y: y)!.brightnessComponent
                off += abs(a - b); white += a
            }
            most = max(most, off)
        }
        #expect(white > 100 && most < 1.5, "\(most) pixels")
    }
    @Test func theDotsGoOnWithoutTheApp() {
        #expect((0..<3).allSatisfy { i in (0..<100).allSatisfy { (0.35...1).contains(DotLayers.strength(i, at: Double($0) / 50)) } })
        #expect(abs(DotLayers.strength(1, at: 3) - DotLayers.strength(1, at: 3 + DotLayers.period)) < 0.0001, "no jump when it starts again")
        let dots = DotLayers(), window = NSWindow(contentRect: CGRect(x: -9000, y: -9000, width: 60, height: 20), styleMask: .borderless, backing: .buffered, defer: false); window.isReleasedWhenClosed = false
        window.contentView?.addSubview(dots); #expect(dots.shapes.allSatisfy { $0.animation(forKey: "wave") != nil })
        #expect(dots.hitTest(.zero) == nil, "clicks go to the pill")
    }
}
