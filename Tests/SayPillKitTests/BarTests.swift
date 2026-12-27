import AppKit
import Testing
@testable import SayPillKit

/// Drives the real floating panel and looks at the pixels it shows.
@Suite(.serialized) @MainActor struct BarTests {
    private func whitePixels(_ bar: BarPanel) async throws -> Int {
        try await Task.sleep(for: .milliseconds(350))
        let view = bar.panel.contentView!, image = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
        view.cacheDisplay(in: view.bounds, to: image)
        var count = 0
        for x in 0..<image.pixelsWide { for y in 0..<image.pixelsHigh {
            if let c = image.colorAt(x: x, y: y), c.alphaComponent > 0.9, c.brightnessComponent > 0.9 { count += 1 }
        } }
        return count
    }
    @Test func waveformAppearsAndMovesWithTheVoice() async throws {
        let name = "saypill-bar-test", store = UserDefaults(suiteName: name)!, folder = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { store.removePersistentDomain(forName: name); try? FileManager.default.removeItem(at: folder) }
        let controller = DictationController(settings: Settings(store: store, folder: folder))
        let bar = BarPanel(controller: controller, openSettings: {})
        defer { bar.panel.orderOut(nil) }
        _ = try await whitePixels(bar)
        controller.phase = .recording(handsFree: false)
        let quiet = try await whitePixels(bar)
        #expect(quiet > 50, "the waveform should show as soon as recording starts")
        for _ in 0..<14 { controller.meter.push(0.8) }
        let loud = try await whitePixels(bar)
        #expect(loud > quiet * 3, "quiet \(quiet), loud \(loud)")
        controller.phase = .idle
        #expect(try await whitePixels(bar) < 50, "back to the small pill")
    }
    /// Width of the dark pill and how far its middle is from the middle of the window, in points.
    private func pill(_ bar: BarPanel) -> (width: Double, offset: Double, window: Double) {
        let view = bar.panel.contentView!, image = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
        view.cacheDisplay(in: view.bounds, to: image)
        let scale = Double(image.pixelsWide) / view.bounds.width, y = image.pixelsHigh - Int(17 * scale)
        let dark = (0..<image.pixelsWide).filter { (image.colorAt(x: $0, y: y)?.alphaComponent ?? 0) > 0.12 }
        guard let first = dark.first, let last = dark.last else { return (0, 0, view.bounds.width) }
        return (Double(last - first + 1) / scale, (Double(first + last + 1) / 2 / scale) - view.bounds.width / 2, view.bounds.width)
    }
    @Test(arguments: [false, true]) func growsAndShrinksInPlace(reduceMotion: Bool) async throws {
        let name = "saypill-grow-test", store = UserDefaults(suiteName: name)!, folder = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { store.removePersistentDomain(forName: name); try? FileManager.default.removeItem(at: folder) }
        let controller = DictationController(settings: Settings(store: store, folder: folder))
        let bar = BarPanel(controller: controller, openSettings: {})
        defer { bar.panel.orderOut(nil) }
        bar.reduceMotion = { reduceMotion }
        try await Task.sleep(for: .milliseconds(400))
        #expect(abs(pill(bar).width - 42) < 3 && pill(bar).window == 72)
        for (phase, target) in [(DictationController.Phase.recording(handsFree: false), 124.0), (.recording(handsFree: true), 184), (.idle, 42)] {
            let start = pill(bar).width
            controller.phase = phase
            var widths: [Double] = []
            for _ in 0..<45 {
                try await Task.sleep(for: .milliseconds(8))
                let now = pill(bar)
                widths.append(now.width)
                #expect(abs(now.offset) < 1.5, "stays centred, was off by \(now.offset)")
            }
            let between = Set(widths.filter { $0 > min(start, target) + 4 && $0 < max(start, target) - 4 })
            // It glides instead of jumping. A slow Mac shows few steps of it.
            #expect(between.isEmpty == reduceMotion, "\(start) to \(target): \(widths)")
            #expect(abs(widths.last! - target) < 3, "ends at \(widths.last!)")
        }
        #expect(pill(bar).window == 72, "the idle window covers no more than the small pill")
    }
    @Test func theRowOfLanguagesOpensAndCloses() async throws {
        let name = "saypill-row-test", store = UserDefaults(suiteName: name)!, folder = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { store.removePersistentDomain(forName: name); try? FileManager.default.removeItem(at: folder) }
        let controller = DictationController(settings: Settings(store: store, folder: folder)), bar = BarPanel(controller: controller, openSettings: {})
        defer { bar.panel.orderOut(nil) }
        var output = Output(recent: ["es"], usual: ["de", "ja"], available: ["es", "de", "ja"])
        controller.output = output; controller.phase = .recording(handsFree: false)
        try await Task.sleep(for: .milliseconds(700))
        let bottom = bar.panel.frame.minY, low = bar.panel.frame.height
        output.find("de"); output.toggle(); controller.output = output
        try await Task.sleep(for: .milliseconds(700))
        #expect(bar.panel.frame.height == low + LanguageRow.height + 4 && bar.panel.frame.minY == bottom && bar.panel.frame.width >= LanguageRow.width(output))
        #expect(abs(pill(bar).width - (BarView.pillSize(for: controller.phase, output: output).width - 6)) < 3 && abs(pill(bar).offset) < 1.5)
        output.close(); controller.output = output; controller.phase = .working
        try await Task.sleep(for: .milliseconds(700))
        #expect(bar.panel.frame.height == low && abs(pill(bar).width - 124) < 3)
    }
    /// After a translation, only the small pill is there. It grows under the mouse and shrinks when the mouse leaves.
    @Test func theWayBackIsSmall() async throws {
        let name = "saypill-back-test", store = UserDefaults(suiteName: name)!, folder = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { store.removePersistentDomain(forName: name); try? FileManager.default.removeItem(at: folder) }
        let controller = DictationController(settings: Settings(store: store, folder: folder)), bar = BarPanel(controller: controller, openSettings: {})
        defer { bar.panel.orderOut(nil) }
        var mouse = CGPoint(x: 500, y: 500); controller.mouse = { mouse }
        controller.showTranslated("de", own: false)
        try await Task.sleep(for: .milliseconds(500))
        #expect(bar.panel.frame.size == CGSize(width: 72, height: 32) && abs(pill(bar).width - 42) < 3, "covers no more than the resting pill")
        controller.pointer(over: true); #expect(controller.phase == .translated("de", own: false), "the mouse was there before and hasn't moved")
        mouse.x += 10; controller.pointer(over: true); try await Task.sleep(for: .milliseconds(500))
        #expect(controller.phase == .translated("de", own: false, open: true) && bar.panel.frame.width > 200)
        controller.pointer(over: false); controller.pointer(over: true); try await Task.sleep(for: .milliseconds(600))
        #expect(controller.phase == .translated("de", own: false, open: true), "a slip of the mouse")
        controller.pointer(over: false); try await Task.sleep(for: .milliseconds(1000))
        #expect(controller.phase == .translated("de", own: false) && bar.panel.frame.width == 72)
        controller.dismissNotice(); #expect(controller.phase == .idle)
        // It goes away by itself, also if macOS never says that the mouse has left. While the mouse moves on it, it stays.
        #expect(controller.translatedSeconds == 10); controller.translatedSeconds = 1
        for open in [false, true] {
            controller.showTranslated("de", own: open, open: open); try await Task.sleep(for: .milliseconds(500)); #expect(controller.phase != .idle)
            if open { for _ in 0..<6 { mouse.x += 10; controller.pointer(over: true); try await Task.sleep(for: .milliseconds(250)); #expect(controller.phase != .idle) } }
            for _ in 0..<40 where controller.phase != .idle { try await Task.sleep(for: .milliseconds(100)) }
            #expect(controller.phase == .idle)
        }
    }
    @Test func hidesWhenNotInUseButStillShowsDictation() async throws {
        let name = "saypill-hide-test", store = UserDefaults(suiteName: name)!, folder = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { store.removePersistentDomain(forName: name); try? FileManager.default.removeItem(at: folder) }
        let settings = Settings(store: store, folder: folder), controller = DictationController(settings: settings)
        let bar = BarPanel(controller: controller, openSettings: {})
        defer { bar.panel.orderOut(nil) }
        func visible() async throws -> Bool { try await Task.sleep(for: .milliseconds(400)); return bar.panel.isVisible }
        #expect(try await visible())
        settings.showBar = false; #expect(try await !visible())
        controller.phase = .recording(handsFree: false); #expect(try await visible())
        controller.phase = .idle; #expect(try await !visible())
        controller.show("Hello", seconds: 5); #expect(try await visible())
        controller.dismissNotice(); #expect(try await !visible())
        settings.showBar = true; #expect(try await visible())
    }
    /// Real mouse events on the X of the ⌘V note: quick and slow clicks, in the middle and near the edge, also with a small slip.
    @Test func closeButtonAlwaysWorks() async throws {
        let name = "saypill-close-test", store = UserDefaults(suiteName: name)!, folder = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { store.removePersistentDomain(forName: name); try? FileManager.default.removeItem(at: folder) }
        let controller = DictationController(settings: Settings(store: store, folder: folder))
        let bar = BarPanel(controller: controller, openSettings: {})
        defer { bar.panel.orderOut(nil) }
        func send(_ type: NSEvent.EventType, _ p: CGPoint) {
            bar.panel.sendEvent(NSEvent.mouseEvent(with: type, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: bar.panel.windowNumber,
                                                   context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1)!)
        }
        // The button is 26 points wide and ends 9 points from the right edge of the window.
        var failed: [String] = []
        for wait in [300, 1500] { for hold in [10, 90, 300] { for (dx, dy, slip) in [(0.0, 0.0, 0.0), (10, 10, 0), (0, 0, 2), (15, 0, 0)] {
            controller.show(.pasteYourself("No text field. Select one and press"), seconds: 10)
            try await Task.sleep(for: .milliseconds(wait))
            let p = CGPoint(x: bar.panel.frame.width - 22 + dx, y: 22 + dy)
            send(.leftMouseDown, p); try await Task.sleep(for: .milliseconds(hold))
            if slip > 0 { send(.leftMouseDragged, CGPoint(x: p.x - slip, y: p.y)) }
            send(.leftMouseUp, CGPoint(x: p.x - slip, y: p.y)); try await Task.sleep(for: .milliseconds(60))
            if controller.phase != .idle { failed.append("after \(wait) ms, held \(hold) ms, offset \(dx)/\(dy), slip \(slip)") }
            controller.phase = .idle; try await Task.sleep(for: .milliseconds(320))
        } } }
        #expect(failed.isEmpty, "\(failed.count) of 24 clicks ignored: \(failed.joined(separator: "; "))")
    }
    /// X on the left throws away or stops, the white button on the right does what people want most.
    @Test func buttonsAreWherePeopleSeeThem() async throws {
        let name = "saypill-buttons-test", store = UserDefaults(suiteName: name)!, folder = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { store.removePersistentDomain(forName: name); try? FileManager.default.removeItem(at: folder) }
        let controller = DictationController(settings: Settings(store: store, folder: folder))
        controller.phase = .recording(handsFree: true)
        let bar = BarPanel(controller: controller, openSettings: {}); defer { bar.panel.orderOut(nil) }
        /// How bright the pill is there, next to the sign in the circle.
        func light(_ x: CGFloat) -> CGFloat {
            let view = bar.panel.contentView!, image = view.bitmapImageRepForCachingDisplay(in: view.bounds)!; view.cacheDisplay(in: view.bounds, to: image)
            let scale = CGFloat(image.pixelsWide) / view.bounds.width
            return image.colorAt(x: Int(x * scale), y: Int(22 * scale))?.usingColorSpace(.deviceRGB)?.brightnessComponent ?? 0
        }
        for phase in [DictationController.Phase.recording(handsFree: true), .reading(.reading), .reading(.paused)] {
            controller.phase = phase; try await Task.sleep(for: .milliseconds(600)); let width = bar.panel.frame.width
            #expect(light(22 - 9) < 0.4 && light(width - 22 + 9) > 0.95, "\(phase): grey on the left, white on the right")
        }
        controller.phase = .idle
    }
    /// Runs in real time.
    @Test func pasteNoteDisappearsAfterTenSeconds() async throws {
        let name = "saypill-note-test", store = UserDefaults(suiteName: name)!, folder = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { store.removePersistentDomain(forName: name); try? FileManager.default.removeItem(at: folder) }
        let controller = DictationController(settings: Settings(store: store, folder: folder))
        let bar = BarPanel(controller: controller, openSettings: {})
        defer { bar.panel.orderOut(nil) }
        #expect(DictationController.pasteNoteSeconds == 10)
        controller.show(.pasteYourself("No text field. Select one and press"), seconds: DictationController.pasteNoteSeconds)
        let early = try await whitePixels(bar)
        try await Task.sleep(for: .seconds(8.15))
        let late = try await whitePixels(bar)
        #expect(late > 50, "still there after 9 seconds")
        #expect(late < early - 40, "the ring runs down: \(early) to \(late)")
        try await Task.sleep(for: .seconds(1.6))
        #expect(controller.phase == .idle)
        #expect(try await whitePixels(bar) < 50, "gone after 10 seconds")
    }
}

@Suite struct LevelScaleTests {
    /// Levels measured in real recordings: room noise -63 to -53 dB, normal speech around -43, loud syllables -36 to -31.
    @Test func quietIsFlatAndSpeechIsNot() {
        var scale = LevelScale()
        for db in [-57, -55, -60, -54, -58, -56, -53, -59] as [Float] { #expect(scale.level(decibels: db) < 0.1) }
        let normal = scale.level(decibels: -43), loud = scale.level(decibels: -34)
        #expect(normal > 0.1 && normal < 0.5, "normal \(normal)")
        #expect(loud > normal + 0.2 && loud < 1, "loud \(loud)")
    }
    @Test func softSpeechStillShows() {
        var scale = LevelScale()
        for db in [-57, -59, -56] as [Float] { _ = scale.level(decibels: db) }
        #expect(scale.level(decibels: -46) > 0.1)
    }
    /// A call can turn the microphone far down for other apps.
    @Test func aQuietMicrophoneFillsTheBarToo() {
        var scale = LevelScale(), highest: Float = 0
        for i in 0..<150 { let v = scale.level(decibels: i % 6 == 0 ? -72 : -58); if i > 100 { highest = max(highest, v) } }
        #expect(highest > 0.6, "highest \(highest)")
        for db in [-73, -72, -74, -71] as [Float] { #expect(scale.level(decibels: db) < 0.1, "pauses stay flat") }
    }
    @Test func adaptsToANoisyRoom() {
        var scale = LevelScale()
        for _ in 0..<50 { _ = scale.level(decibels: -44) }
        #expect(scale.level(decibels: -43) < 0.1)
        #expect(scale.level(decibels: -28) > 0.1)
    }
    @Test func staysVisibleWhileTalkingForLong() {
        var scale = LevelScale(), last: Float = 0
        for i in 0..<600 { last = max(scale.level(decibels: i % 12 == 0 ? -54 : -40), i > 590 ? last : 0) }  // a minute with short pauses
        #expect(last > 0.1)
    }
}

@Suite struct CountdownTests {
    @Test func runsDownFromTenToOne() {
        let start = Date(), ends = start.addingTimeInterval(10)
        func at(_ t: Double) -> (seconds: Int, share: Double) { Countdown<Never>.left(until: ends, at: start.addingTimeInterval(t), total: 10) }
        #expect(at(0).seconds == 10 && at(0).share == 1)
        #expect(at(0.5).seconds == 10 && at(1.01).seconds == 9 && at(9.5).seconds == 1)
        #expect(abs(at(5).share - 0.5) < 0.001)
        #expect(at(12).seconds == 1 && at(12).share == 0)     // while it fades out
    }
}
