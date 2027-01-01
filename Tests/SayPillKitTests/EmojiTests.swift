import AppKit
import Foundation
import InputLink
import Testing
@testable import SayPillKit

/// Where emojis go that were clicked while someone talked.
@Suite struct EmojiPlaceTests {
    private func words(_ t: String) -> [String] { EmojiPlaces.words(t).map(\.text) }
    private func put(_ emoji: String, _ place: Int, _ text: String) -> String { EmojiPlaces.put([(emoji, place)], into: text) }

    @Test func putsThemBetweenTheWords() {
        let text = "Thank you so much. See you at 6:15, OK? Bye!"
        #expect(put("❤️", 2, text) == "Thank you ❤️ so much. See you at 6:15, OK? Bye!")
        for n in [3, 4, 5] { #expect(put("❤️", n, text) == "Thank you so much ❤️ See you at 6:15, OK? Bye!", "near the end of a sentence, the end is meant") }
        #expect(put("🎉", 0, text) == "🎉 " + text)
        #expect(put("🎉", 99, text) == text + " 🎉" && put("🎉", 99, "See you soon.") == "See you soon 🎉" && put("🎉", 9, "See you at 5 p.m.") == "See you at 5 p.m. 🎉")
        #expect(put("🎉", 1, "") == "🎉" && put("🎉", 1, "OK") == "OK 🎉")
        #expect(EmojiPlaces.put([("🎉", 2), ("❤️", 2), ("🔥", 99)], into: "Thank you so very much") == "Thank you 🎉❤️ so very much 🔥")
        #expect(put("🎉", 2, "Hi Anna,\n\nthanks for the draft") == "Hi Anna 🎉,\n\nthanks for the draft" || put("🎉", 2, "Hi Anna,\n\nthanks for the draft") == "Hi Anna, 🎉\n\nthanks for the draft")
        #expect(put("🎉", 99, "今日は晴れです。") == "今日は晴れです🎉" && put("🎉", 99, "すごい！") == "すごい！🎉")
        // Arabic has its own question mark and comma.
        #expect(put("🎉", 2, "كيف حالك؟ أراك غدًا.") == "كيف حالك؟ 🎉 أراك غدًا." && put("🎉", 1, "كيف حالك؟ أراك غدًا.") == "كيف حالك؟ 🎉 أراك غدًا.")
        #expect(put("🎉", 99, "أراك غدًا.") == "أراك غدًا 🎉" && put("🎉", 1, "شكرًا، أراك غدًا في المحطة.") == "شكرًا 🎉، أراك غدًا في المحطة.")
        #expect(put("🎉", 4, "He said “thank you very much” and left the room") == "He said “thank you 🎉 very much” and left the room")
    }
    @Test func findsThePlaceInWhatWasHeard() {
        let all = words("I love this idea, but we should talk about the price first.")
        func count(_ before: String, _ after: String?) -> Int { EmojiPlaces.count(before: words(before), after: after.map(words), of: all) }
        #expect(count("I love this idea.", "but we should talk about the price first.") == 4)
        #expect(count("", all.joined(separator: " ")) == 0 && count(all.joined(separator: " "), "") == all.count)
        // A model finishes a sentence that was cut off, and hears another word at the cut.
        #expect([8, 9].contains(count("I love this idea, but we should talk about it.", "about the price first.")))
        #expect(count("I love this idea, but we should talk about it. Thank you.", "the price first.") == 9)
        #expect(count("I love this eye", "dea, but we should talk about the price first.") == 4 || count("I love this eye", "dea, but we should talk about the price first.") == 3)
        #expect(count("I love this idea", nil) == 4)
        // Too short to recognize, or heard as something else.
        #expect(EmojiPlaces.count(before: [], after: Array(all.dropFirst(2)), of: all, share: 0.2) == 2 && EmojiPlaces.count(before: [], after: all, of: all, share: 0) == 0)
        #expect((6...10).contains(EmojiPlaces.count(before: ["ich", "habe"], after: ["preis"], of: all, share: 0.66)))
        let sound = (0..<48_000).map { Float((8_000..<16_000).contains($0) || $0 >= 40_000 ? 0.1 : 0.0003) }
        #expect(EmojiPlaces.share(sound, before: 30_000) == 0.5 && EmojiPlaces.share(sound, before: 0) == 0 && EmojiPlaces.share(sound, before: 48_000) == 1)
    }
    @Test func keepsThePlaceWhenTheTextChanges() {
        func moved(_ place: Int, _ old: String, _ new: String) -> Int { EmojiPlaces.moved(place, from: words(old), to: words(new)) }
        #expect(moved(6, "it costs twenty five euros okay and I will buy it", "It costs 25 euros okay, and I will buy it.") == 5)
        #expect(moved(5, "In Spanish thank you very much for your help", "Thank you very much for your help.") == 3)
        #expect(moved(9, "one two three four five six seven eight nine", "One two") == 2 && moved(0, "a b", "c a b") == 0)
        let long = (0..<45_000).map { "w\($0 % 977)" }, began = Date()
        #expect(EmojiPlaces.moved(30_000, from: long, to: Array(long.dropFirst(2))) == 29_998)
        #expect(Date().timeIntervalSince(began) < 3)
    }
    @Test func aTranslationLosesNone() {
        #expect(EmojiPlaces.keep(["❤️", "🎉"], in: "Gracias ❤️ y hasta luego.") == "Gracias ❤️ y hasta luego 🎉")
        #expect(EmojiPlaces.keep(["❤️"], in: "Gracias ❤️") == "Gracias ❤️" && EmojiPlaces.keep(["❤️", "❤️"], in: "Hola ❤️") == "Hola ❤️ ❤️")
    }
    @Test func cutsInAPause() {
        var sound = (0..<48_000).map { Float(sin(Double($0) / 9)) * 0.2 }
        for i in 22_000..<24_000 { sound[i] = 0.0002 }
        #expect((22_000...24_000).contains(EmojiPlaces.cut(sound, near: 24_500)) && abs(EmojiPlaces.cut(sound, near: 40_000) - 39_200) < 4_000)
        #expect(EmojiPlaces.cut([], near: 100) == 0 && EmojiPlaces.cut(sound, near: 48_000) <= 48_000)
    }
    @Test func emojisStandTogetherButApartFromWords() {
        #expect(!Spacing.needsSpace(after: "❤️", before: "🎉") && Spacing.needsSpace(after: "u", before: "❤️") && Spacing.needsSpace(after: "❤️", beforeRest: "a") && !Spacing.needsSpace(after: "❤️", beforeRest: "."))
        #expect(!Spacing.isEmoji("5") && !Spacing.isEmoji("#") && Spacing.isEmoji("👍🏽") && Spacing.isEmoji("☀️") && Spacing.isEmoji("🇩🇪"))
    }
}

/// The list. The iPhone keyboard has the same tests.
@MainActor @Suite struct EmojiListTests {
    private func store() -> UserDefaults { UserDefaults(suiteName: "test.\(UUID())")! }
    private func words(_ t: String) -> [String] { t.split(whereSeparator: \.isWhitespace).map(String.init) }

    @Test func everyEmojiOnce() {
        let all = [EmojiList.smileys, EmojiList.animals, EmojiList.food, EmojiList.activity, EmojiList.travel, EmojiList.objects, EmojiList.symbols, EmojiList.flags].flatMap(words)
        #expect(all.count == 1914 && Set(all).count == all.count && all.allSatisfy { $0.count == 1 } && Emojis.usual.allSatisfy(all.contains))
        #expect(!Emojis.canDraw("a") && !Emojis.canDraw("🇽🇽") && Emojis.groups.count == 8 && Emojis.groups.map(\.all.count).reduce(0, +) > 1850)
    }
    @Test func skinTonesAreRemembered() {
        #expect(Emojis.choices("👍") == ["👍", "👍🏻", "👍🏼", "👍🏽", "👍🏾", "👍🏿"] && Emojis.choices("😂").isEmpty && Emojis.base("👍🏽") == "👍")
        let s = store(); Emojis(store: s).choose(4, for: "👍🏻"); #expect(Emojis(store: s).inYourTone("👍") == "👍🏾")
    }
    @Test func theLastOnesComeFirst() {
        let s = store(), e = Emojis(store: s)
        e.use("🚀"); e.use("🦄"); e.use("🚀"); #expect(e.shown == Emojis.usual, "nothing moves under the mouse")
        e.settle(); #expect(Array(e.shown.prefix(3)) == ["🚀", "🦄", "😂"] && Emojis(store: s).shown == e.shown)
    }
    @Test func theMostUsedOnesComeNext() {
        let all = Emojis.groups.flatMap(\.all)
        #expect(Emojis.popular.count == 80 && Set(Emojis.popular.map(Emojis.base)).count == 80 && Emojis.popular.allSatisfy(all.contains), "\(Emojis.popular.filter { !all.contains($0) })")
        // Nothing twice, also in another tone.
        let rest = Emojis.popular(without: ["👍🏽", "🦄", "😂"])
        #expect(rest.count == 78 && rest.first == "❤️" && !rest.contains("👍") && Emojis.popular(without: []) == Emojis.popular)
    }
    @Test func everySectionHasItsIcon() {
        #expect(Emojis.groups.map(\.symbol) == ["face.smiling", "pawprint.fill", "fork.knife", "sparkles", "airplane", "lightbulb.fill", "heart.fill", "flag.fill"])
        for name in Emojis.groups.map(\.symbol) + ["clock.fill"] { #expect(NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil, "\(name)") }
    }
    @Test func starsAreWhereTheSparklesAre() {
        let party = Emojis.groups.first { $0.id == "activity" }!
        #expect(party.symbol == "sparkles" && Array(party.all.prefix(5)) == ["✨", "⭐", "🌟", "💫", "🌠"] && party.all.contains("⚽"))
        let all = Emojis.groups.flatMap(\.all); #expect(Set(all).count == all.count)
    }
    /// Addresses and short numbers have other words than what was said. An emoji stays where it was clicked, and never breaks one apart.
    @Test(arguments: [("My email is Daniel at example.com thanks a lot", 4, "My email is daniel@example.com 🎉 thanks a lot"), ("My email is Daniel at example.com thanks a lot", 6, "My email is daniel@example.com 🎉 thanks a lot"),
                      ("My email is Daniel at example.com thanks a lot", 7, "My email is daniel@example.com 🎉 thanks a lot"), ("My email is Daniel at example.com thanks a lot", 8, "My email is daniel@example.com thanks 🎉 a lot"),
                      ("We have 2,300,000 followers now and it grows", 6, "We have 2.3 million followers 🎉 now and it grows"), ("We have 200,000 followers now and it grows", 2, "We have 🎉 200K followers now and it grows"),
                      ("We have 200,000 followers now and it grows", 5, "We have 200K followers 🎉 now and it grows"), ("Meet me at 6:15 or call a well-known friend", 4, "Meet me at 6:15 🎉 or call a well-known friend"),
                      ("Meet me at 6:15 or call a well-known friend of mine", 9, "Meet me at 6:15 or call a well-known 🎉 friend of mine"), ("See you on the third of January at my place", 7, "See you on the 3rd of January 🎉 at my place")])
    func staysNextToAddressesAndNumbers(_ said: String, _ place: Int, _ written: String) {
        let text = SpokenEmail.apply(to: Numbers.written(said, locale: Locale(identifier: "en_US")))
        #expect(EmojiPlaces.put([("🎉", EmojiPlaces.moved(place, from: EmojiPlaces.words(said).map(\.text), to: EmojiPlaces.words(text).map(\.text)))], into: text) == written)
    }
}

/// When the pill slides over the emojis.
@Suite struct EmojiCoverTests {
    private let away = CGPoint.zero, there = CGPoint(x: 50, y: 50)

    @Test func hidesAFewSecondsAfterTheStart() {
        let wait = DictationController.nameSeconds; var cover = EmojiCover(at: 100, mouse: away)
        cover.update(at: 100 + wait - 0.1, mouse: away, isOver: false, isOnWave: false, picksEmojis: false); #expect(!cover.isCovered)
        cover.update(at: 100 + wait, mouse: away, isOver: false, isOnWave: false, picksEmojis: false); #expect(cover.isCovered)
    }
    @Test func hidesTogetherWithTheNameOfTheLanguage() {
        for name in [1.9, 2.4, 3.6, 6] {
            var cover = EmojiCover(at: 0, mouse: away)
            for n in 1..<Int(name * 10) { cover.update(at: Double(n) / 10, mouse: away, isOver: false, isOnWave: false, picksEmojis: false, isNamed: true); #expect(!cover.isCovered) }
            cover.update(at: name, mouse: away, isOver: false, isOnWave: false, picksEmojis: false, isNamed: false); #expect(cover.isCovered, "at the same moment, \(name)")
            cover.update(at: name + 1, mouse: away, isOver: false, isOnWave: false, picksEmojis: false, isNamed: true); #expect(cover.isCovered, "a new name doesn't bring them back")
        }
        // The mouse was there when the name went away.
        var cover = EmojiCover(at: 0, mouse: away); cover.update(at: 1, mouse: there, isOver: true, isOnWave: true, picksEmojis: false, isNamed: true)
        cover.update(at: 3, mouse: there, isOver: true, isOnWave: true, picksEmojis: false); cover.update(at: 3.5, mouse: away, isOver: false, isOnWave: false, picksEmojis: false); #expect(!cover.isCovered)
        cover.update(at: 4.05, mouse: away, isOver: false, isOnWave: false, picksEmojis: false); #expect(!cover.isCovered)
        cover.update(at: 4.11, mouse: away, isOver: false, isOnWave: false, picksEmojis: false); #expect(cover.isCovered)
    }
    @Test func staysWhileTheRowOfLanguagesIsOpen() {
        var cover = EmojiCover(at: 0, mouse: away)
        for n in 1...8 { cover.update(at: Double(n), mouse: away, isOver: false, isOnWave: false, picksEmojis: false, isBusy: true) }
        cover.update(at: 8.1, mouse: away, isOver: false, isOnWave: false, picksEmojis: false); #expect(!cover.isCovered)
        cover.update(at: 8.71, mouse: away, isOver: false, isOnWave: false, picksEmojis: false); #expect(cover.isCovered)
    }
    @Test func comesBackWithTheMouseAndHidesWhenItLeft() {
        var cover = EmojiCover(at: 0, mouse: away); cover.update(at: 8, mouse: away, isOver: false, isOnWave: false, picksEmojis: false)
        cover.update(at: 9, mouse: there, isOver: true, isOnWave: false, picksEmojis: false); cover.update(at: 10, mouse: there, isOver: true, isOnWave: false, picksEmojis: false)
        #expect(cover.isCovered, "X and the check mark don't move away under the mouse")
        cover.update(at: 11, mouse: there, isOver: true, isOnWave: true, picksEmojis: false); #expect(cover.isCovered, "a mouse that only passes")
        cover.update(at: 11.13, mouse: there, isOver: true, isOnWave: true, picksEmojis: false); #expect(!cover.isCovered)
        cover.update(at: 20, mouse: there, isOver: true, isOnWave: false, picksEmojis: false); #expect(!cover.isCovered)
        cover.update(at: 20.5, mouse: away, isOver: false, isOnWave: false, picksEmojis: false); #expect(!cover.isCovered)
        cover.update(at: 21, mouse: away, isOver: false, isOnWave: false, picksEmojis: false); #expect(!cover.isCovered, "the last look at the mouse was long ago, but it only just left")
        cover.update(at: 21.11, mouse: away, isOver: false, isOnWave: false, picksEmojis: false); #expect(cover.isCovered)
    }
    @Test func aMouseThatOnlyLiesThereDoesNotCount() {
        var cover = EmojiCover(at: 0, mouse: there), changes = 0
        for n in 1...300 { let was = cover.isCovered; cover.update(at: Double(n) / 10, mouse: there, isOver: true, isOnWave: true, picksEmojis: false); if was != cover.isCovered { changes += 1 } }
        #expect(cover.isCovered && changes == 1, "it hides once and stays")
    }
    @Test func staysWhileAllEmojisAreOpen() {
        var cover = EmojiCover(at: 0, mouse: away)
        for n in 1...30 { cover.update(at: Double(n), mouse: away, isOver: false, isOnWave: false, picksEmojis: true) }
        #expect(!cover.isCovered)
        cover.update(at: 30.1, mouse: away, isOver: false, isOnWave: false, picksEmojis: false); #expect(!cover.isCovered)
        cover.update(at: 30.71, mouse: away, isOver: false, isOnWave: false, picksEmojis: false); #expect(cover.isCovered)
    }
}
