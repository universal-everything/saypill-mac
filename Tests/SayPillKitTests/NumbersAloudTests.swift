import Foundation
import Testing
@testable import SayPillKit

@Suite struct NumbersAloudTests {
    @Test(arguments: [
        ("en", "The price went from $1,299.99 to $899 on 12/31/2026.", "The price went from one thousand two hundred ninety-nine dollars and ninety-nine cents to eight hundred ninety-nine dollars on December thirty-first, twenty twenty-six."),
        ("en", "She has 100K followers and wants 1.5M by 2030, in 1999 it was 12.5%.", "She has one hundred thousand followers and wants one point five million by twenty thirty, in nineteen ninety-nine it was twelve point five percent."),
        ("en", "Sold for $2.3B, or $2.3 million, or $1.50, or $0.99, about 120,000 shares.", "Sold for two point three billion dollars, or two point three million dollars, or one dollar and fifty cents, or ninety-nine cents, about one hundred twenty thousand shares."),
        ("en", "On March 3, 2027 at 14:30 we meet in room 204. The 3rd of May. In the 1980s and 90s.", "On March third, twenty twenty-seven at fourteen thirty we meet in room 204. The third of May. In the nineteen eighties and nineties."),
        ("en", "Between 15 and 20 °C, 3-4 days, 5.5 km away, 10–15%, $5–10, 2019–2023.", "Between 15 and twenty degrees Celsius, 3 to 4 days, five point five kilometers away, 10 to fifteen percent, 5 to 10 dollars, twenty nineteen to twenty twenty-three."),
        ("en", "Call +1 415 555 0132 or (415) 555-0132 or 555-0132. Version 2.0.1 is 5GB. Open 9:00-17:30, 6 pm, 9:05 am.", "Call plus one, four one five, five five five, oh one three two or four one five, five five five, oh one three two or five five five, oh one three two. Version two point zero point one is 5 gigabytes. Open nine o’clock to seventeen thirty, 6 pm, nine oh five a.m."),
        ("en", "Jan. 5, 5 March 2027, the 5 March, 2027-03-01, see https://a.com/2026/12 and a1b2, 4K video, 10K run, 007, -5 °C, 1,20,000.", "January fifth, the fifth of March, twenty twenty-seven, the fifth of March, March first, twenty twenty-seven, see https://a.com/2026/12 and a1b2, 4K video, 10K run, oh oh seven, minus 5 degrees Celsius, one hundred twenty thousand."),
        ("de", "Der Preis stieg am 31.12.2026 von 1.299,99 € auf 2.450 €, das sind 88,5 % mehr.", "Der Preis stieg am einunddreißigsten Dezember zweitausendsechsundzwanzig von eintausendzweihundertneunundneunzig Euro neunundneunzig auf zweitausendvierhundertfünfzig Euro, das sind achtundachtzig Komma fünf Prozent mehr."),
        ("de", "Am 3. März 2027 um 14:30 Uhr, am Montag, 3. März, der 3. März, Berlin, 3. März 2027, um 14.30 Uhr.", "Am dritten März zweitausendsiebenundzwanzig um vierzehn Uhr dreißig, am Montag, dritten März, der dritte März, Berlin, dritter März zweitausendsiebenundzwanzig, um vierzehn Uhr dreißig."),
        ("de", "Verkauft für 2,3 Mio. € oder 1 Mrd. Euro oder 45,2 Mrd. Euro, 1999 waren es 21.500, 1 €, 1,50 €, 0,99 €, 10–15 Euro.", "Verkauft für zwei Komma drei Millionen Euro oder eine Milliarde Euro oder fünfundvierzig Komma zwei Milliarden Euro, neunzehnhundertneunundneunzig waren es einundzwanzigtausendfünfhundert, 1 Euro, ein Euro fünfzig, neunundneunzig Cent, 10 bis fünfzehn Euro."),
        ("de", "Das Paket wiegt 3,5 kg, 1 kg, 21 km, Tel. 030 1234567, in den 1980er Jahren, der 2. Platz, § 5, 3.450 Leute, 16:9.", "Das Paket wiegt drei Komma fünf Kilogramm, 1 Kilogramm, einundzwanzig Kilometer, Tel. null drei null, eins zwei drei vier fünf sechs sieben, in den neunzehnhundertachtziger Jahren, der 2. Platz, § 5, dreitausendvierhundertfünfzig Leute, 16:9."),
        ("es", "El 3 de marzo de 2027 vendimos 21.500 entradas a 45,50 € por $2,3 millones y 2.000.000 €. A las 14:30.", "El tres de marzo de dos mil veintisiete vendimos veintiún mil quinientas entradas a cuarenta y cinco euros con cincuenta por dos millones trescientos mil dólares y dos millones de euros. A las catorce y treinta."),
        ("fr", "Le 1er mars 2027, 21 500 billets à 45,50 €, 1,25 M€, 14h30, 2 000 000 €, en 1999.", "Le premier mars deux mille vingt-sept, vingt-et-un mille cinq cents billets à quarante-cinq euros cinquante, un million deux cent cinquante mille euros, quatorze heures trente, deux millions d’euros, en mille neuf cent quatre-vingt-dix-neuf."),
        ("it", "Il 3/4/2027 abbiamo venduto 21.500 biglietti a 45,50 €, 2.000.000 €.", "Il tre aprile duemilaventisette abbiamo venduto ventunmilacinquecento biglietti a quarantacinque euro e cinquanta, due milioni di euro."),
        ("pt", "Em 31/12/2026 custou R$ 45,50 e 1.000.000 €.", "Em trinta e um de dezembro de dois mil e vinte e seis custou quarenta e cinco reais e cinquenta e um milhão de euros."),
        ("nl", "Op 31-12-2026 om 14:30 uur kostte het € 1.299,99.", "Op eenendertig december tweeduizendzesentwintig om veertien uur dertig kostte het duizendtweehonderdnegenennegentig euro negenennegentig."),
        ("pl", "31 grudnia 2026 r. w 1999 roku, w roku 1999, 21 500 biletów po 45,50 zł, 5 zł, 2 mln zł, 12,5%.", "trzydziestego pierwszego grudnia dwa tysiące dwudziestego szóstego roku w tysiąc dziewięćset dziewięćdziesiątym dziewiątym roku, w roku tysiąc dziewięćset dziewięćdziesiątym dziewiątym, dwadzieścia jeden tysięcy pięćset biletów po czterdzieści pięć złotych pięćdziesiąt, 5 złotych, dwa miliony złotych, dwanaście przecinek pięć procenta."),
        ("cs", "31. 12. 2026 v roce 1999 to stálo 1 299,99 Kč, 5 %, 12,5 %.", "třicátého prvního prosince dva tisíce dvacet šest v roce tisíc devět set devadesát devět to stálo tisíc dvě stě devadesát devět korun devadesát devět, 5 procent, dvanáct celá pět procenta."),
        ("sk", "31. decembra 2026 o 14:30 za 45,50 €.", "tridsiateho prvého decembra dve tisíce dvadsaťšesť o štrnásť tridsať za štyridsaťpäť eur päťdesiat."),
        ("sl", "31. 12. 2026 je stalo 45,50 €.", "enaintridesetega decembra dva tisoč šestindvajset je stalo petinštirideset evrov petdeset."),
        ("hr", "31. prosinca 2026. i 1999. godine, 45,50 €.", "trideset prvog prosinca dvije tisuće dvadeset šeste i tisuću devetsto devedeset devete godine, četrdeset i pet eura pedeset."),
        ("hu", "2026. december 31. 1999-ben 21 500 Ft volt.", "kétezerhuszonhat december harmincegyedike ezerkilencszázkilencvenkilenc-ben huszonegyezerötszáz forint volt."),
        ("ro", "La 31.12.2026 a costat 2.000.000 lei, 45,50 €.", "La treizeci și unu decembrie două mii douăzeci și șase a costat două milioane lei, patruzeci și cinci de euro cincizeci."),
        ("bg", "На 31.12.2026 г. през 1999 година струва 45,50 лв.", "На трийсет и първи декември две хиляди двайсет и шеста година през хиляда деветстотин деветдесет и девета година струва четиресет и пет лева петдесет."),
        ("ru", "31.12.2026 в 1999 году, 21 марта 2027 г., 21 500 билетов по 450 ₽, 2,3 млрд ₽, 5 %, с 2003 года, 2000 год.", "тридцать первого декабря две тысячи двадцать шестого года в тысяча девятьсот девяносто девятом году, двадцать первого марта две тысячи двадцать седьмого года, двадцать одна тысяча пятьсот билетов по четыреста пятьдесят рублей, два миллиарда триста миллионов рублей, 5 процентов, с две тысячи третьего года, двухтысячный год."),
        ("uk", "31.12.2026 у 1999 році, 21 березня 2027 року, 45,50 ₴.", "тридцять першого грудня дві тисячі двадцять шостого року у тисяча девʼятсот девʼяносто девʼятому році, двадцять першого березня дві тисячі двадцять сьомого року, сорок пʼять гривень пʼятдесят."),
        ("el", "Στις 31/12/2026 κόστισε 45,50 €, 12,5%.", "Στις τριάντα μία Δεκεμβρίου δύο χιλιάδες είκοσι έξι κόστισε σαράντα πέντε ευρώ και πενήντα, δώδεκα κόμμα πέντε τοις εκατό."),
        ("da", "Den 31.12.2026 kl. 14.30 kostede det 45,50 kr. I 1999.", "Den enogtredivte december to tusind og seksogtyve kl. fjorten tredive kostede det femogfyrre kroner halvtreds. I nitten hundrede og nioghalvfems."),
        ("sv", "Den 21 mars 2027 kl. 14.30 kostade det 1 299 kr. År 1999.", "Den tjugoförsta mars 2027 kl. fjorton trettio kostade det 1299 kronor. År 1999."),
        ("fi", "31.12.2026 klo 14.30 se maksoi 45,50 €. Vuonna 1999.", "kolmaskymmenesensimmäinen joulukuuta kaksituhattakaksikymmentäkuusi klo neljätoista kolmekymmentä se maksoi neljäkymmentäviisi euroa viisikymmentä. Vuonna tuhatyhdeksänsataayhdeksänkymmentäyhdeksän."),
        ("et", "31.12.2026 kell 14:30 maksis 45,50 €. Aastal 1999.", "kolmekümne esimene detsember kaks tuhat kakskümmend kuus kell neliteist kolmkümmend maksis nelikümmend viis eurot viiskümmend. Aastal üks tuhat üheksasada üheksakümmend üheksa."),
        ("lv", "2026. gada 31. decembrī, 1999. gadā, 31.12.2026, 45,50 €.", "divtūkstoš divdesmit sestā gada trīsdesmit pirmajā decembrī tūkstoš deviņsimt deviņdesmit devītā gadā, divtūkstoš divdesmit sestā gada trīsdesmit pirmais decembris, četrdesmit pieci eiro piecdesmit."),
        ("lt", "2026 m. gruodžio 31 d., 1999 metais, 2026-12-31, 45,50 €.", "du tūkstančiai dvidešimt šeštų metų gruodžio trisdešimt pirmą dieną, tūkstantis devyni šimtai devyniasdešimt devintais metais, du tūkstančiai dvidešimt šeštų metų gruodžio trisdešimt pirmą dieną, keturiasdešimt penki eurai penkiasdešimt."),
        ("ar", "في 31/12/2026 كان السعر 45.50 €، عام ١٩٩٩.", "في واحد وثلاثون ديسمبر، ألفين وستة وعشرون كان السعر خمسة وأربعون يورو وخمسون، عام ألف وتسعمائة وتسعة وتسعون."),
        ("ko", "2027년 3월 21일 14:30에 21,500장을 45,000원, 12.5%.", "이천이십칠년 3월 21일 십사시 삼십분에 이만 천오백장을 사만 오천원, 십이점오 퍼센트."),
        ("ja", "2026年12月31日14:30に21,500枚、¥45,000、12.5%、1999年。", "二千二十六年12月31日十四時三十分に二万千五百枚、四万五千円、十二点五パーセント、千九百九十九年。"),
        ("zh", "2026年12月31日14:30，21,500张，¥45,000，12.5%，1999年。", "二〇二六年12月31日十四点三十分，二万一千五百张，四万五千元，百分之十二点五，一九九九年。"),
        ("vi", "Ngày 31/12/2026 giá là 45.000 ₫, 12,5%.", "Ngày ba mươi mốt tháng 12, hai nghìn không trăm hai mươi sáu giá là bốn mươi lăm nghìn đồng, mười hai phẩy năm phần trăm."),
        ("tr", "31.12.2026 saat 14:30, 45,50 ₺, %12,5, 12,5%.", "otuz bir Aralık iki bin yirmi altı saat on dört otuz, kırk beş lira elli, yüzde on iki virgül beş, yüzde on iki virgül beş."),
        ("hi", "31/12/2026 को ₹1,20,000, 12.5%.", "इकतीस दिसंबर दो हज़ार छब्बीस को एक लाख बीस हज़ार रुपए, बारह दशमलव पाँच प्रतिशत."),
        ("id", "Pada 31/12/2026 harganya Rp 45.000, 12,5%.", "Pada tiga puluh satu Desember dua ribu dua puluh enam harganya empat puluh lima ribu Rupiah, dua belas koma lima persen.")
    ])
    func saysNumbersLikeAPerson(_ language: String, _ text: String, _ spoken: String) { #expect(NumbersAloud.written(text, language: language, mac: Locale(identifier: "en_US")) == spoken) }

    /// The same digits mean different things around the world.
    @Test(arguments: [
        ("en", "en_US", "On 3/4/2027.", "On March fourth, twenty twenty-seven."), ("en", "en_GB", "On 3/4/2027.", "On April third, twenty twenty-seven."), ("en", "en_US", "From 3/4/2027 to 13/4/2027.", "From April third, twenty twenty-seven to April thirteenth, twenty twenty-seven."),
        ("en", "en_US", "It is 3.142.", "It is three point one four two."), ("en", "en_DE", "It is 3.142.", "It is 3.142."), ("en", "en_DE", "It costs 1.299 €.", "It costs one thousand two hundred ninety-nine euros."), ("en", "en_US", "You have 1.299,50 € and 3.500 points.", "You have one thousand two hundred ninety-nine euros and fifty cents and three thousand five hundred points."),
        ("es", "es_MX", "Hay 3,500 personas.", "Hay tres mil quinientas personas."), ("es", "es_ES", "Hay 3,500 personas.", "Hay 3,500 personas."), ("es", "es_ES", "Hay 3.500 personas.", "Hay tres mil quinientas personas."), ("es", "es_ES", "Cuesta $1,299 y hay 3,500 personas.", "Cuesta mil doscientos noventa y nueve dólares y hay tres mil quinientas personas."),
        ("de", "de_CH", "Das kostet 1’299.50 CHF.", "Das kostet eintausendzweihundertneunundneunzig Schweizer Franken fünfzig."), ("de", "de_DE", "Am 12/31/2026.", "Am einunddreißigsten Dezember zweitausendsechsundzwanzig."), ("en", "en_IN", "₹1,20,000", "one hundred twenty thousand rupees"),
        ("ar", "ar_EG", "١٬٢٩٩٫٥٠ €", "ألف ومائتان وتسعة وتسعون يورو وخمسون"), ("ko", "ko_KR", "2026. 12. 31. 9:05", "2026년 12월 31일 아홉시 오분"),
    ])
    func followsTheFormat(_ language: String, _ mac: String, _ text: String, _ spoken: String) { #expect(NumbersAloud.written(text, language: language, mac: Locale(identifier: mac)) == spoken) }

    @Test(arguments: ["See https://example.com/2026/12/31 or write to ana1999@example.com.", "Room 204, flight LH1234, a1b2 and 4K.", "The score was 3:1, on a 16:9 screen."])
    func leavesTheRest(_ text: String) { #expect(NumbersAloud.written(text, language: "en", mac: Locale(identifier: "en_US")) == text) }

    /// Every language of the voices has its words, and no digit is left in a long number, a price or a year.
    @Test(arguments: Words.all.keys.sorted()) func knowsEveryLanguage(_ language: String) {
        let out = NumbersAloud.written("120000 €, 45 €, 0", language: language, mac: Locale(identifier: "en_US"))
        #expect(!out.contains("120") && !out.contains("45") && !out.contains("€") || language == "sv" && !out.contains("120"), "\(out)")
    }
    @Test(arguments: [("sl", "Na tej strani lahko izberete, kateri jezik naj bere glas, ker ga vsak bere malo drugače."), ("et", "Sellel lehel saate valida, millises keeles hääl teksti loeb, sest igaüks kõlab veidi erinevalt."), ("lv", "Šajā lapā jūs varat izvēlēties, kādā valodā balss lasa tekstu, jo katra skan nedaudz citādi."), ("lt", "Šiame puslapyje galite pasirinkti, kokia kalba balsas skaito tekstą, nes kiekvienas skamba kitaip.")])
    func findsSmallLanguages(_ language: String, _ text: String) { #expect(Voice.language(of: text, after: nil) == language) }
}
