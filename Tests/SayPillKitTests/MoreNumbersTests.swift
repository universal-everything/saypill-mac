import Foundation
import Testing
@testable import SayPillKit

@Suite struct MoreNumbersTests {
    private let german = Locale(identifier: "de_DE")
    /// As TinyASR wrote them.
    @Test(arguments: [
        ("Dar prieš du tūkstančiai dešimtų metų federacinius rinkimus, apklausus tūkstantį keturis šimtus žmonių paaiškėjo.", "Dar prieš 2010 metų federacinius rinkimus, apklausus 1400 žmonių paaiškėjo."),
        ("Lyginant su du tūkstančiai aštuntais metais, padaugėjo aštuoniais procentais.", "Lyginant su 2008 metais, padaugėjo aštuoniais procentais."),
        ("Po žemės drebėjimą tūkstantis septyni šimtai penkiasdešim penktais metais.", "Po žemės drebėjimą 1755 metais."),
        ("Tūkstantis septyni šimtai šešiasdešim septintais metais buvo pristatyti pirmieji bėgiai.", "1767 metais buvo pristatyti pirmieji bėgiai."),
        ("Per septyniasdešimt metimų, pataikydamas vienuolika po keturis ir du po šešis.", "Per 70 metimų, pataikydamas 11 po keturis ir du po šešis."),
        ("Apie keturiasdešim iš kitų kalinių.", "Apie 40 iš kitų kalinių."), ("Du tūkstančiai dvidešimt šeši.", "2026."), ("Dvidešimt penki tūkstančiai žmonių", "25.000 žmonių"),
        ("Šimtai žmonių ir tūkstančiai paukščių.", "Šimtai žmonių ir tūkstančiai paukščių."), ("Dešimtas kartas, dešimtis kartų.", "Dešimtas kartas, dešimtis kartų."), ("Turiu du šunis ir tris kates.", "Turiu du šunis ir tris kates."),
    ]) func lithuanian(_ said: String, _ written: String) { #expect(MoreNumbers.apply(to: said, locale: german) == written) }
    @Test(arguments: [
        ("Av ett tusen firehundre personer som stemte før det føderale valget i 2010, økte antallet med åtte prosent.", "Av 1400 personer som stemte før det føderale valget i 2010, økte antallet med åtte prosent."),
        ("Det var trettiseks av hundre seksten konkurrenter som ikke fullførte rennet.", "Det var 36 av 116 konkurrenter som ikke fullførte rennet."),
        ("Noen rapporter bekrefter at opptil tretti ble skadet, og at åtte er døde.", "Noen rapporter bekrefter at opptil 30 ble skadet, og at åtte er døde."),
        ("Marie Therese på elleve år og broren hennes på fire år kom hjem.", "Marie Therese på 11 år og broren hennes på fire år kom hjem."),
        ("Han ble født i nitten åttifire og flyttet hit i to tusen og tjueseks.", "Han ble født i 1984 og flyttet hit i 2026."), ("Hun er femogtyve år gammel og bor ikke her lenger.", "Hun er 25 år gammel og bor ikke her lenger."),
        ("Tusen takk for hjelpen, jeg setter stor pris på det!", "Tusen takk for hjelpen, jeg setter stor pris på det!"), ("Jeg tenkte at vi kunne ta en eller to kaffe i morgen.", "Jeg tenkte at vi kunne ta en eller to kaffe i morgen."),
        ("Vi har ti og tjue kroner, men ikke nok til bussen.", "Vi har 10 og 20 kroner, men ikke nok til bussen."),
    ]) func norwegian(_ said: String, _ written: String) { #expect(MoreNumbers.apply(to: said, locale: german) == written) }
    @Test(arguments: [
        ("هفتاد امتیاز را تنها با 41 پرتاب کسب کرد.", "70 امتیاز را تنها با 41 پرتاب کسب کرد."), ("هفتاد امتیاز را تنها با ۴۱ پرتاب کسب کرد.", "۷۰ امتیاز را تنها با ۴۱ پرتاب کسب کرد."),
        ("او در سال دو هزار و بیست و شش به ایران رفت.", "او در سال 2026 به ایران رفت."), ("نه، من این کار را نمی‌کنم و دو برادر دارم.", "نه، من این کار را نمی‌کنم و دو برادر دارم."), ("آنها در یک ده کوچک زندگی می‌کنند.", "آنها در یک ده کوچک زندگی می‌کنند."),
    ]) func persian(_ said: String, _ written: String) { #expect(MoreNumbers.apply(to: said, locale: german) == written) }
    @Test(arguments: ["Hun er elleve år gammel og bor i København, hvor hun også går i skole.", "Zwei Hunde und dreißig Katzen.", "Thirty-six people came to the meeting.", "Hon är elva år.", "", "Dreihundert"]) func otherLanguagesStay(_ text: String) { #expect(MoreNumbers.apply(to: text, locale: german, spoken: ["da", "de", "en", "sv"]) == text && Numbers.written(text, locale: german) == Numbers.written(text, locale: german, spoken: ["lt", "fa"])) }
    @Test func theUsersOwnWordsStay() { #expect(MoreNumbers.apply(to: "Vakar žiūrėjau Dvidešimt penki.", keep: ["Dvidešimt penki"], locale: german) == "Vakar žiūrėjau Dvidešimt penki.") }
}
