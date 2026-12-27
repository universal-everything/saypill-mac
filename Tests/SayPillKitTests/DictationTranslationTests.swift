import AppKit
import CoreGraphics
import Foundation
import InputLink
import SwiftUI
import Testing
@testable import SayPillKit

@Suite struct OutputTests {
    let all: Set<String> = ["de", "en", "es", "ja", "fr", "zh"]
    func output(_ recent: [String] = ["es"], _ usual: [String] = ["en", "de", "fr", "ja"]) -> Output { Output(recent: recent, usual: usual, available: all) }

    @Test func offWithoutLanguages() {
        var o = Output(recent: [], usual: ["en"], available: [])
        #expect(!o.isOn); o.toggle(); o.choose("de"); o.toggleRow(); #expect(o == Output() && !o.isOpen)
    }
    @Test func unknownChatStaysAsSpoken() {
        var o = output(); #expect(o.choices == [nil, "es", "en", "de"] && o.chosen == nil && !o.isOpen)
        o.toggle(); #expect(o.chosen == "es" && o.isOpen, "the language used last")
        o.toggle(); #expect(o.chosen == nil); o.toggle(); #expect(o.chosen == "es", "and never another one")
    }
    @Test func knownChat() {
        var o = output(); o.find("de")
        #expect(o.chosen == "de" && o.choices == ["de", nil, "es", "en"] && !o.isOpen)
        for _ in 0..<3 { o.toggle(); #expect(o.chosen == nil && o.isOpen); o.toggle(); #expect(o.chosen == "de", "only between the chat's language and the user's own words") }
    }
    @Test func shiftKeepsWhatWasPicked() {
        var o = output(); o.find("de"); o.move(-1); #expect(o.chosen == "en")
        o.toggle(); #expect(o.chosen == nil); o.toggle(); #expect(o.chosen == "en", "picked with the arrow keys")
        o.choose("fr"); o.toggle(); o.toggle(); #expect(o.chosen == "fr", "picked with the mouse"); o.choose(nil); o.toggle(); #expect(o.chosen == "fr")
        var late = output(); late.toggle(); #expect(late.chosen == "es" && late.needsChat); late.find("ja"); #expect(late.chosen == "ja" && !late.needsChat, "nobody picked es, so the chat counts")
        var own = output(); own.move(1); #expect(own.chosen == "es" && !own.needsChat); own.find("ja"); #expect(own.chosen == "es", "picked, so it stays")
    }
    /// Only a chat in another language turns it on by itself.
    @Test func theUsersOwnLanguage() {
        func new() -> Output { Output(recent: ["es"], usual: ["de", "en"], available: all, home: "de-CH") }
        var o = new(); o.name(true); o.find("de"); #expect(o.chosen == nil && LanguageTag.isHint(o) && LanguageTag.name(o) == "Translate" && !o.needsChat, "off, and gray")
        o.toggle(); #expect(o.chosen == "es", "never into the own language"); o.toggle(); #expect(o.chosen == nil)
        var other = new(); other.find("en"); #expect(other.chosen == "en" && other.isNamed, "on by itself"); other.toggle(); #expect(other.chosen == nil); other.toggle(); #expect(other.chosen == "en")
        var quick = new(); quick.toggle(); #expect(quick.chosen == "es"); quick.find("de"); #expect(quick.chosen == "es", "switched on by the user")
        var only = Output(recent: ["de"], usual: ["de", "fr"], available: all, home: "de"); only.toggle(); #expect(only.chosen == "fr"); only.move(1); #expect(only.chosen == nil)
        var wished = new(); wished.find("de"); wished.choose("de"); #expect(wished.chosen == "de", "for people who speak another language there")
    }
    @Test func whichLanguageIsTheirOwn() {
        let name = "saypill-home-\(UUID())", store = UserDefaults(suiteName: name)!; defer { store.removePersistentDomain(forName: name) }
        let app = AppLanguage(store: store, domain: name, all: ["en", "de", "pt-BR"])
        #expect(Translation.home(app: app, own: ["en-US", "de-DE"]) == "en", "the first one of the Mac"); #expect(Translation.home(app: app, own: ["tr-TR", "en"]) == "tr", "even if SayPill isn't translated into it")
        app.choose("de"); #expect(Translation.home(app: app, own: ["en-US", "de-DE"]) == "de", "chosen for SayPill")
        app.choose("pt-BR"); #expect(Translation.home(app: app, own: ["en-US"]) == "pt"); app.choose(nil); #expect(Translation.home(app: app, own: ["en-US"]) == "en")
    }
    @MainActor @Test func offIsRememberedForTheLanguage() async throws {
        let name = "saypill-off-\(UUID())", store = UserDefaults(suiteName: name)!, folder = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        defer { store.removePersistentDomain(forName: name); try? FileManager.default.removeItem(at: folder) }
        struct Fake: Translator { func targets() async -> Set<String> { ["de", "es", "en"] }; func state(from: String, to: String) async -> LanguageState { .ready }; func translate(_ text: String, from: String, to: String) async throws -> String { "X" } }
        let settings = Settings(store: store, folder: folder); guard settings.model.isInstalled else { return }  // not on every Mac
        settings.recognizesChat = false; settings.recentLanguages = ["es"]
        let c = DictationController(settings: settings); c.languages = Languages(translator: Fake()); await c.languages.refresh(target: nil); c.micAllowed = true; c.home = { "de" }
        c.microphones = Microphones(chosen: { nil }, own: { nil }, isSlow: { _ in false }, open: { _, _, _ in throw RecorderError.noMicrophone })
        func start() { c.cancelClicked(); c.begin() }  // without a microphone, it ends by itself a moment later
        func find(_ language: String) { c.found(language, for: c.session!) }
        start(); find("en"); #expect(c.output.chosen == "en"); c.handle(.toggleTranslation); #expect(c.output.chosen == nil && settings.notTranslated == ["en"])
        start(); find("en-GB"); #expect(c.output.chosen == nil && LanguageTag.name(c.output) == "Not translated", "still off in the next dictation")
        start(); find("es"); #expect(c.output.chosen == "es", "other languages are still translated"); start(); find("de"); #expect(c.output.chosen == nil); c.handle(.toggleTranslation); c.handle(.toggleTranslation)
        #expect(settings.notTranslated == ["en"] && Settings(store: store, folder: folder).notTranslated == ["en"], "the own language isn't noted, and a restart changes nothing")
        start(); find("en"); c.handle(.toggleTranslation); #expect(c.output.chosen == "en" && settings.notTranslated.isEmpty); start(); find("en"); #expect(c.output.chosen == "en", "on again until switched off")
        start(); c.choose(nil); #expect(settings.notTranslated.isEmpty); find("en"); #expect(c.output.chosen == nil && settings.notTranslated == ["en"], "switched off before the chat was recognized")
        settings.translatesDictation = false; settings.translatesDictation = true; #expect(settings.notTranslated.isEmpty, "a fresh start in the settings"); c.cancelClicked()
    }
    @Test func aLateChatNeverOverrulesTheUser() {
        var o = output(); o.move(1); o.move(1); o.move(1); #expect(o.chosen == "de")
        o.find("ja"); #expect(o.chosen == "de" && o.choices == ["ja", nil, "de", "es"])
        var p = output(); p.choose(nil); p.find("ja"); #expect(p.chosen == nil)
        var q = output(["zh"]); q.toggle(); q.find("zh-Hant"); #expect(q.chosen == "zh-Hant" && q.choices.filter { $0?.hasPrefix("zh") == true }.count == 1)
    }
    @Test func leftAndRight() {
        var o = output(); o.find("de"); o.move(1); #expect(o.chosen == nil && o.isOpen); o.move(-1); #expect(o.chosen == "de")
        o.move(-1); #expect(o.chosen == "en", "around at the end"); o.move(1); #expect(o.chosen == "de" && o.isDecided)
    }
    @Test func theNameOnlyForAMoment() {
        var o = output(); o.name(true); let long = LanguageTag.width(o); o.name(false); #expect(LanguageTag.width(o) == 60 && long > 100)
        o.find("de"); #expect(o.isNamed); o.toggle(); #expect(!o.isNamed && LanguageTag.width(o) == 60, "the row says it already")
        o.name(true); #expect(!o.isNamed); o.choose("es"); #expect(o.isNamed && !o.isOpen)
        o.name(false); o.isOver = true; #expect(o.showsName && LanguageTag.name(o) == Translation.name("es"), "under the mouse"); o.toggleRow(); #expect(!o.showsName)
        var unknown = output(); #expect(LanguageTag.name(unknown) == "Translate"); unknown.isOver = true; #expect(LanguageTag.name(unknown) == "Not translated")
        var off = Output(); off.name(true); #expect(!off.isNamed && LanguageTag.width(off) == 0)
    }
    @Test func fromTheMenu() {
        var o = output(); o.toggleRow(); #expect(o.isOpen); o.choose("ja"); #expect(o.chosen == "ja" && !o.isOpen && o.choices.count == Output.most && o.choices.contains("ja") && o.choices.contains(nil))
        var small = Output(recent: [], usual: [], available: all); small.choose("fr"); #expect(small.choices == [nil, "fr"])
    }
}

@Suite struct ShiftTests {
    let fn = CGEventFlags.maskSecondaryFn.rawValue, shift = CGEventFlags.maskShift.rawValue
    func monitor(_ on: Bool = true) -> HotkeyMonitor { let m = HotkeyMonitor(trigger: .fn); m.setTranslating(allowed: on); return m }

    /// While something is read in a translation, one tap turns the translation off and on.
    @Test func whileReading() {
        let m = monitor(false); m.setReading(allowed: true); m.setReading(active: true)
        func tap(_ from: TimeInterval, _ to: TimeInterval, with other: UInt64 = 0, key: Bool = false) -> HotkeyMonitor.Read? {
            let down = m.process(.flagsChanged, code: 56, flags: shift | other, at: from); #expect(down.read == nil && !down.swallow && down.actions.isEmpty)
            if key { _ = m.process(.keyDown, code: 0, flags: shift, at: from + 0.05); _ = m.process(.keyUp, code: 0, flags: shift, at: from + 0.1) }
            let up = m.process(.flagsChanged, code: 56, flags: other, at: to); #expect(!up.swallow && up.actions.isEmpty); return up.read
        }
        #expect(tap(1, 1.1) == nil, "not translated"); m.setReading(translates: true)
        #expect(tap(2, 2.1) == .translate && tap(3, 3.2) == .translate)
        // With the row open, Tab and the arrow keys belong to it. Before and after, they belong to the app.
        var keys = HotkeyMachine(); keys.isReading = true
        #expect(!keys.key(48, down: true).swallow); keys.isChoosing = true
        for (code, action) in [(48, .nextLanguage), (124, .nextLanguage), (123, .previousLanguage)] as [(UInt16, HotkeyMachine.Action)] { let result = keys.key(code, down: true); #expect(result.actions == [action] && result.swallow && keys.key(code, down: false).swallow) }
        #expect(!keys.key(48, down: true, isShortcut: true).swallow && !keys.key(0, down: true).swallow, "Command + Tab changes the app"); keys.isReading = false; #expect(!keys.key(48, down: true).swallow)
        #expect(tap(4, 4.2, key: true) == nil, "a capital letter"); #expect(tap(5, 6) == nil, "held for another reason"); #expect(tap(7, 7.1, with: CGEventFlags.maskCommand.rawValue) == nil, "a shortcut")
        m.setReading(active: false); #expect(tap(8, 8.1) == nil)
    }
    @Test func tapsWhileHolding() {
        let m = monitor()
        #expect(m.process(.flagsChanged, code: 63, flags: fn, at: 1).actions == [.begin])
        for t in [1.5, 2, 2.5] {
            let down = m.process(.flagsChanged, code: 56, flags: fn | shift, at: t); #expect(down.actions == [.toggleTranslation] && !down.swallow)
            #expect(m.process(.flagsChanged, code: 56, flags: fn, at: t + 0.1).actions.isEmpty)
        }
        #expect(m.process(.flagsChanged, code: 63, flags: 0, at: 3).actions == [.finish])
    }
    @Test func bothKeysTogether() {
        let m = monitor(); #expect(m.process(.flagsChanged, code: 60, flags: shift, at: 1).actions.isEmpty)
        #expect(m.process(.flagsChanged, code: 63, flags: fn | shift, at: 1.1).actions == [.begin, .toggleTranslation])
    }
    @Test func nothingWhenOff() {
        let m = monitor(false); _ = m.process(.flagsChanged, code: 63, flags: fn, at: 1)
        #expect(m.process(.flagsChanged, code: 56, flags: fn | shift, at: 1.5).actions.isEmpty)
        #expect(monitor().process(.flagsChanged, code: 56, flags: shift, at: 1).actions.isEmpty, "not without a dictation")
    }
    @Test func typingCapitalsHandsFree() {
        let m = monitor(); m.click()
        _ = m.process(.flagsChanged, code: 56, flags: shift, at: 1); _ = m.process(.keyDown, code: 4, flags: shift, at: 1.1); _ = m.process(.keyUp, code: 4, flags: shift, at: 1.2)
        #expect(m.process(.flagsChanged, code: 56, flags: 0, at: 1.3).actions.isEmpty)
        #expect(m.process(.flagsChanged, code: 56, flags: shift, at: 2).actions.isEmpty); #expect(m.process(.flagsChanged, code: 56, flags: 0, at: 2.1).actions == [.toggleTranslation])
    }
    @Test func shortcutsStillCancel() {
        let m = monitor(); _ = m.process(.flagsChanged, code: 63, flags: fn, at: 1); _ = m.process(.flagsChanged, code: 56, flags: fn | shift, at: 1.1)
        let arrow = m.process(.keyDown, code: 123, flags: fn | shift, at: 1.2); #expect(arrow.actions == [.cancel] && !arrow.swallow)
    }
    @MainActor @Test func arrowsWhileTheRowIsOpen() {
        for handsFree in [false, true] {
            let m = monitor(); if handsFree { m.click() } else { _ = m.process(.flagsChanged, code: 63, flags: fn, at: 1) }
            m.setChoosing(true)
            let codes: [(Int64, HotkeyMachine.Action)] = handsFree ? [(123, .previousLanguage), (124, .nextLanguage)] : [(115, .previousLanguage), (119, .nextLanguage)]
            // macOS may give the keys to SayPill directly. Then this listener must neither act nor end the dictation.
            let direct = m.process(.keyDown, code: codes[0].0, flags: fn, at: 2).actions.isEmpty
            for (code, action) in codes { #expect(m.process(.keyDown, code: code, flags: fn, at: 2.1).actions == (direct ? [] : [action])) }
            m.setChoosing(false)
            #expect(m.process(.keyDown, code: codes[0].0, flags: fn, at: 3).actions == (handsFree ? [] : [.cancel]), "a normal shortcut again")
        }
        var machine = HotkeyMachine(); machine.isChoosing = true; #expect(machine.key(123, down: true).actions.isEmpty, "not without a dictation")
        _ = machine.click(); let left = machine.key(123, down: true); #expect(left.actions == [.previousLanguage] && left.swallow); #expect(machine.key(123, down: false).swallow)
        #expect(machine.key(4, down: true).actions.isEmpty)
    }
    @MainActor @Test func tabToo() {
        var hands = HotkeyMachine(); _ = hands.click(); #expect(hands.key(48, down: true).actions.isEmpty && !hands.key(48, down: true).swallow, "a normal Tab without the row")
        hands.isChoosing = true
        for _ in 0..<3 { let tab = hands.key(48, down: true); #expect(tab.actions == [.nextLanguage] && tab.swallow); #expect(hands.key(48, down: false).swallow) }
        let apps = hands.key(48, down: true, isShortcut: true); #expect(apps.actions.isEmpty && !apps.swallow, "Command + Tab changes the app")
        #expect(hands.shift(down: true).isEmpty && hands.shift(down: false) == [.toggleTranslation], "and Shift still only switches it on and off")
        for (trigger, code, flag) in [(TriggerKey.fn, Int64(63), fn), (.rightOption, 61, TriggerKey.rightOption.flagBit | CGEventFlags.maskAlternate.rawValue)] {
            let m = HotkeyMonitor(trigger: trigger); m.setTranslating(allowed: true)
            _ = m.process(.flagsChanged, code: code, flags: flag, at: 1); m.setChoosing(true); defer { m.setChoosing(false) }
            let direct = m.process(.keyDown, code: 124, flags: flag, at: 2).actions.isEmpty  // see above
            #expect(m.process(.keyDown, code: 48, flags: flag, at: 2.1).actions == (direct ? [] : [.nextLanguage]))
        }
    }
    @Test func nextToReadScreen() {
        let m = monitor(); m.setReading(allowed: true); let control = CGEventFlags.maskControl.rawValue
        _ = m.process(.flagsChanged, code: 59, flags: control, at: 1); _ = m.process(.flagsChanged, code: 63, flags: control | fn, at: 1.05)
        #expect(m.process(.flagsChanged, code: 63, flags: control, at: 1.2).read == .toggle)
        _ = m.process(.flagsChanged, code: 59, flags: 0, at: 1.3)
        #expect(m.process(.flagsChanged, code: 63, flags: fn, at: 3).actions == [.begin]); #expect(m.process(.flagsChanged, code: 56, flags: fn | shift, at: 3.5).actions == [.toggleTranslation])
    }
}

@Suite struct ChatLanguageTests {
    static let size = CGSize(width: 1000, height: 700), columns: [ClosedRange<CGFloat>] = [0...300, 300...1000]
    static let menu = ["Search", "Direct Messages", "Family group", "Work group", "Add a friend", "Settings", "Unread messages"]
    static func line(_ text: String, _ x: CGFloat, _ y: CGFloat) -> ScreenLine { ScreenLine(text: text, box: CGRect(x: x, y: y, width: CGFloat(text.count) * 8, height: 16)) }
    static func chat(_ messages: [String], bottom: CGFloat = 560) -> [ScreenLine] {
        menu.enumerated().map { line($1, 20, 80 + CGFloat($0) * 40) } + messages.reversed().enumerated().map { line($1, 330, bottom - CGFloat($0) * 40) } + [line("Send a message", 330, 660)]
    }
    static func find(_ lines: [ScreenLine], caret: CGPoint? = nil) -> String? { ChatLanguage.find(in: lines, columns: columns, size: size, caret: caret) }

    @Test(arguments: [("de", ["Hallo! Wann bist du da?", "Wir warten am Eingang."]), ("es", ["¿A qué hora llegas mañana?", "Yo llevo la comida"]), ("ja", ["明日は何時に来ますか？", "駅で待っています"]), ("ko", ["내일 몇 시에 와요?"]), ("en", ["When will you get here?", "We are waiting outside"])])
    func messagesCountNotMenus(_ language: String, _ messages: [String]) {
        #expect(Self.find(Self.chat(messages)) == language)
        #expect(Self.find(Self.chat(messages), caret: CGPoint(x: 400, y: 668)) == language)
    }
    @Test func notWhenUnsure() {
        #expect(Self.find(Self.chat([])) == nil)
        #expect(Self.find(Self.chat(["Ok", "12:45", "👍"])) == nil)
        #expect(Self.find([Self.line("Select a chat to start messaging", 522, 342)]) == nil, "no chat is open")
        #expect(Self.find(Self.chat(["Kas sa tuled täna õhtul meile külla?", "Ma ei tea veel, võib-olla"])) != "fi", "Apple takes Estonian for Finnish")
    }
    @Test func namesAndTimesDontCount() {
        for (language, messages) in [("ja", ["もう着きましたか？", "はい"]), ("ko", ["잘 도착했어요?"]), ("de", ["Bist du schon da?"])] {
            let all = messages.flatMap { ["Alexander Today at 9:41 PM", $0] }
            #expect(Self.find(Self.chat(all)) == language)
        }
        #expect(Self.find(Self.chat(["Alexander Today at 9:41 PM", "Ok"])) == nil)
        #expect(Self.find(Self.chat(["Bist du schon da? 21:40", "Ja, gerade eben. 21:41", "Wollen wir essen gehen? 21:42"])) == "de", "times next to the messages")
        #expect(Self.find(Self.chat(["¿Ya llegaste a casa 21:40", "Sí, hace un rato 21:41"])) == "es")
    }
    @Test func theNewestMessagesDecide() {
        let old = (0..<14).map { "This is an old message number \($0) from last year" }, new = (0..<12).map { "Das hier ist eine neue Nachricht von heute, Nummer \($0)" }
        let lines = (old + new).enumerated().map { Self.line($1, 330, 70 + CGFloat($0) * 20) }
        #expect(ChatLanguage.find(in: lines, columns: Self.columns, size: Self.size) == "de")
    }
    @Test func oneMessageInAnotherLanguage() {
        let german = ["Kommst du heute Abend noch vorbei?", "Ja, aber erst nach der Arbeit.", "Dann bringe ich etwas zu essen mit.", "Sehr gut, ich freue mich schon.", "Hast du den Schlüssel dabei?"]
        let english = ["Okay, I can talk just like this already and that is great too."]
        #expect(Self.find(Self.chat(german + english)) == "de", "the newest one is English")
        #expect(Self.find(Self.chat(german + english + english)) == "de")
        #expect(Self.find(Self.chat(german + english + ["Verstehst du mich jetzt?"])) == "de")
        #expect(Self.find(Self.chat(["Okay, das passt mir sehr gut."] + ["Are you coming tonight?", "Yes, right after work.", "Then I will bring some food.", "Great, looking forward to it."])) == "en")
    }
    @Test func anEmailAboveTheOldMessage() {
        let lines = [Self.line("Hallo Tom, kannst du mir bitte die Unterlagen schicken?", 330, 300), Self.line("Vielen Dank und viele Grüße aus Berlin", 330, 330)]
        #expect(Self.find(lines, caret: CGPoint(x: 400, y: 120)) == "de")
    }
    @Test func columnsFromThePicture() {
        for dark in [false, true] {
            let context = CGContext(data: nil, width: 2000, height: 1400, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            context.setFillColor(CGColor(gray: dark ? 0.16 : 0.94, alpha: 1)); context.fill(CGRect(x: 0, y: 0, width: 600, height: 1400))
            context.setFillColor(CGColor(gray: dark ? 0.2 : 1, alpha: 1)); context.fill(CGRect(x: 600, y: 0, width: 1400, height: 1400))
            let found = ChatLanguage.columns(of: context.makeImage()!, size: Self.size)
            #expect(found.count == 2 && abs(found[1].lowerBound - 300) < 5, "\(found)")
        }
        #expect(ChatLanguage.columns(of: CGContext(data: nil, width: 10, height: 10, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.makeImage()!, size: CGSize(width: 5, height: 5)).count == 1)
    }
    @Test func whereToLook() {
        for id in ["com.hnc.Discord", "ru.keepcoder.Telegram", "net.whatsapp.WhatsApp", "com.apple.MobileSMS", "com.google.Chrome", "com.readdle.SparkDesktop.appstore", "com.anthropic.claudefordesktop", "com.openai.chat"] { #expect(ChatLanguage.isChat(bundleID: id), "\(id)") }
        for id in ["com.apple.Terminal", "com.apple.dt.Xcode", "com.apple.Notes", "com.apple.iWork.Pages"] { #expect(!ChatLanguage.isChat(bundleID: id), "\(id)") }
    }
    @Test func spokenLanguage() {
        #expect(ChatLanguage.spoken("Ich bin gleich da", chosen: .auto, own: ["en-US", "de-DE"]) == "de")
        #expect(ChatLanguage.spoken("On my way", chosen: .auto, own: ["en-US", "de-DE"]) == "en")
        #expect(ChatLanguage.spoken("Ok", chosen: .fr) == "fr")
        // SayPill in German on a Mac with only German: English is still English.
        for text in ["Hey, how's it going?", "Can you understand me now?", "See you tomorrow at eight in the park.", "On my way.", "See you tomorrow.", "Warm hands."] { #expect(ChatLanguage.spoken(text, chosen: .auto, own: ["de"]) == "en", "\(text)") }
        for text in ["Ja, bis gleich.", "Hallo.", "Alles klar."] { #expect(ChatLanguage.spoken(text, chosen: .auto, own: ["de"]) == "de", "\(text)") }
        #expect(!Translation.ownLanguages.isEmpty)
    }
    private struct Upper: Translator {
        func targets() async -> Set<String> { ["de"] }
        func state(from: String, to: String) async -> LanguageState { .ready }
        func translate(_ text: String, from: String, to: String) async throws -> String { text.uppercased() + " " }
    }
    @Test func paragraphsStay() async throws {
        #expect(try await ChatLanguage.translate("Hi, how are you doing today?\n\nI will see you tomorrow at the station. Take care.\n\n😀", from: "en", to: "de", with: Upper()) == "HI, HOW ARE YOU DOING TODAY?\n\nI WILL SEE YOU TOMORROW AT THE STATION. TAKE CARE.\n\n😀")
    }
    /// Someone who speaks English and wants English gets exactly the words they said.
    @Test func neverTouchesTheRightLanguage() async throws {
        let said = ["en": ["Okay.", "Hi.", "Listen.", "Yes, sure.", "See you soon!", "Can you send me the file?", "I tested it. It works. Great.", "Warm hands.", "So far, so good. Let me know when you get there, okay?"],
                    "de": ["Ja.", "Okay, danke.", "Alles klar.", "Bis gleich!", "Kannst du mir die Datei schicken?", "Das Meeting ist um acht. Super.", "Ich habe das Update im Browser getestet."],
                    "es": ["Hola.", "Vale, gracias.", "¿Me puedes mandar el archivo?"], "fr": ["Oui.", "D’accord, merci.", "Tu peux m’envoyer le fichier ?"], "ja": ["はい。", "ありがとう。", "8時に行きます。"]]
        for (language, texts) in said { for text in texts { for own in [["de"], ["en-US"], ["en-US", "de-DE"], ["es-ES"]] {
            let touched = ChatLanguage.pieces(text, into: language, own: own).contains { $0.isForeign }; #expect(!touched, "\(language): \(text)")
            #expect(try await ChatLanguage.translate(text, from: "en", to: language, with: Upper(), own: own) == text)
        } } }
        for (text, to) in [("Can you send me the file?", "de"), ("I will be there at eight.", "es"), ("Ich bin um acht da.", "en"), ("Kannst du mir die Datei schicken?", "en"), ("On my way.", "ja")] { let foreign = ChatLanguage.pieces(text, into: to, own: ["en", "de"]).contains { $0.isForeign }; #expect(foreign, "\(text) into \(to)") }
    }
    /// Many people have only one language on their Mac and speak others too.
    @Test(arguments: [["en-US"], ["de-DE"], ["ja-JP"], ["fr-FR"], ["en-US", "de-DE"]]) func translatesWhateverLanguagesTheMacHas(own: [String]) {
        let said = ["de": ["Ich bin um acht da.", "In Spanisch heißt das anders, glaube ich.", "Ich komme morgen etwas später, weil mein Zug ausfällt."], "en": ["I will be there at eight.", "The market opens at eight and closes in the afternoon."],
                    "fr": ["Le marché ouvre à huit heures et ferme en fin d’après-midi."], "es": ["El mercado abre a las ocho y cierra por la tarde."], "nl": ["De markt gaat om acht uur open en sluit in de middag."], "pl": ["Targ otwiera się o ósmej i zamyka po południu."], "ja": ["市場は八時に開き、午後に閉まります。"]]
        for (language, texts) in said { for text in texts { for target in said.keys {
            #expect(ChatLanguage.pieces(text, into: target, own: own).contains { $0.isForeign } == (target != language), "\(text) into \(target)")
        } } }
    }
    @Test func onlyTheForeignSentences() async throws {
        let text = "Ich komme heute etwas später nach Hause. Please don’t wait for me with the food. Der Zug hat leider wieder Verspätung. Ja."
        #expect(try await ChatLanguage.translate(text, from: "de", to: "en", with: Upper(), own: ["de", "en"]) == "ICH KOMME HEUTE ETWAS SPÄTER NACH HAUSE. Please don’t wait for me with the food. DER ZUG HAT LEIDER WIEDER VERSPÄTUNG. JA.")
        for text in ["", "  ", "a", " Hello there, how are you?  Fine. ", "今日は暑いですね。明日も暑いです。"] { let whole = ChatLanguage.pieces(text, into: "de", own: ["en"]).map(\.text).joined(); #expect(whole == text) }
    }
    @Test func theMissingLanguage() {
        #expect(LanguagePair(from: "en", to: "ja").unknown(["en-US", "de-DE"]) == "ja"); #expect(LanguagePair(from: "ja", to: "en").unknown(["en-US"]) == "ja"); #expect(LanguagePair(from: "en", to: "de").unknown(["en", "de"]) == "de")
    }
}

@MainActor @Suite struct LanguagePillTests {
    /// Shift only switches back and forth, so nothing but time closes the row. Often the mouse rests exactly where it opens.
    @Test func theRowGoesByItself() async throws {
        let name = "saypill-row-goes-\(UUID())", store = UserDefaults(suiteName: name)!, folder = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        defer { store.removePersistentDomain(forName: name); try? FileManager.default.removeItem(at: folder) }
        let c = DictationController(settings: Settings(store: store, folder: folder))
        #expect(c.rowSeconds == 5); c.rowSeconds = 0.4
        var mouse = CGPoint(x: 100, y: 40); c.mouse = { mouse }
        c.output = Output(recent: ["es"], usual: ["de", "ja"], available: ["es", "de", "ja"])
        func closes(_ comment: Comment) async throws { for _ in 0..<200 where c.output.isOpen { try await Task.sleep(for: .milliseconds(50)) }; #expect(!c.output.isOpen, comment) }
        c.toggleLanguages(); #expect(c.output.isOpen); try await closes("nobody touches it")
        c.toggleLanguages(); c.isOverRow = true; try await closes("the mouse only rests there")
        c.toggleLanguages()
        for _ in 0..<30 { mouse.x += 1; try await Task.sleep(for: .milliseconds(40)) }
        #expect(c.output.isOpen, "someone is choosing"); try await closes("and then no longer")
    }
    @Test func theRowNeedsRoom() {
        let hold = DictationController.Phase.recording(handsFree: false)
        var o = Output(recent: ["es"], usual: ["de", "ja"], available: ["es", "de", "ja"])
        let off = BarView.size(for: hold), hint = BarView.size(for: hold, output: o)
        #expect(BarView.pillSize(for: hold) == CGSize(width: 130, height: 44) && off.height == 44 + EmojiRow.height && BarView.pillSize(for: hold, output: o).width > 130 && hint.height == off.height)
        o.toggle(); let row = BarView.size(for: hold, output: o)
        #expect(row.height == off.height + LanguageRow.height + 4 && row.width > BarView.pillSize(for: hold, output: o).width)
        #expect(BarView.size(for: .working, output: o).height == 44)
    }
    @Test func onFromTheStartButLooksOnlyAfterAYes() {
        let name = "saypill-translation-test", store = UserDefaults(suiteName: name)!; defer { store.removePersistentDomain(forName: name) }
        let folder = FileManager.default.temporaryDirectory
        let fresh = Settings(store: store, folder: folder); #expect(fresh.translatesDictation && !fresh.recognizesChat)
        store.set(true, forKey: "translatesDictation"); #expect(Settings(store: store, folder: folder).recognizesChat, "someone who tried 1.0.10")
        store.set(false, forKey: "translatesDictation"); let off = Settings(store: store, folder: folder); #expect(!off.translatesDictation && !off.recognizesChat)
    }
    @Test func theSameTextAfterAutomaticQuotes() {
        #expect(Spacing.isSame("It’s “fine” – really", "It's \"fine\" - really") && Spacing.isSame("a\u{a0}b", "a b"))
        #expect(!Spacing.isSame("See you", "See you!") && !Spacing.isSame("", "a"))
    }
    @MainActor @Test func filmsDrawEveryMoment() async throws {
        for clip in Clip.allCases {
            #expect(clip.length < 10 && clip.telling < clip.length)
            for t in stride(from: 0, to: clip.length, by: 1.1) {
                try await Task.sleep(for: .milliseconds(60))  // drawing keeps the main thread busy, and other tests measure times there
                let picture = ImageRenderer(content: FilmScene(clip: clip, t: t)).cgImage
                #expect(picture?.width == Int(FilmScene.size.width) && picture?.height == Int(FilmScene.size.height))
            }
        }
        #expect(ImageRenderer(content: WelcomeScene(t: 2)).cgImage?.width == Int(WelcomeScene.size.width))
        #expect(Clip.reading(translates: false) == [.read], "no translation on older Macs")
        #expect(FilmScene.keyName("Tap `⇧ Shift`") == "⇧ Shift" && FilmScene.keyName("Then press `⇥ Tab`, `←` or `→`") == "⇥ Tab")
    }
    /// The films must show what the keys really do.
    @MainActor @Test func filmsTellTheTruth() {
        let other = FilmScene.other, third = FilmScene.third, known: Set<String> = [other, third, "en"]
        func same(_ clip: Clip, _ t: Double, _ o: Output, _ comment: Comment) {
            let film = FilmScene(clip: clip, t: t); #expect(film.chosen == o.chosen && film.languages == o.choices && film.rowOpen == o.isOpen, comment)
        }
        var o = Output(recent: [other], usual: [third], available: known, home: "en")
        same(.pick, 0.5, o, "a new chat: off"); o.toggle(); same(.pick, 1.5, o, "Shift"); o.move(1); same(.pick, 2.8, o, "Tab"); o.move(-1); same(.pick, 3.8, o, "left"); o.move(1); same(.pick, 5, o, "right")
        o = Output(recent: [third], usual: [], available: known, home: "en"); o.find(other)
        same(.shift, 1, o, "a chat in another language: on"); o.toggle(); same(.shift, 2.5, o, "Shift: off"); o.toggle(); same(.shift, 4.5, o, "again: on")
        o = Output(recent: [third], usual: [], available: known, home: "en"); o.find(other); #expect(FilmScene(clip: .translate, t: 2).chosen == o.chosen, "without any key")
    }
    @Test func oldHistoryStillLoads() throws {
        let old = try JSONDecoder().decode([HistoryEntry].self, from: Data(#"[{"id":"6B1E3C58-3F0B-4F0A-8B0C-2D1D0F1A2B3C","date":1,"text":"Hi"}]"#.utf8))
        #expect(old[0].text == "Hi" && old[0].original == nil)
    }
}
