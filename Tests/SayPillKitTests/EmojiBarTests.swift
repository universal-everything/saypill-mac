import AppKit
import Carbon.HIToolbox
import Testing
@testable import SayPillKit

/// Three taps on the main key: only emojis, no dictation.
@Suite struct ThreeTapTests {
    private static let flags: [TriggerKey: UInt64] = [.fn: CGEventFlags.maskSecondaryFn.rawValue, .rightCommand: 0x10 | CGEventFlags.maskCommand.rawValue, .rightOption: 0x40 | CGEventFlags.maskAlternate.rawValue, .rightControl: 0x2000 | CGEventFlags.maskControl.rawValue]
    @Test(arguments: TriggerKey.allCases) func threeTapsOpenTheEmojis(key: TriggerKey) {
        for (press, gap) in [(0.05, 0.08), (0.15, 0.2), (0.3, 0.45)] {
            let m = HotkeyMonitor(trigger: key); var got: [HotkeyMachine.Action] = [], t = 100.0
            for _ in 0..<3 {
                got += m.process(.flagsChanged, code: key.keyCode, flags: Self.flags[key]!, at: t).actions; t += press
                got += m.process(.flagsChanged, code: key.keyCode, flags: 0, at: t).actions; t += gap
            }
            #expect(got == [.begin, .cancel, .begin, .lock, .cancel, .emojis], "\(key), press \(press), gap \(gap)")
            #expect(m.process(.flagsChanged, code: key.keyCode, flags: Self.flags[key]!, at: t + 60).actions == [.begin], "the next press dictates again")
        }
    }
    private func twoTaps() -> HotkeyMachine {
        var m = HotkeyMachine()
        for (down, t) in [(true, 0.0), (false, 0.1), (true, 0.3), (false, 0.4)] { _ = m.trigger(down: down, at: t) }
        return m
    }
    /// Tab with the main key. With Command it changes the app, and with Control the tab.
    @Test(arguments: TriggerKey.allCases) func tabOpensTheEmojis(key: TriggerKey) {
        let m = HotkeyMonitor(trigger: key), flags = Self.flags[key]!, opens = key == .fn || key == .rightOption
        _ = m.process(.flagsChanged, code: key.keyCode, flags: flags, at: 1)
        let r = m.process(.keyDown, code: 48, flags: flags, at: 1.2); #expect(r.actions == [opens ? .emojis : .cancel] && r.swallow == opens)
        guard opens else { return }
        #expect(m.process(.keyDown, code: 48, flags: flags, at: 1.6).swallow, "held down, nothing of it reaches the app")
        _ = m.process(.keyUp, code: 48, flags: flags, at: 1.7)
        #expect(m.process(.flagsChanged, code: key.keyCode, flags: 0, at: 1.8).actions == [.takeEmojiSoon], "only the first Tab: the bar stays for a moment")
        // Hands-free, Tab belongs to the app. While the languages are open, it goes through them.
        let free = HotkeyMonitor(trigger: key); free.click(); #expect(free.process(.keyDown, code: 48, flags: 0, at: 1).actions.isEmpty)
        let row = HotkeyMonitor(trigger: key); _ = row.process(.flagsChanged, code: key.keyCode, flags: flags, at: 1); row.choosesForTests(true)
        #expect(row.process(.keyDown, code: 48, flags: flags, at: 1.2).actions == [.nextLanguage])
    }
    /// Like Command + Tab: go on while the main key is held, and letting go writes that emoji. `isOurs`: macOS gives the keys to SayPill in the other way.
    @Test(arguments: [TriggerKey.fn, .rightOption], [false, true]) func lettingGoWritesTheEmoji(key: TriggerKey, isOurs: Bool) {
        func opened() -> HotkeyMachine {
            var m = HotkeyMachine(); m.tabOpens = true; m.tabElsewhere = isOurs; #expect(m.trigger(down: true, at: 1) == [.begin])
            #expect(m.key(48, down: true, at: 1.2).actions == (isOurs ? [] : [.emojis])); m.reset(); m.isPicking = true; m.picksElsewhere = isOurs; return m  // as the app does when the bar opens
        }
        for step in [UInt16(48), 124, 119, 123, 115] {
            var m = opened(); for _ in 0..<5 { #expect(m.key(48, down: true, at: 1.3).actions.isEmpty, "the first Tab, held down, doesn't go on") }
            _ = m.key(48, down: false); #expect(m.key(step, down: true, at: 1.5).actions.isEmpty == isOurs); _ = m.key(step, down: false)
            #expect(m.trigger(down: false, at: 1.8) == [.takeEmoji]); #expect(m.trigger(down: true, at: 9) == [.begin], "the next press dictates")
        }
        var m = opened(); _ = m.key(48, down: false); #expect(m.trigger(down: false, at: 1.4) == [.takeEmojiSoon], "the bar stays for a moment"); #expect(m.key(48, down: true).actions.isEmpty == isOurs)
        #expect(m.trigger(down: true, at: 9) == [.begin])
        m = opened(); _ = m.key(48, down: false); _ = m.key(48, down: true); _ = m.key(48, down: false); _ = m.key(53, down: true); m.isPicking = false
        #expect(m.trigger(down: false, at: 2).isEmpty, "closed with Esc: nothing is written")
        m = HotkeyMachine(); m.tabElsewhere = isOurs; _ = m.trigger(down: true, at: 1); _ = m.key(48, down: true, at: 1.1)
        #expect(m.trigger(down: false, at: 1.15) == [.takeEmojiSoon] && m.state == .idle, "let go before the bar is there")
        // Three taps, the last one held: Tab goes on, letting go writes.
        m = twoTaps(); #expect(m.trigger(down: true, at: 0.6) == [.cancel, .emojis]); m.isPicking = true; #expect(m.trigger(down: false, at: 0.7).isEmpty)
    }
    @Test func everythingElseStillEndsTheDictation() {
        var m = twoTaps(); #expect(m.trigger(down: true, at: 0.95) == [.finish], "too late for a third tap")
        m = twoTaps(); _ = m.key(0, down: true, at: 0.5); #expect(m.trigger(down: true, at: 0.6) == [.finish], "something was typed in between")
        m = HotkeyMachine(); _ = m.click(); #expect(m.trigger(down: true, at: 0.1) == [.finish], "started with a click")
        m = HotkeyMachine(); _ = m.trigger(down: true, at: 0); _ = m.key(49, down: true, at: 0.1); _ = m.trigger(down: false, at: 0.2); #expect(m.trigger(down: true, at: 0.4) == [.finish], "started with Space")
        m = HotkeyMachine(); _ = m.trigger(down: true, at: 0); _ = m.trigger(down: false, at: 0.1); _ = m.trigger(down: true, at: 0.3); _ = m.trigger(down: false, at: 1.5)
        #expect(m.trigger(down: true, at: 1.7) == [.finish], "the second one was held")
    }

    /// The films must show what the keys really do.
    @MainActor @Test(arguments: TriggerKey.allCases) func theFilmIsRight(key: TriggerKey) {
        let controller = DictationController(settings: Settings(store: UserDefaults(suiteName: "saypill-film-emojis-\(UUID())")!, folder: FileManager.default.temporaryDirectory))
        func chosen(_ t: Double) -> Int? { FilmScene(clip: .emojis, talkKey: key.label, t: t).chosenEmoji }
        controller.openEmojis(); #expect(chosen(2) == controller.chosenEmoji)
        controller.handle(.nextEmoji); #expect(chosen(2.8) == controller.chosenEmoji)
        controller.handle(.nextEmoji); #expect(chosen(4) == controller.chosenEmoji)
        controller.insert = { _, _ in .inserted }; controller.handle(.takeEmoji); #expect(controller.phase == .idle && controller.chosenEmoji == nil && chosen(5) == nil)
    }
    /// Fn + Tab and nothing else: the heart is written a moment later. Every key gives that time again, and the mouse stops it.
    @MainActor @Test func writesItByItself() async throws {
        let controller = DictationController(settings: Settings(store: UserDefaults(suiteName: "saypill-soon-\(UUID())")!, folder: FileManager.default.temporaryDirectory))
        var typed: [String] = [], mouse = CGPoint.zero; controller.insert = { text, _ in typed.append(text); return .inserted }; controller.mouse = { mouse }
        controller.takeSeconds = 0.5; controller.emojiSeconds = 1.2
        func wait(_ seconds: Double) async throws { try await Task.sleep(for: .seconds(seconds)); await controller.placing.value }
        // What has to happen can come late on a busy computer.
        func until(_ done: () -> Bool) async throws { for _ in 0..<500 where !done() { try await wait(0.02) } }
        controller.handle(.emojis); try await wait(0.7); #expect(controller.phase == .emojis && typed.isEmpty, "not while the key is held")
        controller.handle(.takeEmojiSoon); try await wait(0.25); #expect(controller.phase == .emojis); try await until { !typed.isEmpty }; #expect(typed == [Emojis.usual[0]] && controller.phase == .idle)
        typed = []; controller.handle(.takeEmojiSoon); controller.handle(.emojis); try await until { !typed.isEmpty }; #expect(typed == [Emojis.usual[0]], "the other way around")
        typed = []; controller.handle(.emojis); controller.handle(.takeEmojiSoon)
        for _ in 0..<2 { try await wait(0.3); controller.handle(.nextEmoji) }; #expect(typed.isEmpty); let third = controller.settings.emojis.shown[2]; try await until { !typed.isEmpty }; #expect(typed == [third], "the time starts anew")
        typed = []; controller.handle(.emojis); controller.handle(.takeEmojiSoon); controller.handle(.closeEmojis); try await wait(0.75); #expect(typed.isEmpty, "Esc")
        controller.handle(.emojis); controller.handle(.takeEmojiSoon); controller.pointer(over: true); mouse.x = 40; controller.pointer(over: true); try await wait(0.75)
        #expect(controller.phase == .emojis && typed.isEmpty, "someone chooses with the mouse"); try await until { controller.phase == .idle }; #expect(controller.phase == .idle && typed.isEmpty)
        try await wait(0.1); controller.openEmojis(); controller.closeEmojis(); controller.switchToEmojis(); try await wait(0.75); #expect(controller.phase == .emojis && typed.isEmpty, "opened with the button"); controller.closeEmojis()
    }
    @MainActor private final class Given: ArrowKeys {
        var isOn = false
        override func start(modifiers: Int, only: Set<Int>?) -> Bool { isOn = true; return true }
        override func stop() { isOn = false }
        override func stopWhenReleased() { stop() }
    }
    /// macOS lets SayPill keep these keys from the app in front in two ways. Both do the same.
    @MainActor @Test func keysInTheBar() {
        var m = HotkeyMachine(); m.isPicking = true
        for (code, action) in [(UInt16(124), HotkeyMachine.Action.nextEmoji), (123, .previousEmoji), (48, .nextEmoji), (36, .takeEmoji), (76, .takeEmoji), (53, .closeEmojis)] {
            let r = m.key(code, down: true); #expect(r.actions == [action] && r.swallow); #expect(m.key(code, down: false).swallow)
        }
        let back = m.key(48, down: true, isShortcut: true, isBack: true); #expect(back.actions == [.previousEmoji] && back.swallow && m.key(48, down: false).swallow, "Shift + Tab")
        // Return writes the emoji once, however long it is held. The next one belongs to the app and sends the message.
        #expect(m.key(36, down: true).actions == [.takeEmoji]); m.isPicking = false
        for _ in 0..<5 { let r = m.key(36, down: true); #expect(r.actions.isEmpty && r.swallow) }
        #expect(m.key(36, down: false).swallow); var r = m.key(36, down: true); #expect(r.actions.isEmpty && !r.swallow); m.isPicking = true
        r = m.key(0, down: true); #expect(r.actions == [.closeEmojis] && !r.swallow, "typing on")
        r = m.key(124, down: true, isShortcut: true); #expect(r.actions == [.closeEmojis] && !r.swallow, "Command + arrow stays what it is")
        #expect(m.trigger(down: true, at: 9) == [.begin], "the main key dictates")
        m.isPicking = false; _ = m.reset(); r = m.key(53, down: true); #expect(r.actions.isEmpty)

        let monitor = HotkeyMonitor(trigger: .fn), arrows = Given(); monitor.pickKeys = arrows
        var got: [HotkeyMachine.Action] = []; monitor.onAction = { got.append($0) }
        monitor.setPicking(true); #expect(arrows.isOn && monitor.listensToOthers)
        for code in [kVK_RightArrow, kVK_LeftArrow, kVK_Tab, ArrowKeys.shiftTab, kVK_Escape, kVK_Return] { arrows.onKey(code) }
        #expect(got == [.nextEmoji, .previousEmoji, .nextEmoji, .previousEmoji, .closeEmojis, .takeEmoji])
        for code in [124, 123, 48, 36, 53] as [Int64] { #expect(monitor.process(.keyDown, code: code, flags: 0, at: 1).actions.isEmpty, "macOS has already given it to SayPill") }
        #expect(monitor.process(.keyDown, code: 48, flags: CGEventFlags.maskShift.rawValue, at: 1).actions.isEmpty)
        #expect(monitor.process(.keyDown, code: 48, flags: CGEventFlags.maskCommand.rawValue, at: 1).actions == [.closeEmojis], "Command + Tab changes the app")
        for shift in [36, 124] as [Int64] { #expect(monitor.process(.keyDown, code: shift, flags: CGEventFlags.maskShift.rawValue, at: 1).actions == [.closeEmojis], "Shift + Return is a new line") }
        #expect(monitor.process(.keyDown, code: 0, flags: 0, at: 2).actions == [.closeEmojis])
        monitor.setPicking(false); #expect(!arrows.isOn && !monitor.listensToOthers)
        // Tab while the main key is held, but not while the languages are open.
        let tab = Given(); monitor.tabKeys = tab; monitor.arrows = Given(); got = []
        monitor.setTabbing(true); #expect(tab.isOn); tab.onKey(kVK_Tab); #expect(got == [.emojis])
        monitor.setChoosing(true); #expect(!tab.isOn); monitor.setChoosing(false); #expect(tab.isOn)
        monitor.setTabbing(false); #expect(!tab.isOn)
    }
}

extension BarTests {
    /// The mouse on the small pill: the microphone, only emojis, and the three used last.
    @Test func smallPillUnderTheMouse() async throws {
        let name = "saypill-small-pill-test", store = UserDefaults(suiteName: name)!, folder = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        store.removePersistentDomain(forName: name)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { store.removePersistentDomain(forName: name); try? FileManager.default.removeItem(at: folder) }
        let controller = DictationController(settings: Settings(store: store, folder: folder)), stage = BarStage(.idle), bar = BarPanel(controller: controller, stage: stage, openSettings: {})
        defer { bar.panel.orderOut(nil); bar.emojis.panel.orderOut(nil) }
        var typed: [String] = [], risen: [Rising] = []; controller.insert = { text, _ in typed.append(text); return .inserted }
        let watch = controller.risen.sink { risen.append($0) }; defer { watch.cancel() }
        func soon(_ isThere: () -> Bool) async throws { for _ in 0..<500 where !isThere() { try await Task.sleep(for: .milliseconds(10)) } }
        var mouse = CGPoint.zero; controller.mouse = { mouse }
        let rest = CGSize(width: 72, height: 32), open = CGSize(width: SmallPill.size.width + 6, height: 32), usual = Emojis.usual
        controller.phase = .working; try await Task.sleep(for: .milliseconds(400)); controller.phase = .idle; try await soon { bar.panel.frame.size == rest }
        #expect(bar.panel.isVisible && bar.panel.frame.size == rest)
        stage.mouseMoved(); #expect(!stage.isOver, "a mouse that only lies there")
        func enter() async throws { mouse = CGPoint(x: bar.panel.frame.midX, y: bar.panel.frame.midY); stage.mouseMoved(); try await soon { stage.isSettled && bar.panel.frame.size == open }; try await Task.sleep(for: .milliseconds(300)) }
        func click(_ x: CGFloat) async throws {
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                bar.panel.sendEvent(NSEvent.mouseEvent(with: type, location: CGPoint(x: 3 + x, y: 16), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: bar.panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1)!)
                try await Task.sleep(for: .milliseconds(60))
            }
        }
        try await enter(); #expect(stage.isOver && bar.panel.frame.size == open && !bar.panel.isKeyWindow)
        let first = SmallPill.edge + SmallPill.microphone + SmallPill.keyboard
        // The last one first, and once more: nothing moves under the mouse.
        for n in [2, 2, 0, 1] {
            typed = []; risen = []; try await click(first + SmallPill.place * (CGFloat(n) + 0.5)); await controller.placing.value
            #expect(typed == [usual[n]] && risen.map(\.emoji) == [usual[n]] && controller.phase == .idle && stage.isOver, "\(n): \(typed)")
            #expect(risen.first.map { bar.panel.frame.contains($0.from) } == true)
        }
        mouse = .zero; try await soon { bar.panel.frame.size == rest }; #expect(!stage.isOver && bar.panel.frame.size == rest, "small again")
        try await enter(); #expect(controller.settings.emojis.shown.prefix(3) == [usual[1], usual[0], usual[2]], "the last one comes first the next time")
        typed = []; try await click(SmallPill.edge + SmallPill.microphone + SmallPill.keyboard / 2); #expect(controller.phase == .emojis && typed.isEmpty)
        try await soon { !stage.isOver }; #expect(!stage.isOver); controller.handle(.closeEmojis); try await soon { bar.panel.frame.size == rest }
        // Someone clicks at once, without looking: that has always meant to dictate.
        mouse.x += 10; stage.mouseMoved(); #expect(!stage.isSettled); try await click(first + 5); #expect(typed.isEmpty && controller.phase != .emojis)
    }

    /// The real bar: real clicks, the arrow keys, and how it goes away.
    @Test func onlyEmojis() async throws {
        let name = "saypill-only-emojis-test", store = UserDefaults(suiteName: name)!, folder = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        store.removePersistentDomain(forName: name)  // a run that was stopped leaves its emojis here
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { store.removePersistentDomain(forName: name); try? FileManager.default.removeItem(at: folder) }
        let controller = DictationController(settings: Settings(store: store, folder: folder)), bar = BarPanel(controller: controller, openSettings: {})
        defer { bar.panel.orderOut(nil); bar.emojis.panel.orderOut(nil) }
        var typed: [String] = []; controller.insert = { text, _ in typed.append(text); return .inserted }
        func soon(_ isThere: () -> Bool) async throws { for _ in 0..<500 where !isThere() { try await Task.sleep(for: .milliseconds(10)) } }
        controller.mouse = { .zero }; controller.settings.showBar = false; controller.emojiSeconds = 60
        let size = CGSize(width: EmojiBar.size.width + 6, height: EmojiBar.size.height + 6), usual = Emojis.usual
        controller.phase = .recording(handsFree: true); try await Task.sleep(for: .milliseconds(100)); controller.phase = .idle
        controller.handle(.emojis); try await soon { bar.panel.isVisible && bar.panel.frame.size == size }
        #expect(bar.panel.isVisible && bar.panel.frame.size == size && !bar.panel.isKeyWindow && controller.session == nil)
        // Return writes the chosen one, once, and the bar goes away: it gets small there, and the emoji rises from the same place.
        var risen: [Rising] = []; let watch = controller.risen.sink { risen.append($0) }; defer { watch.cancel() }
        func gone() async throws { try await soon { !bar.panel.isVisible }; #expect(!bar.panel.isVisible && controller.phase == .idle && controller.chosenEmoji == nil) }
        #expect(controller.chosenEmoji == 0)
        let open = bar.panel.frame  // on a slow computer the bar is already gone when the text is written
        controller.handle(.nextEmoji); controller.handle(.nextEmoji); controller.handle(.takeEmoji); controller.handle(.takeEmoji); await controller.placing.value
        #expect(typed == [usual[2]] && controller.phase == .idle, "once, and at once"); #expect(controller.practiced == [.emojis], "the setup ticks it off")
        #expect(risen.map(\.emoji) == [usual[2]] && abs(risen[0].from.x - (open.minX + 3 + EmojiBar.middle(2))) < 1 && open.contains(risen[0].from), "\(risen)")
        try await gone()
        controller.handle(.emojis); #expect(controller.chosenEmoji == 0); controller.handle(.previousEmoji); #expect(controller.chosenEmoji == EmojiBar.count - 1, "around the end")
        // Opened again while the last one is still going away.
        controller.handle(.takeEmoji); try await Task.sleep(for: .milliseconds(120)); controller.handle(.emojis); try await Task.sleep(for: .milliseconds(900))
        #expect(bar.panel.isVisible && bar.panel.frame.size == size && controller.phase == .emojis)
        controller.handle(.closeEmojis)
        // Clicks: each hits its emoji, and nothing moves under the mouse.
        try await Task.sleep(for: .milliseconds(150)); typed = []  // nobody clicks at the same moment as an arrow key
        func click(_ x: CGFloat) async throws {
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                bar.panel.sendEvent(NSEvent.mouseEvent(with: type, location: CGPoint(x: x, y: size.height / 2), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: bar.panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1)!)
                try await Task.sleep(for: .milliseconds(60))
            }
        }
        for n in 0..<EmojiBar.count {
            controller.handle(.emojis); try await soon { bar.panel.isVisible && bar.panel.frame.size == size }; try await Task.sleep(for: .milliseconds(450))  // open, and standing still
            let there = controller.settings.emojis.shown[n]; typed = []
            try await click(3 + EmojiBar.middle(n)); await controller.placing.value; #expect(typed == [there] && controller.phase == .idle, "\(n): \(typed), not \(there), \(controller.phase), \(controller.picksEmojis)")
        }
        try await gone(); controller.handle(.emojis); try await soon { bar.panel.isVisible && bar.panel.frame.size == size }; try await Task.sleep(for: .milliseconds(450))  // open, and standing still
        try await click(3 + EmojiBar.first + EmojiBar.place * CGFloat(EmojiBar.count) + EmojiBar.dots / 2); try await soon { bar.emojis.panel.isVisible }
        #expect(controller.picksEmojis && bar.emojis.panel.isVisible && !bar.panel.frame.intersects(bar.emojis.panel.frame) && bar.emojis.panel.frame.minY - bar.panel.frame.maxY < 8, "all of them, right above it")
        controller.pick("🦄", atOnce: true); #expect(controller.settings.emojis.recent.first == "🦄" && controller.phase == .idle)
        try await soon { !bar.panel.isVisible && !bar.emojis.panel.isVisible }
        #expect(!bar.panel.isVisible && !bar.emojis.panel.isVisible && !controller.picksEmojis && controller.phase == .idle)
        // The button on the left closes it and writes nothing, also while the window with all emojis is open, or after Fn and Tab, when one would be written by itself.
        controller.takeSeconds = 1.2; typed = []
        for way in ["bar", "all", "tab"] {
            controller.handle(.emojis); if way == "tab" { controller.handle(.takeEmojiSoon) }
            try await soon { bar.panel.isVisible && bar.panel.frame.size == size }; try await Task.sleep(for: .milliseconds(450))
            if way == "all" { controller.picksEmojis = true; try await soon { bar.emojis.panel.isVisible } }
            try await click(3 + EmojiBar.close / 2); #expect(controller.phase == .idle && !controller.picksEmojis, "\(way)")
            try await soon { !bar.panel.isVisible && !bar.emojis.panel.isVisible }; #expect(!bar.panel.isVisible && !bar.emojis.panel.isVisible, "\(way)")
        }
        try await Task.sleep(for: .milliseconds(1300)); #expect(typed.isEmpty && controller.phase == .idle, "\(typed)")
        // By itself, but not while someone uses it or looks through all emojis.
        controller.emojiSeconds = 0.4; controller.handle(.emojis)
        for _ in 0..<4 { try await Task.sleep(for: .milliseconds(200)); controller.handle(.nextEmoji) }; #expect(controller.phase == .emojis)
        controller.picksEmojis = true; try await Task.sleep(for: .milliseconds(900)); #expect(controller.phase == .emojis)
        controller.picksEmojis = false; try await soon { controller.phase == .idle }; #expect(controller.phase == .idle)
        // Where nothing can be written, the note says so as always.
        controller.insert = { _, _ in .passwordField }; controller.handle(.emojis); controller.handle(.takeEmoji); await controller.placing.value
        if case .message = controller.phase {} else { Issue.record("a note, not \(controller.phase)") }
        controller.phase = .idle
    }
}
