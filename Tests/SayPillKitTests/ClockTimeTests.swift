import Foundation
import Testing
@testable import SayPillKit

/// The same tests in the Mac app and the mobile app, as is the rule.
@Suite struct ClockTimeTests {
    static let us = Locale(identifier: "en_US")
    static func write(_ s: String, _ region: Locale = us, _ own: [String] = []) -> String { ClockTimes.apply(to: s, locale: region, keep: own) }

    @Test(arguments: [
        "See you at 6.15.": "See you at 6:15.", "At 6.15.": "At 6:15.", "at 6.15": "at 6:15", "Let's meet at 6.15 tomorrow.": "Let's meet at 6:15 tomorrow.", "Open until 9.30.": "Open until 9:30.", "I'm here till 18.45, then I leave.": "I'm here till 18:45, then I leave.",
        "It starts at 6.15 pm.": "It starts at 6:15 pm.", "6.15 p.m.": "6:15 p.m.", "6.15pm works for me.": "6:15pm works for me.", "Wake me at 5.05 a.m. please.": "Wake me at 5:05 a.m. please.", "It is 7.40 in the morning.": "It is 7:40 in the morning.",
        "Does at about 6.15 work?": "Does at about 6:15 work?", "At 7.45 on gate 9.": "At 7:45 on gate 9.", "Can you call me at 14.05?": "Can you call me at 14:05?", "The train at 0.10 is the last one.": "The train at 0:10 is the last one.", "At 23.59 it ends.": "At 23:59 it ends.",
        "I'll be back home by 6.30.": "I'll be back home by 6:30.", "Dinner is ready around 7.15.": "Dinner is ready around 7:15.", "I take the 6.15 train.": "I take the 6:15 train.", "My 9.30 meeting is cancelled.": "My 9:30 meeting is cancelled.",
        "We open from 9.15 to 17.30 on Monday.": "We open from 9:15 to 17:30 on Monday.", "At 6.15 or 6.45?": "At 6:15 or 6:45?", "From 6.15 to 7.30 pm.": "From 6:15 to 7:30 pm.", "It's 6.15-7.30 pm.": "It's 6:15-7:30 pm.",
        "The ticket costs 6.50. See you at 6.50.": "The ticket costs 6.50. See you at 6:50.", "The iOS meeting is at 9.30.": "The iOS meeting is at 9:30.", "SayPill 0.2.1 came out on 24.12.2026 at 10.30.": "SayPill 0.2.1 came out on 24.12.2026 at 10:30.",
    ]) func writesTimesWithAColon(_ heard: String, _ right: String) { #expect(Self.write(heard) == right) }

    /// Sometimes the model leaves only a space.
    @Test(arguments: [
        "My train gets in at 6 15. See you later.": "My train gets in at 6:15. See you later.", "At 6 15.": "At 6:15.", "Let's meet at 10 30 tomorrow.": "Let's meet at 10:30 tomorrow.", "It starts at 6 15 p.m. today.": "It starts at 6:15 p.m. today.", "6 15 pm works for me.": "6:15 pm works for me.", "Open until 18 45.": "Open until 18:45.",
        "We open from 9 15 to 17 30 on Monday.": "We open from 9:15 to 17:30 on Monday.", "At 6.15 or 6 45?": "At 6:15 or 6:45?", "I'll be back home by 6 30.": "I'll be back home by 6:30.", "I take the 6 15 train.": "I take the 6:15 train.",
    ]) func writesTimesWithASpace(_ heard: String, _ right: String) { #expect(Self.write(heard) == right) }

    @Test(arguments: [
        "At 10 20 people came.", "We start at 5 15 minute talks.", "At 6 15 percent.", "At 6 15 euros.", "They sell it at 6 15.", "I bought 6 15 times.", "Pages 6 15 and 20.", "At 6 15 20.", "Call me at 0176 12 34 56.", "Call me at 555 12 30.", "Call me at 12 30 55 10.", "My number is 6 15.", "At 6 5.", "At 6 75.", "At 24 15.", "At 6 155.", "At 6  15.",
        "We open the new school by 20 25.", "It is 6 15 meters long.", "At $6 15.", "Version 6 15 is out.", "It grew by 2 15 today.", "Seats 6 15.",
    ]) func leavesOtherNumbersWithASpace(_ text: String) { #expect(Self.write(text) == text) }

    @Test(arguments: [
        // Decimal numbers and measures.
        "It is 6.15 meters long.", "The board is cut at 2.15 meters.", "It weighs 3.45.", "Pi is about 3.14.", "It grew by 2.15 percent.", "It grew by 2.15 today.", "The average is at 3.20.", "Interest stays at 4.25.", "Set the threshold at 0.50.", "At 1.25 times the size.", "At 6.5.", "At 6.155.", "At 6.75.", "At 24.15.", "At 3.10 percent.", "At 5.25%.",
        // Prices.
        "It costs 6.15.", "They sell it at 6.15.", "At $6.15.", "At €6.15.", "At 6.15 €.", "At 6.15 euros.", "At 6.15 dollars.", "At 3.50 each.", "At 3.50 a piece.", "At 2.15 per kilo.", "The price starts at 4.50.", "The shares closed at 6.15 today.", "The euro is at 1.15.", "Prices start from 2.15.", "From 2.15 to 3.40.",
        // Versions, dates, chapters and addresses.
        "Version 2.15 is out.", "We are on version 2.15 today.", "It ran until version 2.15.", "Android is at 17.10.", "We support macOS 10.15.", "It works since 10.15.", "It is due by 3.10.", "On 24.12.2026.", "Until 1.10.2027.", "See chapter 6.15.", "John 3.16.", "Install version 2.15 at 6.15.", "The server is at 192.168.10.20.", "At 10.20.30.", "Look at saypill.com/6.15.",
        // Already right, or no number at all.
        "See you at 6:15.", "See you at six.", "",
    ]) func leavesOtherNumbers(_ text: String) { #expect(Self.write(text) == text) }

    /// Denmark, Finland and Indonesia write times with a dot, in English too.
    @Test func followsTheRegion() {
        for id in ["en_US", "en_GB", "en_DE", "de_DE", "en_US@rg=dezzzz", "fr_FR", "zh_Hant_TW", "ar_EG"] { #expect(Self.write("See you at 6.15.", Locale(identifier: id)) == "See you at 6:15.", "\(id)") }
        for id in ["en_DK", "da_DK", "fi_FI", "id_ID", "en_US@rg=dkzzzz"] { #expect(Self.write("See you at 6.15.", Locale(identifier: id)) == "See you at 6.15.", "\(id)") }
    }
    @Test(arguments: ["Wir treffen uns um 6.15 Uhr.", "Der Laden ist bis 9.30 offen.", "Vi ses klockan 9.30.", "Butiken är öppen till 9.30.", "Jeg tror at 6.15 er for tidligt.", "Ci vediamo alle 6.15.", "Nos vemos a las 6.15."])
    func leavesOtherLanguages(_ text: String) { #expect(Self.write(text) == text) }

    @Test func keepsYourOwnWords() { #expect(Self.write("Meet me at 6.15 at 6.15.", Self.us, ["6.15"]) == "Meet me at 6.15 at 6.15."); #expect(Self.write("We play at 6.15 Club at 7.15.", Self.us, ["6.15 Club"]) == "We play at 6.15 Club at 7:15.") }

    /// Five hours of talking, all in one text and even without a full stop. Only its own computing time counts, not the waiting for other tests.
    @Test func staysQuick() {
        let text = String(repeating: "and then we met at 6.15 because the other one was 2.15 meters long ", count: 3_000), began = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
        #expect(Self.write(text).components(separatedBy: "6:15").count == 3_001)
        let seconds = Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - began) / 1e9; #expect(seconds < 10, "\(seconds) s")
    }
}
