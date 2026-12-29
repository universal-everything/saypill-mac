import CoreGraphics
import Foundation

/// The key that goes with the main key. Its name is printed on the keyboard, so it isn't translated.
public enum ReadKey: String, CaseIterable, Sendable {
    case control, option, command
    var label: String { switch self { case .control: return "⌃ Control"; case .option: return "⌥ Option"; case .command: return "⌘ Command" } }
    var flag: UInt64 { switch self { case .control: return CGEventFlags.maskControl.rawValue; case .option: return CGEventFlags.maskAlternate.rawValue; case .command: return CGEventFlags.maskCommand.rawValue } }
    /// Right Command can't go with Command: nobody could tell the two apart in a sentence, and macOS mostly doesn't either.
    static func all(with main: TriggerKey) -> [ReadKey] { allCases.filter { $0.flag != main.modifier } }
    func fitting(_ main: TriggerKey) -> ReadKey { flag == main.modifier ? Self.all(with: main)[0] : self }
}

/// The main key and Control, or the keys chosen instead, pressed together and let go without another key, starts and stops reading the screen. No system calls, so it can be tested.
/// It counts only on release, because macOS arranges windows with Control + Fn + another key.
struct ReadChord {
    static let limit = 1.0
    var key = ReadKey.control, main = TriggerKey.fn
    private var since: TimeInterval?
    /// Both keys are down and nothing else has happened.
    var isPending: Bool { since != nil }

    /// `pressed`: both keys just came together. `fired`: they were let go again.
    mutating func flags(_ flags: UInt64, at now: TimeInterval) -> (pressed: Bool, fired: Bool) {
        let both = key.flag | main.modifier | main.flagBit  // the right-hand one, not its twin on the left
        let others = ReadKey.allCases.reduce(CGEventFlags([.maskShift, .maskSecondaryFn]).rawValue) { $0 | $1.flag } & ~both
        if flags & others != 0 { since = nil; return (false, false) }
        if flags & both == both { let new = since == nil; if new { since = now }; return (new, false) }
        defer { since = nil }
        return (false, since.map { now - $0 < Self.limit } ?? false)
    }
    /// Another key was pressed, so it was a normal shortcut.
    mutating func otherKey() { since = nil }
}
