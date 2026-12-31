import Foundation
import Testing
@testable import SayPillKit

/// Amounts, dates and email addresses. The left sides are mostly what the speech models really wrote. The Mac app and the mobile app have the same tests.
@Suite struct SpokenAmountTests {
    static func us(_ s: String, _ own: [String] = []) -> String { Amounts.apply(to: s, group: ",", decimal: ".", keep: own) }
    static func de(_ s: String) -> String { Amounts.apply(to: s, group: ".", decimal: ",") }

    @Test(arguments: [
        ("She has 200,000 followers.", "She has 200K followers."), ("It costs around $200,000.", "It costs around $200K."), ("The budget is 50,000.", "The budget is 50K."), ("About 10,000 people came to the concert.", "About 10K people came to the concert."),
        ("It grew from 200,000 to 300,000.", "It grew from 200K to 300K."), ("They got 100k likes.", "They got 100K likes."), ("We need 750,000 by the end of June.", "We need 750K by the end of June."), ("We have 200 thousand users.", "We have 200K users."),
        ("It was 2,300,000.", "It was 2.3 million."), ("They paid $1,000,000 for it.", "They paid $1 million for it."), ("The population is 8,000,000,000.", "The population is 8 billion."), ("Somewhere between 900,000 and 1,250,000.", "Somewhere between 900K and 1.25 million."),
        ("We raised three and a half million last year.", "We raised 3.5 million last year."), ("It was a million and a half.", "It was 1.5 million."), ("We sold two and a half thousand tickets.", "We sold 2,500 tickets."), ("Between two and 3 million people live there.", "Between 2 and 3 million people live there."),
    ]) func shortensRoundNumbers(_ heard: String, _ right: String) { #expect(Self.us(heard) == right) }

    @Test(arguments: [
        "Exactly 200,345 people voted.", "It is exactly 200,000 dollars.", "It grew from 200,000 to 215,350.", "The invoice is €12,350.", "We sold 1,500 tickets.", "I paid $3,000 for it.", "It is 10,000 km away.", "That was 20,000 years ago.", "One in 10,000 people has it.", "The order number is 200,000.",
        "That is half a million views.", "We have 3 million users now.", "A million thanks to everyone.", "It costs 200,000.50 dollars.", "I live in 10115 Berlin.", "It was 2,356,000 last year.", "Between you and me, 3 million is a lot.", "In 2026 we moved.", "It is 100,000% true.", "The salary is $120,000 to $135,500.", "My account number is 200,000.", "",
        // A number by itself mostly goes into a form.
        "$250,000.", "200,000", "1,000,000",
    ]) func leavesTheRest(_ text: String) { #expect(Self.us(text) == text) }

    @Test(arguments: [
        ("Es waren 2.300.000.", "Es waren 2,3 Millionen."), ("Es waren zwei Millionen 300.000 Leute da.", "Es waren 2,3 Millionen Leute da."), ("Es waren zwei Millionen 312.450 Leute da.", "Es waren 2.312.450 Leute da."), ("Das Haus hat 1.000.000 Euro gekostet.", "Das Haus hat 1 Million Euro gekostet."), ("Wir haben dreieinhalb Millionen eingesammelt.", "Wir haben 3,5 Millionen eingesammelt."), ("Das sind anderthalb Milliarden Euro.", "Das sind 1,5 Milliarden Euro."), ("Es waren zweieinhalbtausend Leute da.", "Es waren 2.500 Leute da."),
        // Nobody writes "200K Euro" in German.
        ("Das kostet ungefähr 200.000 Euro.", "Das kostet ungefähr 200.000 Euro."), ("Genau 2.000.000 Leute haben gewählt.", "Genau 2.000.000 Leute haben gewählt."), ("Eine Million Dank an alle.", "Eine Million Dank an alle."), ("Das ist eine halbe Million Aufrufe.", "Das ist eine halbe Million Aufrufe."),
    ]) func german(_ heard: String, _ right: String) { #expect(Self.de(heard) == right) }

    /// English with German numbers, and other languages.
    @Test func followsTheRegion() {
        #expect(Self.de("We have 200.000 users and made $2.300.000 last year.") == "We have 200K users and made $2,3 million last year.")
        for text in ["Ça coûte environ 200.000 euros par an.", "Cuesta unos 200.000 euros al año.", "Het kost ongeveer 200.000 euro per jaar."] { #expect(Self.de(text) == text) }
        #expect(Self.us("Club 200,000 has 300,000 members.", ["Club 200,000"]) == "Club 200,000 has 300K members.")
    }
    @Test func theTranslatorGetsFullNumbers() {
        #expect(FullNumbers.write("It costs €250K, and 200K people watched the 4K video before the 10K run.", from: "en") == "It costs €250,000, and 200,000 people watched the 4K video before the 10K run.")
        #expect(FullNumbers.write("Das sind 200K.", from: "de") == "Das sind 200K.")
    }
}

@Suite struct SpokenDateTests {
    static let us = Locale(identifier: "en_US"), de = Locale(identifier: "en_US@rg=dezzzz"), uk = Locale(identifier: "en_GB")

    @Test(arguments: [
        ("The deadline is March twenty first 2027.", "The deadline is March 21, 2027.", "The deadline is 21 March 2027."), ("I was born on 5 May 1984.", "I was born on May 5, 1984.", "I was born on 5 May 1984."), ("It happened on December 24, 2026.", "It happened on December 24, 2026.", "It happened on 24 December 2026."),
        ("Let's meet on January 3.", "Let's meet on January 3.", "Let's meet on 3 January."), ("Let's meet on January 3rd.", "Let's meet on January 3.", "Let's meet on 3 January."), ("Let's meet on January third.", "Let's meet on January 3.", "Let's meet on 3 January."), ("Let's do March 1st at 3:30 p.m.", "Let's do March 1 at 3:30 p.m.", "Let's do 1 March at 3:30 p.m."),
        ("Only April 1 and April 2 are free.", "Only April 1 and April 2 are free.", "Only 1 April and 2 April are free."), ("On March the 5th of 2026 we met.", "On March 5, 2026 we met.", "On 5 March 2026 we met."), ("Let's meet on January the third.", "Let's meet on January 3.", "Let's meet on 3 January."), ("We are away from March 3 to 5.", "We are away from March 3 to 5.", "We are away from March 3 to 5."), ("On December 24 we are closed.", "On December 24 we are closed.", "On 24 December we are closed."),
    ]) func followsTheRegion(_ heard: String, _ american: String, _ european: String) {
        #expect(SpokenDates.apply(to: heard, locale: Self.us) == american)
        #expect(SpokenDates.apply(to: heard, locale: Self.de) == european); #expect(SpokenDates.apply(to: heard, locale: Self.uk) == european)
    }
    /// Said with "the", it reads the same everywhere.
    @Test(arguments: [
        ("Let's meet on the third of January.", "Let's meet on the 3rd of January."), ("From the third to the fifth of June.", "From the 3rd to the 5th of June."), ("The first of April is a joke day.", "The 1st of April is a joke day."), ("See you on Monday the twelfth.", "See you on Monday the 12th."), ("The meeting is on the twenty second.", "The meeting is on the 22nd."),
        ("The rent is due on the fifth.", "The rent is due on the 5th."), ("It is his twenty first birthday.", "It is his 21st birthday."), ("Use the date 12 slash 24 slash 2026.", "Use the date 12/24/2026."), ("My birthday is on 0312, 1990.", "My birthday is on 03/12/1990."), ("The thirty-first of December works.", "The 31st of December works."),
    ]) func writesTheDay(_ heard: String, _ right: String) { for region in [Self.us, Self.de] { #expect(SpokenDates.apply(to: heard, locale: region) == right) } }
    @Test(arguments: [
        "He finished second in the race.", "This is the third time I ask.", "They may second that.", "We march first and talk later.", "In May 25 users signed up.", "In March 20 people came.", "In May 2025 we moved.", "First of all, thank you.", "The second March release is out.", "She lives on the third floor.", "Back in the 1990s.", "The winner is the first.", "From the first moment I knew.", "I may be 3rd in line.", "January 3-5 is fine.",
        "It works with version 5.1 now.", "One third of them left.", "Give me a second.", "",
    ]) func leavesTheRest(_ text: String) { for region in [Self.us, Self.de] { #expect(SpokenDates.apply(to: text, locale: region) == text) } }

    @Test(arguments: [
        ("Treffen wir uns am dritten Januar.", "Treffen wir uns am 3. Januar."), ("Treffen wir uns am dritten ersten.", "Treffen wir uns am 3.1."), ("Die Frist ist der einundzwanzigste März 2027.", "Die Frist ist der 21. März 2027."), ("Mein Geburtstag ist der dritte zwölfte 1990.", "Mein Geburtstag ist der 3.12.1990."), ("Am siebten zehnten passt es mir.", "Am 7.10. passt es mir."),
        ("Bis Montag, den zwölften.", "Bis Montag, den 12."), ("Das Treffen ist am zweiundzwanzigsten.", "Das Treffen ist am 22."), ("Vom dritten bis zum fünften Juni.", "Vom 3. bis zum 5. Juni."), ("Das ist sein einundzwanzigster Geburtstag.", "Das ist sein 21. Geburtstag."), ("Am 1. März um 15.30 Uhr.", "Am 1. März um 15:30 Uhr."), ("Der erste April ist ein Scherztag.", "Der 1. April ist ein Scherztag."),
        ("Er kommt am fünften.", "Er kommt am 5."), ("Am Montag, dem dritten Januar, um 9.30 Uhr.", "Am Montag, dem 3. Januar, um 9:30 Uhr."), ("Der zweite Weltkrieg endete 1945.", "Der zweite Weltkrieg endete 1945."), ("Bitte achten Sie auf die Zeit.", "Bitte achten Sie auf die Zeit."), ("Er wurde Zweiter im Rennen.", "Er wurde Zweiter im Rennen."), ("Das ist das dritte Mal, dass ich frage.", "Das ist das dritte Mal, dass ich frage."), ("Am ersten Tag war alles gut.", "Am ersten Tag war alles gut."), ("Es war der erste zweite Platz für uns.", "Es war der erste zweite Platz für uns."), ("Wir sehen uns am 24.12.2026 um 10:30 Uhr.", "Wir sehen uns am 24.12.2026 um 10:30 Uhr."),
    ]) func german(_ heard: String, _ right: String) { for region in [Self.us, Self.de] { #expect(SpokenDates.apply(to: heard, locale: region) == right) } }
    @Test func otherLanguagesStay() { for text in ["On se voit le 3 janvier 2027.", "Nos vemos el 3 de enero de 2027.", "Ci vediamo il 3 gennaio 2027.", "Widzimy się 3 stycznia 2027 roku."] { #expect(SpokenDates.apply(to: text, locale: Self.us) == text) } }
}

@Suite struct SpokenEmailTests {
    @Test(arguments: [
        ("Daniel at heavyexample.io", "daniel@heavyexample.io"), ("Daniel at heavy example.io", "daniel@heavyexample.io"), ("My email is Daniel at heavyexample.io.", "My email is daniel@heavyexample.io."), ("Daniel at heavyexample.io is my email.", "daniel@heavyexample.io is my email."), ("Please write to anna.miller at gmail.com.", "Please write to anna.miller@gmail.com."),
        ("You can reach me at john underscore smith at outlook dot com.", "You can reach me at john_smith@outlook.com."), ("You can reach me at Daniel at heavyexample.io.", "You can reach me at daniel@heavyexample.io."), ("Send it to info at company-name.co.uk.", "Send it to info@company-name.co.uk."), ("My email address is tom84 at yahoo.com.", "My email address is tom84@yahoo.com."),
        ("Send the invoice to billing at apple.com and the contract to Peter.", "Send the invoice to billing@apple.com and the contract to Peter."), ("Contact support at saypill.com.", "Contact support@saypill.com."), ("Write to Anna at example.org and Tom at example.org.", "Write to anna@example.org and tom@example.org."), ("My email is Daniel@Example.com.", "My email is daniel@example.com."),
        ("Meine E-Mail-Adresse ist Daniel at heavyexample.io.", "Meine E-Mail-Adresse ist daniel@heavyexample.io."), ("Schreib bitte an anna.müller at gmail.com.", "Schreib bitte an anna.mueller@gmail.com."), ("Meine Mail ist max unterstrich-mustermann at gmx.de.", "Meine Mail ist max_mustermann@gmx.de."), ("Schick es bitte an info ät firma-name punkt de.", "Schick es bitte an info@firma-name.de."),
        ("Mon adresse est marie.dupont arobase gmail.com.", "Mon adresse est marie.dupont@gmail.com."), ("Mi correo es maria.lópez@gmail.com.", "Mi correo es maria.lopez@gmail.com."), ("Daniel Fischer at example.org", "danielfischer@example.org"), ("My email is John Smith at gmail.com.", "My email is johnsmith@gmail.com."), ("Email Sarah at example.org please.", "Email sarah@example.org please."), ("It's hello at saypill.com.", "It's hello@saypill.com."), ("Daniel at heavyexample.io and Anna at heavyexample.io.", "daniel@heavyexample.io and anna@heavyexample.io."),
        ("Monika at heavyexample.io", "monika@heavyexample.io"), ("office at heavy example.io", "office@heavyexample.io"), ("Give it to Peter at apple.com.", "Give it to peter@apple.com."), ("Daniel @ heavyexample.io", "daniel@heavyexample.io"), ("La mia email è marco.rossi-gmail.com", "La mia email è marco.rossi@gmail.com"),
    ]) func writesAddresses(_ heard: String, _ right: String) { #expect(SpokenEmail.apply(to: heard) == right) }

    @Test(arguments: [
        "He works at Apple.com.", "Have a look at SayPill.com.", "Look at saypill.com.", "Sign up at example.org today.", "We met at booking.com last year.", "You can reach me at saypill.com.", "Get SayPill at saypill.com.", "It is available at apple.com.", "I met Sarah at stripe.com.", "Send me the file at saypill.com.", "I got an email while working at apple.com.",
        "Sarah at monday.com is my contact.", "Peter at stripe.com said yes.", "The team at stripe.com is great.", "Shop at apple.com", "More at example.org", "Please contact our support team at apple.com.", "Send an email to the team at stripe.com.", "We looked at node.js at work.", "Schau mal auf saypill.com.", "Er arbeitet bei booking.com.", "We met at 2.15 at home.", "I was at home.Then I left.", "See www.gmail.com for the email.", "Meet me at the station.", "",
    ]) func leavesTheRest(_ text: String) { #expect(SpokenEmail.apply(to: text) == text) }

    /// An address in its own sentence, and names of companies in several words.
    @Test(arguments: [
        ("I said this. Daniel at heavyexample dot io.", "I said this. daniel@heavyexample.io."), ("I said this.  Daniel at heavyexample.io. But it didn't work.", "I said this.  daniel@heavyexample.io. But it didn't work."), ("I said this: Daniel at heavyexample.io.", "I said this: daniel@heavyexample.io."), ("I said this, Daniel at heavyexample.io.", "I said this, daniel@heavyexample.io."),
        ("Daniel at Heavy Everything dot io.", "daniel@heavyeverything.io."), ("Daniel at heavy everything.io", "daniel@heavyeverything.io"), ("Here it is. Zdenka at heavy everything.io.", "Here it is. zdenka@heavyeverything.io."), ("daniel at heavyexample dot io", "daniel@heavyexample.io"), ("You can use Daniel at heavyexample.io.", "You can use daniel@heavyexample.io."), ("Please use Zdenka at heavyexample.io for the invoice.", "Please use zdenka@heavyexample.io for the invoice."),
        ("Daniel at example dot org and Anna at example dot org.", "daniel@example.org and anna@example.org."), ("Two addresses: daniel at example dot org, and anna at example dot org.", "Two addresses: daniel@example.org, and anna@example.org."), ("Ich habe das gesagt. Daniel ät Heavy Everything punkt io.", "Ich habe das gesagt. daniel@heavyeverything.io."),
    ]) func addressesInTheirOwnSentence(_ heard: String, _ right: String) { #expect(SpokenEmail.apply(to: heard) == right) }
    @Test(arguments: [
        "I like it. Look at saypill.com.", "I like it. SayPill at saypill dot com.", "Lunch at booking.com. Then home.", "Big sale. Shoes at zalando.de. Buy now.", "We had a look. Everything at amazon.com. Nothing here.", "Thanks. Brunch at nobu.com. Dinner at nobu.com. Docs at example.org.", "Careers at stripe.com. Pricing at stripe.com. Booking at stripe.com.",
        "Use Claude at anthropic.com.", "Try Photoshop at adobe.com.", "I use Sarah at stripe.com as my contact.", "Shop at everything.com today.", "Meet me at home and visit example.com.", "He works at apple dot com.", "I was at work.It was late. Then I left.", "Peter at apple.com said yes. I met Peter at apple.com.",
    ]) func sentencesNextToOthersStay(_ text: String) { #expect(SpokenEmail.apply(to: text) == text) }

    /// What the models wrote in other languages: the word for the sign sticks to the name or to the provider.
    @Test(arguments: [
        ("Můj e-mail je mariazavináč.gmail.com", "Můj e-mail je maria@gmail.com"), ("Pošlete to na infozavináčexample.com", "Pošlete to na info@example.com"), ("Moja adresa je Tomas zavináčoutlook.com.", "Moja adresa je tomas@outlook.com."),
        ("Az email címem Anna.bergkukat gmail.com", "Az email címem anna.berg@gmail.com"), ("Írjon ide, Júlia kukacjahu.com", "Írjon ide, julia@yahoo.com"), ("Mój adres to tomasmałpaoutlook.com", "Mój adres to tomas@outlook.com"),
        ("Mijn e-mail is mariaapenstaartje@gmail.com", "Mijn e-mail is maria@gmail.com"), ("Mijn adres is thomas@penstaartjeoutlook.com.", "Mijn adres is thomas@outlook.com."), ("Mon adresse est anna.bergarobase gmail.com", "Mon adresse est anna.berg@gmail.com"),
        ("La mia email è mariachiocciola gmail.com", "La mia email è maria@gmail.com"), ("Min e-post är anna.bergsnabela gmail.com.", "Min e-post är anna.berg@gmail.com."), ("Min e-mail er Mariasnabel at email.com", "Min e-mail er maria@gmail.com"),
        ("Pišite na lauraafna.hotmail.com", "Pišite na laura@hotmail.com"), ("Moj naslov je Tomas Afna Outlook Pikacom.", "Moj naslov je tomas@outlook.com."), ("Môj e-mail je Anna bodkaberg zavináč gmail bodkacom.", "Môj e-mail je anna.berg@gmail.com."),
        ("Scrieți la infoarondexample.com.", "Scrieți la info@example.com."), ("Rašykite adresu Julia eta yaho.com", "Rašykite adresu julia@yahoo.com"), ("Moj e-mail je maria atgmail.com", "Moj e-mail je maria@gmail.com"), ("Kirjoita osoitteeseen julia.jahu.com.", "Kirjoita osoitteeseen julia@yahoo.com."),
        ("Lähetä se osoitteeseen info at example.com.", "Lähetä se osoitteeseen info@example.com."), ("Το email μου είναι mariapapaki gmail.com", "Το email μου είναι maria@gmail.com"), ("Địa chỉ của tôi là thomas a còng outlook com", "Địa chỉ của tôi là thomas@outlook.com"),
        // The name stays in its own letters: nobody knows how it is spelled in the address.
        ("Моя почта Мария собака джемейл.ком.", "Моя почта мария@gmail.com."), ("Напишите на Юлия собакаяху точка ком.", "Напишите на юлия@yahoo.com."), ("제 이메일은 마리아골뱅이지메일닷컴이에요.", "제 이메일은 마리아@gmail.com이에요."), ("인포골뱅이example.com으로 연락 주세요.", "info@example.com으로 연락 주세요."),
        ("メールアドレスはアナ.ペルアットマークgmail.comです。", "メールアドレスはアナ.ペル@gmail.comです。"),
    ]) func otherLanguages(_ heard: String, _ right: String) { #expect(SpokenEmail.apply(to: heard) == right) }
    @Test(arguments: [
        "Una arroba de patatas cuesta poco en example.com.", "Наша собака example.com не читает.", "Купил корм для собаки на example.com.", "Собака лает на example.com.", "Ta małpa jest znana z example.com.", "Egy kukac van az almában, írja az example.com.",
        "La chiocciola è lenta. Leggi example.com.", "Kúpil som zavináč na example.com.", "Πήγα με το παπάκι στο example.com.", "어제 골뱅이 example.com에서 주문했어요.", "Il a parlé à Paul et gmail.com est tombé en panne.", "Marie et outlook.com, c'est une longue histoire.", "Моя почта на gmail.com не работает.",
        // Not certain: "ana" or "an", "Thomas" or "Thoma", "Martin" or "tiền", and a company nobody can spell.
        "Mi correo es anarroba gmail.com.", "Min adresse er Thomasnabela outlook.com", "Ma tiền a còng gmail com", "Отправьте на Мартин собакаэкземпл точка ком.", "Stuur het naar martijnapenstaartjexample.org",
    ]) func animalsStay(_ text: String) { #expect(SpokenEmail.apply(to: text) == text) }
    @Test func staysQuick() {
        let text = String(repeating: "Наша собака любит гулять, a una arroba de trigo pesa once kilos. メールはアットマークで。 Mój kot i małpa z example.com. ", count: 2_200), start = Date()
        #expect(SpokenEmail.apply(to: text) == text); #expect(Date().timeIntervalSince(start) < 10)
    }

    @Test func yourOwnAddressStays() { #expect(SpokenEmail.apply(to: "Write to Daniel.V@Example.com.", keep: ["Daniel.V@Example.com"]) == "Write to Daniel.V@Example.com.") }

    /// As people say them, and not only as a dictionary spells them.
    @Test(arguments: [
        ("Hundred two.", "102."), ("If I say hundred two or hundred and four.", "If I say 102 or 104."), ("a hundred and two", "102"), ("We have a hundred thousand users.", "We have 100K users."), ("hundred twenty thousand people came to the show", "120K people came to the show"),
        ("There are a hundred and twenty thousand of them.", "There are 120K of them."), ("It costs two hundred and fifty thousand dollars.", "It costs 250K dollars."), ("She has one hundred K followers now.", "She has 100K followers now."), ("We got hundred twenty K views.", "We got 120K views."),
        ("They want one point five million by next year.", "They want 1.5 million by next year."), ("It was a thousand five hundred last week.", "It was 1500 last week."), ("I need a hundred dollars.", "I need 100 dollars."), ("I am a hundred percent sure.", "I am 100% sure."),
        ("Version two point zero point seven is out.", "Version 2.0.7 is out."), ("Ich brauche noch hundert Euro.", "Ich brauche noch 100 Euro."),
    ]) func numbersAsPeopleSayThem(_ heard: String, _ right: String) { #expect(Numbers.written(heard, locale: Locale(identifier: "en_US")) == right) }

    @Test(arguments: [
        "I told you a hundred times.", "a couple hundred two", "A thousand thanks to all of you.", "It took a hundred years or two.", "one or two hundred people", "Thanks a million!", "Tausend Dank für alles!", "Das hat ein paar hundert Euro gekostet.", "The hundred and first visitor gets a cake.", "The lamp is at 300 K, in kelvin.",
    ]) func wordsThatStay(_ text: String) { #expect(Numbers.written(text, locale: Locale(identifier: "en_US")) == text) }

    @Test func twoNumbersStayTwo() {
        #expect(Numbers.written("Between two hundred and three thousand people came.", locale: Locale(identifier: "en_US")) == "Between 200 and 3000 people came.")
        #expect(Numbers.written("two hundred and three hundred", locale: Locale(identifier: "en_US")) == "200 and 300")
    }

    /// Short in a message, in full in a form.
    @Test func numberByItself() {
        func write(_ text: String, _ alone: Bool, _ region: String = "en_US", _ spoken: [String] = ["en", "de"]) -> String { Numbers.written(text, locale: Locale(identifier: region), alone: alone, spoken: spoken) }
        for (heard, right) in [("120,000", "120K"), ("One hundred twenty thousand.", "120K."), ("A hundred thousand", "100K"), ("$250,000.", "$250K."), ("a hundred million", "100 million")] { #expect(write(heard, true) == right) }
        #expect(write("one hundred twenty thousand", true, "en_DE") == "120K")
        #expect(write("120,000", false) == "120,000" && write("A hundred thousand", false) == "100,000")
        // German, exact, or English isn't spoken here.
        for text in ["120.000", "215,350", "1,000", "a million"] { #expect(write(text, true) == text) }
        #expect(write("hundertzwanzigtausend", true, "en_DE") == "120.000" && write("120,000", true, "ja_JP", ["ja"]) == "120,000")
        #expect(Place.isTable("com.microsoft.Excel", windowTitle: nil) && Place.isTable("com.apple.Safari", windowTitle: "Budget - Google Sheets") && !Place.isTable("com.tinyspeck.slackmacgap", windowTitle: "general"))
    }
}
