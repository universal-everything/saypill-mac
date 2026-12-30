import Testing
@testable import SayPillKit

/// Both translators make half past four out of "halb vier". They get numbers right.
@Suite struct SpokenTimesTests {
    @Test(arguments: [
        ("de", "Der Termin ist um halb vier.", "Der Termin ist um 3:30 Uhr."), ("de", "Halb 8 Uhr abends", "7:30 Uhr abends"), ("de", "kurz nach halb eins", "kurz nach 12:30 Uhr"),
        ("de", "um fünf vor halb neun oder fünf nach halb neun", "um 8:25 Uhr oder 8:35 Uhr"), ("de", "um Viertel nach drei, um Viertel vor eins", "um 3:15 Uhr, um 12:45 Uhr"),
        ("de", "um viertel vier und um dreiviertel vier", "um 3:15 Uhr und um 3:45 Uhr"), ("de", "Ein Viertel vier Freunde", "Ein Viertel vier Freunde"), ("de", "halb voll, halb zwölfjährig, halb 3,5", "halb voll, halb zwölfjährig, halb 3,5"),
        ("de", "Um 15:30 Uhr", "Um 15:30 Uhr"), ("de", "eineinhalb vier", "eineinhalb vier"), ("de", "halb 16 Uhr", "15:30 Uhr"),
        ("nl", "om half vier", "om 3:30 uur"), ("nl", "anderhalf uur", "anderhalf uur"), ("sv", "klockan halv fyra", "klockan 3:30"), ("da", "klokken halv fire", "klokken 3:30"), ("nb", "klokken halv fire", "klokken 3:30"),
        ("fi", "Nähdään puoli neljältä.", "Nähdään 3:30."), ("fi", "puoli tuntia", "puoli tuntia"), ("hu", "Fél négykor találkozunk.", "3:30 találkozunk."), ("cs", "v půl čtvrté", "v 3:30"), ("cs", "půl hodiny", "půl hodiny"), ("sk", "o pol štvrtej", "o 3:30"),
        ("pl", "o wpół do czwartej", "o 3:30"), ("ru", "в половине четвёртого, в полвосьмого, пол-одиннадцатого", "в 3:30, в 7:30, 10:30"), ("uk", "о пів на четверту", "о 3:30"), ("hr", "u pola četiri", "u 3:30"), ("sl", "ob pol štirih", "ob 3:30"),
        ("et", "kell pool neli", "kell 3:30"), ("lt", "pusę keturių", "3:30"), ("lv", "Tiksimies pusčetros.", "Tiksimies 3:30."),
        ("en", "at half past three, at a quarter to one", "at 3:30, at 12:45"), ("en", "half three", "half three"), ("es", "a las tres y media, tres y media toneladas", "a las 3:30, tres y media toneladas"),
        ("fr", "à trois heures et demie, pendant trois heures et demie", "à 3:30, pendant trois heures et demie"), ("it", "alle tre e mezza", "alle 3:30"), ("pt", "às três e meia", "às 3:30"), ("ro", "la ora trei și jumătate", "la ora 3:30"), ("el", "στις τρεις και μισή", "στις 3:30"),
        ("ja", "3時半", "3時半"),
        // Words that only look like a time.
        ("de", "Halb ein Kind, halb ein Mann", "Halb ein Kind, halb ein Mann"),
        ("de", "Das ist halb ein Witz.", "Das ist halb ein Witz."),
        ("de", "Ein Viertel nach drei Monaten", "Ein Viertel nach drei Monaten"),
        ("nl", "Hij is half een robot", "Hij is half een robot"),
        ("sv", "halv ett äpple", "halv ett äpple"),
        ("hu", "Fél egy kutyától.", "Fél egy kutyától."),
        ("hu", "Fél két dologtól.", "Fél két dologtól."),
        ("cs", "půl druhé hodiny", "půl druhé hodiny"),
        ("sk", "pol jednej fľaše", "pol jednej fľaše"),
        ("ru", "половина первого тайма", "половина первого тайма"),
        ("ru", "вторая половина второго года", "вторая половина второго года"),
        ("lt", "pusę vienos dienos", "pusę vienos dienos"),
        ("pl", "kwadrans po pierwszej połowie", "kwadrans po pierwszej połowie"),
        ("en", "I gave a quarter to one person", "I gave a quarter to one person"),
        ("en", "A quarter to three people", "A quarter to three people"),
        ("hu", "A lányom fél egy kicsit.", "A lányom fél egy kicsit."),
        ("en", "Our share grew from a quarter to one third.", "Our share grew from a quarter to one third."),
        ("en", "from a quarter to 10 percent", "from a quarter to 10 percent"),
        ("en", "I gave a quarter to one of the kids.", "I gave a quarter to one of the kids."),
        ("de", "So sah das Viertel vor zehn Jahren aus.", "So sah das Viertel vor zehn Jahren aus."),
        ("de", "ins Viertel nach zwei Jahren", "ins Viertel nach zwei Jahren"),
        ("de", "Er ist halb ein Kind.", "Er ist halb ein Kind."),
        ("fr", "Après deux heures et demie de route", "Après deux heures et demie de route"),
        ("fr", "Après trois heures et quart d’attente", "Après trois heures et quart d’attente"),
        ("nl", "Het was half een grap.", "Het was half een grap."),
        ("ru", "половина второго тайма", "половина второго тайма"),
        ("id", "Rapatnya jam setengah empat dan 35 orang datang.", "Rapatnya jam 3:30 dan 35 orang datang."), ("id", "jam setengah satu", "jam 12:30"), ("id", "jam delapan kurang seperempat", "jam 7:45"), ("id", "satu setengah jam", "satu setengah jam"), ("id", "setengah jam lagi", "setengah jam lagi"),
        ("hi", "बैठक साढ़े तीन बजे है", "बैठक 3:30 बजे है"), ("hi", "पौने आठ बजे", "7:45 बजे"), ("hi", "डेढ़ बजे", "1:30 बजे"), ("hi", "साढ़े तीन घंटे", "साढ़े तीन घंटे"),
        ("hu", "Háromnegyed nyolc.", "7:45."), ("hu", "Negyed nyolc.", "7:15."), ("hu", "Fél nyolc.", "7:30."), ("hu", "Háromnegyed ötkor indul az utolsó busz.", "4:45 indul az utolsó busz."), ("hu", "Negyed hétkor vacsorázunk.", "6:15 vacsorázunk."),
        ("hu", "háromnegyed 8-kor, negyed 8-kor", "7:45-kor, 7:15-kor"), ("hu", "Ma negyed egykor és háromnegyed egykor", "Ma 12:15 és 12:45"), ("hu", "Holnap negyed nyolc jó lesz.", "Holnap 7:15 jó lesz."),
        ("hu", "A negyed három legjobb étterme.", "A negyed három legjobb étterme."), ("hu", "Háromnegyed óra múlva", "Háromnegyed óra múlva"), ("hu", "egy negyed óra", "egy negyed óra"),
        ("de", "Um halb ein Uhr", "Um 12:30 Uhr"), ("nl", "om half een bij mij", "om 12:30 uur bij mij"), ("hu", "Ma fél egy körül", "Ma 12:30 körül"), ("hu", "Holnap fél nyolc jó lesz.", "Holnap 7:30 jó lesz."),
        ("cs", "Sejdeme se v půl osmé u mě", "Sejdeme se v 7:30 u mě"), ("ru", "Встреча в половине восьмого вечера", "Встреча в 7:30 вечера"), ("en", "It's a quarter to three already", "It's 2:45 already"), ("sv", "Vi ses halv ett.", "Vi ses 12:30."),
    ]) func timesBecomeNumbers(_ language: String, _ said: String, _ wanted: String) { #expect(SpokenTimes.digits(said, language: language) == wanted) }
    @Test func chineseWithAScriptStaysAsItIs() { #expect(SpokenTimes.digits("半", language: "zh-Hans") == "半"); #expect(SpokenTimes.digits("um halb vier", language: "de-AT") == "um 3:30 Uhr") }
}
