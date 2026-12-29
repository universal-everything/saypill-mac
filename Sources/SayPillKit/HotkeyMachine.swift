import Foundation

/// Turns raw key events into dictation actions. No system calls, so it can be tested.
///   hold the key            -> record while held
///   key + Space, double tap -> hands-free until the key is pressed again
///   triple tap, key + Tab   -> no dictation, only the bar with emojis
///   Esc                     -> discard
///   Shift                   -> translate or not, if translation is on
///   Tab, arrow left, right  -> through the languages, while their row is open
///   Return                  -> takes the language and closes the row
///   key + anything else     -> it was a normal shortcut (Fn + arrow), so discard, but never after a few seconds of talking
public struct HotkeyMachine {
    public enum Action: Equatable, Sendable { case begin, lock, finish, cancel, toggleTranslation, nextLanguage, previousLanguage, takeLanguage, emojis, nextEmoji, previousEmoji, takeEmoji, takeEmojiSoon, closeEmojis }
    public enum State: Equatable { case idle, holding(since: TimeInterval), locked }

    static let space: UInt16 = 49, escape: UInt16 = 53, tab: UInt16 = 48, returns: Set<UInt16> = [36, 76]
    static let tapLimit = 0.35, doubleTapGap = 0.5

    public private(set) var state = State.idle
    public private(set) var triggerIsDown = false
    private var lastTap: TimeInterval?
    /// The second tap has just started a dictation: when its key went down, and when it was let go. A third one right after that asks for emojis.
    private var secondPress: TimeInterval?, secondTap: TimeInterval?
    private var swallowed: Set<UInt16> = []
    /// Shift went down hands-free, and nothing was typed since.
    private var shiftAlone = false
    /// The row of languages is open. `arrowsElsewhere`: macOS already gives the arrow keys to SayPill in another way.
    var isChoosing = false, arrowsElsewhere = false
    /// The bar with emojis is open.
    var isPicking = false, picksElsewhere = false
    /// The quick way, like Command + Tab: the main key that opened the bar is still held. `hasMoved`: and another emoji was chosen meanwhile, so letting go writes it.
    /// `withTab`: opened with Tab. Letting go right after that writes the first emoji a moment later, unless someone goes on.
    private var opened = false, hasMoved = false, withTab = false
    /// The Tab that opened the bar is still held down. It doesn't go on by itself.
    private var firstTab = false
    /// Tab with the main key opens the bar. Not with Command or Control: there it changes the app or the tab.
    var tabOpens = true, tabElsewhere = false
    private static let picking: [UInt16: Action] = [123: .previousEmoji, 115: .previousEmoji, 124: .nextEmoji, 119: .nextEmoji, tab: .nextEmoji, 36: .takeEmoji, 76: .takeEmoji, escape: .closeEmojis]
    /// Something is being read, and the row belongs to that.
    var isReading = false
    static let arrows: [UInt16: Action] = [123: .previousLanguage, 115: .previousLanguage, 124: .nextLanguage, 119: .nextLanguage, tab: .nextLanguage, 36: .takeLanguage, 76: .takeLanguage]  // with Fn they are Home and End

    public init() {}

    public mutating func trigger(down: Bool, at time: TimeInterval) -> [Action] {
        guard down != triggerIsDown else { return [] }
        triggerIsDown = down
        defer { if !down { opened = false; hasMoved = false; withTab = false } }
        if !down, opened, hasMoved, isPicking, state == .idle { return [.takeEmoji] }
        if !down, opened, withTab, !hasMoved { state = .idle; return [.takeEmojiSoon] }
        if down { opened = false; hasMoved = false; withTab = false }
        switch (state, down) {
        case (.idle, true):
            let isDoubleTap = lastTap.map { time - $0 < Self.doubleTapGap } ?? false
            lastTap = nil; secondTap = nil; secondPress = isDoubleTap ? time : nil
            state = isDoubleTap ? .locked : .holding(since: time)
            return isDoubleTap ? [.begin, .lock] : [.begin]
        case (.holding(let since), false):
            state = .idle
            guard time - since < Self.tapLimit else { return [.finish] }
            lastTap = time
            return [.cancel]
        case (.locked, true):
            state = .idle
            defer { forgetSecond() }
            opened = secondTap.map { time - $0 < Self.doubleTapGap } == true
            return opened ? [.cancel, .emojis] : [.finish]
        case (.locked, false):
            if let secondPress, time - secondPress < Self.tapLimit { secondTap = time }
            secondPress = nil
            return []
        default:
            return []
        }
    }

    private mutating func forgetSecond() { secondPress = nil; secondTap = nil }

    /// While the key is held, it counts at once. Hands-free, people may be typing, so only Shift by itself counts, when it is let go.
    public mutating func shift(down: Bool) -> [Action] {
        switch state {
        case .idle: return []
        case .holding: shiftAlone = false; return down ? [.toggleTranslation] : []
        case .locked:
            defer { shiftAlone = down }
            return shiftAlone && !down ? [.toggleTranslation] : []
        }
    }

    /// `isBack`: Shift + Tab.
    /// `isShortcut`: another key is held as well, such as Command with Tab, which has to keep working.
    /// `swallow` keeps the key from also reaching the app you dictate into.
    /// Someone who has held the key this long is dictating, so another key was a slip.
    static let dictating = 3.0
    public mutating func key(_ code: UInt16, down: Bool, at time: TimeInterval = 0, isShortcut: Bool = false, isBack: Bool = false) -> (actions: [Action], swallow: Bool) {
        shiftAlone = false
        guard down else { if code == Self.tab { firstTab = false }; return ([], swallowed.remove(code) != nil) }
        forgetSecond()
        if isPicking, state == .idle {
            guard !isShortcut || isBack, let step = isBack ? .previousEmoji : Self.picking[code] else { return ([.closeEmojis], false) }  // whoever types on is done with the emojis
            if code == Self.tab, firstTab { return ([], true) }
            if opened, step == .nextEmoji || step == .previousEmoji { hasMoved = true }
            swallowed.insert(code)
            return picksElsewhere ? ([], false) : ([step], true)
        }
        // What was said is still being written, and the bar comes after that.
        if opened, triggerIsDown, state == .idle, code == Self.tab, !isShortcut { swallowed.insert(code); return ([], true) }
        if isChoosing, state != .idle || isReading, let step = Self.arrows[code], !isShortcut || code != Self.tab && !Self.returns.contains(code) {
            guard !arrowsElsewhere else { return ([], false) }
            swallowed.insert(code)
            return ([step], true)
        }
        // Return has closed the row and is still held down. It must not send anything.
        if Self.returns.contains(code), swallowed.contains(code) { return ([], true) }
        switch (state, code) {
        case (.holding, Self.space):
            state = .locked
            swallowed.insert(code)
            return ([.lock], true)
        case (.holding, Self.tab) where tabOpens && !isShortcut && !isBack:
            opened = true; hasMoved = false; withTab = true; firstTab = true
            guard !tabElsewhere else { return ([], false) }
            state = .idle
            swallowed.insert(code)
            return ([.emojis], true)
        case (.locked, Self.space) where triggerIsDown:  // key repeat of the locking Space
            return ([], true)
        case (.holding, Self.escape), (.locked, Self.escape):
            state = .idle
            swallowed.insert(code)
            return ([.cancel], true)
        case (.holding(let since), _) where time - since > Self.dictating:
            return ([], false)
        case (.holding, _):
            state = .idle
            return ([.cancel], false)
        default:
            return ([], swallowed.contains(code))
        }
    }

    /// A click on the floating bar: start hands-free, or stop.
    public mutating func click() -> [Action] {
        lastTap = nil; forgetSecond()
        if state == .idle { state = .locked; return [.begin, .lock] }
        state = .idle
        return [.finish]
    }

    /// Hands-free, or long enough into a dictation that another key must not end it.
    func isBusy(at now: TimeInterval) -> Bool {
        switch state { case .idle: return false; case .locked: return true; case .holding(let since): return now - since > Self.doubleTapGap }
    }
    /// The key was part of another shortcut, so only remember whether it is down.
    mutating func ignore(down: Bool) { triggerIsDown = down; lastTap = nil; forgetSecond() }
    /// This key was used up when it went down, so its release stays hidden too.
    mutating func swallow(_ code: UInt16) { swallowed.insert(code) }
    func isSwallowed(_ code: UInt16) -> Bool { swallowed.contains(code) }

    /// The recording ended for another reason.
    public mutating func reset() { state = .idle; lastTap = nil; forgetSecond() }
}
