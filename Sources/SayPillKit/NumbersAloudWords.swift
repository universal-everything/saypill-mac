import Foundation

/// What macOS can't tell about a language: how its numbers are written, small words around numbers, and the endings of days and years.
struct Words: Sendable {
    let group: Character, decimal: Character
    var minus = "minus", plus = "plus"
    /// Between two numbers: "ten to fifteen". Nil where the numbers would need other endings.
    var to: String?
    /// In versions: "two point zero point one".
    var point: String?
    /// For 1, for 2 to 4, for more, and after a decimal.
    let percents: [String]
    /// Before the cents in a price.
    var cents = " "

    func percent(_ n: NumbersAloud.Number) -> String? {
        guard n.isWhole else { return percents.last }
        guard percents.count == 4, let last = n.digits.suffix(2).last?.wholeNumberValue else { return percents.first }
        let two = Int(n.digits.suffix(2)) ?? 0, isTeen = 11...19 ~= two
        return last == 1 && !isTeen ? percents[0] : 2...4 ~= last && !isTeen ? percents[1] : percents[2]
    }

    static let all: [String: Words] = {
        func w(_ group: Character, _ decimal: Character, _ percents: String..., minus: String = "minus", plus: String = "plus", to: String? = nil, point: String? = nil, cents: String = " ") -> Words {
            Words(group: group, decimal: decimal, minus: minus, plus: plus, to: to, point: point, percents: percents, cents: cents)
        }
        return [
            "en": w(",", ".", "percent", to: "to", point: "point"), "de": w(".", ",", "Prozent", to: "bis", point: "Punkt"),
            "es": w(".", ",", "por ciento", minus: "menos", plus: "más", to: "a", point: "punto", cents: " con "), "fr": w(" ", ",", "pour cent", minus: "moins", to: "à", point: "point"),
            "it": w(".", ",", "per cento", minus: "meno", plus: "più", to: "a", point: "punto", cents: " e "), "pt": w(".", ",", "por cento", minus: "menos", plus: "mais", to: "a", point: "ponto", cents: " e "),
            "nl": w(".", ",", "procent", minus: "min", to: "tot", point: "punt"), "pl": w(" ", ",", "procent", "procent", "procent", "procenta", to: "do", point: "kropka"),
            "cs": w(" ", ",", "procento", "procenta", "procent", "procenta", to: "až", point: "tečka"), "sk": w(" ", ",", "percento", "percentá", "percent", "percenta", to: "až", point: "bodka"),
            "sl": w(".", ",", "odstotek", "odstotki", "odstotkov", "odstotka", to: "do", point: "pika"), "hr": w(".", ",", "posto", to: "do", point: "točka"),
            "hu": w(" ", ",", "százalék", minus: "mínusz", plus: "plusz", point: "pont"), "ro": w(".", ",", "la sută", to: "până la", point: "punct"),
            "bg": w(" ", ",", "процент", "процента", "процента", "процента", minus: "минус", plus: "плюс", to: "до", point: "точка"), "ru": w(" ", ",", "процент", "процента", "процентов", "процента", minus: "минус", plus: "плюс", point: "точка"),
            "uk": w(" ", ",", "відсоток", "відсотки", "відсотків", "відсотка", minus: "мінус", plus: "плюс", point: "крапка"), "el": w(".", ",", "τοις εκατό", minus: "μείον", plus: "συν", to: "έως", point: "τελεία", cents: " και "),
            "da": w(".", ",", "procent", to: "til", point: "punkt"), "sv": w(" ", ",", "procent", to: "till", point: "punkt"),
            "fi": w(" ", ",", "prosenttia", minus: "miinus", point: "piste"), "et": w(" ", ",", "protsenti", minus: "miinus", plus: "pluss", to: "kuni", point: "punkt"),
            "lv": w(" ", ",", "procents", "procenti", "procenti", "procenti", minus: "mīnus", plus: "pluss", to: "līdz", point: "punkts"), "lt": w(" ", ",", "procentas", "procentai", "procentų", "procento", plus: "plius", to: "iki", point: "taškas"),
            "ar": w(",", ".", "بالمئة", minus: "سالب", plus: "زائد", to: "إلى", point: "نقطة", cents: " و"), "ko": w(",", ".", "퍼센트", minus: "마이너스", plus: "플러스", to: "에서 ", point: "점"),
            "ja": w(",", ".", "パーセント", minus: "マイナス", plus: "プラス", to: "から", point: "点"), "zh": w(",", ".", "", minus: "负", plus: "加", to: "到", point: "点"),
            "vi": w(".", ",", "phần trăm", minus: "âm", plus: "cộng", to: "đến", point: "chấm"), "tr": w(".", ",", "", minus: "eksi", plus: "artı", point: "nokta"),
            "hi": w(",", ".", "प्रतिशत", minus: "माइनस", plus: "प्लस", to: "से", point: "पॉइंट"), "id": w(".", ",", "persen", to: "sampai", point: "titik"),
        ]
    }()

    // MARK: Currencies and units

    /// How the word for the currency starts, in all languages. The full names also have the country: "US dollars", "złotych polskich".
    static let currencies: [String: [String]] = [
        "USD": ["dol", "dól", "đô", "дол", "δολ", "दॉल", "डॉल", "دول", "달러"], "GBP": ["pound", "pfund", "libr", "livre", "sterl", "pond", "funt", "liber", "libier", "font", "lir", "лир", "фунт", "λίρ", "pund", "punta", "puntaa", "nael", "mārc", "svar", "جنيه", "파운드", "bảng", "पाउंड"],
        "JPY": ["yen", "jen", "yên", "ien", "yeni", "йен", "иен", "єн", "γιεν", "ين", "엔", "येन"], "CNY": ["元"], "PLN": ["złot"], "CZK": ["korun"], "HUF": ["forint"], "RUB": ["рубл"], "UAH": ["грив"], "RON": ["lei", "leu"], "BGN": ["лев", "лв"], "DKK": ["kron"], "SEK": ["kron"], "NOK": ["kron"],
        "TRY": ["lira"], "INR": ["rup", "रुप"], "KRW": ["원", "won"], "VND": ["đồng"], "IDR": ["rup"], "BRL": ["rea"], "ILS": [],
    ]
    static let ownNames = ["zhUSD": "美元", "zhEUR": "欧元", "zhGBP": "英镑", "zhJPY": "日元", "zhCNY": "元", "jaUSD": "ドル", "jaEUR": "ユーロ", "jaGBP": "ポンド", "jaJPY": "円", "trTRY": "lira"]

    func code(of sign: String, _ language: String) -> String? {
        let sign = sign.trimmingCharacters(in: CharacterSet(charactersIn: ". ")).uppercased()
        switch sign {
        case "$", "US$", "USD", "A$", "C$": return "USD"
        case "€", "EUR": return "EUR"
        case "£", "GBP": return "GBP"
        case "¥", "JPY": return language == "zh" && sign == "¥" ? "CNY" : "JPY"
        case "CHF": return "CHF"
        case "RP": return "IDR"
        case "₹": return "INR"
        case "₽", "РУБ": return "RUB"
        case "₴", "ГРН": return "UAH"
        case "₩": return "KRW"
        case "₺": return "TRY"
        case "₫": return "VND"
        case "₪": return "ILS"
        case "R$": return "BRL"
        case "ZŁ", "PLN": return "PLN"
        case "KČ", "CZK": return "CZK"
        case "FT", "HUF": return "HUF"
        case "ЛВ": return "BGN"
        case "KR": return ["da": "DKK", "sv": "SEK", "nb": "NOK"][language]
        default: return nil
        }
    }
    /// "Dos millones de euros": some languages need a small word between a round million and what is counted.
    func link(after amount: String, before name: String) -> String {
        let last = amount.split(separator: " ").last.map { $0.lowercased() } ?? "", isVowel = "aeiouéèh".contains(name.lowercased().first ?? "x")
        if ["million", "millions", "milliard", "milliards"].contains(last), minus == "moins" { return isVowel ? " d’" : " de " }
        if last.hasSuffix("millón") || last.hasSuffix("millones") || last.hasSuffix("milhão") || last.hasSuffix("milhões") || last.hasSuffix("bilhões") || last.hasSuffix("bilhão") { return " de " }
        if last.hasSuffix("milioni") || last.hasSuffix("milione") || last.hasSuffix("miliardi") || last.hasSuffix("miliardo") { return " di " }
        return " "
    }

    static func unit(_ sign: String) -> Dimension? {
        switch sign.replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "\u{A0}", with: "") {
        case "km": UnitLength.kilometers
        case "m": UnitLength.meters
        case "cm": UnitLength.centimeters
        case "mm": UnitLength.millimeters
        case "ft": UnitLength.feet
        case "kg": UnitMass.kilograms
        case "g": UnitMass.grams
        case "mg": UnitMass.milligrams
        case "t": UnitMass.metricTons
        case "lb", "lbs": UnitMass.pounds
        case "oz": UnitMass.ounces
        case "l", "L": UnitVolume.liters
        case "ml", "mL": UnitVolume.milliliters
        case "km/h": UnitSpeed.kilometersPerHour
        case "mph": UnitSpeed.milesPerHour
        case "km²", "km2": UnitArea.squareKilometers
        case "m²", "m2": UnitArea.squareMeters
        case "m³", "m3": UnitVolume.cubicMeters
        case "°C", "℃": UnitTemperature.celsius
        case "°F", "℉": UnitTemperature.fahrenheit
        case "°": UnitAngle.degrees
        case "KB", "kB": UnitInformationStorage.kilobytes
        case "MB": UnitInformationStorage.megabytes
        case "GB": UnitInformationStorage.gigabytes
        case "TB": UnitInformationStorage.terabytes
        case "kWh": UnitEnergy.kilowattHours
        case "kW": UnitPower.kilowatts
        case "MW": UnitPower.megawatts
        case "W": UnitPower.watts
        case "V": UnitElectricPotentialDifference.volts
        case "Hz": UnitFrequency.hertz
        case "kHz": UnitFrequency.kilohertz
        case "MHz": UnitFrequency.megahertz
        case "GHz": UnitFrequency.gigahertz
        case "h": UnitDuration.hours
        case "min": UnitDuration.minutes
        case "s": UnitDuration.seconds
        default: nil
        }
    }

    // MARK: Days and years

    /// The day in a date, as in "třicátého prvního prosince". From 1 to 20, then 30. `whole`: how 21 to 29 and 31 are made of the ten and the rest.
    private struct Days { let list: [String]; var tens: (String, String)?; var link = " " }
    private static func days(_ all: String, _ twenty: String? = nil, _ thirty: String? = nil, link: String = " ") -> Days { Days(list: all.split(separator: " ").map(String.init), tens: twenty.map { ($0, thirty!) }, link: link) }
    private static let days: [String: Days] = [
        "cs": days("prvního druhého třetího čtvrtého pátého šestého sedmého osmého devátého desátého jedenáctého dvanáctého třináctého čtrnáctého patnáctého šestnáctého sedmnáctého osmnáctého devatenáctého dvacátého třicátého", "dvacátého", "třicátého"),
        "sk": days("prvého druhého tretieho štvrtého piateho šiesteho siedmeho ôsmeho deviateho desiateho jedenásteho dvanásteho trinásteho štrnásteho pätnásteho šestnásteho sedemnásteho osemnásteho devätnásteho dvadsiateho tridsiateho", "dvadsiateho", "tridsiateho"),
        "pl": days("pierwszego drugiego trzeciego czwartego piątego szóstego siódmego ósmego dziewiątego dziesiątego jedenastego dwunastego trzynastego czternastego piętnastego szesnastego siedemnastego osiemnastego dziewiętnastego dwudziestego trzydziestego", "dwudziestego", "trzydziestego"),
        "ru": days("первого второго третьего четвёртого пятого шестого седьмого восьмого девятого десятого одиннадцатого двенадцатого тринадцатого четырнадцатого пятнадцатого шестнадцатого семнадцатого восемнадцатого девятнадцатого двадцатого тридцатого", "двадцать", "тридцать"),
        "uk": days("першого другого третього четвертого пʼятого шостого сьомого восьмого девʼятого десятого одинадцятого дванадцятого тринадцятого чотирнадцятого пʼятнадцятого шістнадцятого сімнадцятого вісімнадцятого девʼятнадцятого двадцятого тридцятого", "двадцять", "тридцять"),
        "bg": days("първи втори трети четвърти пети шести седми осми девети десети единайсети дванайсети тринайсети четиринайсети петнайсети шестнайсети седемнайсети осемнайсети деветнайсети двайсети трийсети", "двайсет", "трийсет", link: " и "),
        "hr": days("prvog drugog trećeg četvrtog petog šestog sedmog osmog devetog desetog jedanaestog dvanaestog trinaestog četrnaestog petnaestog šesnaestog sedamnaestog osamnaestog devetnaestog dvadesetog tridesetog", "dvadeset", "trideset"),
        "sv": days("första andra tredje fjärde femte sjätte sjunde åttonde nionde tionde elfte tolfte trettonde fjortonde femtonde sextonde sjuttonde artonde nittonde tjugonde trettionde", "tjugo", "trettio", link: ""),
        "fi": days("ensimmäinen toinen kolmas neljäs viides kuudes seitsemäs kahdeksas yhdeksäs kymmenes yhdestoista kahdestoista kolmastoista neljästoista viidestoista kuudestoista seitsemästoista kahdeksastoista yhdeksästoista kahdeskymmenes kolmaskymmenes", "kahdeskymmenes", "kolmaskymmenes", link: ""),
        "et": days("esimene teine kolmas neljas viies kuues seitsmes kaheksas üheksas kümnes üheteistkümnes kaheteistkümnes kolmeteistkümnes neljateistkümnes viieteistkümnes kuueteistkümnes seitsmeteistkümnes kaheksateistkümnes üheksateistkümnes kahekümnes kolmekümnes", "kahekümne", "kolmekümne"),
        "lv": days("pirmais otrais trešais ceturtais piektais sestais septītais astotais devītais desmitais vienpadsmitais divpadsmitais trīspadsmitais četrpadsmitais piecpadsmitais sešpadsmitais septiņpadsmitais astoņpadsmitais deviņpadsmitais divdesmitais trīsdesmitais", "divdesmit", "trīsdesmit"),
        "lt": days("pirmą antrą trečią ketvirtą penktą šeštą septintą aštuntą devintą dešimtą vienuoliktą dvyliktą tryliktą keturioliktą penkioliktą šešioliktą septynioliktą aštuonioliktą devynioliktą dvidešimtą trisdešimtą", "dvidešimt", "trisdešimt"),
        "da": days("første anden tredje fjerde femte sjette syvende ottende niende tiende ellevte tolvte trettende fjortende femtende sekstende syttende attende nittende tyvende tredivte"),
        "sl": days("prvega drugega tretjega četrtega petega šestega sedmega osmega devetega desetega enajstega dvanajstega trinajstega štirinajstega petnajstega šestnajstega sedemnajstega osemnajstega devetnajstega dvajsetega tridesetega"),
        "hu": days("elseje másodika harmadika negyedike ötödike hatodika hetedike nyolcadika kilencedike tizedike tizenegyedike tizenkettedike tizenharmadika tizennegyedike tizenötödike tizenhatodika tizenhetedike tizennyolcadika tizenkilencedike huszadika harmincadika"),
    ]
    static func day(_ d: Int, _ language: String) -> String? {
        guard 1...31 ~= d, let days = days[language], days.list.count == 21 else { return nil }
        if d <= 20 { return days.list[d - 1] }
        if d == 30 { return days.list[20] }
        let rest = days.list[d % 10 - 1], isTwenty = d < 30
        switch language {
        case "da": return ["en", "to", "tre", "fire", "fem", "seks", "syv", "otte", "ni"][d % 10 - 1] + "og" + (isTwenty ? "tyvende" : "tredivte")
        case "sl": return ["ena", "dva", "tri", "štiri", "pet", "šest", "sedem", "osem", "devet"][d % 10 - 1] + "in" + (isTwenty ? "dvajsetega" : "tridesetega")
        case "hu": return (isTwenty ? "huszon" : "harminc") + (d % 10 == 1 ? "egyedike" : d % 10 == 2 ? "kettedike" : rest)
        default: return (isTwenty ? days.tens!.0 : days.tens!.1) + days.link + rest
        }
    }

    /// Where the year is a "ninety-ninth" with an ending that depends on the word for "year" next to it. Without one, it may not be a year at all.
    private struct Years { let units: [String], tens: [String], thousand: String, forms: [(noun: String, before: String, ending: String)]; var bothChange = false }
    private static func years(_ units: String, _ tens: String, _ thousand: String, _ forms: [(String, String, String)], both: Bool = false) -> Years { Years(units: units.split(separator: " ").map(String.init), tens: tens.split(separator: " ").map(String.init), thousand: thousand, forms: forms, bothChange: both) }
    private static let years: [String: Years] = [
        "ru": years("перв втор трет четвёрт пят шест седьм восьм девят десят одиннадцат двенадцат тринадцат четырнадцат пятнадцат шестнадцат семнадцат восемнадцат девятнадцат", "двадцат тридцат сороков пятидесят шестидесят семидесят восьмидесят девяност", "двухтысячн", [("году", "", "ом"), ("года", "", "ого"), ("год", "", "ый")]),
        "uk": years("перш друг трет четверт пʼят шост сьом восьм девʼят десят одинадцят дванадцят тринадцят чотирнадцят пʼятнадцят шістнадцят сімнадцят вісімнадцят девʼятнадцят", "двадцят тридцят сороков пʼятдесят шістдесят сімдесят вісімдесят девʼяност", "двохтисячн", [("році", "", "ому"), ("року", "", "ого"), ("рік", "", "ий")]),
        "pl": years("pierwsz drug trzec czwart piąt szóst siódm ósm dziewiąt dziesiąt jedenast dwunast trzynast czternast piętnast szesnast siedemnast osiemnast dziewiętnast", "dwudziest trzydziest czterdziest pięćdziesiąt sześćdziesiąt siedemdziesiąt osiemdziesiąt dziewięćdziesiąt", "dwutysięczn", [("roku", "w", "ym"), ("roku", "", "ego"), ("rok", "", "y")], both: true),
        "bg": years("първ втор трет четвърт пет шест седм осм девет десет единайсет дванайсет тринайсет четиринайсет петнайсет шестнайсет седемнайсет осемнайсет деветнайсет", "двайсет трийсет четиресет петдесет шейсет седемдесет осемдесет деветдесет", "двехилядн", [("година", "", "а"), ("г", "", "а")]),
        "hr": years("prv drug treć četvrt pet šest sedm osm devet deset jedanaest dvanaest trinaest četrnaest petnaest šesnaest sedamnaest osamnaest devetnaest", "dvadeset trideset četrdeset pedeset šezdeset sedamdeset osamdeset devedeset", "dvijetisućit", [("godin", "", "e")]),
        "lv": years("pirm otr treš ceturt piekt sest septīt astot devīt desmit vienpadsmit divpadsmit trīspadsmit četrpadsmit piecpadsmit sešpadsmit septiņpadsmit astoņpadsmit deviņpadsmit", "divdesmit trīsdesmit četrdesmit piecdesmit sešdesmit septiņdesmit astoņdesmit deviņdesmit", "divtūkstoš", [("gadā", "", "ajā"), ("gada", "", "ā"), ("gads", "", "ais")]),
        "lt": years("pirm antr treč ketvirt penkt šešt septint aštunt devint dešimt vienuolikt dvylikt trylikt keturiolikt penkiolikt šešiolikt septyniolikt aštuoniolikt devyniolikt", "dvidešimt trisdešimt keturiasdešimt penkiasdešimt šešiasdešimt septyniasdešimt aštuoniasdešimt devyniasdešimt", "dutūkstant", [("metais", "", "ais"), ("metų", "", "ų")]),
    ]
    /// Whether years in this language need an ending.
    static func needsEnding(_ language: String) -> Bool { years[language] != nil }
    /// `before` and `after`: the words next to the year. `isDate`: after a day and a month. Nil if nothing tells that it is a year.
    static func year(_ y: Int, _ language: String, before: String, after: String, isDate: Bool, say: (Int) -> String) -> String? {
        guard let table = years[language] else { return nil }
        let form = isDate ? table.forms.first { $0.noun == ["ru": "года", "uk": "року", "lv": "gada", "lt": "metų"][language] || language == "pl" && $0.ending == "ego" || ["bg", "hr"].contains(language) }
            : table.forms.first { f in after.hasPrefix(f.noun) && (f.before.isEmpty || before == f.before) } ?? table.forms.first { before.hasPrefix($0.noun) && ["hr", "pl", "bg"].contains(language) }
        guard let form else { return nil }
        func ended(_ stem: String) -> String {
            let e = form.ending
            switch (language, stem) {
            case ("ru", "трет"): return "трет" + (e == "ый" ? "ий" : e == "ом" ? "ьем" : "ьего")
            case ("ru", _) where e == "ый" && ["втор", "шест", "седьм", "восьм", "сороков"].contains(stem): return stem + "ой"
            case ("uk", "трет"): return "трет" + (e == "ий" ? "ій" : e == "ому" ? "ьому" : "ього")
            case ("pl", "drug"), ("pl", "trzec"): return stem + "i" + (e == "y" ? "" : e == "ym" ? "m" : "ego")
            case ("lt", "treč"): return stem + "i" + e
            default: return stem + e
            }
        }
        let low = y % 100, high = y - low
        if low == 0 { return y == 2000 ? ended(table.thousand) : nil }
        // "Две тысячи", but "тысяча девятьсот".
        var start = say(high)
        if language == "ru", start.hasPrefix("одна ") { start = String(start.dropFirst(5)) } else if language == "uk", start.hasPrefix("одна ") { start = String(start.dropFirst(5)) }
        if low < 20 { return start + (language == "bg" ? " и " : " ") + ended(table.units[low - 1]) }
        let ten = table.tens[low / 10 - 2]
        guard low % 10 > 0 else { return start + (language == "bg" ? " и " : " ") + ended(ten) }
        return start + " " + (table.bothChange ? ended(ten) : say(low / 10 * 10)) + (language == "bg" ? " и " : " ") + ended(table.units[low % 10 - 1])
    }
}
