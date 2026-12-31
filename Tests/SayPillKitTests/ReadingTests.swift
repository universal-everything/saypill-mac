import AppKit
import CoreGraphics
import Testing
@testable import SayPillKit

/// The main key with one more, and what must not happen to dictation because of it.
@Suite struct ReadChordTests {
    private let fn = CGEventFlags.maskSecondaryFn.rawValue, control = CGEventFlags.maskControl.rawValue
    private func monitor(_ trigger: TriggerKey = .fn, on: Bool = true) -> HotkeyMonitor { let m = HotkeyMonitor(trigger: trigger); m.setReading(allowed: on); return m }

    static let pairs = TriggerKey.allCases.flatMap { main in ReadKey.all(with: main).map { (main, $0) } }
    private static let left: [ReadKey: Int64] = [.control: 59, .option: 58, .command: 55]
    /// Every main key with every key that goes with it, whichever comes first and whichever is let go first.
    @Test(arguments: pairs, [(true, true), (true, false), (false, true), (false, false)]) func readsWithEveryPair(pair: (TriggerKey, ReadKey), order: (mainFirst: Bool, mainUpFirst: Bool)) {
        let (main, key) = pair, m = monitor(main); m.setReading(key: key)
        let a = (code: main.keyCode, flags: main.modifier | main.flagBit), b = (code: Self.left[key]!, flags: key.flag), first = order.mainFirst ? a : b, second = order.mainFirst ? b : a
        var actions: [HotkeyMachine.Action] = []
        for (n, r) in [m.process(.flagsChanged, code: first.code, flags: first.flags, at: 1), m.process(.flagsChanged, code: second.code, flags: a.flags | b.flags, at: 1.1)].enumerated() { actions += r.actions; #expect(r.read == nil, "\(n)") }
        #expect(m.listensToOthers, "another key would make it a normal shortcut")
        #expect(actions == (order.mainFirst ? [.begin, .cancel] : []), "nothing may stay recording")
        let up = order.mainUpFirst ? a : b, last = order.mainUpFirst ? b : a
        #expect(m.process(.flagsChanged, code: up.code, flags: last.flags, at: 1.3).read == .toggle)
        let end = m.process(.flagsChanged, code: last.code, flags: 0, at: 1.4)
        #expect(end.read == nil && end.actions.isEmpty && !m.listensToOthers)
        #expect(m.process(.flagsChanged, code: a.code, flags: a.flags, at: 1.5).actions == [.begin], "no double tap, and dictation still works")
    }
    @Test func theMainKeyIsOnTheRight() {
        for main in TriggerKey.allCases where main != .fn {
            let key = ReadKey.all(with: main)[0], m = monitor(main); m.setReading(key: key); #expect(ReadKey.all(with: main).count == 2 && !ReadKey.all(with: main).contains { $0.flag == main.modifier })
            _ = m.process(.flagsChanged, code: Self.left[key]!, flags: key.flag, at: 1); let twin = m.process(.flagsChanged, code: 0, flags: key.flag | main.modifier, at: 1.1)
            #expect(twin.actions.isEmpty && !m.listensToOthers, "its twin on the left does nothing")
            #expect(m.process(.flagsChanged, code: 0, flags: key.flag, at: 1.2).read == nil)
            _ = m.process(.flagsChanged, code: main.keyCode, flags: key.flag | main.modifier | main.flagBit, at: 2); _ = m.process(.keyDown, code: 12, flags: key.flag | main.modifier | main.flagBit, at: 2.1)
            #expect(m.process(.flagsChanged, code: main.keyCode, flags: key.flag, at: 2.2).read == nil, "a normal shortcut such as Control + Command + Q")
        }
    }
    /// Someone who had Command + Fn and now takes Right Command as the main key, and goes back later.
    @MainActor @Test func thePairAlwaysFits() {
        let name = "saypill-tests-keys-\(UUID())", store = UserDefaults(suiteName: name)!, folder = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        defer { store.removePersistentDomain(forName: name); try? FileManager.default.removeItem(at: folder) }
        let s = Settings(store: store, folder: folder); #expect(s.trigger == .fn && s.readWith == .control)
        s.readKey = .command; s.trigger = .rightCommand; #expect(s.readWith == .control)
        s.trigger = .rightControl; #expect(s.readWith == .command); s.readKey = .control; #expect(s.readWith == .option)
        s.readKey = .command; s.trigger = .fn; #expect(s.readWith == .command); s.trigger = .rightControl
        #expect(Settings(store: store, folder: folder).trigger == .rightControl)
    }
    @Test func aNewMainKeyCountsAtOnce() {
        let m = monitor(); m.setTrigger(.rightCommand); let main = TriggerKey.rightCommand, flags = main.modifier | main.flagBit
        _ = m.process(.flagsChanged, code: 59, flags: control, at: 1); _ = m.process(.flagsChanged, code: 63, flags: control | fn, at: 1.1); #expect(m.process(.flagsChanged, code: 63, flags: control, at: 1.2).read == nil, "no longer Fn")
        _ = m.process(.flagsChanged, code: main.keyCode, flags: control | flags, at: 2); #expect(m.process(.flagsChanged, code: main.keyCode, flags: control, at: 2.2).read == .toggle)
    }
    @Test func windowShortcutsStayMacOSs() {
        let m = monitor()
        _ = m.process(.flagsChanged, code: 59, flags: control, at: 1); _ = m.process(.flagsChanged, code: 63, flags: control | fn, at: 1.1)
        let f = m.process(.keyDown, code: 3, flags: control | fn, at: 1.2)
        #expect(!f.swallow && f.actions.isEmpty && f.read == nil)
        _ = m.process(.keyUp, code: 3, flags: control | fn, at: 1.3)
        #expect(m.process(.flagsChanged, code: 63, flags: control, at: 1.4).read == nil)
        #expect(m.process(.flagsChanged, code: 59, flags: 0, at: 1.5).read == nil)
        for flag in [CGEventFlags.maskShift, .maskAlternate, .maskCommand] {
            let m = monitor(); _ = m.process(.flagsChanged, code: 59, flags: control, at: 1); _ = m.process(.flagsChanged, code: 63, flags: control | fn, at: 1.1)
            _ = m.process(.flagsChanged, code: 56, flags: control | fn | flag.rawValue, at: 1.2)
            #expect(m.process(.flagsChanged, code: 63, flags: control | flag.rawValue, at: 1.3).read == nil)
        }
    }
    @Test func aRunningDictationGoesOn() {
        let m = monitor()
        #expect(m.process(.flagsChanged, code: 63, flags: fn, at: 1).actions == [.begin])
        #expect(m.process(.flagsChanged, code: 59, flags: control | fn, at: 4).actions.isEmpty, "Control in the middle of a sentence")
        #expect(m.process(.flagsChanged, code: 59, flags: fn, at: 4.1).read == nil)
        #expect(m.process(.flagsChanged, code: 63, flags: 0, at: 6).actions == [.finish])
    }
    @Test(arguments: [ReadKey.option, .command]) func otherKeysCanBeChosen(key: ReadKey) {
        let m = monitor(); m.setReading(key: key)
        let right: Int64 = key == .option ? 61 : 54, flag = key.flag | (key == .option ? 0x40 : 0x10)  // the right-hand one
        var actions = m.process(.flagsChanged, code: right, flags: flag, at: 1).actions
        actions += m.process(.flagsChanged, code: 63, flags: flag | fn, at: 1.1).actions
        #expect(actions.isEmpty || actions == [.begin, .cancel], "nothing may stay recording")
        #expect(m.process(.flagsChanged, code: 63, flags: flag, at: 1.2).read == .toggle)
        #expect(m.process(.flagsChanged, code: right, flags: 0, at: 1.3).actions.isEmpty)
        _ = m.process(.flagsChanged, code: 59, flags: control, at: 3); _ = m.process(.flagsChanged, code: 63, flags: control | fn, at: 3.1)
        #expect(m.process(.flagsChanged, code: 63, flags: control, at: 3.2).read == nil, "Control is no longer the key")
    }
    @Test func offMeansNothingChanges() {
        let m = monitor(on: false)
        _ = m.process(.flagsChanged, code: 59, flags: control, at: 1)
        #expect(m.process(.flagsChanged, code: 63, flags: control | fn, at: 1.1).actions == [.begin])
        let up = m.process(.flagsChanged, code: 63, flags: control, at: 1.2)
        #expect(up.read == nil && up.actions == [.cancel])
    }
    /// Only while something is read, and only by themselves. Everywhere else they stay what they are.
    @Test func arrowsJump() {
        let m = monitor(), always = CGEventFlags([.maskSecondaryFn, .maskNumericPad]).rawValue  // macOS sends these with every arrow key
        func press(_ code: Int64, _ flags: UInt64 = 0) -> HotkeyMonitor.Read? {
            let down = m.process(.keyDown, code: code, flags: flags | always, at: 1), held = m.process(.keyDown, code: code, flags: flags | always, at: 1.5), up = m.process(.keyUp, code: code, flags: flags | always, at: 2)
            #expect(held.read == nil && up.read == nil && down.actions.isEmpty && down.swallow == (down.read != nil) && held.swallow == down.swallow && up.swallow == down.swallow)
            return down.read
        }
        #expect(press(124) == nil, "nothing is read"); m.setReading(active: true); #expect(press(124) == nil, "paused")
        m.setSkips(true, elsewhere: false)
        #expect(press(124) == .forward && press(123) == .back && press(126) == nil && press(0) == nil)
        for other in [CGEventFlags.maskCommand, .maskShift, .maskAlternate, .maskControl] { #expect(press(123, other.rawValue) == nil) }
        m.choosesForTests(true)
        let step = m.process(.keyDown, code: 124, flags: always, at: 3); #expect(step.read == nil && step.actions == [.nextLanguage], "while the row of languages is open, the arrow keys belong to it")
        let take = m.process(.keyDown, code: 36, flags: 0, at: 3.2); #expect(take.actions == [.takeLanguage] && take.swallow)
        m.choosesForTests(false); #expect(m.process(.keyDown, code: 36, flags: 0, at: 3.6).swallow, "held down, it must not send anything")
        #expect(m.process(.keyUp, code: 36, flags: 0, at: 3.7).swallow && !m.process(.keyDown, code: 36, flags: 0, at: 3.8).swallow, "a normal Return again"); m.choosesForTests(true)
        _ = m.process(.keyUp, code: 124, flags: always, at: 3.1); m.choosesForTests(false); #expect(press(124) == .forward)
        m.setSkips(true, elsewhere: true); #expect(press(124) == nil, "macOS brings it already, never twice")
        m.setSkips(false, elsewhere: false); #expect(press(124) == nil)
    }
    /// The space bar pauses and goes on. The app in front never gets it, neither while it reads nor in the pause.
    @Test func spacePauses() {
        let m = monitor()
        func press(_ flags: UInt64 = 0) -> HotkeyMonitor.Read? {
            let down = m.process(.keyDown, code: 49, flags: flags, at: 1), held = m.process(.keyDown, code: 49, flags: flags, at: 1.5), up = m.process(.keyUp, code: 49, flags: flags, at: 2)
            #expect(held.read == nil && up.read == nil && down.actions.isEmpty && down.swallow == (down.read != nil) && held.swallow == down.swallow && up.swallow == down.swallow)
            return down.read
        }
        #expect(press() == nil, "nothing is read"); m.setReading(active: true); #expect(press() == nil, "someone has to scroll")
        m.setPauses(true, elsewhere: false); #expect(press() == .pause && press() == .pause, "pauses, and goes on")
        for other in [CGEventFlags.maskCommand, .maskShift, .maskAlternate, .maskControl] { #expect(press(other.rawValue) == nil) }
        m.choosesForTests(true); #expect(press() == .pause, "also while the row of languages is open"); m.choosesForTests(false)
        #expect(m.process(.keyDown, code: 49, flags: 0, at: 3).read == .pause); m.setReading(active: false); m.setPauses(false, elsewhere: false)
        #expect(m.process(.keyDown, code: 49, flags: 0, at: 3.5).swallow && m.process(.keyUp, code: 49, flags: 0, at: 4).swallow, "stopped while it is still held down")
        #expect(press() == nil, "a normal space bar again")
        m.setReading(active: true); m.setPauses(true, elsewhere: true); #expect(press() == nil, "macOS brings it already, never twice")
    }
    /// Dictating stops the reading, so the space bar locks the dictation as always.
    @Test func spaceStillLocksADictation() {
        let m = monitor(); m.setReading(active: true); m.setPauses(true, elsewhere: false)
        #expect(m.process(.flagsChanged, code: 63, flags: fn, at: 1).actions == [.begin])
        let space = m.process(.keyDown, code: 49, flags: fn, at: 1.2); #expect(space.actions == [.lock] && space.read == nil && space.swallow)
    }
    @MainActor @Test func spacePausesWithoutAccess() {
        let m = monitor(), key = Given(), jumps = Given(); m.pauseKey = key; m.skipArrows = jumps
        var got: [String] = []; m.onRead = { got.append("\($0)") }
        m.setReading(active: true); m.setReading(skips: true); m.setReading(pauses: true); #expect(key.isOn && jumps.isOn); key.onStep(0)
        m.setReading(skips: false); #expect(key.isOn && !jumps.isOn, "in the pause, too"); key.onStep(0); #expect(got == ["pause", "pause"])
        m.setReading(pauses: false); #expect(!key.isOn, "the space bar is free again")
    }
    /// Without access to all apps, macOS gives the arrow keys to SayPill, each to only one of the two.
    @MainActor private final class Given: ArrowKeys {
        var isOn = false
        override func start(modifiers: Int, only: Set<Int>?) -> Bool { isOn = true; return true }
        override func stop() { isOn = false }
    }
    @MainActor @Test func arrowsJumpOrChangeTheLanguageWithoutAccess() {
        let m = monitor(), jumps = Given(), languages = Given(); m.skipArrows = jumps; m.arrows = languages
        var got: [String] = []
        m.onRead = { got.append("\($0)") }; m.onAction = { got.append("\($0)") }
        func press() -> [String] { got = []; for keys in [jumps, languages] where keys.isOn { keys.onStep(1); keys.onStep(-1) }; return got }
        m.setReading(active: true); m.setReading(skips: true); #expect(press() == ["forward", "back"])
        for _ in 0..<2 {
            m.setChoosing(true); #expect(press() == ["nextLanguage", "previousLanguage"])
            m.setChoosing(false); #expect(press() == ["forward", "back"], "they jump again after the row has closed")
        }
        m.setChoosing(true); m.setReading(skips: false); #expect(press() == ["nextLanguage", "previousLanguage"], "paused with the row open")
        m.setReading(skips: true); #expect(press() == ["nextLanguage", "previousLanguage"], "goes on, and the row is still open")
        m.setChoosing(false); #expect(press() == ["forward", "back"])
        m.setReading(skips: false); m.setReading(active: false); #expect(press() == [], "the arrow keys are free again")
    }
    @Test func startsInAQuietPlace() {
        var sound = [Float](repeating: 0.5, count: 10_000); for i in 5_200..<5_260 { sound[i] = 0 }
        #expect(abs(VoicePlayer.quiet(sound, near: 5, rate: 1000) - 5.23) < 0.03)
        #expect(VoicePlayer.quiet(sound, near: 0, rate: 1000) == 0 && VoicePlayer.quiet([], near: 3, rate: 1000) == 3)
    }
    @Test func theOtherWayRound() async {
        let two = [Spot(from: 0, to: 9, top: 615, bottom: 634, letters: 1), Spot(from: 0, to: 9, top: 645, bottom: 664, letters: 1)]
        #expect(ReadingPath.fits(284, top: 235, spots: two) && !ReadingPath.fits(664, top: 235, spots: two) && ReadingPath.fits(.infinity, top: 235, spots: two) && ReadingPath.fits(664, top: 235, spots: []))
        #expect(ReadingPath.scrollBack(height: 1000, word: 500) == nil && ReadingPath.scrollBack(height: 1000, word: 1200) == nil && ReadingPath.scrollBack(height: 1000, word: .infinity) == nil)
        #expect(ReadingPath.scrollBack(height: 1000, word: 20) == -400 && ReadingPath.scrollBack(height: 1000, word: 150) == -270 && ReadingPath.scrollBack(height: 1000, word: 250) == nil && ReadingPath.scrollBack(height: 1000, word: -900) == -500)
        var done = 0; await WindowText.glide(-60) { done += $0 }; #expect(done == -60)
        #expect(ScrollingHand.isPerson(mark: 0, delta: -3, gliding: true, up: true) && !ScrollingHand.isPerson(mark: 0, delta: 3, gliding: true, up: true))
    }
    @Test func escapeStopsReadingOnce() {
        let m = monitor()
        m.setReading(active: true); #expect(m.listensToOthers)
        #expect(m.process(.keyDown, code: 0, flags: 0, at: 1).read == nil, "typing goes on")
        let esc = m.process(.keyDown, code: 53, flags: 0, at: 2); #expect(esc.read == .stop && esc.swallow)
        #expect(m.process(.keyUp, code: 53, flags: 0, at: 2.1).swallow)
        #expect(!m.process(.keyDown, code: 53, flags: 0, at: 3).swallow, "Esc belongs to the app again")
    }
}

@Suite struct ReadingPathTests {
    /// Lines of 16 points, 22 points apart.
    private func block(_ lines: [String], x: CGFloat = 100, y: CGFloat, width: CGFloat? = nil, size: CGFloat = 16) -> [ScreenLine] {
        let longest = CGFloat(lines.map(\.count).max() ?? 1)
        return lines.enumerated().map { ScreenLine(text: $1, box: CGRect(x: x, y: y + CGFloat($0) * size * 1.4, width: (width ?? longest * 8) * CGFloat($1.count) / longest, height: size)) }
    }
    private func all(_ lines: [ScreenLine], at p: CGPoint) -> [String] { var path = ReadingPath(lines, at: p); return path?.take(height: 2000, final: true).map(\.text) ?? [] }

    /// Nouns are capitalized in German, so a line can start with one in the middle of a sentence.
    @Test func startsAtTheSentenceInGermanToo() {
        let lines = block(["Heute war ein langer Tag, denn die neue", "Regelung für alle Städte wurde nach vielen", "Monaten endlich beschlossen. Danach gab es", "Kuchen für alle."], y: 100)
        #expect(all(lines, at: CGPoint(x: 140, y: 152)).first == "Heute war ein langer Tag, denn die neue Regelung für alle Städte wurde nach vielen Monaten endlich beschlossen.")
        #expect(all(lines, at: CGPoint(x: 120, y: 175)).first == "Danach gab es Kuchen für alle.")
    }
    @Test func datesAndAbbreviationsDoNotEndASentence() {
        #expect(ReadingPath.sentences("Wir treffen uns am 24. Dezember bei Dr. Müller. Das kostet ca. 20 Euro, z. B. für Kaffee. Danach gehen wir.") == ["Wir treffen uns am 24. Dezember bei Dr. Müller.", "Das kostet ca. 20 Euro, z. B. für Kaffee.", "Danach gehen wir."])
        #expect(ReadingPath.sentences("Der 1. FC Köln gewann am 3. Mai. Ask J. Doe. He is 24. Then he left.") == ["Der 1. FC Köln gewann am 3. Mai.", "Ask J. Doe.", "He is 24.", "Then he left."])
    }
    /// A narrow text below a wide one: its lines are full although there is space next to them. Before, every line that began with a capital letter started a new sentence.
    @Test func narrowTextBelowAWideOneIsNotCutAtItsLines() {
        let wide = block(["This is a very wide line of text that runs across the whole window and then it ends here.", "It has another wide line below it, so that the column is known to be this wide, and ends."], y: 60)
        let narrow = block(["Am Morgen kam die neue", "Regelung für alle großen", "Städte des Landes, und die", "Menschen lasen davon."], y: 140)
        #expect(all(wide + narrow, at: CGPoint(x: 150, y: 66)).last == "Am Morgen kam die neue Regelung für alle großen Städte des Landes, und die Menschen lasen davon.")
        let spaced = narrow.enumerated().map { ScreenLine(text: $1.text, box: $1.box.offsetBy(dx: 0, dy: CGFloat($0) * 14)) }
        #expect(all(spaced, at: CGPoint(x: 120, y: 145)).count == 1, "widely spaced lines")
        #expect(all(block(["Buy milk", "Call the plumber", "Eggs", "Book the flight"], y: 100), at: CGPoint(x: 110, y: 105)).count == 4, "a list stays a list")
    }
    /// A link or a bold word splits a line for the text recognition.
    @Test func splitLinesAreOneLine() {
        func part(_ t: String, _ x: CGFloat, _ y: CGFloat) -> ScreenLine { ScreenLine(text: t, box: CGRect(x: x, y: y, width: CGFloat(t.count) * 8, height: 16)) }
        let lines = [part("You can read all of", 100, 100), part("this long page", 260, 101), part("in every app you", 380, 100), part("like. It never stops.", 100, 123), part("Another column", 700, 100)]
        for x in [120, 300, 450] as [CGFloat] { #expect(all(lines, at: CGPoint(x: x, y: 108)) == ["You can read all of this long page in every app you like.", "It never stops."]) }
        #expect(ReadingPath.whole(lines).count == 3)
    }

    private var article: [ScreenLine] {
        block(["Big news"], y: 50, size: 34) + block(["The first sentence is here. The second one", "runs over two lines and ends now. A third", "sentence closes it."], y: 110) + block(["Another paragraph follows."], y: 200)
    }
    @Test func startsWithTheWholeSentenceUnderTheMouse() {
        #expect(all(article, at: CGPoint(x: 150, y: 118)) == ["The first sentence is here.", "The second one runs over two lines and ends now.", "A third sentence closes it.", "Another paragraph follows."])
        #expect(all(article, at: CGPoint(x: 150, y: 140)).first == "The second one runs over two lines and ends now.")
        #expect(all(article, at: CGPoint(x: 150, y: 60)).first == "Big news")
        #expect(all(article, at: CGPoint(x: 400, y: 118)).first == "The second one runs over two lines and ends now.", "the second sentence on the line")
        #expect(all(article, at: CGPoint(x: 415, y: 140)).first == "A third sentence closes it.")
        #expect(all(article, at: CGPoint(x: 150, y: 162)).first == "A third sentence closes it.")
        #expect(all(article, at: CGPoint(x: 150, y: 190)) == ["Another paragraph follows."], "in the gap above it")
        #expect(ReadingPath([], at: .zero) == nil)
    }
    @Test func staysInItsColumn() {
        let left = block(["Left one goes on", "and on here."], x: 100, y: 100) + block(["Left two."], x: 100, y: 180)
        let right = block(["Right one goes on", "and on there."], x: 500, y: 100) + block(["Right two."], x: 500, y: 180)
        #expect(all(left + right, at: CGPoint(x: 120, y: 105)) == ["Left one goes on and on here.", "Left two."])
        #expect(all(left + right, at: CGPoint(x: 520, y: 105)) == ["Right one goes on and on there.", "Right two."])
    }
    @Test func leavesOutBulletsAndLines() {
        #expect(all(block(["• First point"], y: 100) + block(["- Second point"], y: 140) + block(["———"], y: 180), at: CGPoint(x: 110, y: 105)) == ["First point", "Second point"])
    }
    @Test func aSentenceGoesOnAfterAShortLine() {
        let lines = block(["We never see your", "payment details, and we don't learn who you are because Apple does that."], y: 100)
        #expect(all(lines, at: CGPoint(x: 110, y: 105)) == ["We never see your payment details, and we don't learn who you are because Apple does that."])
    }
    @Test func putsSplitWordsTogether() {
        let lines = block(["This is an exam-", "ple with text-to-", "speech in it."], y: 100)
        var path = ReadingPath(lines, at: CGPoint(x: 110, y: 105)) { $0 == "example" }
        #expect(path?.take(height: 2000, final: true).map(\.text) == ["This is an example with text-to-speech in it."])
    }
    /// A long page seen through a window of 400 points, with a bar at the top and one at the bottom that never move.
    @Test func readsALongPageWhileItScrolls() {
        let words = ["alpha", "bravo", "charlie", "delta", "echo", "foxtrot", "golf", "hotel", "india", "juliet", "kilo", "lima", "mike", "november", "oscar", "papa", "quebec", "romeo", "sierra", "tango"]
        let page = words.enumerated().flatMap { n, w in block(["The word \(w) starts this paragraph and it", "ends with \(w) here."], y: 80 + CGFloat(n) * 80) }
        let bars = [ScreenLine(text: "Home Products Prices", box: CGRect(x: 100, y: 10, width: 300, height: 16)), ScreenLine(text: "We use cookies here", box: CGRect(x: 100, y: 375, width: 300, height: 16))]
        func screen(_ y: CGFloat) -> [ScreenLine] { bars + page.map { ScreenLine(text: $0.text, box: $0.box.offsetBy(dx: 0, dy: -y)) }.filter { $0.box.minY > 30 && $0.box.maxY < 370 } }
        var path = ReadingPath(screen(0), at: CGPoint(x: 120, y: 85))!, read = path.take(height: 400, final: false).map(\.text), y: CGFloat = 0
        for _ in 0..<40 {
            let to = min(y + 173, 1350); let moved = path.see(screen(to))
            #expect(moved.map { abs($0 - (to - y)) < 1 } == true, "moved \(String(describing: moved)) instead of \(to - y)")
            y = to
            read += path.take(height: 400, final: moved == 0).map(\.text)
            if moved == 0 { break }
        }
        #expect(read.filter { $0.contains("cookies") }.count <= 1 && !read.contains { $0.contains("Prices") })
        #expect(read.filter { $0.hasPrefix("The word") } == words.map { "The word \($0) starts this paragraph and it ends with \($0) here." }, "each once and in order")
    }
    /// People lose their place when the page jumps too far.
    @Test func scrollsLikeAPersonWould() {
        let lines = (0..<20).map { ScreenLine(text: "Sentence number \($0) is here.", box: CGRect(x: 100, y: 50 + CGFloat($0) * 45, width: 250, height: 16)) }
        var path = ReadingPath(lines, at: CGPoint(x: 120, y: 55))!
        let pieces = path.take(height: 1000, final: false)
        #expect(pieces.map(\.top) == lines.prefix(pieces.count).map(\.box.minY), "every passage knows its place")
    }
    /// The page moves only when it has to, and the word that is being said always stays in sight.
    @Test func scrollsOnlyWhenItHasTo() {
        func now(_ word: CGFloat, speaking: Bool = true, needsMore: Bool = false, left: Double = 9, person: Double? = nil) -> ReadingPath.Scroll {
            ReadingPath.scroll(height: 1000, word: word, speaking: speaking, needsMore: needsMore, left: left, person: person)
        }
        #expect([20, 400, 660].allSatisfy { now($0) == .wait && now($0, needsMore: true) == .wait }, "in the middle or above, the page stays")
        #expect(now(700) == .by(400) && now(950) == .by(500), "up to the upper third")
        #expect([100, 340, 490].allSatisfy { now($0, needsMore: true, left: 1) == .wait }, "even if there is nothing more to read, it waits for the end")
        #expect(now(600, needsMore: true, left: 1) == .by(300))
        #expect(now(300, speaking: false, needsMore: true) == .by(500) && now(300, speaking: false) == .wait)
        #expect(now(1200) == .by(500) && now(-50) == .wait && now(.infinity, needsMore: true, left: 1) == .wait, "out of sight")
        for word in stride(from: CGFloat(0), to: 1000, by: 10) { for more in [true, false] { if case .by(let step) = now(word, needsMore: more, left: 0.5) { #expect(word - step >= 200) } } }
    }
    @Test func thePersonDecides() {
        func now(_ word: CGFloat, speaking: Bool = true, needsMore: Bool = false, person: Double) -> ReadingPath.Scroll {
            ReadingPath.scroll(height: 1000, word: word, speaking: speaking, needsMore: needsMore, left: 1, person: person)
        }
        #expect([100, 700, 880].allSatisfy { now($0, needsMore: true, person: 60) == .wait }, "it never pulls the page back")
        #expect(now(950, person: 1) == .wait && now(950, person: 5) == .by(500), "only before the text gets lost, and not at once")
        #expect(now(.infinity, person: 60) == .wait && now(1300, speaking: false, person: 60) == .wait)
        #expect(now(.infinity, speaking: false, needsMore: true, person: 60) == .askThePerson, "they are somewhere else")
    }
    @MainActor @Test func aHandStopsTheScrolling() async {
        #expect(ScrollingHand.isPerson(mark: 0, delta: -3, gliding: false) && ScrollingHand.isPerson(mark: 0, delta: 3, gliding: true))
        #expect(!ScrollingHand.isPerson(mark: ScrollingHand.mark, delta: -3, gliding: false) && !ScrollingHand.isPerson(mark: 0, delta: -3, gliding: true), "its own")
        let hand = ScrollingHand(); var done = 0
        await WindowText.glide(400, until: { hand.last != nil }) { done += $0; if done > 50 { hand.scroll() } }
        #expect(done > 50 && done < 120)
    }
    @Test func scrollingGlides() {
        let places = (0...100).map { WindowText.glidePlace(400, at: Double($0) / 100) }, parts = zip(places, places.dropFirst()).map { $1 - $0 }
        #expect(places.first == 0 && places.last == 400 && WindowText.glidePlace(400, at: 3) == 400)
        #expect(parts.allSatisfy { (0...7).contains($0) } && parts[2] < parts[50] && parts[97] < parts[50])
        #expect(WindowText.glideTime(400) > 1.5)
    }
    @Test func aStillPageHasNotMoved() {
        var path = ReadingPath(article, at: CGPoint(x: 150, y: 118))!
        #expect(path.see(article) == 0); #expect(path.see(block(["Something else entirely"], y: 90)) == nil)
    }
}

@Suite @MainActor struct WindowUnderMouseTests {
    private func window(_ id: Int, _ level: Int, _ frame: CGRect, alpha: Double = 1) -> [String: Any] {
        [kCGWindowNumber as String: CGWindowID(id), kCGWindowLayer as String: level, kCGWindowAlpha as String: alpha, kCGWindowBounds as String: frame.dictionaryRepresentation]
    }
    @Test func takesTheFrontmostRealWindow() {
        let screen = CGRect(x: 0, y: 0, width: 1500, height: 900), windows = [window(1, 25, screen), window(2, 0, screen, alpha: 0), window(3, 0, CGRect(x: 100, y: 50, width: 400, height: 300)), window(4, 0, screen)]
        let front = WindowText(under: CGPoint(x: 150, y: 80), windows: windows)
        #expect(front?.id == 3 && front?.point == CGPoint(x: 50, y: 30))
        #expect(WindowText(under: CGPoint(x: 900, y: 80), windows: windows)?.id == 4)
        #expect(WindowText(under: CGPoint(x: 1600, y: 80), windows: windows) == nil)
    }
}

@Suite struct VoiceTests {
    @Test(arguments: [("de", "Das kostet 49,90 € im Monat.", "Das kostet neunundvierzig Euro neunzig im Monat."), ("en", "It costs $1,250 now.", "It costs one thousand two hundred fifty dollars now."), ("en", "Nothing to change.", "Nothing to change."), ("fr", "Cela coûte 5 €.", "Cela coûte 5 euros.")])
    func saysCurrencies(_ language: String, _ text: String, _ spoken: String) { #expect(Voice.spoken(text, language: language) == spoken) }
    @Test(.onlyDefaultVoices) func findsTheLanguage() {
        #expect(Voice.language(of: "Wir haben die Unterlagen geprüft und schicken sie bis Donnerstag.", after: "en") == "de")
        #expect(Voice.language(of: "Overview", after: "de") == "de", "too short to tell")
        #expect(Voice.language(of: "我们已经检查了这些文件，并将在星期四之前把简短的摘要发送给您，如果您有任何问题，请随时与我们联系，我们会尽快回复您。谢谢您的耐心等待和理解，祝您一切顺利。", after: nil) == nil)
    }
    @MainActor @Test func everyMenuEntryHasAnIcon() {
        let items = AppDelegate.menuItems(hasHistory: true).filter { !$0.isSeparatorItem }
        #expect(items.map(\.title) == ["Copy Last Dictation", "Microphone", "How to Use SayPill…", "Languages…", "Translation…", "Read Screen…", "Dictionary…", "Emojis…", "History…", "Settings…", "Quit SayPill"])
        #expect(items[7].action.map(NSStringFromSelector) == "openEmojis")
        #expect(items.allSatisfy { $0.image != nil && ($0.action != nil || $0.submenu != nil) })
        #expect(SettingsView.Page.allCases.allSatisfy { NSImage(systemSymbolName: $0.icon, accessibilityDescription: nil) != nil })
        #expect(AppDelegate.menuItems(hasHistory: false)[0].action == nil)
    }
    @Test func longSentencesAreSplitWhereASpeakerBreathes() {
        let long = "SayPill reads the text under your mouse in every app that you use on this Mac, and it carries on with the next paragraph until you stop it with the same keys."
        let parts = Voice.parts(long, language: "en")
        #expect(parts == ["SayPill reads the text under your mouse in every app that you use on this Mac,", "and it carries on with the next paragraph until you stop it with the same keys."])
        #expect(Voice.parts("Short.", language: "en") == ["Short."])
        let plain = Array(repeating: "größer", count: 60).joined(separator: " "), all = Voice.parts(plain, language: "de")
        #expect(all.allSatisfy { $0.decomposedStringWithCompatibilityMapping.unicodeScalars.count <= 110 } && all.dropLast().allSatisfy { $0.hasSuffix(",") })
        #expect(all.joined(separator: " ").filter { $0 != "," } == plain, "no word gets lost")
    }
    @Test func readingUsesTheDictionaryAndTheCorrections() {
        let words = ReadingWords(dictionary: ["SayPill", "Siobhan", "YouTube"], corrections: [Correction(heard: "my email", write: "tom@example.com"), Correction(heard: "Sapell", write: "SayPill"), Correction(heard: " ", write: "")])
        let judge: WordList.Judge = { ["sapell", "siobahn", "saypil"].contains($0.lowercased()) ? .unknown : .common }
        #expect(words.corrected("Sapell is new. Siobahn uses it.", judge: judge) == "SayPill is new. Siobhan uses it.")
        #expect(words.corrected("Please check my email address.", judge: judge) == "Please check my email address.", "a shortcut is only for dictation")
        #expect(words.spoken("SayPill reads YouTube, not SayPillow or GitHub.") == "Say Pill reads You Tube, not SayPillow or GitHub.")
        #expect(words.known == ["SayPill", "Siobhan", "YouTube", "tom@example.com", "SayPill"])
        #expect(ReadingWords().corrected("Nothing changes, SayPill.", judge: judge) == "Nothing changes, SayPill.")
    }
    @Test func shortSentencesAreSpokenTogether() {
        func p(_ t: String, _ end: Bool = false) -> ReadingPath.Piece { ReadingPath.Piece(text: t, endsParagraph: end) }
        #expect(ReadAloud.together(p("Glücklich sein."), p("Deswegen.")) == p("Glücklich sein. Deswegen."))
        #expect(ReadAloud.together(p("Martin."), p(String(repeating: "a", count: 110), true))?.endsParagraph == true)
        #expect(ReadAloud.together(p("Ein Titel", true), p("Der Text beginnt hier.")) == nil, "never across paragraphs")
        #expect(ReadAloud.together(p(String(repeating: "a", count: 60)), p(String(repeating: "b", count: 60))) == nil)
    }
    @Test func speedIsKeptWhilePlaying() async throws {
        var times: [Double] = []
        while times.count < 3, !(times.last.map { (1.8...2.8).contains($0) } ?? false) {  // a busy Mac can need longer to start, but not every time
            let start = Date()
            try await VoicePlayer().play(VoiceHost.silence(3), speed: 1.5, volume: 0)
            times.append(Date().timeIntervalSince(start))
        }
        #expect((1.8...2.8).contains(times.last!), "two seconds instead of three: \(times)")
    }
    @MainActor @Test func pausingKeepsThePlace() async throws {
        let player = VoicePlayer()
        // Not after a fixed time: on a busy Mac the passage could be over before anyone looks, or not have begun. Then it plays again.
        func begin(_ seconds: Double) async throws -> (playing: Task<Void, any Error>, start: Date) {
            for _ in 0..<8 {
                let start = Date(), playing = Task { try await player.play(VoiceHost.silence(seconds), volume: 0) }
                while !player.isPlaying, Date().timeIntervalSince(start) < seconds * 2 { try await Task.sleep(for: .milliseconds(10)) }
                if player.isPlaying, player.time < seconds - 1 { return (playing, start) }
                playing.cancel(); _ = await playing.result
            }
            throw CancellationError()
        }
        let (playing, start) = try await begin(4)
        player.pause(); let place = player.time
        #expect(player.isPaused && !player.isPlaying)
        try await Task.sleep(for: .milliseconds(900)); #expect(player.isPaused && abs(player.time - place) < 0.05, "it waits as long as it takes")
        player.resume(); #expect(player.isPlaying)
        try await playing.value
        #expect(Date().timeIntervalSince(start) > 4.5 && !player.isPaused)
        let stopped = try await begin(5).playing
        player.pause(); stopped.cancel()
        _ = await stopped.result
        #expect(!player.isPaused, "stopping also works in a pause")
    }
    /// macOS has taken in the last sound by then. A pause there made the passage never end.
    @MainActor @Test func pausingAtTheEnd() async throws {
        var paused = 0
        for n in 0..<60 where paused < 8 {  // on a busy Mac, many are over before anyone looks
            let player = VoicePlayer(), length = 0.5, sound = VoiceHost.silence(length), speed = n % 2 == 0 ? 1 : 1.5
            var isOver = false
            let playing = Task { try await player.play(sound, speed: speed, volume: 0); isOver = true }
            defer { playing.cancel() }
            while !player.isPlaying, !isOver { try await Task.sleep(for: .milliseconds(5)) }
            while player.isPlaying, player.time < length - 0.02 * Double(n / 2 % 8 + 1) { try await Task.sleep(for: .milliseconds(2)) }
            player.pause()
            guard player.isPaused else { continue }  // it was over before
            paused += 1; let place = player.time
            try await Task.sleep(for: .milliseconds(150)); #expect(player.isPaused && player.time == place && !isOver)
            player.resume(); #expect(!player.isPaused)
            let start = Date(); while !isOver, Date().timeIntervalSince(start) < 20 { try await Task.sleep(for: .milliseconds(10)) }
            #expect(isOver, "paused at \(place) of \(length), speed \(speed)"); if !isOver { break }
        }
        #expect(paused > 0)
    }
    @MainActor @Test func scrollingCanBeTurnedOff() async {
        var window = WindowText(under: CGPoint(x: 150, y: 80), windows: [[kCGWindowLayer as String: 0, kCGWindowNumber as String: CGWindowID(1), kCGWindowBounds as String: CGRect(x: 0, y: 0, width: 500, height: 400).dictionaryRepresentation]])!
        window.scrolls = false
        #expect(await window.scroll(by: 10, until: { false }) == false)
        let store = UserDefaults(suiteName: "saypill-scroll-test")!; defer { store.removePersistentDomain(forName: "saypill-scroll-test") }
        let folder = FileManager.default.temporaryDirectory
        let settings = Settings(store: store, folder: folder); #expect(settings.scrolls); settings.scrolls = false
        #expect(!Settings(store: store, folder: folder).scrolls)
    }
    @Test func abbreviationsBecomeWords() {
        #expect(Voice.spoken("Das kostet ca. 20 Euro, z. B. für Kaffee, z.B. Nr. 5 usw.", language: "de") == "Das kostet circa 20 Euro, zum Beispiel für Kaffee, zum Beispiel Nummer 5 und so weiter")
        #expect(Voice.spoken("Many cities, e.g. Berlin vs. Paris.", language: "en") == "Many cities, for example, Berlin versus Paris.")
        #expect(Voice.spoken("Die Musca. Ende", language: "de") == "Die Musca. Ende")
    }
    @Test func silenceAroundTheVoiceIsTakenAway() {
        let tone = (0..<44100).map { Float(sin(Double($0) / 20)) * 0.5 }, sound = VoiceHost.trimmed(VoiceHost.silence(0.4) + tone + VoiceHost.silence(0.7))
        #expect((44100...50000).contains(sound.count) && sound.last == 0)
        #expect(VoiceHost.trimmed(VoiceHost.silence(1)).count == 44100)
    }
    @Test func everyVoiceHasItsOwnName() {
        #expect(Set(Voice.allCases.map(\.name)).count == 10 && Voice.female.map(\.rawValue) == ["F1", "F2", "F3", "F4", "F5"])
        #expect(Voice.male.map(\.rawValue) == ["M1", "M2", "M3", "M4", "M5"])
    }
    @Test func soundFileIsComplete() {
        let data = VoicePlayer.wav([0, 1, -1], rate: 44_100)
        #expect(data.count == 50 && data.prefix(4) == Data("RIFF".utf8))
    }
    @MainActor @Test func voicesComeByThemselves() throws {
        func needed(_ own: String..., natural: Bool = true) -> [String] { DictationController.voicesNeeded(own: own, natural: natural).map(\.id) }
        #expect(needed("en-US") == ["supertonic-3"] && needed("ja-JP", "de-DE") == ["supertonic-3"], "one download is enough")
        #expect(needed("de-DE", "zh-Hans-CN") == ["supertonic-3", "kokoro-zh"] && needed("zh-Hans", natural: false) == ["supertonic-3"], "the default voices don't speak Chinese")
        let name = "saypill-voices-test", store = UserDefaults(suiteName: name)!, folder = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        defer { store.removePersistentDomain(forName: name) }
        let c = DictationController(settings: Settings(store: store, folder: folder)); var loaded: [String] = [], here = false
        c.isHere = { $0.id != "supertonic-3" || here }; c.loads = { model, says in loaded.append(model.id + (says ? "!" : "")) }
        c.loadVoices(); c.loadVoices(says: true); #expect(loaded == ["supertonic-3", "supertonic-3!"])
        c.downloads["supertonic-3"] = 0.2; c.loadVoices(); here = true; c.downloads = [:]; c.loadVoices(); #expect(loaded.count == 2, "not twice, and not again")
    }
    @MainActor @Test func asksForTheUsualLanguageRightAway() async {
        struct Pretend: Translator {
            func targets() async -> Set<String> { ["de", "en", "fr", "ja"] }
            func state(from: String, to: String) async -> LanguageState { from == "fr" ? .ready : .missing }
            func translate(_ text: String, from: String, to: String) async throws -> String { text }
        }
        func asked(_ target: String?, _ own: String...) async -> String? { let l = Languages(translator: Pretend()); await l.askForUsual(target: target, own: own); return l.asking }
        #expect(await asked("de", "de-DE") == "en"); #expect(await asked("de", "de-DE", "ja-JP") == "ja"); #expect(await asked("en", "en-US", "fr-FR") == nil); #expect(await asked(nil, "de-DE") == nil)
    }
    @MainActor @Test func isOffUntilTurnedOn() throws {
        let name = "saypill-voice-test", store = UserDefaults(suiteName: name)!, folder = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        defer { store.removePersistentDomain(forName: name) }
        let settings = Settings(store: store, folder: folder), controller = DictationController(settings: settings)
        #expect(!settings.readAloud && !controller.canRead)
        settings.readAloud = true; settings.voice = .m3; settings.voiceSpeed = 1.25
        let again = Settings(store: store, folder: folder)
        #expect(again.readAloud && again.voice == .m3 && again.voiceSpeed == 1.25)
    }
}

@Suite struct KokoroTests {
    @Test(arguments: [
        ("en", "From 9:30 to 11:05, or at 9:00.", "From 9 30 to 11 oh 5, or at 9 o’clock."), ("en", "Until 5:00 pm.", "Until 5 pm."), ("en", "Version v2.0.1 is 15% faster.", "Version two point zero point one is 15 percent faster."),
        ("en", "3.5 million, 192.168.10 and 12:30:15.", "3.5 million, one hundred ninety-two point one hundred sixty-eight point ten and 12:30:15."),
        ("es", "A las 9:30, 25 € y 15 %.", "A las 9 y 30, 25 euros y 15 por ciento."), ("fr", "À 10:00, 25 € et 2.0.1.", "À 10 heures, 25 euros et deux point zéro point un."),
        ("ja", "9:30から15%", "9時30分から15パーセント"), ("zh", "9:30開始，15%，¥500", "9点30分开始，百分之15，500元"), ("en", "Nothing to change.", "Nothing to change."),
    ]) func writesOut(_ language: String, _ text: String, _ spoken: String) { #expect(KokoroText.prepared(text, language: language) == spoken) }

    @Test func splitsWithoutLosingAnything() async throws {
        let ja = "長い夏休みが終わって委員会がようやく再開したとき、誰が報告書を書く約束をしたのか、だれも覚えていませんでした。", zh = String(repeating: "漫长的夏天结束以后", count: 30)
        for (language, text) in [("ja", ja), ("zh", zh)] {
            let parts = try await KokoroText.parts(text, language: language) { $0.count * 2 }
            #expect(parts.count > 1 && parts.joined() == text && parts.allSatisfy { $0.count <= 60 })
        }
        let en = "When the committee met again, it had 1,234,567 reasons to go to github.com and read README.md. " + String(repeating: "Nobody knew why ", count: 12) + "it did."
        let parts = try await KokoroText.parts(en, language: "en") { $0.count }
        #expect(parts.joined(separator: " ") == en && parts.allSatisfy { $0.count <= 124 }); #expect(parts[0].hasSuffix("README.md."))
        #expect(try await KokoroText.parts("Short.", language: "en") { $0.count } == ["Short."])
    }
    @Test func everyLanguageHasAVoiceAndIsNamedOnce() {
        #expect(KokoroPack.allCases.flatMap(\.languages) == ["en", "es", "fr", "ja", "zh"])
        for pack in KokoroPack.allCases { for language in pack.languages { #expect(KokoroPack.voice(language, male: false, chosen: [:]).map(KokoroPack.isMale) == false && KokoroPack.with(language) == pack) } }
        #expect(KokoroPack.with("de") == nil && KokoroPack.voice("de", male: true, chosen: [:]) == nil)
        #expect(!KokoroPack.western.model.files.contains("voices"), "the published voices are gone after the last step")
    }
    @Test func everyVoiceCanBeChosenAndIsInTheDownload() {
        for pack in KokoroPack.allCases { for language in pack.languages { for voice in KokoroPack.voices(language) {
            #expect(pack.model.contents.contains { $0.path.contains("/\(voice).") }, "\(voice)")
            #expect(KokoroPack.voice(language, male: !KokoroPack.isMale(voice), chosen: [language: voice]) == voice)
        } } }
        #expect(KokoroPack.voice("en", male: true, chosen: ["en": "gone"]) == "am_michael" && KokoroPack.voice("fr", male: true, chosen: [:]) == "em_alex")
        #expect(KokoroPack.voices("en").map { KokoroPack.name($0, "en") } == ["Emma", "Clara", "Nora", "Mia", "Leo", "Max", "Theo", "Hugo", "Finn"] && KokoroPack.name("am_puck", "en") == "Theo" && KokoroPack.name("zm_009", "zh") == "Max" && KokoroPack.name("jf_alpha", "ja") == "Emma")
        for pack in KokoroPack.allCases { for language in pack.languages { let names = KokoroPack.voices(language).map { KokoroPack.name($0, language) }; #expect(Set(names).count == names.count) } }
    }
    /// A voice as text becomes the file that the library reads, and the library gets its list.
    @Test func finishesADownload() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("saypill-kokoro-\(UUID())"); defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("voices"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("a/en/base"), withIntermediateDirectories: true)
        let files = [ModelFile(path: "a/en/base/x.bin", size: 3, sha256: "abc", source: "rev/ANE/x.bin"), ModelFile(path: "voices/v.json", size: 1, sha256: "d", source: "rev/voices/v.json")]
        let rows = Dictionary(uniqueKeysWithValues: (1...510).map { (String($0), [Float](repeating: Float($0), count: 256)) })
        try JSONEncoder().encode(rows).write(to: folder.appendingPathComponent("voices/v.json"))
        try KokoroFiles.finish(files, in: folder)
        let data = try Data(contentsOf: folder.appendingPathComponent("a/en/voices/v.bin"))
        #expect(data.count == 510 * 256 * 4 && data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 256 * 4, as: Float.self) } == 2)
        let list = try JSONSerialization.jsonObject(with: Data(contentsOf: folder.appendingPathComponent("a/en/base-index-v3.json"))) as? [[String: Any]]
        #expect(list?.count == 1 && list?[0]["path"] as? String == "ANE/x.bin" && (list?[0]["lfs"] as? [String: Any])?["oid"] as? String == "abc")
        #expect(!FileManager.default.fileExists(atPath: folder.appendingPathComponent("voices").path))
    }
    @Test func changesTheSampleRate() throws {
        let sound = try KokoroHost.converted((0..<24_000).map { sin(Float($0) * 2 * .pi * 440 / 24_000) })
        #expect(abs(sound.count - 44_100) < 100 && sound.contains { $0 > 0.9 })
    }
}
