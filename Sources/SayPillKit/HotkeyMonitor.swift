import AppKit
import Carbon.HIToolbox
import CoreGraphics

public enum TriggerKey: String, CaseIterable, Identifiable, Sendable {
    case fn, rightCommand, rightOption, rightControl
    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .fn: return "Fn 🌐︎"
        case .rightOption: return String(localized: "Right ⌥ Option")
        case .rightCommand: return String(localized: "Right ⌘ Command")
        case .rightControl: return String(localized: "Right ⌃ Control")
        }
    }
    /// What to know before choosing it.
    var hint: LocalizedStringResource? {
        switch self { case .fn, .rightCommand: nil; case .rightOption: "For special characters, use the left one."; case .rightControl: "MacBooks don’t have this key." }
    }
    var keyCode: Int64 { switch self { case .fn: return 63; case .rightOption: return 61; case .rightCommand: return 54; case .rightControl: return 62 } }
    /// Flag bit for this physical key: the right-hand ones have their own bit.
    var flagBit: UInt64 {
        switch self {
        case .fn: return CGEventFlags.maskSecondaryFn.rawValue
        case .rightOption: return 0x40
        case .rightCommand: return 0x10
        case .rightControl: return 0x2000
        }
    }
    /// Held with Tab, it opens the emojis. With Command and Control, Tab does something else in macOS.
    var opensWithTab: Bool { self == .fn || self == .rightOption }
    /// The same for both sides.
    var modifier: UInt64 {
        switch self {
        case .fn: return CGEventFlags.maskSecondaryFn.rawValue
        case .rightOption: return CGEventFlags.maskAlternate.rawValue
        case .rightCommand: return CGEventFlags.maskCommand.rawValue
        case .rightControl: return CGEventFlags.maskControl.rawValue
        }
    }
}

/// Listens for the dictation key everywhere, on its own thread so a busy UI can never slow down typing.
/// With Input Monitoring it only listens: to keys like Fn all the time, and to the others only while you dictate, for Esc, Space and shortcuts like Fn + arrow.
/// With access to all apps, it also keeps Fn from macOS: two taps would otherwise open Apple's dictation if that is switched on.
final class HotkeyMonitor {
    var onAction: (@MainActor (HotkeyMachine.Action) -> Void)?
    enum Read { case toggle, stop, pause, translate, back, forward }
    var onRead: (@MainActor (Read) -> Void)?

    private let lock = NSLock()
    private var machine = HotkeyMachine()
    private var chord = ReadChord()
    /// Reading the screen is turned on, and something is being read right now.
    private var canRead = false, isReading = false
    /// The arrow keys jump. Not in a pause: someone may write something meanwhile.
    private var skips = false, skipsElsewhere = false, skipKeys: Set<Int64> = []
    /// The space bar pauses and goes on. Also in the pause it belongs to SayPill: whoever needs it stops the reading.
    private var pauses = false, pausesElsewhere = false
    /// Shift turns the translation on or off.
    private var canTranslate = false
    /// What is being read is translated, and Shift by itself turns that off and on. When it went down, unless anything else was pressed since.
    private var translatesReading = false, shiftDown: TimeInterval?
    /// Longer than that, someone holds it for another reason.
    static let shiftTap = 0.5
    private var trigger: TriggerKey
    private var tap: CFMachPort?
    /// All other keys. Switched off unless something is being dictated.
    private var others: CFMachPort?
    private var loop: CFRunLoop?
    private var full = false

    init(trigger: TriggerKey) { self.trigger = trigger; chord.main = trigger; machine.tabOpens = trigger.opensWithTab }

    /// macOS switches the listener off when the permission goes away.
    var isRunning: Bool { lock.withLock { tap.map { CGEvent.tapIsEnabled(tap: $0) } ?? false } }

    /// `full`: there is access to all apps. Call it again when that changes.
    func start(full: Bool) -> Bool {
        if isRunning, full == self.full { return true }
        stop()
        let callback: CGEventTapCallBack = { _, type, event, info in
            let me = Unmanaged<HotkeyMonitor>.fromOpaque(info!).takeUnretainedValue()
            return me.handle(type, event) ? nil : Unmanaged.passUnretained(event)
        }
        // The monitor lives as long as the app, so an unretained pointer is safe.
        func listen(to types: [CGEventType]) -> CFMachPort? {
            CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: full ? .defaultTap : .listenOnly,
                              eventsOfInterest: types.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }, callback: callback, userInfo: Unmanaged.passUnretained(self).toOpaque())
        }
        guard let port = listen(to: full ? [.flagsChanged, .keyDown, .keyUp] : [.flagsChanged]) else { return false }
        let others = full ? nil : listen(to: [.keyDown, .keyUp])
        if let others { CGEvent.tapEnable(tap: others, enable: false) }
        CGEvent.tapEnable(tap: port, enable: true)
        guard CGEvent.tapIsEnabled(tap: port) else { CFMachPortInvalidate(port); if let others { CFMachPortInvalidate(others) }; return false }
        lock.withLock { tap = port; self.others = others; self.full = full }
        let thread = Thread { [weak self] in
            let loop = CFRunLoopGetCurrent()
            self?.lock.withLock { self?.loop = loop }
            for port in [port, others].compactMap({ $0 }) { CFRunLoopAddSource(loop, CFMachPortCreateRunLoopSource(nil, port, 0), .commonModes) }
            CFRunLoopRun()
        }
        thread.name = "hotkey"; thread.qualityOfService = .userInteractive
        thread.start()
        return true
    }

    func stop() {
        let (ports, running) = lock.withLock { defer { tap = nil; others = nil; loop = nil; machine.reset() }; return ([tap, others], loop) }
        for case let port? in ports { CFMachPortInvalidate(port) }
        if let running { CFRunLoopStop(running) }
    }

    private func updateOthers() {
        lock.withLock {
            guard let others else { return }
            let wanted = listensToOthers
            if CGEvent.tapIsEnabled(tap: others) != wanted { CGEvent.tapEnable(tap: others, enable: wanted) }
        }
    }
    var listensToOthers: Bool { machine.state != .idle || chord.isPending || isReading || machine.isPicking }
    func setReading(allowed: Bool) { lock.withLock { canRead = allowed; chord = ReadChord(key: chord.key, main: trigger) }; updateOthers() }
    func setReading(key: ReadKey) { lock.withLock { chord = ReadChord(key: key, main: trigger) }; updateOthers() }
    func setReading(active: Bool) { lock.withLock { isReading = active; machine.isReading = active }; updateOthers() }
    @MainActor func setReading(skips on: Bool) { wantsSkips = on; updateSkips() }
    /// While the row of languages is open, the arrow keys belong to it.
    @MainActor private func updateSkips() {
        let (full, before, choosing) = lock.withLock { (self.full, skips, machine.isChoosing) }, on = wantsSkips && !choosing
        guard on != before else { return }
        if on, !full {
            skipArrows.onStep = { [weak self] in self?.onRead?($0 < 0 ? .back : .forward) }
            setSkips(true, elsewhere: skipArrows.start(modifiers: 0, only: ArrowKeys.leftAndRight))
        } else { skipArrows.stop(); setSkips(on, elsewhere: false) }
    }
    @MainActor private var wantsSkips = false
    /// `elsewhere`: macOS already gives the arrow keys to SayPill in another way.
    func setSkips(_ on: Bool, elsewhere: Bool) { lock.withLock { skips = on; skipsElsewhere = elsewhere; if !on { skipKeys = [] } } }
    @MainActor lazy var skipArrows = ArrowKeys()
    @MainActor func setReading(pauses on: Bool) {
        let (full, before) = lock.withLock { (self.full, pauses) }
        guard on != before else { return }
        if on, !full {
            pauseKey.onStep = { [weak self] _ in self?.onRead?(.pause) }
            setPauses(true, elsewhere: pauseKey.start(modifiers: 0, only: [kVK_Space]))
        } else { pauseKey.stop(); setPauses(on, elsewhere: false) }
    }
    /// `elsewhere`: as for the arrow keys.
    func setPauses(_ on: Bool, elsewhere: Bool) { lock.withLock { pauses = on; pausesElsewhere = elsewhere } }
    @MainActor lazy var pauseKey = ArrowKeys()

    func setReading(translates: Bool) { lock.withLock { translatesReading = translates; shiftDown = nil } }
    func setTranslating(allowed: Bool) { lock.withLock { canTranslate = allowed } }
    /// The row of languages opens or closes.
    @MainActor func setChoosing(_ on: Bool) {
        let (full, trigger, before) = lock.withLock { (self.full, self.trigger, machine.isChoosing) }
        guard on != before else { return }
        if on { lock.withLock { machine.isChoosing = true }; updateSkips(); updateTab() }  // macOS gives each key to only one of them
        defer { if !on { updateSkips(); updateTab() } }
        if on, !full {
            arrows.onStep = { [weak self] in self?.onAction?($0 < 0 ? .previousLanguage : $0 > 0 ? .nextLanguage : .takeLanguage) }
            let works = arrows.start(modifiers: trigger == .rightOption ? optionKey : trigger == .rightCommand ? cmdKey : trigger == .rightControl ? controlKey : 0)
            lock.withLock { machine.arrowsElsewhere = works }
        } else { arrows.stop(); lock.withLock { machine.arrowsElsewhere = false } }
        lock.withLock { machine.isChoosing = on }
    }
    /// Someone holds the main key and dictates, so Tab with it opens the emojis. While the row of languages is open, Tab belongs to that.
    @MainActor func setTabbing(_ on: Bool) { wantsTab = on; updateTab() }
    @MainActor private var wantsTab = false
    @MainActor private func updateTab() {
        let (full, trigger, before, choosing) = lock.withLock { (self.full, self.trigger, machine.tabElsewhere, machine.isChoosing) }, on = wantsTab && !choosing && !full && trigger.opensWithTab
        guard on != before else { return }
        if on {
            tabKeys.onKey = { [weak self] _ in self?.onAction?(.emojis) }
            let works = tabKeys.start(modifiers: trigger == .rightOption ? optionKey : 0, only: [kVK_Tab])
            lock.withLock { machine.tabElsewhere = works }
        } else { tabKeys.stop(); lock.withLock { machine.tabElsewhere = false } }
    }
    @MainActor lazy var tabKeys = ArrowKeys()
    /// The bar with emojis is open.
    @MainActor func setPicking(_ on: Bool) {
        let (full, before, held) = lock.withLock { defer { machine.isPicking = on }; return (self.full, machine, trigger == .rightOption ? optionKey : 0) }
        defer { updateOthers() }
        guard on != before.isPicking else { return }
        if on, !full {
            pickKeys.onKey = { [weak self] in
                self?.onAction?($0 == kVK_Escape ? .closeEmojis : [kVK_Return, kVK_ANSI_KeypadEnter].contains($0) ? .takeEmoji : [kVK_LeftArrow, kVK_Home, ArrowKeys.shiftTab].contains($0) ? .previousEmoji : .nextEmoji)
            }
            let works = pickKeys.start(modifiers: held, only: ArrowKeys.leftAndRight.union([kVK_Home, kVK_End, kVK_Escape, kVK_Tab, ArrowKeys.shiftTab, kVK_Return, kVK_ANSI_KeypadEnter]))
            lock.withLock { machine.picksElsewhere = works }
        } else { if before.picksElsewhere { pickKeys.stopWhenReleased() }; lock.withLock { machine.picksElsewhere = false } }
    }
    @MainActor lazy var pickKeys = ArrowKeys()
    /// Only tests put others here.
    @MainActor lazy var arrows = ArrowKeys()
    /// Without taking the real arrow keys away from anybody.
    func choosesForTests(_ on: Bool) { lock.withLock { machine.isChoosing = on } }
    func setTrigger(_ key: TriggerKey) { lock.withLock { trigger = key; chord = ReadChord(key: chord.key, main: key); machine = HotkeyMachine(); machine.tabOpens = key.opensWithTab; machine.isReading = isReading }; updateOthers() }
    func click() { send(lock.withLock { machine.click() }) }
    func reset() { lock.withLock { machine.reset() }; updateOthers() }

    /// Password fields can hide the key release from us. Called regularly while recording.
    func checkPasswordEntry() { if IsSecureEventInputEnabled() { checkStillHeld() } }

    private func checkStillHeld() {
        let flags = CGEventSource.flagsState(.hidSystemState).rawValue
        send(lock.withLock {
            guard machine.triggerIsDown, flags & trigger.flagBit == 0, flags & trigger.modifier == 0 else { return [] }
            return machine.trigger(down: false, at: ProcessInfo.processInfo.systemUptime)
        })
    }

    private func handle(_ type: CGEventType, _ event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let port = lock.withLock({ tap }) { CGEvent.tapEnable(tap: port, enable: true) }
            updateOthers()
            checkStillHeld()
            return false
        }
        // SayPill may paste an emoji with Command + V. That is not someone typing.
        if type != .flagsChanged, event.getIntegerValueField(.eventSourceUnixProcessID) == Int64(getpid()), lock.withLock({ machine.isPicking }) { return false }
        let result = process(type, code: event.getIntegerValueField(.keyboardEventKeycode), flags: event.flags.rawValue, at: ProcessInfo.processInfo.systemUptime)
        send(result.actions)
        if let read = result.read, let onRead { DispatchQueue.main.async { MainActor.assumeIsolated { onRead(read) } } }
        updateOthers()
        return result.swallow
    }

    /// macOS sends this extra key along with every press of Fn. It is not typing.
    static let globe: Int64 = 179
    static let shifts: Set<Int64> = [56, 60]

    func process(_ type: CGEventType, code: Int64, flags: UInt64, at now: TimeInterval) -> (actions: [HotkeyMachine.Action], swallow: Bool, read: Read?) {
        lock.withLock {
            if code == Self.globe { return ([], trigger == .fn, nil) }
            if type == .flagsChanged {
                let isTrigger = code == trigger.keyCode, down = flags & trigger.flagBit != 0
                if canRead {
                    let wasPending = chord.isPending, (pressed, fired) = chord.flags(flags, at: now)
                    if pressed {  // the main key came first and has already started a dictation, or it comes now and must not start one
                        let started = machine.state != .idle
                        if machine.isBusy(at: now) { chord.otherKey() } else {
                            machine.reset()
                            if isTrigger { machine.ignore(down: down) }
                            return (started ? [.cancel] : [], isTrigger && trigger == .fn, nil)
                        }
                    } else if wasPending {
                        if isTrigger { machine.ignore(down: down) }
                        return ([], isTrigger && trigger == .fn, fired ? .toggle : nil)
                    }
                }
                if isReading, translatesReading, machine.state == .idle, Self.shifts.contains(code) {
                    let modifiers = CGEventFlags([.maskCommand, .maskControl, .maskAlternate, .maskSecondaryFn]).rawValue
                    if flags & CGEventFlags.maskShift.rawValue != 0 { shiftDown = flags & modifiers == 0 ? now : nil; return ([], false, nil) }
                    defer { shiftDown = nil }
                    return ([], false, shiftDown.map { now - $0 < Self.shiftTap } == true ? .translate : nil)
                }
                shiftDown = nil
                let shift = canTranslate && flags & CGEventFlags.maskShift.rawValue != 0
                if canTranslate, Self.shifts.contains(code) { return (machine.shift(down: shift), false, nil) }
                guard isTrigger else { return ([], false, nil) }
                let actions = machine.trigger(down: down, at: now)
                // Both keys pressed together: that is the first tap on Shift.
                return (actions == [.begin] && shift ? actions + machine.shift(down: true) : actions, trigger == .fn, nil)
            }
            if type == .keyDown {
                chord.otherKey(); shiftDown = nil
                if isReading, machine.state == .idle, code == Int64(HotkeyMachine.escape) { isReading = false; machine.isReading = false; machine.swallow(UInt16(code)); return ([], true, .stop) }
            }
            let modifiers = CGEventFlags([.maskCommand, .maskControl, .maskAlternate, .maskShift]).rawValue
            if type == .keyDown, code == Int64(HotkeyMachine.space), pauses, !pausesElsewhere, isReading, machine.state == .idle, flags & modifiers == 0, !machine.isSwallowed(HotkeyMachine.space) {
                machine.swallow(HotkeyMachine.space)  // held down, it counts once, and nothing of it reaches the app
                return ([], true, .pause)
            }
            if code == Int64(kVK_LeftArrow) || code == Int64(kVK_RightArrow), !skipsElsewhere {
                if type == .keyDown, skipKeys.contains(code) { return ([], true, nil) }  // held down
                if type == .keyDown, skips, isReading, !machine.isChoosing, machine.state == .idle, flags & modifiers == 0 { skipKeys.insert(code); return ([], true, code == Int64(kVK_LeftArrow) ? .back : .forward) }
                if type == .keyUp, skipKeys.remove(code) != nil { return ([], true, nil) }
            }
            let others = CGEventFlags([.maskCommand, .maskControl, .maskAlternate]).subtracting(trigger == .rightOption ? .maskAlternate : trigger == .rightControl ? .maskControl : [])
            let result = machine.key(UInt16(truncatingIfNeeded: code), down: type == .keyDown, at: now, isShortcut: flags & (machine.isPicking && machine.state == .idle ? modifiers & ~(machine.triggerIsDown ? trigger.modifier : 0) : others.rawValue) != 0,
                                     isBack: code == Int64(kVK_Tab) && flags & modifiers == CGEventFlags.maskShift.rawValue)
            return (result.actions, result.swallow, nil)
        }
    }

    private func send(_ actions: [HotkeyMachine.Action]) {
        guard !actions.isEmpty else { return }
        updateOthers()
        guard let onAction else { return }
        DispatchQueue.main.async { MainActor.assumeIsolated { actions.forEach(onAction) } }
    }
}
