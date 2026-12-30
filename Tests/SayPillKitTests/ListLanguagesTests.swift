import Foundation
import Testing
@testable import SayPillKit

/// Lists in every language: `language|kind|what was said|the items`. L: bullets, N: numbers, -: no list.
@Suite struct ListLanguagesTests {
    static let said = #"""
fr|L|Ma liste, c'est du lait, des œufs, du pain.|Du lait;Des œufs;Du pain
fr|L|Liste de courses : lait, œufs et pain.|Lait;Œufs;Pain
fr|L|Appeler Anna, réserver l'hôtel, envoyer la facture, en liste.|Appeler Anna;Réserver l'hôtel;Envoyer la facture
fr|N|Premièrement, appeler Anna. Deuxièmement, réserver l'hôtel. Troisièmement, envoyer la facture.|Appeler Anna;Réserver l'hôtel;Envoyer la facture
fr|-|D'abord je suis allé à la maison, ensuite j'ai dormi.|
fr|-|Nous avons besoin de lait, d'œufs et de pain.|
fr|-|Ma liste est longue, ennuyeuse et vieille.|
es|L|Mi lista es leche, huevos, pan.|Leche;Huevos;Pan
es|L|Lista de la compra: leche, huevos y pan.|Leche;Huevos;Pan
es|L|Llamar a Ana, reservar el hotel, enviar la factura, como lista.|Llamar a Ana;Reservar el hotel;Enviar la factura
es|N|Primero, llamar a Ana. Segundo, reservar el hotel. Tercero, enviar la factura.|Llamar a Ana;Reservar el hotel;Enviar la factura
es|-|Primero fui a casa y luego dormí.|
es|-|Necesitamos leche, huevos y pan.|
es|-|Mi lista es larga, aburrida y vieja.|
it|L|La mia lista è latte, uova, pane.|Latte;Uova;Pane
it|L|Lista della spesa: latte, uova e pane.|Latte;Uova;Pane
it|L|Chiamare Anna, prenotare l'albergo, inviare la fattura, come lista.|Chiamare Anna;Prenotare l'albergo;Inviare la fattura
it|N|Primo, chiamare Anna. Secondo, prenotare l'albergo. Terzo, inviare la fattura.|Chiamare Anna;Prenotare l'albergo;Inviare la fattura
it|-|Prima sono andato a casa, poi ho dormito.|
it|-|Abbiamo bisogno di latte, uova e pane.|
it|-|La mia lista è lunga, noiosa e vecchia.|
pt|L|Minha lista é leite, ovos, pão.|Leite;Ovos;Pão
pt|L|Lista de compras: leite, ovos e pão.|Leite;Ovos;Pão
pt|L|Ligar para Ana, reservar o hotel, enviar a fatura, como lista.|Ligar para Ana;Reservar o hotel;Enviar a fatura
pt|N|Primeiro, ligar para Ana. Segundo, reservar o hotel. Terceiro, enviar a fatura.|Ligar para Ana;Reservar o hotel;Enviar a fatura
pt|-|Primeiro fui para casa, depois dormi.|
pt|-|Precisamos de leite, ovos e pão.|
pt|-|Minha lista é longa, chata e velha.|
nl|L|Mijn lijst is melk, eieren, brood.|Melk;Eieren;Brood
nl|L|Boodschappenlijst: melk, eieren en brood.|Melk;Eieren;Brood
nl|L|Anna bellen, het hotel boeken, de factuur sturen, als lijst.|Anna bellen;Het hotel boeken;De factuur sturen
nl|N|Ten eerste, Anna bellen. Ten tweede, het hotel boeken. Ten derde, de factuur sturen.|Anna bellen;Het hotel boeken;De factuur sturen
nl|-|Eerst ging ik naar huis, daarna ging ik slapen.|
nl|-|We hebben melk, eieren en brood nodig.|
nl|-|Mijn lijst is lang, saai en oud.|
nl|-|Ten eerste is het goedkoop, ten tweede is het snel en ten derde vindt iedereen het leuk.|
da|L|Min liste er mælk, æg, brød.|Mælk;Æg;Brød
da|L|Indkøbsliste: mælk, æg og brød.|Mælk;Æg;Brød
da|L|Ringe til Anna, bestille hotellet, sende regningen, som liste.|Ringe til Anna;Bestille hotellet;Sende regningen
da|N|For det første, ringe til Anna. For det andet, bestille hotellet. For det tredje, sende regningen.|Ringe til Anna;Bestille hotellet;Sende regningen
da|-|Først gik jeg hjem, så sov jeg.|
da|-|Vi skal bruge mælk, æg og brød.|
da|-|For det første er det billigt, for det andet er det hurtigt, og for det tredje kan alle lide det.|
nb|L|Listen min er melk, egg, brød.|Melk;Egg;Brød
nb|L|Handleliste: melk, egg og brød.|Melk;Egg;Brød
nb|L|Ringe Anna, bestille hotellet, sende regningen, som liste.|Ringe Anna;Bestille hotellet;Sende regningen
nb|N|For det første, ringe Anna. For det andre, bestille hotellet. For det tredje, sende regningen.|Ringe Anna;Bestille hotellet;Sende regningen
nb|-|Først gikk jeg hjem, så sov jeg.|
nb|-|Vi trenger melk, egg og brød.|
sv|L|Min lista är mjölk, ägg, bröd.|Mjölk;Ägg;Bröd
sv|L|Inköpslista: mjölk, ägg och bröd.|Mjölk;Ägg;Bröd
sv|L|Ringa Anna, boka hotellet, skicka räkningen, som lista.|Ringa Anna;Boka hotellet;Skicka räkningen
sv|N|För det första, ringa Anna. För det andra, boka hotellet. För det tredje, skicka räkningen.|Ringa Anna;Boka hotellet;Skicka räkningen
sv|-|Först gick jeg hem, sedan sov jag.|
sv|-|Vi behöver mjölk, ägg och bröd.|
sv|-|Min lista är lång, tråkig och gammal.|
pl|L|Moja lista to mleko, jajka, chleb.|Mleko;Jajka;Chleb
pl|L|Lista zakupów: mleko, jajka i chleb.|Mleko;Jajka;Chleb
pl|L|Zadzwonić do Anny, zarezerwować hotel, wysłać fakturę, jako lista.|Zadzwonić do Anny;Zarezerwować hotel;Wysłać fakturę
pl|N|Po pierwsze, zadzwonić do Anny. Po drugie, zarezerwować hotel. Po trzecie, wysłać fakturę.|Zadzwonić do Anny;Zarezerwować hotel;Wysłać fakturę
pl|-|Najpierw poszedłem do domu, potem spałem.|
pl|-|Potrzebujemy mleka, jajek i chleba.|
pl|-|Moja lista jest długa, nudna i stara.|
cs|L|Můj seznam je mléko, vejce, chléb.|Mléko;Vejce;Chléb
cs|L|Nákupní seznam: mléko, vejce a chléb.|Mléko;Vejce;Chléb
cs|L|Zavolat Anně, rezervovat hotel, poslat fakturu, jako seznam.|Zavolat Anně;Rezervovat hotel;Poslat fakturu
cs|N|Za prvé, zavolat Anně. Za druhé, rezervovat hotel. Za třetí, poslat fakturu.|Zavolat Anně;Rezervovat hotel;Poslat fakturu
cs|-|Nejdřív jsem šel domů, pak jsem spal.|
cs|-|Potřebujeme mléko, vejce a chléb.|
cs|-|Můj seznam je dlouhý, nudný a starý.|
sk|L|Môj zoznam je mlieko, vajcia, chlieb.|Mlieko;Vajcia;Chlieb
sk|L|Nákupný zoznam: mlieko, vajcia a chlieb.|Mlieko;Vajcia;Chlieb
sk|L|Zavolať Anne, rezervovať hotel, poslať faktúru, ako zoznam.|Zavolať Anne;Rezervovať hotel;Poslať faktúru
sk|N|Po prvé, zavolať Anne. Po druhé, rezervovať hotel. Po tretie, poslať faktúru.|Zavolať Anne;Rezervovať hotel;Poslať faktúru
sk|-|Najprv som išiel domov, potom som spal.|
sk|-|Potrebujeme mlieko, vajcia a chlieb.|
sl|L|Moj seznam je mleko, jajca, kruh.|Mleko;Jajca;Kruh
sl|L|Nakupovalni seznam: mleko, jajca in kruh.|Mleko;Jajca;Kruh
sl|L|Poklicati Ano, rezervirati hotel, poslati račun, kot seznam.|Poklicati Ano;Rezervirati hotel;Poslati račun
sl|N|Prvič, poklicati Ano. Drugič, rezervirati hotel. Tretjič, poslati račun.|Poklicati Ano;Rezervirati hotel;Poslati račun
sl|-|Najprej sem šel domov, potem sem spal.|
sl|-|Potrebujemo mleko, jajca in kruh.|
hr|L|Moj popis je mlijeko, jaja, kruh.|Mlijeko;Jaja;Kruh
hr|L|Popis za kupnju: mlijeko, jaja i kruh.|Mlijeko;Jaja;Kruh
hr|L|Nazvati Anu, rezervirati hotel, poslati račun, kao popis.|Nazvati Anu;Rezervirati hotel;Poslati račun
hr|N|Prvo, nazvati Anu. Drugo, rezervirati hotel. Treće, poslati račun.|Nazvati Anu;Rezervirati hotel;Poslati račun
hr|-|Prvo sam išao kući, onda sam spavao.|
hr|-|Trebamo mlijeko, jaja i kruh.|
sr|L|Moja lista je mleko, jaja, hleb.|Mleko;Jaja;Hleb
sr|L|Моја листа је млеко, јаја, хлеб.|Млеко;Јаја;Хлеб
sr|L|Списак за куповину: млеко, јаја и хлеб.|Млеко;Јаја;Хлеб
sr|N|Прво, позвати Ану. Друго, резервисати хотел. Треће, послати рачун.|Позвати Ану;Резервисати хотел;Послати рачун
sr|-|Прво сам ишао кући, онда сам спавао.|
sr|-|Треба нам млеко, јаја и хлеб.|
ru|L|Мой список: молоко, яйца, хлеб.|Молоко;Яйца;Хлеб
ru|L|Мой список — молоко, яйца, хлеб.|Молоко;Яйца;Хлеб
ru|L|Список покупок: молоко, яйца и хлеб.|Молоко;Яйца;Хлеб
ru|L|Позвонить Анне, забронировать отель, отправить счёт, списком.|Позвонить Анне;Забронировать отель;Отправить счёт
ru|L|Мой список, молоко, яйца, хлеб.|Молоко;Яйца;Хлеб
ru|-|Мой список, который я написал вчера, длинный, скучный и старый.|
ru|-|Мой список длинный, скучный и старый.|
ru|-|Мой список лежит на столе, рядом с телефоном, под книгой.|
ru|N|Во-первых, позвонить Анне. Во-вторых, забронировать отель. В-третьих, отправить счёт.|Позвонить Анне;Забронировать отель;Отправить счёт
ru|-|Сначала я пошёл домой, потом спал.|
ru|-|Нам нужно молоко, яйца и хлеб.|
uk|L|Мій список: молоко, яйця, хліб.|Молоко;Яйця;Хліб
uk|L|Список покупок: молоко, яйця і хліб.|Молоко;Яйця;Хліб
uk|L|Подзвонити Анні, забронювати готель, надіслати рахунок, списком.|Подзвонити Анні;Забронювати готель;Надіслати рахунок
uk|L|Мій список, молоко, яйця, хліб.|Молоко;Яйця;Хліб
uk|-|Мій список, який я написав вчора, довгий, нудний і старий.|
uk|-|Мій список довгий, нудний і старий.|
uk|N|По-перше, подзвонити Анні. По-друге, забронювати готель. По-третє, надіслати рахунок.|Подзвонити Анні;Забронювати готель;Надіслати рахунок
uk|-|Спочатку я пішов додому, потім спав.|
uk|-|Нам потрібно молоко, яйця і хліб.|
bg|L|Моят списък е мляко, яйца, хляб.|Мляко;Яйца;Хляб
bg|L|Списък за пазаруване: мляко, яйца и хляб.|Мляко;Яйца;Хляб
bg|L|Да се обадя на Ана, да запазя хотел, да изпратя фактурата, като списък.|Да се обадя на Ана;Да запазя хотел;Да изпратя фактурата
bg|N|Първо, да се обадя на Ана. Второ, да запазя хотел. Трето, да изпратя фактурата.|Да се обадя на Ана;Да запазя хотел;Да изпратя фактурата
bg|-|Първо отидох вкъщи, после спах.|
bg|-|Трябва ни мляко, яйца и хляб.|
el|L|Η λίστα μου είναι γάλα, αυγά, ψωμί.|Γάλα;Αυγά;Ψωμί
el|L|Λίστα για ψώνια: γάλα, αυγά και ψωμί.|Γάλα;Αυγά;Ψωμί
el|L|Να πάρω την Άννα, να κλείσω το ξενοδοχείο, να στείλω το τιμολόγιο, ως λίστα.|Να πάρω την Άννα;Να κλείσω το ξενοδοχείο;Να στείλω το τιμολόγιο
el|N|Πρώτον, να πάρω την Άννα. Δεύτερον, να κλείσω το ξενοδοχείο. Τρίτον, να στείλω το τιμολόγιο.|Να πάρω την Άννα;Να κλείσω το ξενοδοχείο;Να στείλω το τιμολόγιο
el|-|Πρώτα πήγα σπίτι, μετά κοιμήθηκα.|
el|-|Χρειαζόμαστε γάλα, αυγά και ψωμί.|
ro|L|Lista mea este lapte, ouă, pâine.|Lapte;Ouă;Pâine
ro|L|Lista de cumpărături: lapte, ouă și pâine.|Lapte;Ouă;Pâine
ro|L|Să o sun pe Ana, să rezerv hotelul, să trimit factura, ca listă.|Să o sun pe Ana;Să rezerv hotelul;Să trimit factura
ro|N|În primul rând, să o sun pe Ana. În al doilea rând, să rezerv hotelul. În al treilea rând, să trimit factura.|Să o sun pe Ana;Să rezerv hotelul;Să trimit factura
ro|-|Mai întâi am mers acasă, apoi am dormit.|
ro|-|Avem nevoie de lapte, ouă și pâine.|
hu|L|A listám: tej, tojás, kenyér.|Tej;Tojás;Kenyér
hu|L|Bevásárlólista: tej, tojás és kenyér.|Tej;Tojás;Kenyér
hu|L|Felhívni Annát, lefoglalni a szállodát, elküldeni a számlát, listaként.|Felhívni Annát;Lefoglalni a szállodát;Elküldeni a számlát
hu|L|A listám, tej, tojás, kenyér.|Tej;Tojás;Kenyér
hu|-|A listám, amit tegnap írtam, hosszú, unalmas és régi.|
hu|L|A listám tej, sajt és kenyér.|Tej;Sajt;Kenyér
hu|-|A listám hosszú, unalmas és régi.|
hu|-|A listám az asztalon van, a telefon mellett, ahol tegnap hagytam.|
hu|N|Először, felhívni Annát. Másodszor, lefoglalni a szállodát. Harmadszor, elküldeni a számlát.|Felhívni Annát;Lefoglalni a szállodát;Elküldeni a számlát
hu|-|Először hazamentem, aztán aludtam.|
hu|-|Kell nekünk tej, tojás és kenyér.|
fi|L|Listani on maito, munat, leipä.|Maito;Munat;Leipä
fi|L|Ostoslista: maito, munat ja leipä.|Maito;Munat;Leipä
fi|L|Soittaa Annalle, varata hotelli, lähettää lasku, listana.|Soittaa Annalle;Varata hotelli;Lähettää lasku
fi|N|Ensiksi, soittaa Annalle. Toiseksi, varata hotelli. Kolmanneksi, lähettää lasku.|Soittaa Annalle;Varata hotelli;Lähettää lasku
fi|-|Ensin menin kotiin, sitten nukuin.|
fi|-|Tarvitsemme maitoa, munia ja leipää.|
et|L|Minu nimekiri on piim, munad, leib.|Piim;Munad;Leib
et|L|Ostunimekiri: piim, munad ja leib.|Piim;Munad;Leib
et|L|Helistada Annale, broneerida hotell, saata arve, nimekirjana.|Helistada Annale;Broneerida hotell;Saata arve
et|N|Esiteks, helistada Annale. Teiseks, broneerida hotell. Kolmandaks, saata arve.|Helistada Annale;Broneerida hotell;Saata arve
et|-|Kõigepealt läksin koju, siis magasin.|
et|-|Meil on vaja piima, mune ja leiba.|
lv|L|Mans saraksts ir piens, olas, maize.|Piens;Olas;Maize
lv|L|Iepirkumu saraksts: piens, olas un maize.|Piens;Olas;Maize
lv|L|Piezvanīt Annai, rezervēt viesnīcu, nosūtīt rēķinu, kā saraksts.|Piezvanīt Annai;Rezervēt viesnīcu;Nosūtīt rēķinu
lv|N|Pirmkārt, piezvanīt Annai. Otrkārt, rezervēt viesnīcu. Treškārt, nosūtīt rēķinu.|Piezvanīt Annai;Rezervēt viesnīcu;Nosūtīt rēķinu
lv|-|Vispirms es aizgāju mājās, tad gulēju.|
lv|-|Mums vajag pienu, olas un maizi.|
lt|L|Mano sąrašas yra pienas, kiaušiniai, duona.|Pienas;Kiaušiniai;Duona
lt|L|Pirkinių sąrašas: pienas, kiaušiniai ir duona.|Pienas;Kiaušiniai;Duona
lt|L|Paskambinti Onai, užsakyti viešbutį, išsiųsti sąskaitą, kaip sąrašas.|Paskambinti Onai;Užsakyti viešbutį;Išsiųsti sąskaitą
lt|N|Pirma, paskambinti Onai. Antra, užsakyti viešbutį. Trečia, išsiųsti sąskaitą.|Paskambinti Onai;Užsakyti viešbutį;Išsiųsti sąskaitą
lt|-|Pirmiausia nuėjau namo, paskui miegojau.|
lt|-|Mums reikia pieno, kiaušinių ir duonos.|
mt|L|Il-lista tiegħi hija ħalib, bajd, ħobż.|Ħalib;Bajd;Ħobż
mt|L|Lista tax-xiri: ħalib, bajd u ħobż.|Ħalib;Bajd;Ħobż
mt|L|Inċempel lil Anna, nibbukkja l-lukanda, nibgħat il-kont, bħala lista.|Inċempel lil Anna;Nibbukkja l-lukanda;Nibgħat il-kont
mt|N|L-ewwel, inċempel lil Anna. It-tieni, nibbukkja l-lukanda. It-tielet, nibgħat il-kont.|Inċempel lil Anna;Nibbukkja l-lukanda;Nibgħat il-kont
mt|-|L-ewwel mort id-dar, imbagħad irqadt.|
mt|-|Għandna bżonn ħalib, bajd u ħobż.|
tr|L|Listem: süt, yumurta, ekmek.|Süt;Yumurta;Ekmek
tr|L|Alışveriş listesi: süt, yumurta ve ekmek.|Süt;Yumurta;Ekmek
tr|L|Anna'yı aramak, oteli ayırtmak, faturayı göndermek, liste olarak.|Anna'yı aramak;Oteli ayırtmak;Faturayı göndermek
tr|L|Listem: ilaç, süt, ekmek.|İlaç;Süt;Ekmek
tr|-|Listem uzun, sıkıcı ve eski.|
tr|N|Birincisi, Anna'yı aramak. İkincisi, oteli ayırtmak. Üçüncüsü, faturayı göndermek.|Anna'yı aramak;Oteli ayırtmak;Faturayı göndermek
tr|-|Önce eve gittim, sonra uyudum.|
tr|-|Süt, yumurta ve ekmek lazım.|
id|L|Daftar saya adalah susu, telur, roti.|Susu;Telur;Roti
id|L|Daftar belanja: susu, telur, dan roti.|Susu;Telur;Roti
id|L|Menelepon Anna, memesan hotel, mengirim tagihan, sebagai daftar.|Menelepon Anna;Memesan hotel;Mengirim tagihan
id|N|Pertama, menelepon Anna. Kedua, memesan hotel. Ketiga, mengirim tagihan.|Menelepon Anna;Memesan hotel;Mengirim tagihan
id|-|Pertama saya pulang, lalu saya tidur.|
id|-|Kita butuh susu, telur, dan roti.|
vi|L|Danh sách của tôi là sữa, trứng, bánh mì.|Sữa;Trứng;Bánh mì
vi|L|Danh sách mua sắm: sữa, trứng và bánh mì.|Sữa;Trứng;Bánh mì
vi|L|Gọi cho Anna, đặt khách sạn, gửi hóa đơn, thành danh sách.|Gọi cho Anna;Đặt khách sạn;Gửi hóa đơn
vi|N|Thứ nhất, gọi cho Anna. Thứ hai, đặt khách sạn. Thứ ba, gửi hóa đơn.|Gọi cho Anna;Đặt khách sạn;Gửi hóa đơn
vi|-|Đầu tiên tôi về nhà, sau đó tôi ngủ.|
vi|-|Chúng ta cần sữa, trứng và bánh mì.|
hi|L|मेरी सूची है दूध, अंडे, रोटी।|दूध;अंडे;रोटी
hi|L|शॉपिंग लिस्ट: दूध, अंडे और रोटी।|दूध;अंडे;रोटी
hi|L|मेरी लिस्ट में दूध, अंडे और रोटी है।|दूध;अंडे;रोटी
hi|N|पहला, अन्ना को फोन करना। दूसरा, होटल बुक करना। तीसरा, बिल भेजना।|अन्ना को फोन करना;होटल बुक करना;बिल भेजना
hi|-|पहले मैं घर गया, फिर मैं सो गया।|
hi|-|हमें दूध, अंडे और रोटी चाहिए।|
ar|L|قائمتي هي حليب، بيض، خبز.|حليب;بيض;خبز
ar|L|قائمة التسوق: حليب، بيض وخبز.|حليب;بيض;خبز
ar|L|الاتصال بآنا، حجز الفندق، إرسال الفاتورة، كقائمة.|الاتصال بآنا;حجز الفندق;إرسال الفاتورة
ar|N|أولاً، الاتصال بآنا. ثانياً، حجز الفندق. ثالثاً، إرسال الفاتورة.|الاتصال بآنا;حجز الفندق;إرسال الفاتورة
ar|-|أولاً ذهبت إلى البيت، ثم نمت.|
ar|-|نحتاج إلى حليب، بيض وخبز.|
fa|L|لیست من: شیر، تخم مرغ، نان.|شیر;تخم مرغ;نان
fa|L|لیست خرید: شیر، تخم مرغ و نان.|شیر;تخم مرغ;نان
fa|L|به آنا زنگ بزنم، هتل رزرو کنم، صورتحساب را بفرستم، به صورت لیست.|به آنا زنگ بزنم;هتل رزرو کنم;صورتحساب را بفرستم
fa|N|اول، زنگ زدن به آنا. دوم، رزرو هتل. سوم، فرستادن صورتحساب.|زنگ زدن به آنا;رزرو هتل;فرستادن صورتحساب
fa|-|اول به خانه رفتم، بعد خوابیدم.|
fa|-|ما شیر، تخم مرغ و نان لازم داریم.|
ja|L|私のリストは、牛乳、卵、パンです。|牛乳;卵;パン
ja|L|買い物リスト、牛乳、卵とパン。|牛乳;卵;パン
ja|L|アンナに電話する、ホテルを予約する、請求書を送る、箇条書きで。|アンナに電話する;ホテルを予約する;請求書を送る
ja|N|一つ目、アンナに電話する。二つ目、ホテルを予約する。三つ目、請求書を送る。|アンナに電話する;ホテルを予約する;請求書を送る
ja|-|まず家に帰って、それから寝ました。|
ja|-|牛乳、卵、パンが必要です。|
ja|-|リストはテーブルの上にあります。|
zh|L|我的清单是牛奶、鸡蛋、面包。|牛奶;鸡蛋;面包
zh|L|购物清单：牛奶、鸡蛋和面包。|牛奶;鸡蛋;面包
zh|L|給安娜打電話，預訂酒店，發送發票，做成列表。|給安娜打電話;預訂酒店;發送發票
zh|N|第一，给安娜打电话。第二，预订酒店。第三，发送发票。|给安娜打电话;预订酒店;发送发票
zh|-|首先我回家了，然后我睡觉了。|
zh|-|我们需要牛奶、鸡蛋和面包。|
zh|-|第一个人来了，第二个人也来了，第三个人没来。|
ko|L|제 목록은 우유, 계란, 빵입니다.|우유;계란;빵
ko|L|쇼핑 목록: 우유, 계란, 빵.|우유;계란;빵
ko|L|안나에게 전화하기, 호텔 예약하기, 청구서 보내기, 목록으로.|안나에게 전화하기;호텔 예약하기;청구서 보내기
ko|N|첫째, 안나에게 전화하기. 둘째, 호텔 예약하기. 셋째, 청구서 보내기.|안나에게 전화하기;호텔 예약하기;청구서 보내기
ko|-|먼저 집에 갔다가 잤어요.|
ko|-|우유, 계란, 빵이 필요해요.|
th|L|รายการของฉันคือ นม ไข่ ขนมปัง|นม;ไข่;ขนมปัง
th|L|รายการซื้อของ: นม, ไข่, ขนมปัง|นม;ไข่;ขนมปัง
th|L|โทรหาแอนนา จองโรงแรม ส่งใบแจ้งหนี้ เป็นรายการ|โทรหาแอนนา;จองโรงแรม;ส่งใบแจ้งหนี้
th|N|ข้อหนึ่ง โทรหาแอนนา ข้อสอง จองโรงแรม ข้อสาม ส่งใบแจ้งหนี้|โทรหาแอนนา;จองโรงแรม;ส่งใบแจ้งหนี้
th|-|ฉันกลับบ้านก่อน แล้วก็นอน|
th|-|เราต้องการนม ไข่ และขนมปัง|
"""#.split(separator: "\n").map(String.init)

    @Test(arguments: said) func lists(_ line: String) {
        let part = line.components(separatedBy: "|"), list = SpokenLists.find(in: part[2], languages: [part[0], "en"])
        if part[1] == "-" { #expect(list == nil); return }
        #expect(list?.items == part[3].components(separatedBy: ";")); #expect(list?.isNumbered == (part[1] == "N")); #expect(list?.after == "")
    }
    @Test func everyLanguageHasLists() {
        #expect(SpokenLists.codes == Set(SpokenLanguage.allCases.filter { $0 != .auto }.map(\.rawValue)))
        for code in ListWords.texts.keys { let words = ListWords(code)!; #expect(words.numbers.count == 10 && words.ordinals.count == 10, "\(code)") }
    }
}
