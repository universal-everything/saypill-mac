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
        // Only the pill, which is on top, not the emojis below it.
        for x in 0..<image.pixelsWide { for y in 0..<min(image.pixelsHigh, 44 * image.pixelsWide / Int(view.bounds.width)) {
            if let c = image.colorAt(x: x, y: y), c.alphaComponent > 0.9, c.brightnessComponent > 0.9 { count += 1 }
        } }
        return count
    }
    /// GitHub's Mac can take much longer for the same movement. Whether it ended right is checked after this.
    private func soon(_ isThere: () -> Bool) async throws { for _ in 0..<500 where !isThere() { try await Task.sleep(for: .milliseconds(10)) } }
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
        controller.phase = .idle; try await soon { bar.panel.frame.width == 72 }
        #expect(try await whitePixels(bar) < 50, "back to the small pill")
    }
    /// Width of the dark pill and how far its middle is from the middle of the window, in points. `below`: how many other bubbles are above it.
    /// `upper`: its width near the upper edge, where the emojis below it never touch it.
    private func pill(_ bar: BarPanel, below: Int = 0) -> (width: Double, offset: Double, window: Double, upper: Double) {
        let view = bar.panel.contentView!, image = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
        view.cacheDisplay(in: view.bounds, to: image)
        let scale = Double(image.pixelsWide) / view.bounds.width
        func isDark(_ x: Int, _ y: Int) -> Bool { (image.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.12 }
        var top = 0, end = 0
        for _ in 0...below { top = end; while top < image.pixelsHigh, !isDark(image.pixelsWide / 2, top) { top += 1 }; end = top; while end < image.pixelsHigh, isDark(image.pixelsWide / 2, end) { end += 1 } }
        let dark = (0..<image.pixelsWide).filter { isDark($0, (top + end) / 2) }
        // It slides over the emojis while they fade out, so its middle is measured near its upper edge, and only what belongs together counts.
        let y = top + Int(3 * scale), middle = image.pixelsWide / 2
        guard y < image.pixelsHigh, isDark(middle, y) else { return (0, 0, view.bounds.width, 0) }
        // Emojis that fade out right beside it are fainter than the pill and don't count.
        let edge = (image.colorAt(x: middle, y: y)?.alphaComponent ?? 0) * 0.7
        func isPill(_ x: Int) -> Bool { (image.colorAt(x: x, y: y)?.alphaComponent ?? 0) > edge }
        let left = (0...middle).reversed().first { !isPill($0) }.map { $0 + 1 } ?? 0, right = (middle..<image.pixelsWide).first { !isPill($0) }.map { $0 - 1 } ?? image.pixelsWide - 1
        guard let first = dark.first, let last = dark.last else { return (0, 0, view.bounds.width, 0) }
        return (Double(last - first + 1) / scale, (Double(left + right + 1) / 2 / scale) - view.bounds.width / 2, view.bounds.width, Double(right - left + 1) / scale)
    }
    @Test(arguments: [false, true]) func growsAndShrinksInPlace(reduceMotion: Bool) async throws {
        let name = "saypill-grow-test", store = UserDefaults(suiteName: name)!, folder = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { store.removePersistentDomain(forName: name); try? FileManager.default.removeItem(at: folder) }
        let controller = DictationController(settings: Settings(store: store, folder: folder))
        let bar = BarPanel(controller: controller, openSettings: {})
        defer { bar.panel.orderOut(nil) }
        bar.reduceMotion = { reduceMotion }
        try await Task.sleep(for: .milliseconds(400)); try await soon { bar.panel.frame.width == 72 }
        #expect(abs(pill(bar).width - 42) < 3 && pill(bar).window == 72)
        for (phase, target) in [(DictationController.Phase.recording(handsFree: false), 124.0), (.recording(handsFree: true), 184), (.idle, 42)] {
            let start = pill(bar).upper
            controller.phase = phase
            var widths: [Double] = [], upper: [Double] = []
            for _ in 0..<45 {
                try await Task.sleep(for: .milliseconds(8))
                let now = pill(bar)
                widths.append(now.width); upper.append(now.upper)
                #expect(abs(now.offset) < 1.5, "stays centred, was off by \(now.offset)")
            }
            let end = upper.last!, between = Set(upper.filter { $0 > min(start, end) + 4 && $0 < max(start, end) - 4 })
            // It glides instead of jumping. A slow Mac shows few steps of it, and in the first ones the emojis still touch the pill.
            #expect(between.isEmpty == reduceMotion, "\(start) to \(end): \(upper)")
            try await soon { abs(pill(bar).width - target) < 3 }
            #expect(abs(pill(bar).width - target) < 3, "ends at \(pill(bar).width)")
        }
        try await soon { bar.panel.frame.width == 72 }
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
        try await Task.sleep(for: .milliseconds(700)); try await soon { bar.panel.frame.height == 44 + EmojiRow.height }
        let bottom = bar.panel.frame.minY, low = bar.panel.frame.height
        output.find("de"); output.toggle(); controller.output = output
        try await Task.sleep(for: .milliseconds(700)); try await soon { bar.panel.frame.height == low + LanguageRow.height + 4 && abs(pill(bar, below: 1).width - (BarView.pillSize(for: controller.phase, output: output).width - 6)) < 3 }
        #expect(bar.panel.frame.height == low + LanguageRow.height + 4 && bar.panel.frame.minY == bottom && bar.panel.frame.width >= LanguageRow.width(output))
        #expect(abs(pill(bar, below: 1).width - (BarView.pillSize(for: controller.phase, output: output).width - 6)) < 3 && abs(pill(bar, below: 1).offset) < 1.5)
        output.close(); controller.output = output; controller.phase = .working
        try await Task.sleep(for: .milliseconds(700)); try await soon { bar.panel.frame.height == low - EmojiRow.height && abs(pill(bar).width - 124) < 3 }
        #expect(bar.panel.frame.height == low - EmojiRow.height && abs(pill(bar).width - 124) < 3, "the emojis are only there while someone talks")
    }
    /// The arrow keys while something is read: a small bubble on the side they go to. The pill itself doesn't move.
    @Test func aJumpShowsWhereItGoes() async throws {
        let name = "saypill-jump-test", store = UserDefaults(suiteName: name)!, folder = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { store.removePersistentDomain(forName: name); try? FileManager.default.removeItem(at: folder) }
        let controller = DictationController(settings: Settings(store: store, folder: folder)), bar = BarPanel(controller: controller, openSettings: {})
        defer { bar.panel.orderOut(nil) }
        controller.followReader(); controller.phase = .reading(.reading); try await Task.sleep(for: .milliseconds(600)); try await soon { bar.panel.frame.width == 170 }
        let before = bar.panel.frame; #expect(before.width == 170)
        controller.reader.onSkip(10); #expect(controller.jump?.isBack == false); try await Task.sleep(for: .milliseconds(500))
        try await soon { bar.panel.frame.width == 170 + JumpBubble.room }
        let there = bar.panel.frame; #expect(there.width == 170 + JumpBubble.room && abs(there.midX - before.midX) < 1 && there.minY == before.minY && there.height == before.height)
        controller.reader.onSkip(-10); try await Task.sleep(for: .milliseconds(500)); #expect(controller.jump?.isBack == true, "every key starts the time anew")
        try await Task.sleep(for: .milliseconds(900)); try await soon { controller.jump == nil && bar.panel.frame == before }; #expect(controller.jump == nil && bar.panel.frame == before, "and it goes by itself")
        controller.reader.onSkip(10); controller.reader.onChange(.stopped); #expect(controller.jump == nil && controller.phase == .idle)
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
        try await Task.sleep(for: .milliseconds(500)); try await soon { bar.panel.frame.size == CGSize(width: 72, height: 32) && abs(pill(bar).width - 42) < 3 }
        #expect(bar.panel.frame.size == CGSize(width: 72, height: 32) && abs(pill(bar).width - 42) < 3, "covers no more than the resting pill")
        controller.pointer(over: true); #expect(controller.phase == .translated("de", own: false), "the mouse was there before and hasn't moved")
        mouse.x += 10; controller.pointer(over: true); try await Task.sleep(for: .milliseconds(500)); try await soon { bar.panel.frame.width > 200 }
        #expect(controller.phase == .translated("de", own: false, open: true) && bar.panel.frame.width > 200)
        controller.pointer(over: false); controller.pointer(over: true); try await Task.sleep(for: .milliseconds(600))
        #expect(controller.phase == .translated("de", own: false, open: true), "a slip of the mouse")
        controller.pointer(over: false); try await Task.sleep(for: .milliseconds(1000)); try await soon { bar.panel.frame.width == 72 }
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
        func isVisible(_ wanted: Bool) async throws -> Bool { try await Task.sleep(for: .milliseconds(400)); try await soon { bar.panel.isVisible == wanted }; return bar.panel.isVisible == wanted }
        #expect(try await isVisible(true))
        settings.showBar = false; #expect(try await isVisible(false))
        controller.phase = .recording(handsFree: false); #expect(try await isVisible(true))
        controller.phase = .idle; #expect(try await isVisible(false))
        controller.show("Hello", seconds: 5); #expect(try await isVisible(true))
        controller.dismissNotice(); #expect(try await isVisible(false))
        settings.showBar = true; #expect(try await isVisible(true))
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
        // The very first pill of a new process takes a moment longer to appear. In the app, that was long before.
        controller.show(.pasteYourself("No text field. Select one and press"), seconds: 10); try await Task.sleep(for: .milliseconds(1500)); controller.phase = .idle; try await Task.sleep(for: .milliseconds(400))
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
            controller.phase = phase; try await Task.sleep(for: .milliseconds(600)); let width = bar.panel.frame.width, edge = (width - BarView.pillSize(for: phase).width) / 2
            try await soon { light(edge + 22 - 9) < 0.4 && light(width - edge - 22 + 9) > 0.95 }
            #expect(light(edge + 22 - 9) < 0.4 && light(width - edge - 22 + 9) > 0.95, "\(phase): grey on the left, white on the right")
        }
        controller.phase = .idle
    }
    /// Real clicks on the bubble below the pill, and the window with all emojis.
    @Test func emojisBelowThePill() async throws {
        let name = "saypill-emoji-test", store = UserDefaults(suiteName: name)!, folder = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { store.removePersistentDomain(forName: name); try? FileManager.default.removeItem(at: folder) }
        let controller = DictationController(settings: Settings(store: store, folder: folder)), bar = BarPanel(controller: controller, openSettings: {})
        defer { bar.panel.orderOut(nil); bar.emojis.panel.orderOut(nil) }
        var typed: [String] = []; controller.insert = { text, _ in typed.append(text); return .inserted }
        controller.mouse = { .zero }; bar.coverAfter = 60
        controller.phase = .recording(handsFree: false); try await Task.sleep(for: .milliseconds(600)); try await soon { bar.panel.frame.width == EmojiRow.width + 6 }
        let window = bar.panel.frame.size, left = (window.width - EmojiRow.width) / 2 + EmojiRow.first
        #expect(window == CGSize(width: EmojiRow.width + 6, height: 44 + EmojiRow.height))
        func click(_ x: CGFloat) async throws {
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                bar.panel.sendEvent(NSEvent.mouseEvent(with: type, location: CGPoint(x: x, y: EmojiRow.height / 2), modifierFlags: [.function], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: bar.panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1)!)
                try await Task.sleep(for: .milliseconds(60))
            }
        }
        for n in 0..<EmojiRow.count { try await click(left + EmojiRow.place * (CGFloat(n) + 0.5)) }
        #expect(typed == Array(Emojis.usual.prefix(EmojiRow.count)), "each click hits its emoji, also while Fn is held")
        #expect(Array(controller.settings.emojis.shown.prefix(3)) == Array(Emojis.usual.prefix(3)), "nothing moves under the mouse")
        try await click(left + EmojiRow.place * CGFloat(EmojiRow.count) + 17); try await Task.sleep(for: .milliseconds(200))
        #expect(controller.picksEmojis && bar.emojis.panel.isVisible && !bar.emojis.panel.isKeyWindow && !bar.panel.frame.intersects(bar.emojis.panel.frame))
        // One from there comes first in the bubble at once.
        controller.pick("🦄", atOnce: true); #expect(controller.settings.emojis.shown.first == "🦄")
        controller.pick("🐝"); #expect(controller.settings.emojis.shown.first == "🦄", "from the bubble, nothing moves under the mouse")
        controller.phase = .recording(handsFree: true); try await Task.sleep(for: .milliseconds(100)); #expect(controller.picksEmojis, "still recording")
        controller.phase = .working; for _ in 0..<60 where bar.emojis.panel.isVisible { try await Task.sleep(for: .milliseconds(50)) }
        #expect(!controller.picksEmojis && !bar.emojis.panel.isVisible, "all emojis close with the recording")
        // While someone talks, a clicked one rises from where it was, and is gone after a second.
        let spot = CGPoint(x: bar.panel.frame.midX, y: bar.panel.frame.minY + 17)
        func seen() -> Int {
            guard let view = bar.rising.panel.contentView, view.bounds.width > 0, let image = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return 0 }
            view.cacheDisplay(in: view.bounds, to: image)
            return (0..<image.pixelsHigh).first { y in stride(from: 0, to: image.pixelsWide, by: 2).contains { (image.colorAt(x: $0, y: y)?.alphaComponent ?? 0) > 0.05 } } ?? -1
        }
        controller.risen.send(Rising(emoji: "❤️", from: spot)); try await Task.sleep(for: .milliseconds(60)); let low = seen()
        #expect(bar.rising.panel.isVisible && bar.rising.panel.ignoresMouseEvents && !bar.rising.panel.isKeyWindow && bar.rising.panel.frame.contains(spot))
        controller.risen.send(Rising(emoji: "🎉", from: CGPoint(x: spot.x + 60, y: spot.y))); try await Task.sleep(for: .milliseconds(250)); let high = seen()
        #expect(low > high && high >= 0, "it moves up: \(low) to \(high)")
        try await Task.sleep(for: .milliseconds(1100)); try await soon { !bar.rising.panel.isVisible }; #expect(!bar.rising.panel.isVisible && bar.rising.panel.contentView?.subviews.isEmpty != false, "nothing is left over")
        #expect(RisingEmoji.look(1).opacity == 0 && RisingEmoji.look(0).up == 0 && RisingEmoji.look(0.5, reduceMotion: true).up == 0)
        // Emojis that wait make the pill wider.
        let free = DictationController.Phase.recording(handsFree: true); var output = Output(), widths: [CGFloat] = []
        for _ in 0..<6 { widths.append(BarView.pillSize(for: free, output: output).width); output.waiting.append("🎉") }
        #expect(widths[0] == 190 && widths[1] > 190 && widths[4] > widths[3] && widths[5] == widths[4], "never wider than three and a number: \(widths)")
    }
    /// The pill slides over the emojis and back, with the mouse where someone would have it.
    @Test func pillSlidesOverTheEmojis() async throws {
        let name = "saypill-cover-test", store = UserDefaults(suiteName: name)!, folder = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { store.removePersistentDomain(forName: name); try? FileManager.default.removeItem(at: folder) }
        let controller = DictationController(settings: Settings(store: store, folder: folder)), bar = BarPanel(controller: controller, openSettings: {})
        defer { bar.panel.orderOut(nil); bar.emojis.panel.orderOut(nil) }
        var mouse = CGPoint(x: -500, y: -500); controller.mouse = { mouse }; bar.coverAfter = 0.8
        func film(_ name: String) async throws {
            guard let place = ProcessInfo.processInfo.environment["SAYPILL_FILM"], let view = bar.panel.contentView else { return }
            for n in 0..<12 {
                if let image = view.bitmapImageRepForCachingDisplay(in: view.bounds) { view.cacheDisplay(in: view.bounds, to: image); try image.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: place).appendingPathComponent("\(name)-\(10 + n).png")) }
                try await Task.sleep(for: .milliseconds(35))
            }
        }
        func until(_ covered: Bool) async throws { for _ in 0..<150 where bar.cover?.isCovered != covered { try await Task.sleep(for: .milliseconds(20)) } }
        let narrow = CGSize(width: BarView.pillSize(for: .recording(handsFree: false), output: controller.output).width, height: 44)
        controller.phase = .recording(handsFree: false); try await Task.sleep(for: .milliseconds(500))
        let open = bar.panel.frame; #expect(bar.cover?.isCovered == false && open.height == 44 + EmojiRow.height)
        try await until(true); try await film("down"); for _ in 0..<60 where bar.panel.frame.size != narrow { try await Task.sleep(for: .milliseconds(20)) }
        #expect(bar.panel.frame.size == narrow && bar.panel.frame.minY == open.minY && bar.panel.frame.midX == open.midX, "the pill is where the emojis were: \(bar.panel.frame), \(open)")
        // With the mouse on it, the emojis come back right under the mouse.
        mouse = CGPoint(x: open.midX, y: open.minY + 17); try await until(false); try await film("up"); try await Task.sleep(for: .milliseconds(500)); try await soon { bar.panel.frame == open }
        #expect(bar.panel.frame == open && bar.cover?.isCovered == false, "they stay while the mouse is there")
        try await Task.sleep(for: .milliseconds(900)); #expect(bar.cover?.isCovered == false)
        mouse = CGPoint(x: -500, y: -500); let left = Date(); try await until(true)
        #expect(bar.cover?.isCovered == true && Date().timeIntervalSince(left) > 0.5, "a moment after the mouse left")
        // Each recording begins with the emojis.
        controller.phase = .working; try await Task.sleep(for: .milliseconds(100)); #expect(bar.cover == nil)
        // With translation, the button gets small in the same movement.
        bar.coverAfter = 60; var output = Output(recent: ["es"], usual: ["de", "ja"], available: ["es", "de", "ja"]); output.name(true)
        controller.output = output; controller.phase = .recording(handsFree: false); try await Task.sleep(for: .milliseconds(600)); #expect(bar.cover?.isCovered == false)
        output.name(false); controller.output = output; await Task.yield(); try await until(true); try await film("both")
        for _ in 0..<60 where bar.panel.frame.height != 44 { try await Task.sleep(for: .milliseconds(20)) }
        #expect(bar.cover?.isCovered == true && bar.panel.frame.size == BarView.pillSize(for: controller.phase, output: output), "\(bar.panel.frame)")
        controller.output = Output(); controller.phase = .working; try await Task.sleep(for: .milliseconds(100))
        controller.phase = .recording(handsFree: false); try await until(false); #expect(bar.cover?.isCovered == false)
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
        let start = Date()
        controller.show(.pasteYourself("No text field. Select one and press"), seconds: DictationController.pasteNoteSeconds)
        let early = try await whitePixels(bar)
        try await Task.sleep(for: .seconds(8.15))
        let late = try await whitePixels(bar)
        #expect(late > 50, "still there after 9 seconds")
        #expect(late < early - 40, "the ring runs down: \(early) to \(late)")
        try await soon { controller.phase == .idle }
        let end = Date().timeIntervalSince(start); #expect(controller.phase == .idle && end > 9.5, "after \(end) seconds")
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
