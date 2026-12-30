import Foundation

/// What people say to make a list, in every language that has spaces between its words. The others are in UnspacedLists.swift.
/// One line per kind of word, with the choices between bars. They are parts of regular expressions; in `n` and `o`, commas separate one, two, three.
/// The Mac app and the mobile app have the same file: changes belong in both.
struct ListWords {
    /// `list` is also an ordinary word, `points` ("bullet points") hardly ever is, so it disappears from the text. `bare`: a list and nothing more, not a "shopping list".
    /// `each`: what someone says before every item, and `after`: what is right behind it if it is only talked about.
    let list: String, bare: String, points: String, each: String, after: String
    /// `around`: everything else that may be in the same clause: "okay, here is my new …". `make`: "make a list" is an order and goes too. `keep`: "we need" stays.
    let around: Set<String>, make: Set<String>, mine: Set<String>, keep: Set<String>
    let isWord: String, forWord: String, ofWord: String, and: String, asList: String
    /// "My list is on the table": what follows is about the list. After a full stop, only `talks` tells that.
    let goes: Set<String>, talks: Set<String>, adjectives: Set<String>, ask: Set<String>
    let need: String, filler: String, articles: String, ends: String
    /// "number one", and `last`: "finally". `about`: "the first bullet point". `noItem`: "first was Tom". `announces`: "there are three reasons".
    let number: String, numbers: [String], ordinals: [String], last: String, about: String, noItem: String, announces: String
    /// Words that belong to the sentence around the list, right after the last item.
    let tail: String
    /// Arabic writes "and" together with the next word.
    let joinsAnd: Bool
    /// Apple can tell verbs from other words. In Turkish, a capital i keeps its dot.
    let knowsVerbs: Bool, isTurkish: Bool
    /// "Мой список, молоко, …": without a word for "is", the comma is all there is.
    let omitsIs: Bool
    /// French has a space before it, one that never ends a line.
    let colon: String

    init?(_ code: String) {
        guard let own = Self.fields(code) else { return nil }
        let like = own["like"].flatMap(Self.fields) ?? [:]
        func get(_ key: String) -> String {
            let text = own[key] ?? like[key] ?? ""
            return code == "sr" && !text.isEmpty ? text + "|" + Self.cyrillic(text) : text
        }
        func dotted(_ text: String) -> String { code == "tr" ? text.replacingOccurrences(of: "i", with: "[iİ]") : text }
        func pattern(_ key: String) -> String { let text = dotted(get(key)); return text.isEmpty ? "(?!)" : text.replacingOccurrences(of: " (?![?-])", with: "\\\\s+", options: .regularExpression) }
        func set(_ key: String) -> Set<String> { Set(get(key).split { "| ".contains($0) }.map(String.init)) }
        func ten(_ key: String) -> [String] { (own[key] ?? like[key] ?? "").components(separatedBy: ",").map { (code == "sr" ? $0 + "|" + Self.cyrillic($0) : dotted($0)).replacingOccurrences(of: " ", with: "\\s+") } }
        list = pattern("list"); bare = pattern("bare"); points = pattern("points"); each = get("each").isEmpty ? points : pattern("each")
        after = get("after").isEmpty ? [pattern("goes"), pattern("is"), pattern("and")].joined(separator: "|") : pattern("after")
        make = set("make"); around = set("around").union(make); mine = set("mine"); keep = set("keep")
        isWord = pattern("is"); forWord = pattern("for"); ofWord = pattern("of"); and = pattern("and"); asList = pattern("as")
        goes = set("goes"); talks = set("talks"); adjectives = set("adj"); ask = set("ask")
        need = pattern("need"); filler = pattern("filler"); articles = pattern("art"); ends = pattern("ends")
        number = pattern("number"); numbers = ten("n"); ordinals = ten("o"); last = pattern("last"); about = pattern("about"); noItem = pattern("no"); announces = pattern("announces")
        tail = pattern("tail"); joinsAnd = code == "ar"; knowsVerbs = ["en", "de", "fr", "es", "it", "pt", "ru"].contains(code); isTurkish = code == "tr"; colon = code == "fr" ? "\u{A0}:" : ":"; omitsIs = ["ru", "uk", "hu", "tr", "ar"].contains(code)
    }
    private static func fields(_ code: String) -> [String: String]? {
        texts[code].map { text in Dictionary(text.split(separator: "\n").compactMap { line in line.range(of: ": ").map { (String(line[..<$0.lowerBound]), String(line[$0.upperBound...])) } }, uniquingKeysWith: { a, _ in a }) }
    }
    /// Serbian is written in both alphabets.
    static func cyrillic(_ text: String) -> String {
        var out = text
        for (a, b) in [("lj", "љ"), ("nj", "њ"), ("dž", "џ")] { out = out.replacingOccurrences(of: a, with: b) }
        return String(out.map { letters[$0] ?? $0 })
    }
    private static let letters = Dictionary(uniqueKeysWithValues: zip("abvgdđežzijklmnoprstćufhcčš", "абвгдђежзијклмнопрстћуфхцчш"))

    static let texts: [String: String] = [
"en": #"""
list: (?:to[ -]?do[ -]|\p{L}+[ -])?list
bare: list
points: bullet[ -]?points?|bullets
each: bullet[ -]?point
after: is|are|was|were|has|have|on|in|by|and|or|of|for|from|about|style|format|lists?|number
around: okay|ok|so|and|now|also|well|then|please|here|here's|heres|is|are|comes|this|that|that's|these|we|i|you|need|needs|want|have|got|let's|lets|let|me|us|a|an|my|our|the|your|new|short|quick|little|following|next|as|in|with|for|to|do|can|could|tomorrow|today|tonight|monday|tuesday|wednesday|thursday|friday|saturday|sunday|weekend|week
make: make|create|write|start|give|add
mine: my|our|your|the|this|that|these
keep: need|needs|want|have|got|for|tomorrow|today|tonight
is: is|are
for: for
of: of
and: and|or
as: (?:as|in|into) (?:a )?(?:bullet[ -]?)?(?:list|bullet[ -]?points|bullets|points)
goes: on|in|at|by|with|of|from|to|for|about|as
talks: not|also|still|already|only|just|very|too|so|really|quite|if|when|while|because|although|since|once|unless|before|after|i|i'm|i've|i'll|it|it's|its|he|she|they|we|you|that|that's|what|which|who|where|there|is|are|was|were|has|have|had|will|would|should|can|could|must|may|might|and|or|but|then|see|thanks|thank|let|please
adj: long|short|old|new|full|empty|ready|done|complete|finished|boring|big|small|good|bad|great|nice|wrong|right|fine|important|perfect
need: (?:so )?(?:we|i|you|they|there)(?: (?:still|also))?(?: (?:need|want|have|are|got)|'ve got)(?: to(?: (?:buy|get))?)?
ask: send|show|give
filler: okay|ok|so
art: as|in|a|an|the|my
ends: end (?:of )?(?:the )?list
number: number|point
n: one,two,three,four,five,six,seven,eight,nine,ten
o: first(?:ly)?(?: of all)?,second(?:ly)?,third(?:ly)?,fourth(?:ly)?,fifth(?:ly)?,sixth(?:ly)?,seventh(?:ly)?,eighth(?:ly)?,ninth(?:ly)?,tenth(?:ly)?
last: finally|lastly
about: the|a|an|this|that|these|those|each|every|any|no|one|first|second|third|last|next|another|other|of|per|my|your|his|her|our|their|as|with|in|new|extra|final|single|main|by|use|using
no: was|is|were|are|came|comes|goes|place|places|prize|class|grade|floor|time|day|days|week|month|year|quarter|half|round|row|part|step|name|names|one|thing|things|person|people|language|edition|generation|chapter|page|option|line|gear|version|attempt|or|and|to
announces: reasons?|plan|list|steps?|things?|points?|tasks?|goals?|questions?|ideas?|options?|topics?|to-?dos?|rules?|changes|following|agenda
"""#,
"de": #"""
list: (?:\p{L}+[ -])?\p{L}*liste
bare: liste
points: bullet[ -]?points?|stichpunkte?n?|auf ?zählungspunkte?n?|spiegelstriche?n?|auf ?zählung
each: stichpunkt|auf ?zählungspunkt|spiegelstrich|bullet[ -]?point
after: ist|sind|war|waren|hat|haben|auf|in|im|aus|und|oder|von|vom|für|zu|zum|über|nummer
around: okay|ok|so|also|gut|und|nun|jetzt|dann|bitte|hier|ist|sind|kommt|kommen|das|dies|wir|ich|du|brauche|brauchen|will|wollen|möchte|möchten|habe|haben|mir|uns|eine|ein|einen|die|der|den|meine|unsere|deine|neue|kurze|kleine|folgende|folgenden|nächste|als|in|mit|für|zu|kannst|könntest|noch|mal|morgen|heute|abend|montag|dienstag|mittwoch|donnerstag|freitag|samstag|sonntag|wochenende|woche
make: mach|mache|machen|erstell|erstelle|erstellen|schreib|schreibe|schreiben|gib
mine: meine|unsere|deine|die|diese|das
keep: brauche|brauchen|will|wollen|möchte|möchten|habe|haben|für|morgen|heute
is: ist|sind|lautet
for: für|zum|zur
of: von
and: und|oder|sowie
as: (?:als|in) (?:einer? )?(?:\p{L}*liste|bullet[ -]?points?|stichpunkte?n?|auf ?zählung|auf ?zählungspunkte?n?|spiegelstriche?n?)
goes: auf|in|im|an|am|bei|mit|von|zu|für|über|als
talks: nicht|auch|noch|schon|nur|sehr|so|ziemlich|echt|wirklich|wenn|falls|weil|obwohl|während|da|bevor|nachdem|sobald|ich|er|sie|es|wir|ihr|du|das|was|welche|wer|wo|dort|ist|sind|war|waren|hat|haben|hatte|wird|werden|kann|können|soll|sollen|sollte|muss|müssen|und|oder|aber|dann|bis|danke|bitte|sag
adj: lang|länger|kurz|alt|neu|voll|leer|fertig|komplett|langweilig|groß|klein|gut|schlecht|super|toll|schön|falsch|richtig|okay|wichtig|perfekt
need: (?:also )?(?:(?:wir|ich|du|ihr|sie)(?: (?:brauchen|brauche|brauchst|haben|habe|kaufen|müssen|muss)))(?: (?:noch|auch|heute|morgen))*|es (?:gibt|fehlen|fehlt)(?: (?:noch|auch))?
ask: kannst|könntest|schick|schicke|zeig|gib
filler: okay|ok|so|also|gut
art: als|in|die|meine|ein|eine
ends: ende (?:der |von der )?(?:liste|aufzählung)|(?:liste|aufzählung) (?:zu )?ende|listenende
number: nummer|punkt
n: eins,zwei,drei,vier,fünf,sechs,sieben,acht,neun,zehn
o: erstens,zweitens,drittens,viertens,fünftens,sechstens,siebtens|siebentens,achtens,neuntens,zehntens
last: schließlich|zuletzt
about: der|die|das|den|dem|des|ein|eine|einen|einem|eines|kein|keinen|dieser|diesen|diesem|dieses|diese|jeder|jeden|jedem|jedes|erste|ersten|erster|zweite|zweiten|dritte|dritten|letzte|letzten|letzter|nächste|nächsten|nächster|andere|anderen|mein|meinen|meine|dein|deinen|unser|unseren|pro|als|mit|im|am|zum|vom|beim|neuer|neuen|per|zwei|drei|vier|fünf|mehrere|viele|alle
no: ist|sind|war|waren|hat|haben|habe|hast|hatte|hatten|wird|werden|werde|wurde|kann|können|könnte|muss|müssen|soll|sollen|sollte|sollten|will|wollen|darf|dürfen|möchte|möchten|mag|mögen|gibt|geht|kommt|braucht|fehlt|fehlen|kostet|\p{L}+ (?:ich|er|es|wir|ihr|man)|und|oder
announces: gründe?|plan|liste|schritte?|dinge|sachen|punkte|aufgaben|ziele|fragen?|ideen|themen|to-?dos?|regeln|änderungen|folgendes|folgende|agenda
"""#,
"fr": #"""
list: liste(?: de courses| des courses| de tâches| des tâches| à faire| d'achats)?
bare: liste
points: bullet[ -]?points?|puces|liste à puces
around: okay|ok|alors|donc|bon|et|maintenant|aussi|s'il|te|vous|plaît|voici|voilà|c'est|est|sont|il|me|nous|faut|avons|ai|j'ai|besoin|d'une|de|la|le|les|une|un|des|ma|mon|mes|notre|nos|ta|votre|petite|nouvelle|suivante|en|avec|pour|demain|aujourd'hui|ce|cette|soir|semaine|peux|tu|pouvez
make: fais|fait|faire|faites|crée|créer|créez|écris|écrire|écrivez|ajoute|note
mine: ma|notre|ta|votre|la|cette
keep: faut|besoin|pour|avons
is: est|c'est|contient|comprend
for: pour
of: de|des|du
and: et|ou|puis
as: (?:en|comme|sous forme de?|dans) (?:une )?(?:liste(?: à puces)?|puces|bullet[ -]?points?)
goes: sur|dans|à|de|du|des|avec|pour|chez|en|par
talks: ne|n'est|pas|très|trop|assez|aussi|encore|déjà|vraiment|si|quand|parce|car|mais|je|j'ai|tu|il|elle|on|nous|vous|ils|elles|ça|ce|c'est|que|qui|où|et|merci|peux|tu
adj: longue|courte|prête|vide|pleine|complète|finie|ennuyeuse|grande|petite|bonne|mauvaise|fausse|juste|nouvelle|vieille|importante|parfaite
need: (?:il (?:me|nous) faut|il faut|nous avons besoin de|on a besoin de|j'ai besoin de|je dois(?: acheter)?|nous devons(?: acheter)?|on doit(?: acheter)?|il y a)
ask: envoie|envoyez|montre|donne|peux|pouvez
filler: okay|ok|alors|donc|bon
art: en|une|un|la|ma|des|les|de|avec|d'une
ends: fin de (?:la )?liste
number: numéro|point
n: un,deux,trois,quatre,cinq,six,sept,huit,neuf,dix
o: premièrement|tout d'abord|d'abord|en premier(?: lieu)?|primo,deuxièmement|ensuite|en deuxième(?: lieu)?|secundo,troisièmement|en troisième(?: lieu)?|tertio,quatrièmement,cinquièmement,sixièmement,septièmement,huitièmement,neuvièmement,dixièmement
last: enfin|finalement|pour finir
about: le|la|les|un|une|ce|cette|mon|ma|ton|ta|son|sa|notre|votre|chaque|premier|deuxième|dernier|au|du|de
no: est|était|sont|étaient|a|ont|et|ou
announces: raisons?|plan|liste|étapes?|choses?|points?|tâches?|objectifs?|questions?|idées?|sujets?
"""#,
"es": #"""
list: lista(?: de la compra| de compras| de tareas| de pendientes| del súper)?
bare: lista
points: bullet[ -]?points?|viñetas|lista con viñetas
around: okay|ok|vale|bueno|pues|y|ahora|también|por|favor|aquí|está|esta|es|son|necesito|necesitamos|quiero|queremos|tengo|tenemos|hay|una|un|la|las|los|el|mi|mis|nuestra|tu|su|nueva|corta|pequeña|siguiente|en|con|para|mañana|hoy|semana|puedes|me|te
make: haz|hacer|haga|crea|crear|escribe|escribir|añade|apunta|anota
mine: mi|nuestra|tu|su|la|esta
keep: necesito|necesitamos|queremos|quiero|para|tenemos
is: es|son|incluye|tiene
for: para
of: de|del
and: y|e|o|u
as: (?:como|en|en forma de) (?:una )?(?:lista(?: con viñetas)?|viñetas|bullet[ -]?points?)
goes: en|a|de|del|con|para|por|sobre|al
talks: no|muy|demasiado|también|todavía|ya|bastante|si|cuando|porque|pero|yo|tú|él|ella|nosotros|ellos|usted|eso|esto|que|quien|donde|y|gracias|está|estaba
adj: larga|corta|lista|vacía|llena|completa|aburrida|grande|pequeña|buena|mala|nueva|vieja|importante|perfecta|correcta
need: (?:(?:necesito|necesitamos|quiero|queremos|hay que|tengo que|tenemos que)(?: comprar)?|hay|faltan|falta)
ask: envía|manda|muestra|dame|puedes|te|le
filler: okay|ok|vale|bueno|pues
art: en|una|un|la|mi|las|los|con|como
ends: fin de (?:la )?lista
number: número|punto
n: uno,dos,tres,cuatro,cinco,seis,siete,ocho,nueve,diez
o: primero|en primer lugar|primeramente,segundo|en segundo lugar,tercero|en tercer lugar,cuarto|en cuarto lugar,quinto|en quinto lugar,sexto,séptimo,octavo,noveno,décimo
last: por último|finalmente
about: el|la|los|las|un|una|este|esta|mi|tu|su|cada|primer|segundo|último|al|del|de
no: es|fue|era|son|fueron|lugar|puesto|premio|piso|día|vez|y|o
announces: razones|razón|plan|lista|pasos?|cosas?|puntos?|tareas?|objetivos?|preguntas?|ideas?|temas?
"""#,
"it": #"""
list: (?:lista|elenco)(?: della spesa| delle cose da fare| delle cose| degli acquisti)?
bare: lista|elenco
points: bullet[ -]?points?|punti elenco|elenco puntato
around: okay|ok|allora|bene|quindi|e|adesso|ora|anche|per|favore|ecco|qui|questa|questo|è|sono|ho|abbiamo|bisogno|di|serve|servono|ci|mi|voglio|vogliamo|una|un|la|il|i|l'elenco|mia|mio|nostra|nostro|tua|nuova|breve|piccola|seguente|in|con|domani|oggi|puoi|come
make: fai|fare|fammi|crea|creare|scrivi|scrivere|aggiungi|prepara
mine: mia|mio|nostra|nostro|tua|la|il|questa
keep: bisogno|serve|servono|per|vogliamo|abbiamo
is: è|sono|comprende|contiene
for: per
of: di|dei|delle|degli|del|della
and: e|ed|o
as: (?:come|in|sotto forma di|a) (?:una? )?(?:lista|elenco(?: puntato)?|punti elenco|bullet[ -]?points?)
goes: su|sul|sulla|in|nel|nella|a|al|di|del|della|con|per|da|sotto
talks: non|molto|troppo|anche|ancora|già|abbastanza|se|quando|perché|ma|io|tu|lui|lei|noi|voi|loro|che|chi|dove|e|grazie|questo|l'ho|ho
adj: lunga|lungo|corta|corto|breve|pronta|pronto|vuota|piena|completa|noiosa|grande|piccola|bella|brutta|nuova|vecchia|importante|perfetta|giusta|sbagliata
need: (?:abbiamo bisogno di|ho bisogno di|ci servono|ci serve|mi servono|mi serve|dobbiamo(?: comprare)?|devo(?: comprare)?|bisogna(?: comprare)?|ci sono)
ask: manda|mandami|invia|mostra|dammi|puoi|ti|vi
filler: okay|ok|allora|bene|quindi
art: in|una|un|la|il|i|mia|mio|con|come|di
ends: fine (?:della )?(?:lista|elenco)|fine dell'elenco
number: numero|punto
n: uno,due,tre,quattro,cinque,sei,sette,otto,nove,dieci
o: primo|per prima cosa|in primo luogo|prima di tutto|innanzitutto,secondo|in secondo luogo,terzo|in terzo luogo,quarto,quinto,sesto,settimo,ottavo,nono,decimo
last: infine|per finire
about: il|lo|la|i|gli|le|un|una|questo|quello|mio|tuo|suo|ogni|primo|secondo|ultimo|al|del|di
no: è|era|sono|erano|ha|posto|premio|piano|giorno|me|te|lui|lei|noi|voi|e|o
announces: ragioni|motivi|piano|lista|elenco|passi|cose|punti|compiti|obiettivi|domande|idee|temi
"""#,
"pt": #"""
list: lista(?: de compras| de tarefas| de afazeres| do supermercado)?
bare: lista
points: bullet[ -]?points?|marcadores|tópicos|lista com marcadores
around: okay|ok|então|bom|bem|pois|e|agora|também|por|favor|aqui|está|esta|essa|é|são|eu|nós|preciso|precisamos|quero|queremos|temos|tenho|de|uma|um|a|as|os|o|minha|meu|nossa|sua|tua|nova|pequena|seguinte|em|com|para|amanhã|hoje|podes|pode|me
make: faz|faça|fazer|cria|crie|criar|escreve|escreva|escrever|adiciona|anota|anote
mine: minha|meu|nossa|sua|tua|a|esta|essa
keep: preciso|precisamos|queremos|quero|para|temos
is: é|são|inclui|tem
for: para
of: de|do|da|dos|das
and: e|ou
as: (?:como|em|em forma de|numa) (?:uma )?(?:lista(?: com marcadores)?|marcadores|tópicos|bullet[ -]?points?)
goes: em|na|no|à|ao|de|da|do|com|para|por|sobre
talks: não|muito|demais|também|ainda|já|bastante|se|quando|porque|mas|eu|tu|você|ele|ela|nós|eles|isso|isto|que|quem|onde|e|obrigado|obrigada|está|estava
adj: longa|curta|comprida|pronta|vazia|cheia|completa|chata|grande|pequena|boa|má|nova|velha|importante|perfeita|certa|errada
need: (?:(?:nós |eu )?(?:precisamos|preciso) (?:de |comprar )?|(?:temos|tenho) (?:de|que)(?: comprar)?|queremos|quero|há|faltam|falta)
ask: envia|envie|manda|mande|mostra|mostre|dá|pode|podes|te|lhe
filler: okay|ok|então|bom|bem|pois
art: em|uma|um|a|minha|as|os|com|como|de
ends: fim da lista|fim de lista|fim lista
number: número|ponto
n: um,dois,três,quatro,cinco,seis,sete,oito,nove,dez
o: primeiro|em primeiro lugar|primeiramente,segundo|em segundo lugar,terceiro|em terceiro lugar,quarto|em quarto lugar,quinto|em quinto lugar,sexto,sétimo,oitavo,nono,décimo
last: por último|por fim|finalmente
about: o|a|os|as|um|uma|este|esta|esse|meu|teu|seu|cada|primeiro|segundo|último|ao|do|de
no: é|foi|era|são|foram|lugar|prémio|prêmio|andar|dia|vez|e|ou
announces: razões|motivos|plano|lista|passos|coisas|pontos|tarefas|objetivos|perguntas|ideias|temas
"""#,
"nl": #"""
list: (?:\p{L}*lijst(?:je)?|to[ -]?do[ -]?lijst(?:je)?)
bare: lijst|lijstje
points: bullet[ -]?points?|bullets|opsommingstekens|opsomming
around: okay|oké|ok|dus|nou|goed|en|nu|dan|ook|graag|alsjeblieft|hier|is|zijn|komt|komen|dit|dat|deze|we|wij|ik|heb|hebben|nodig|wil|willen|moet|moeten|een|de|het|mijn|onze|jouw|je|nieuwe|korte|kleine|volgende|als|in|met|voor|morgen|vandaag|week|kun|kan|mij|me
make: maak|maken|schrijf|schrijven|zet|geef
mine: mijn|onze|jouw|je|de|het|deze|die|dit
keep: nodig|hebben|heb|willen|voor|moeten
is: is|zijn|bevat
for: voor
of: van|met
and: en|of
as: (?:als|in) (?:een )?(?:\p{L}*lijst(?:je)?|opsomming|bullet[ -]?points?|bullets|opsommingstekens)
goes: op|in|aan|bij|van|voor|met|naar|uit|over|onder|naast
talks: niet|ook|nog|al|alleen|heel|erg|te|zo|best|echt|als|wanneer|omdat|want|maar|ik|jij|je|hij|zij|ze|we|wij|jullie|het|dat|wat|wie|waar|en|bedankt|daar|er
adj: lang|kort|klaar|leeg|vol|compleet|saai|groot|klein|goed|slecht|nieuw|oud|belangrijk|perfect|juist|fout
need: (?:(?:we|wij|ik) (?:hebben|heb|moeten|moet)(?: nog| ook)?(?: nodig)?|er zijn)
ask: stuur|laat|geef|kun|kan
filler: okay|oké|ok|dus|nou|goed
art: als|in|een|de|het|mijn|met
ends: einde (?:van de )?(?:lijst|opsomming)
number: nummer|punt
n: één|een,twee,drie,vier,vijf,zes,zeven,acht,negen,tien
o: ten eerste|eerst|als eerste|allereerst,ten tweede|als tweede,ten derde|als derde,ten vierde,ten vijfde,ten zesde,ten zevende,ten achtste,ten negende,ten tiende
last: tot slot|ten slotte|als laatste
about: de|het|een|dit|dat|deze|die|elk|elke|ieder|eerste|tweede|laatste|mijn|jouw|per
no: is|was|zijn|waren|heb|hebben|heeft|ging|gingen|ga|gaan|moet|moeten|wil|willen|kan|kunnen|zal|zullen|wordt|werd|kwam|\p{L}+ (?:ik|je|jij|hij|zij|ze|we|wij|het|er|men)|en|of
announces: redenen|reden|plan|lijst|stappen|dingen|punten|taken|doelen|vragen|ideeën|onderwerpen
"""#,
"da": #"""
list: \p{L}*liste(?:n)?(?: min| vores)?
bare: liste|listen
points: bullet[ -]?points?|punktopstilling|punktform
around: okay|ok|altså|så|og|nu|også|tak|her|er|det|kommer|vi|jeg|skal|har|brug|for|vil|bruge|en|et|den|min|mit|vores|din|ny|kort|lille|følgende|som|i|med|til|morgen|i dag|uge|kan|du|mig
make: lav|lave|skriv|skrive|opret|giv
mine: min|vores|din|den|denne|listen
keep: skal|brug|har|til|for
is: er|indeholder
for: til|for
of: af|over
and: og|eller|samt
as: (?:som|i|på) (?:en )?(?:\p{L}*liste|punktform|punktopstilling|bullet[ -]?points?)
goes: på|i|ved|til|fra|af|med|for|om|under|over|hos
talks: ikke|også|stadig|allerede|kun|meget|for|så|ret|hvis|når|fordi|men|jeg|du|han|hun|vi|i|de|det|den|der|hvad|hvem|hvor|og|tak
adj: lang|kort|klar|færdig|tom|fuld|komplet|kedelig|stor|lille|god|dårlig|ny|gammel|vigtig|perfekt|rigtig|forkert
need: (?:(?:vi|jeg) (?:skal(?: bruge| købe| have)?|har brug for|mangler)|der er)
ask: send|vis|giv|kan
filler: okay|ok|altså|så
art: som|i|en|et|den|min|med
ends: slut på (?:listen|liste)|listen? slut
number: nummer|punkt
n: et|en|ét,to,tre,fire,fem,seks,syv,otte,ni,ti
o: for det første|først,for det andet|andet,for det tredje|tredje,for det fjerde,for det femte,for det sjette,for det syvende,for det ottende,for det niende,for det tiende
last: til sidst|endelig
about: det|den|de|et|en|dette|hver|første|andet|sidste|mit|min|per
no: er|var|har|havde|skal|skulle|vil|ville|kan|kunne|gik|kom|blev|bliver|\p{L}+ (?:jeg|du|han|hun|vi|de|det|den|man|der)|og|eller
announces: grunde|årsager|plan|liste|trin|ting|punkter|opgaver|mål|spørgsmål|idéer|ideer|emner
"""#,
"nb": #"""
like: da
list: \p{L}*(?:liste|lista|listen|listene)(?: min| vår)?
points: bullet[ -]?points?|kulepunkter|punktliste|punktform
around: okay|ok|altså|så|og|nå|også|takk|her|er|det|kommer|vi|jeg|skal|har|trenger|vil|ha|en|ei|et|den|min|mi|vår|din|ny|kort|liten|følgende|som|i|med|til|for|morgen|dag|uke|kan|du|meg
make: lag|lage|skriv|skrive|opprett|gi
keep: skal|trenger|har|til|for
is: er|inneholder
as: (?:som|i|på) (?:en |ei )?(?:\p{L}*liste|kulepunkter|punktform|bullet[ -]?points?)
talks: ikke|også|fortsatt|allerede|bare|veldig|for|så|ganske|hvis|når|fordi|men|jeg|du|han|hun|vi|dere|de|det|den|der|hva|hvem|hvor|og|takk
adj: lang|kort|klar|ferdig|tom|full|komplett|kjedelig|stor|liten|god|dårlig|ny|gammel|viktig|perfekt|riktig|feil
need: (?:(?:vi|jeg) (?:trenger|må(?: kjøpe)?|skal(?: ha| kjøpe)?|mangler)|det er)
ends: slutt på (?:listen|lista|liste)|liste slutt
n: en|ett|én,to,tre,fire,fem,seks,sju|syv,åtte,ni,ti
o: for det første|først,for det andre|andre,for det tredje|tredje,for det fjerde,for det femte,for det sjette,for det sjuende|for det syvende,for det åttende,for det niende,for det tiende
last: til slutt|endelig
"""#,
"sv": #"""
list: \p{L}*(?:lista|listan)(?: min)?
bare: lista|listan
points: bullet[ -]?points?|punktlista|punktform|punkter
around: okay|okej|ok|alltså|så|och|nu|också|tack|här|är|det|kommer|vi|jag|behöver|ska|har|vill|ha|en|ett|den|min|mitt|vår|din|ny|kort|liten|följande|som|i|med|till|för|imorgon|morgon|idag|vecka|kan|du|mig
make: gör|göra|skriv|skriva|skapa|ge
mine: min|vår|din|den|denna|listan
keep: behöver|ska|har|till|för
is: är|innehåller
for: till|för|inför
of: på|med|över
and: och|eller|samt
as: (?:som|i) (?:en )?(?:\p{L}*lista|punktform|punkter|bullet[ -]?points?)
goes: på|i|vid|till|från|av|med|för|om|under|över|hos
talks: inte|också|fortfarande|redan|bara|mycket|för|så|ganska|om|när|eftersom|men|jag|du|han|hon|vi|ni|de|det|den|där|vad|vem|var|och|tack
adj: lång|kort|klar|färdig|tom|full|komplett|tråkig|stor|liten|bra|dålig|ny|gammal|viktig|perfekt|rätt|fel
need: (?:(?:vi|jag) (?:behöver(?: köpa)?|ska(?: köpa)?|måste(?: köpa)?|saknar)|det finns)
ask: skicka|visa|ge|kan
filler: okay|okej|ok|alltså|så
art: som|i|en|ett|den|min|med
ends: slut på (?:listan|lista)|listan? slut
number: nummer|punkt
n: ett|en,två,tre,fyra,fem,sex,sju,åtta,nio,tio
o: för det första|först,för det andra|andra,för det tredje|tredje,för det fjärde,för det femte,för det sjätte,för det sjunde,för det åttonde,för det nionde,för det tionde
last: till sist|slutligen
about: det|den|de|ett|en|denna|varje|första|andra|sista|min|mitt|per
no: är|var|har|hade|ska|skulle|vill|ville|kan|kunde|gick|kom|blev|blir|måste|\p{L}+ (?:jag|du|han|hon|vi|ni|de|det|den|man)|och|eller
announces: skäl|anledningar|plan|lista|steg|saker|punkter|uppgifter|mål|frågor|idéer|ämnen
"""#,
"pl": #"""
list: list[aęy](?: zakupów| rzeczy| zadań| spraw| rzeczy do zrobienia)?
bare: lista|listę|listy
points: bullet[ -]?point(?:s|y|ów)?|punktory|wypunktowanie|podpunkty|w punktach
around: okej|okay|ok|dobra|dobrze|więc|no|a|i|teraz|też|proszę|oto|to|jest|są|potrzebujemy|potrzebuję|chcę|chcemy|mamy|mam|musimy|moja|moją|mój|nasza|naszą|twoja|nowa|nową|krótka|następująca|jako|w|z|na|do|dla|jutro|dziś|dzisiaj|tydzień|możesz|mi|nam|ta|tę
make: zrób|zrobić|stwórz|utwórz|napisz|zapisz|dodaj
mine: moja|moją|nasza|naszą|twoja|ta
keep: potrzebujemy|potrzebuję|chcemy|na|musimy|mamy
is: to|jest|zawiera|obejmuje
for: na|dla|do
of: z|ze
and: i|oraz|lub|albo|a
as: (?:jako lista|w formie listy|w punktach|jako punkty|jako lista punktowana|na liście)
goes: na|w|we|z|ze|do|od|przy|pod|nad|o|dla|po
talks: nie|też|jeszcze|już|tylko|bardzo|za|zbyt|dość|naprawdę|jeśli|jeżeli|gdy|kiedy|bo|ponieważ|ale|ja|ty|on|ona|my|wy|oni|one|ono|co|kto|gdzie|że|która|który|dziękuję|dzięki|proszę
adj: długa|krótka|gotowa|pusta|pełna|kompletna|nudna|duża|mała|dobra|zła|nowa|stara|ważna|idealna|poprawna|błędna
need: (?:(?:my )?(?:potrzebujemy|potrzebuję|musimy(?: kupić)?|muszę(?: kupić)?|trzeba(?: kupić)?)|brakuje)
ask: wyślij|pokaż|daj|możesz
filler: okej|okay|ok|dobra|dobrze|więc|no
art: jako|w|z|moja|moją|te
ends: koniec listy
number: numer|punkt
n: jeden,dwa,trzy,cztery,pięć,sześć,siedem,osiem,dziewięć,dziesięć
o: po pierwsze|pierwsze,po drugie|drugie,po trzecie|trzecie,po czwarte,po piąte,po szóste,po siódme,po ósme,po dziewiąte,po dziesiąte
last: na koniec|wreszcie
about: ten|ta|to|te|każdy|pierwszy|drugi|ostatni|mój|twój|jego|jej|jeden
no: jest|był|była|było|są|były|miejsce|i|lub
announces: powody|powodów|plan|lista|kroki|kroków|rzeczy|punkty|punktów|zadania|zadań|cele|pytania|pomysły|tematy
"""#,
"cs": #"""
list: (?:nákupní |úkolový )?(?:seznam|lístek|soupis)(?: úkolů| nákupů| věcí| na nákup)?
bare: seznam
points: bullet[ -]?point(?:s|y|ů)?|odrážky|v bodech|body
around: okej|okay|ok|dobře|tak|takže|no|a|i|teď|taky|také|prosím|tady|zde|je|jsou|to|potřebujeme|potřebuji|potřebuju|chci|chceme|máme|mám|musíme|můj|náš|tvůj|nový|krátký|následující|jako|v|s|na|pro|zítra|zítřek|dnes|dnešek|týden|můžeš|mi|nám|tento|ten
make: udělej|udělat|vytvoř|napiš|zapiš|přidej
mine: můj|náš|tvůj|tento|ten
keep: potřebujeme|potřebuji|potřebuju|chceme|na|pro|musíme|máme
is: je|jsou|obsahuje
for: na|pro
of: s|se|z
and: a|i|nebo
as: (?:jako seznam|formou seznamu|ve formě seznamu|v bodech|jako odrážky|do seznamu)
goes: na|v|ve|z|ze|do|od|u|pod|nad|o|pro|po|s|se
talks: není|taky|také|ještě|už|jen|velmi|moc|příliš|docela|opravdu|jestli|pokud|když|protože|ale|já|ty|on|ona|my|vy|oni|ono|co|kdo|kde|že|který|děkuji|díky|prosím|jsem|jsme
adj: dlouhý|krátký|hotový|prázdný|plný|kompletní|nudný|velký|malý|dobrý|špatný|nový|starý|důležitý|správný
need: (?:potřebujeme|potřebuji|potřebuju|musíme(?: koupit)?|musím(?: koupit)?|chybí|jsou tu)
ask: pošli|ukaž|dej|můžeš
filler: okej|okay|ok|dobře|tak|takže|no
art: jako|v|můj|s|na
ends: konec seznamu
number: číslo|bod
n: jedna|jeden,dva,tři,čtyři,pět,šest,sedm,osm,devět,deset
o: za prvé|zaprvé|nejprve|nejdřív,za druhé|zadruhé,za třetí|zatřetí,za čtvrté|začtvrté,za páté|zapáté,za šesté,za sedmé,za osmé,za deváté,za desáté
last: nakonec|na závěr
about: ten|ta|to|tento|každý|první|druhý|poslední|můj|tvůj|jeho|její|jeden
no: je|byl|byla|bylo|jsou|byly|jsem|jsme|místo|a|nebo
announces: důvody|důvodů|plán|seznam|kroky|kroků|věci|věcí|body|bodů|úkoly|úkolů|cíle|otázky|nápady|témata
"""#,
"sk": #"""
list: (?:nákupný )?(?:zoznam|súpis)(?: úloh| nákupov| vecí| na nákup)?
bare: zoznam
points: bullet[ -]?point(?:s|y|ov)?|odrážky|v bodoch|body
around: okej|okay|ok|dobre|tak|takže|no|a|aj|teraz|tiež|prosím|tu|je|sú|to|potrebujeme|potrebujem|chcem|chceme|máme|mám|musíme|môj|náš|tvoj|nový|krátky|nasledujúci|ako|v|s|na|pre|zajtra|zajtrajšok|dnes|týždeň|môžeš|mi|nám|tento|ten
make: urob|urobiť|vytvor|napíš|zapíš|pridaj|sprav
mine: môj|náš|tvoj|tento|ten
keep: potrebujeme|potrebujem|chceme|na|pre|musíme|máme
is: je|sú|obsahuje
for: na|pre
of: s|so|z
and: a|aj|alebo
as: (?:ako zoznam|formou zoznamu|vo forme zoznamu|v bodoch|ako odrážky|do zoznamu)
goes: na|v|vo|z|zo|do|od|u|pri|pod|nad|o|pre|po|s|so
talks: nie|tiež|ešte|už|len|veľmi|príliš|celkom|naozaj|ak|keď|pretože|lebo|ale|ja|ty|on|ona|my|vy|oni|ono|čo|kto|kde|že|ktorý|ďakujem|vďaka|prosím|som|sme
adj: dlhý|krátky|hotový|prázdny|plný|kompletný|nudný|veľký|malý|dobrý|zlý|nový|starý|dôležitý|správny
need: (?:potrebujeme|potrebujem|musíme(?: kúpiť)?|musím(?: kúpiť)?|chýba|chýbajú|sú tu)
ask: pošli|ukáž|daj|môžeš
filler: okej|okay|ok|dobre|tak|takže|no
art: ako|v|môj|s|na
ends: koniec zoznamu
number: číslo|bod
n: jeden|jedna|jedno,dva,tri,štyri,päť,šesť,sedem,osem,deväť,desať
o: po prvé|najprv,po druhé,po tretie,po štvrté,po piate,po šieste,po siedme,po ôsme,po deviate,po desiate
last: nakoniec|na záver
about: ten|tá|to|tento|každý|prvý|druhý|posledný|môj|tvoj|jeho|jej|jeden
no: je|bol|bola|bolo|sú|boli|som|sme|miesto|a|alebo
announces: dôvody|dôvodov|plán|zoznam|kroky|krokov|veci|vecí|body|bodov|úlohy|úloh|ciele|otázky|nápady|témy
"""#,
"sl": #"""
list: (?:nakupovalni |nakupni )?seznam(?: opravil| nakupov| stvari)?
bare: seznam
points: bullet[ -]?point(?:s|i|e)?|alineje|po točkah|oznake
around: okej|okay|ok|dobro|torej|no|in|zdaj|tudi|prosim|tukaj|tu|je|so|to|potrebujemo|potrebujem|rabimo|rabim|hočem|želim|imamo|imam|moj|naš|tvoj|nov|kratek|naslednji|kot|v|z|s|za|jutri|danes|teden|lahko|mi|nam|ta
make: naredi|narediti|ustvari|napiši|zapiši|dodaj
mine: moj|naš|tvoj|ta
keep: potrebujemo|potrebujem|rabimo|rabim|za|imamo
is: je|so|vsebuje
for: za
of: z|s
and: in|ter|ali
as: (?:kot seznam|v obliki seznama|po točkah|kot alineje|na seznam)
goes: na|v|z|s|do|od|pri|pod|nad|o|za|po|iz
talks: ni|tudi|še|že|samo|zelo|preveč|precej|res|če|ko|ker|ampak|jaz|ti|on|ona|mi|vi|oni|ono|kaj|kdo|kje|da|ki|hvala|prosim|sem|smo
adj: dolg|kratek|pripravljen|prazen|poln|popoln|dolgočasen|velik|majhen|dober|slab|nov|star|pomemben|pravilen
need: (?:potrebujemo|potrebujem|rabimo|rabim|moramo(?: kupiti)?|moram(?: kupiti)?|manjka|manjkajo)
ask: pošlji|pokaži|daj|lahko
filler: okej|okay|ok|dobro|torej|no
art: kot|v|moj|z|s|za
ends: konec seznama
number: številka|točka
n: ena|eno|ena,dva|dve,tri,štiri,pet,šest,sedem,osem,devet,deset
o: prvič|najprej,drugič,tretjič|tretič,četrtič,petič,šestič,sedmič,osmič,devetič,desetič
last: na koncu|nazadnje
about: ta|to|vsak|vsaka|prvi|prva|drugi|zadnji|moj|tvoj|njegov|njen|en
no: je|bil|bila|bilo|so|bili|sem|smo|mesto|in|ali
announces: razlogi|razlogov|načrt|seznam|koraki|korakov|stvari|točke|točk|naloge|nalog|cilji|vprašanja|ideje|teme
"""#,
"hr": #"""
list: (?:popis|lista|listu|spisak)(?: za kupnju| za kupovinu| zadataka| obaveza| stvari| kupovine)?
bare: popis|lista|listu|spisak
points: bullet[ -]?point(?:s|i|e)?|grafičke oznake|natuknice|po točkama|u točkama
around: okej|okay|ok|dobro|dakle|pa|i|a|sada|sad|također|molim|te|ovdje|ovde|evo|je|su|to|ovo|trebamo|trebam|treba|nam|mi|želim|želimo|imamo|imam|moj|moja|moju|naš|naša|tvoj|tvoja|novi|nova|kratki|kratka|sljedeći|sljedeća|kao|u|s|sa|za|sutra|danas|tjedan|možeš|ovaj|ova|taj|ta
make: napravi|napraviti|stvori|napiši|zapiši|dodaj|izradi
mine: moj|moja|naš|naša|tvoj|tvoja|ovaj|ova|taj|ta
keep: trebamo|trebam|treba|želimo|za|imamo
is: je|su|sadrži|glasi
for: za
of: s|sa|od
and: i|te|ili
as: (?:kao (?:popis|lista|listu|spisak)|u obliku (?:popisa|liste)|u natuknicama|po točkama|na popis)
goes: na|u|s|sa|do|od|kod|pod|nad|o|za|po|iz
talks: nije|također|takođe|još|već|samo|vrlo|jako|previše|prilično|stvarno|ako|kad|kada|jer|ali|ja|ti|on|ona|mi|vi|oni|ono|što|tko|gdje|da|koji|koja|hvala|molim|sam|smo
adj: dug|duga|dugačak|dugačka|kratak|kratka|spreman|spremna|gotov|gotova|prazan|prazna|pun|puna|potpun|potpuna|dosadan|dosadna|velik|velika|mali|mala|dobar|dobra|loš|loša|nov|nova|star|stara|važan|važna|točan
need: (?:trebamo(?: kupiti)?|trebam(?: kupiti)?|treba(?: nam| mi)?|moramo(?: kupiti)?|moram(?: kupiti)?|nedostaje|nedostaju)
ask: pošalji|pokaži|daj|možeš
filler: okej|okay|ok|dobro|dakle|pa
art: kao|u|moj|moja|s|sa|za
ends: kraj (?:popisa|liste|spiska)
number: broj|točka|tačka
n: jedan|jedna,dva|dvije,tri,četiri,pet,šest,sedam,osam,devet,deset
o: prvo|kao prvo|najprije,drugo|kao drugo,treće|kao treće,četvrto,peto,šesto,sedmo,osmo,deveto,deseto
last: na kraju|konačno|naposljetku
about: taj|ta|to|ovaj|svaki|svaka|prvi|prva|drugi|zadnji|posljednji|moj|tvoj|njegov|njezin|jedan
no: je|bio|bila|bilo|su|bili|sam|smo|mjesto|i|ili
announces: razlozi|razloga|plan|popis|lista|koraci|koraka|stvari|točke|točaka|zadaci|zadataka|ciljevi|pitanja|ideje|teme
"""#,
"sr": #"""
like: hr
list: (?:spisak|lista|listu|popis)(?: za kupovinu| zadataka| obaveza| stvari| kupovine)?
bare: spisak|lista|listu|popis
o: prvo|kao prvo|najpre,drugo|kao drugo,treće|kao treće,četvrto,peto,šesto,sedmo,osmo,deveto,deseto
number: broj|tačka
"""#,
"ru": #"""
list: список(?: покупок| дел| задач| вещей)?|списка
bare: список
points: буллет[ -]?пойнт(?:ы|ов|ами)?|пункты|маркированный список
around: окей|ок|хорошо|так|итак|ну|и|а|теперь|тоже|пожалуйста|вот|это|есть|нам|мне|нужно|нужен|нужны|надо|хочу|хотим|у|нас|меня|мой|наш|твой|новый|короткий|следующий|как|в|с|на|для|завтра|сегодня|неделю|можешь|этот|тот
make: сделай|сделать|создай|создать|напиши|запиши|добавь|составь
mine: мой|наш|твой|этот|тот
keep: нужно|нужен|нужны|надо|хотим|на|для
is: это|такой|включает|содержит
for: на|для
of: из|с
and: и|или|а также
as: (?:списком|в виде списка|как список|по пунктам|пунктами|в список)
goes: на|в|во|с|со|к|от|у|под|над|о|об|для|по|из|за
talks: не|тоже|ещё|еще|уже|только|очень|слишком|довольно|правда|если|когда|потому|но|я|ты|он|она|мы|вы|они|оно|что|кто|где|который|спасибо|лежит|был|была
adj: длинный|короткий|готов|пуст|полный|скучный|большой|маленький|хороший|плохой|новый|старый|важный|правильный
need: (?:(?:нам|мне) (?:нужно|нужны|нужен|нужна|надо)(?: купить)?|нужно(?: купить)?|надо(?: купить)?|не хватает)
ask: пришли|покажи|дай|можешь|отправь
filler: окей|ок|хорошо|так|итак|ну
art: как|в|мой|с|на
ends: конец списка
number: номер|пункт
n: один,два,три,четыре,пять,шесть,семь,восемь,девять,десять
o: во-первых|во первых|первое|сначала,во-вторых|во вторых|второе,в-третьих|в третьих|третье,в-четвертых|в-четвёртых|четвёртое|четвертое,в-пятых|пятое,в-шестых,в-седьмых,в-восьмых,в-девятых,в-десятых
last: наконец|в конце|напоследок
about: этот|тот|каждый|первый|второй|последний|мой|твой|его|её|один
no: это|был|была|было|место|и|или
announces: причины|причин|план|список|шаги|шагов|вещи|вещей|пункты|пунктов|задачи|задач|цели|вопросы|идеи|темы
"""#,
"uk": #"""
list: список(?: покупок| справ| завдань| речей)?|перелік
bare: список|перелік
points: булет[ -]?пойнт(?:и|ів|ами)?|пункти|маркований список
around: окей|ок|добре|так|отже|ну|і|й|та|а|тепер|теж|також|будь|ласка|ось|це|є|нам|мені|потрібно|потрібен|потрібні|треба|хочу|хочемо|у|нас|мене|мій|наш|твій|новий|короткий|наступний|як|в|з|на|для|завтра|сьогодні|тиждень|можеш|цей|той
make: зроби|зробити|створи|створити|напиши|запиши|додай|склади
mine: мій|наш|твій|цей|той
keep: потрібно|потрібен|потрібні|треба|хочемо|на|для
is: це|такий|включає|містить
for: на|для
of: з|із
and: і|й|та|або|чи
as: (?:списком|у вигляді списку|як список|по пунктах|пунктами|у список)
goes: на|в|у|з|із|зі|до|від|під|над|про|для|по|за
talks: не|теж|також|ще|вже|тільки|дуже|надто|досить|справді|якщо|коли|бо|тому|але|я|ти|він|вона|ми|ви|вони|воно|що|хто|де|який|дякую|лежить|був|була
adj: довгий|короткий|готовий|порожній|повний|нудний|великий|маленький|добрий|поганий|новий|старий|важливий|правильний
need: (?:(?:нам|мені) (?:потрібно|потрібні|потрібен|потрібна|треба)(?: купити)?|потрібно(?: купити)?|треба(?: купити)?|не вистачає)
ask: надішли|покажи|дай|можеш
filler: окей|ок|добре|так|отже|ну
art: як|в|мій|з|на
ends: кінець списку
number: номер|пункт
n: один,два,три,чотири,п'ять,шість,сім,вісім,дев'ять,десять
o: по-перше|по перше|перше|спочатку,по-друге|по друге|друге,по-третє|по третє|третє,по-четверте|четверте,по-п'яте|п'яте,по-шосте,по-сьоме,по-восьме,по-дев'яте,по-десяте
last: нарешті|наприкінці|насамкінець
about: цей|той|кожен|перший|другий|останній|мій|твій|його|її|один
no: це|був|була|було|місце|і|та|або
announces: причини|причин|план|список|кроки|кроків|речі|речей|пункти|пунктів|завдання|завдань|цілі|питання|ідеї|теми
"""#,
"bg": #"""
list: списък(?:ът|а)?(?: ми| ни)?(?: за пазаруване| за пазар| със задачи| с покупки)?
bare: списък|списъка|списъкът
points: булет[ -]?пойнт(?:и|с)?|водещи точки|по точки
around: окей|ок|добре|така|значи|ами|и|а|сега|също|моля|ето|това|е|са|ни|ми|трябва|трябват|нуждаем|се|от|искам|искаме|имаме|имам|моят|моя|нашият|нашия|твоят|нов|новия|кратък|следният|следния|като|в|с|за|утре|днес|седмица|можеш|този
make: направи|направя|създай|напиши|запиши|добави|състави
mine: моят|моя|нашият|нашия|твоят|този|ми|ни
keep: трябва|трябват|нуждаем|искаме|за|имаме
is: е|са|включва|съдържа
for: за
of: от|с
and: и|или|както и
as: (?:като списък|под формата на списък|във вид на списък|по точки|в списък)
goes: на|в|във|с|със|към|от|при|под|над|за|по|до
talks: не|също|още|вече|само|много|прекалено|доста|наистина|ако|когато|защото|но|аз|ти|той|тя|ние|вие|те|то|какво|кой|къде|че|който|благодаря|лежи|беше
adj: дълъг|къс|кратък|готов|празен|пълен|скучен|голям|малък|добър|лош|нов|стар|важен|правилен
need: (?:трябва (?:да купя|да купим|ни|ми)|трябват (?:ни|ми)|(?:ни|ми) трябва(?:т)?|нуждаем се от|имаме нужда от|имам нужда от|липсва|липсват)
ask: изпрати|покажи|дай|можеш|ще
filler: окей|ок|добре|така|значи|ами
art: като|в|моят|моя|с|за
ends: край на списъка
number: номер|точка
n: едно|един,две|два,три,четири,пет,шест,седем,осем,девет,десет
o: първо|първо на първо,второ|на второ място,трето|на трето място,четвърто,пето,шесто,седмо,осмо,девето,десето
last: накрая|най-накрая|последно
about: този|тази|това|всеки|всяка|първият|първия|първата|вторият|последният|моят|твоят|един|една
no: е|беше|бе|са|бяха|място|и|или
announces: причини|план|списък|стъпки|неща|точки|задачи|цели|въпроси|идеи|теми
"""#,
"el": #"""
list: (?:λίστα|κατάλογος|κατάλογο)(?: μου| μας)?(?: για ψώνια| με ψώνια| αγορών| εργασιών| για το σούπερ μάρκετ)?(?: μου| μας)?
bare: λίστα|κατάλογος|κατάλογο
points: bullet[ -]?points?|κουκκίδες|κουκίδες|μπούλετ[ς]?
around: οκέι|οκ|εντάξει|λοιπόν|και|τώρα|επίσης|παρακαλώ|ορίστε|εδώ|είναι|αυτή|αυτό|χρειαζόμαστε|χρειάζομαι|θέλω|θέλουμε|έχουμε|έχω|μια|μία|ένα|η|τη|την|το|τα|ο|νέα|σύντομη|μικρή|ακόλουθη|ως|σαν|σε|με|για|αύριο|σήμερα|εβδομάδα|μπορείς|να|μου|μας
make: φτιάξε|κάνε|κάνεις|δημιούργησε|γράψε|πρόσθεσε|σημείωσε
mine: η|την|αυτή|μου|μας
keep: χρειαζόμαστε|χρειάζομαι|θέλουμε|για|έχουμε
is: είναι|περιλαμβάνει|έχει
for: για
of: με|από
and: και|κι|ή
as: (?:ως|ω|σαν|σε|με) (?:μια |μία )?(?:λίστα|κουκκίδες|κουκίδες|bullet[ -]?points?|μορφή λίστας)
goes: στο|στη|στην|στα|σε|με|από|για|πάνω|κάτω|δίπλα
talks: δεν|δε|επίσης|ακόμα|ακόμη|ήδη|μόνο|πολύ|αρκετά|πραγματικά|αν|εάν|όταν|επειδή|γιατί|αλλά|εγώ|εσύ|αυτός|αυτή|εμείς|εσείς|αυτοί|τι|ποιος|πού|που|ότι|και|ευχαριστώ
adj: μεγάλη|μικρή|μακριά|έτοιμη|άδεια|γεμάτη|πλήρης|βαρετή|καλή|κακή|νέα|παλιά|σημαντική|σωστή|λάθος
need: (?:χρειαζόμαστε|χρειάζομαι|πρέπει να(?: αγοράσουμε| αγοράσω| πάρουμε)?|θέλουμε|μας λείπουν|υπάρχουν)
ask: στείλε|δείξε|δώσε|μπορείς|θα
filler: οκέι|οκ|εντάξει|λοιπόν
art: ως|σαν|σε|μια|μία|τη|την|τα|με
ends: τέλος (?:της )?λίστας
number: νούμερο|αριθμός|σημείο
n: ένα,δύο|δυο,τρία,τέσσερα,πέντε,έξι,επτά|εφτά,οκτώ|οχτώ,εννέα|εννιά,δέκα
o: πρώτον|πρώτα|αρχικά,δεύτερον|δεύτερο,τρίτον|τρίτο,τέταρτον|τέταρτο,πέμπτον|πέμπτο,έκτον,έβδομον,όγδοον,ένατον,δέκατον
last: τέλος|τελευταίο
about: το|τα|η|ο|ένα|μια|αυτό|κάθε|πρώτο|δεύτερο|τελευταίο|του
no: είναι|ήταν|έχει|θέση|και|ή
announces: λόγοι|λόγους|σχέδιο|λίστα|βήματα|πράγματα|σημεία|εργασίες|στόχοι|ερωτήσεις|ιδέες|θέματα
"""#,
"ro": #"""
list: list[aăe](?: mea| noastră)?(?: de cumpărături| de sarcini| de lucruri)?(?: mea)?
bare: lista|listă|liste
points: bullet[ -]?point(?:s|uri)?|marcatori|liniuțe
around: okay|okei|ok|bine|deci|păi|și|acum|te|rog|iată|aici|este|e|sunt|asta|aceasta|avem|am|nevoie|de|trebuie|vreau|vrem|ne|îmi|o|un|mea|noastră|ta|nouă|scurtă|următoarea|ca|în|cu|pentru|mâine|azi|astăzi|săptămână|poți|să|mi
make: fă|faci|face|creează|scrie|adaugă|notează
mine: mea|noastră|ta|lista|aceasta|asta
keep: nevoie|trebuie|vrem|pentru|avem
is: este|e|sunt|include|conține
for: pentru
of: de|cu
and: și|sau
as: (?:ca (?:o )?listă|sub formă de listă|în listă|ca marcatori|cu liniuțe)
goes: pe|în|la|de|cu|pentru|din|sub|lângă
talks: nu|și|încă|deja|doar|foarte|prea|destul|chiar|dacă|când|pentru|dar|eu|tu|el|ea|noi|voi|ei|ele|ce|cine|unde|că|care|mulțumesc|era
adj: lungă|scurtă|gata|goală|plină|completă|plictisitoare|mare|mică|bună|proastă|nouă|veche|importantă|corectă|greșită
need: (?:avem nevoie de|am nevoie de|ne trebuie|îmi trebuie|trebuie să(?: cumpărăm| cumpăr| luăm)?|vrem|sunt)
ask: trimite|arată|dă|poți|îți
filler: okay|okei|ok|bine|deci|păi
art: ca|în|o|un|cu|de
ends: sfârșitul listei|sfârșit de listă|sfârșit listă
number: numărul|punctul
n: unu|unul,doi,trei,patru,cinci,șase,șapte,opt,nouă,zece
o: în primul rând|primul|prima|mai întâi,în al doilea rând|al doilea|a doua,în al treilea rând|al treilea|a treia,în al patrulea rând|al patrulea,în al cincilea rând|al cincilea,al șaselea,al șaptelea,al optulea,al nouălea,al zecelea
last: în final|în cele din urmă|la final
about: un|o|acest|această|acel|fiecare|primul|prima|ultimul|meu|tău|său
no: este|e|era|a fost|sunt|loc|premiu|și|sau
announces: motive|plan|listă|lista|pași|lucruri|puncte|sarcini|obiective|întrebări|idei|subiecte
"""#,
"hu": #"""
list: (?:bevásárló|teendő|to-do )?[ -]?list(?:a|ám|ánk|át)
bare: lista|listám|listánk|listát
points: bullet[ -]?point(?:ok|s)?|felsoroláspontok|felsorolás|pontokba szedve
around: oké|okay|ok|jó|jól|na|szóval|tehát|és|most|is|kérlek|íme|itt|van|vannak|ez|az|a|egy|kell|kellenek|nekünk|nekem|szeretnék|szükségünk|szükségem|új|rövid|következő|mint|holnapra|mára|hétre|tudsz|holnapi|mai|heti|bevásárló|teendő
make: csinálj|készíts|írj|írd|hozz|adj
mine: ez|az|a|listám|listánk
keep: kell|kellenek|holnapra|mára|szükségünk
is: a következő|ez|tartalmazza
for: (?!)
of: (?!)
and: és|vagy|meg|valamint
as: (?:listaként|listában|felsorolásként|pontokba szedve|pontokban|listába)
goes: a|az|egy
talks: nem|is|még|már|csak|nagyon|túl|elég|tényleg|ha|amikor|mert|de|én|te|ő|mi|ti|ők|mit|ki|hol|hogy|ami|amit|amely|amelyet|aki|akit|köszönöm|köszi|volt
adj: hosszú|rövid|kész|üres|teli|teljes|unalmas|nagy|kicsi|jó|rossz|új|régi|fontos|tökéletes|helyes
need: (?:(?:nekünk |nekem )?(?:kell|kellenek)|szükségünk van|vennünk kell|vennem kell|hiányzik)
ask: küldd|küldj|mutasd|add|tudnál
filler: oké|okay|ok|jó|na|szóval|tehát
art: a|az|egy|mint
ends: lista vége|vége a listának|a lista vége
number: szám|pont|első szám
n: egy,kettő,három,négy,öt,hat,hét,nyolc,kilenc,tíz
o: először|először is|elsőként,másodszor|másodikként|másodszorra,harmadszor|harmadikként|harmadszorra,negyedszer|negyedikként,ötödször|ötödikként,hatodszor,hetedszer,nyolcadszor,kilencedszer,tizedszer
last: végül|legvégül
about: a|az|egy|ez|minden|első|második|utolsó
no: van|volt|voltam|vagyok|és|vagy
announces: okok?|ok|terv|lista|lépés|lépések|dolog|dolgok|pont|pontok|feladat|feladatok|cél|kérdés|ötlet|téma
"""#,
"fi": #"""
list: (?:kauppa|ostos|tehtävä|to-do-)?list(?:a|ani|amme|an)
bare: lista|listani|listamme|listan
points: bullet[ -]?point(?:s|it|eja)?|luettelomerkit|luettelo|ranskalaiset viivat
around: okei|okay|ok|hyvä|no|niin|siis|eli|ja|nyt|myös|kiitos|tässä|tämä|se|on|ovat|tarvitsemme|tarvitsen|tarvitaan|haluan|haluamme|meillä|minulla|minun|meidän|sinun|uusi|lyhyt|seuraava|kuten|huomiselle|huomenna|tänään|viikolle|voitko|huomisen|päivän
make: tee|tehdä|luo|kirjoita|lisää|laadi
mine: minun|meidän|sinun|tämä|se|listani|listamme
keep: tarvitsemme|tarvitsen|tarvitaan|haluamme|huomiselle
is: on|ovat|sisältää
for: (?!)
of: (?!)
and: ja|tai|sekä
as: (?:listana|luettelona|luettelomerkkeinä|ranskalaisin viivoin|listaksi)
goes: (?!)
talks: ei|myös|vielä|jo|vain|hyvin|liian|aika|melko|todella|jos|kun|koska|mutta|minä|sinä|hän|me|te|he|se|mitä|kuka|missä|että|joka|kiitos|oli|pöydällä
adj: pitkä|lyhyt|valmis|tyhjä|täysi|täynnä|täydellinen|tylsä|iso|suuri|pieni|hyvä|huono|uusi|vanha|tärkeä|oikea|väärä
need: (?:(?:me |minä )?(?:tarvitsemme|tarvitsen|tarvitaan)|pitää ostaa|täytyy ostaa|puuttuu|on)
ask: lähetä|näytä|anna|voitko|lähetän
filler: okei|okay|ok|hyvä|no|niin|siis|eli
art: kuten|tämä|se
ends: listan loppu|lista loppuu|luettelon loppu
number: numero|kohta
n: yksi,kaksi,kolme,neljä,viisi,kuusi,seitsemän,kahdeksan,yhdeksän,kymmenen
o: ensinnäkin|ensiksi|ensin|ensimmäiseksi,toiseksi,kolmanneksi,neljänneksi,viidenneksi,kuudenneksi,seitsemänneksi,kahdeksanneksi,yhdeksänneksi,kymmenenneksi
last: lopuksi|viimeiseksi
about: tämä|se|joka|jokainen|ensimmäinen|toinen|viimeinen|minun|sinun|yksi
no: on|oli|ovat|olivat|olen|olin|menin|sija|ja|tai
announces: syytä|syyt|suunnitelma|lista|vaihetta|asiaa|asiat|kohtaa|tehtävää|tehtävät|tavoitetta|kysymystä|ideaa|aihetta
"""#,
"et": #"""
list: (?:ostu|poe|ülesannete |tegemiste )?[ -]?(?:nimekiri|loend|loetelu|list)
bare: nimekiri|loend|loetelu|list
points: bullet[ -]?point(?:s|id)?|täpploend|loendipunktid|punktidena
around: okei|okay|ok|hästi|noh|nii|siis|ja|nüüd|ka|palun|siin|see|on|meil|mul|vaja|vajame|vajan|tahan|tahame|minu|mu|meie|sinu|uus|lühike|järgmine|kui|homseks|homme|täna|nädalaks|saad|tänane|homne
make: tee|teha|loo|kirjuta|lisa|koosta
mine: minu|mu|meie|sinu|see
keep: vaja|vajame|vajan|homseks|tahame
is: on|sisaldab
for: (?!)
of: (?!)
and: ja|ning|või
as: (?:nimekirjana|loendina|loeteluna|punktidena|listina|täpploendina)
goes: (?!)
talks: ei|ka|veel|juba|ainult|väga|liiga|üsna|tõesti|kui|sest|aga|mina|ma|sina|sa|tema|ta|meie|me|teie|nemad|nad|mida|kes|kus|et|mis|aitäh|oli|laual
adj: pikk|lühike|valmis|tühi|täis|täielik|igav|suur|väike|hea|halb|uus|vana|tähtis|õige|vale
need: (?:meil on vaja|mul on vaja|on vaja|vajame|vajan|peame ostma|pean ostma|puudu on)
ask: saada|näita|anna|saadan
filler: okei|okay|ok|hästi|noh|nii|siis
art: kui|see
ends: nimekirja lõpp|loendi lõpp|loetelu lõpp
number: number|punkt
n: üks,kaks,kolm,neli,viis,kuus,seitse,kaheksa,üheksa,kümme
o: esiteks|kõigepealt,teiseks,kolmandaks,neljandaks,viiendaks,kuuendaks,seitsmendaks,kaheksandaks,üheksandaks,kümnendaks
last: lõpuks|viimaseks
about: see|iga|esimene|teine|viimane|minu|sinu|üks
no: on|oli|olid|olen|olin|koht|ja|või
announces: põhjust|põhjused|plaan|nimekiri|sammu|asja|asjad|punkti|ülesannet|eesmärki|küsimust|ideed|teemat
"""#,
"lv": #"""
list: (?:iepirkumu |pirkumu |darāmo darbu |uzdevumu )?sarakst(?:s|u|ā)
bare: saraksts|sarakstu
points: bullet[ -]?point(?:s|i|us)?|aizzīmes|punktos
around: okei|okay|ok|labi|nu|tā|tātad|un|tagad|arī|lūdzu|šeit|te|šis|ir|mums|man|vajag|vajadzīgs|vajadzīgi|gribu|gribam|mans|mūsu|tavs|jauns|īss|šāds|nākamais|kā|ar|rītdienai|rīt|šodien|šodienai|nedēļai|vari
make: uztaisi|izveido|uzraksti|pieraksti|pievieno|sastādi
mine: mans|mūsu|tavs|šis|tas
keep: vajag|vajadzīgs|vajadzīgi|rītdienai|gribam
is: ir|ietver
for: priekš
of: ar|no
and: un|vai
as: (?:kā saraksts|kā sarakstu|saraksta veidā|punktos|sarakstā)
goes: uz|pie|no|ar|zem|virs|par|pēc|pirms
talks: nav|arī|vēl|jau|tikai|ļoti|pārāk|diezgan|tiešām|ja|kad|jo|bet|es|tu|viņš|viņa|mēs|jūs|viņi|tas|ko|kas|kur|ka|paldies|bija
adj: garš|īss|gatavs|tukšs|pilns|pabeigts|garlaicīgs|liels|mazs|labs|slikts|jauns|vecs|svarīgs|pareizs
need: (?:mums vajag|man vajag|vajag(?: nopirkt)?|mums jānopērk|man jānopērk|jānopērk|trūkst|mums ir)
ask: atsūti|parādi|dod|vari|nosūtīšu
filler: okei|okay|ok|labi|nu|tā|tātad
art: kā|ar|mans
ends: saraksta beigas|saraksts beidzas
number: numurs|punkts
n: viens,divi,trīs,četri,pieci,seši,septiņi,astoņi,deviņi,desmit
o: pirmkārt|vispirms,otrkārt,treškārt,ceturtkārt,piektkārt,sestkārt,septītkārt,astotkārt,devītkārt,desmitkārt
last: visbeidzot|beigās|nobeigumā
about: šis|tas|katrs|pirmais|otrais|pēdējais|mans|tavs|viens
no: ir|bija|esmu|biju|vieta|un|vai
announces: iemesli|plāns|saraksts|soļi|lietas|punkti|uzdevumi|mērķi|jautājumi|idejas|tēmas
"""#,
"lt": #"""
list: (?:pirkinių |darbų |užduočių )?sąraš(?:as|ą)
bare: sąrašas|sąrašą
points: bullet[ -]?point(?:s|ai|us)?|ženkleliai|punktais
around: okei|okay|ok|gerai|na|taip|taigi|ir|dabar|taip pat|prašau|štai|čia|tai|yra|mums|man|reikia|noriu|norime|mano|mūsų|tavo|naujas|trumpas|toks|šis|kitas|kaip|su|rytojui|rytoj|šiandien|savaitei|gali
make: padaryk|sukurk|parašyk|užrašyk|pridėk|sudaryk
mine: mano|mūsų|tavo|šis|tas
keep: reikia|norime|noriu|rytojui
is: yra|tai|toks
for: (?!)
of: su|iš
and: ir|arba|bei
as: (?:kaip sąrašas|kaip sąrašą|sąrašu|sąrašo forma|punktais|į sąrašą)
goes: ant|prie|iš|su|po|virš|apie|į|nuo
talks: ne|nėra|irgi|dar|jau|tik|labai|per|gana|tikrai|jei|jeigu|kai|nes|bet|aš|tu|jis|ji|mes|jūs|jie|ką|kas|kur|kad|kuris|ačiū|buvo|guli
adj: ilgas|trumpas|paruoštas|tuščias|pilnas|baigtas|nuobodus|didelis|mažas|geras|blogas|naujas|senas|svarbus|teisingas
need: (?:mums reikia|man reikia|reikia(?: nupirkti)?|turime nupirkti|turiu nupirkti|trūksta)
ask: atsiųsk|parodyk|duok|gali|atsiųsiu
filler: okei|okay|ok|gerai|na|taip|taigi
art: kaip|su|mano
ends: sąrašo pabaiga|sąrašas baigtas
number: numeris|punktas
n: vienas,du,trys,keturi,penki,šeši,septyni,aštuoni,devyni,dešimt
o: pirma|pirmiausia|visų pirma,antra,trečia,ketvirta,penkta,šešta,septinta,aštunta,devinta,dešimta
last: galiausiai|pagaliau|pabaigoje
about: šis|tas|kiekvienas|pirmas|antras|paskutinis|mano|tavo|vienas
no: yra|buvo|vieta|diena|ir|arba
announces: priežastys|planas|sąrašas|žingsniai|dalykai|punktai|užduotys|tikslai|klausimai|idėjos|temos
"""#,
"mt": #"""
list: (?:il-)?lista(?: tax-xiri| tal-affarijiet)?(?: tiegħi| tagħna)?
bare: lista|il-lista
points: bullet[ -]?points?|punti
around: okay|ok|mela|allura|u|issa|jekk|jogħġbok|hawn|din|dan|hija|hi|huma|għandna|bżonn|għandi|irrid|irridu|neħtieġu|tiegħi|tagħna|ġdida|qasira|li|jmiss|bħala|fi|b'|għal|għada|illum|tista'
make: agħmel|ikteb|oħloq|żid
mine: il-lista|din|tiegħi|tagħna
keep: bżonn|għandna|irridu|għal|neħtieġu
is: hija|hi|huma|fiha
for: għal|għall-|għal-
of: ta'|tal-
and: u|jew
as: (?:bħala lista|f'lista|fi lista|bħala punti|f'forma ta' lista)
goes: fuq|fi|fil-|f'|ma'|mal-|minn|għal|taħt|ħdejn
talks: mhux|mhix|ukoll|għadha|diġà|biss|ħafna|wisq|pjuttost|jekk|meta|għax|imma|jien|int|hu|hi|aħna|intom|huma|x'|min|fejn|li|grazzi|kienet
adj: twila|qasira|lesta|vojta|mimlija|kompluta|kbira|żgħira|tajba|ħażina|ġdida|qadima|importanti
need: (?:għandna bżonn|għandi bżonn|irridu(?: nixtru)?|irrid(?: nixtri)?|neħtieġu|jonqosna|hemm)
ask: ibgħat|uri|agħti|tista'
filler: okay|ok|mela|allura
art: bħala|fi|din
ends: tmiem il-lista|tmiem tal-lista
number: numru|punt
n: wieħed,tnejn,tlieta,erbgħa,ħamsa,sitta,sebgħa,tmienja,disgħa,għaxra
o: l-ewwel|l-ewwel nett,it-tieni,it-tielet,ir-raba',il-ħames,is-sitt,is-seba',it-tmien,id-disa',l-għaxar
last: fl-aħħar
about: il-|dan|din|kull|l-ewwel|l-aħħar
no: hija|hi|hu|kien|kienet|post|premju|darba|u|jew
announces: raġunijiet|pjan|lista|passi|affarijiet|punti|kompiti|miri|mistoqsijiet|ideat|temi
"""#,
"tr": #"""
list: (?:alışveriş |yapılacaklar |market |iş )?liste(?:m|miz|si|sini)?
bare: liste|listem|listemiz
points: bullet[ -]?point(?:s|ler)?|madde işaretleri|maddeler|madde madde
around: tamam|peki|şey|yani|ve|şimdi|ayrıca|lütfen|işte|bu|benim|bizim|senin|bir|yeni|kısa|küçük|şu|yarın|için|bugün|bana|bize|haftalık|yarınki|lazım|ihtiyacımız|var
make: yap|yapar|oluştur|yaz|ekle|hazırla
mine: benim|bizim|senin|bu|şu|listem|listemiz
keep: için|yarın|lazım
is: şu|şöyle|şunlar
for: (?!)
of: (?!)
and: ve|ya da|veya|ile
as: (?:liste olarak|liste halinde|liste şeklinde|madde madde|maddeler halinde)
goes: (?!)
talks: değil|çok|fazla|hala|hâlâ|artık|sadece|oldukça|gerçekten|eğer|çünkü|ama|ben|sen|o|biz|siz|onlar|ne|kim|nerede|teşekkürler|masada|masanın|bence
adj: uzun|kısa|hazır|boş|dolu|tamam|sıkıcı|büyük|küçük|iyi|kötü|yeni|eski|önemli|doğru|yanlış
need: (?:(?:bize|bana) (?:lazım olan(?:lar)?)|almamız gerekenler|almam gerekenler|ihtiyacımız olanlar)
ask: gönder|göster|ver|sana|size
filler: tamam|peki|yani|şey
art: bir|bu
ends: liste bitti|listenin sonu|liste sonu
number: numara|madde
n: bir,iki,üç,dört,beş,altı,yedi,sekiz,dokuz,on
o: birincisi|birinci|birinci olarak|ilk olarak|ilk önce|önce,ikincisi|ikinci|ikinci olarak,üçüncüsü|üçüncü|üçüncü olarak,dördüncüsü|dördüncü|dördüncü olarak,beşincisi|beşinci|beşinci olarak,altıncısı|altıncı,yedincisi|yedinci,sekizincisi|sekizinci,dokuzuncusu|dokuzuncu,onuncusu|onuncu
last: son olarak|sonuncusu
about: bu|şu|her|ilk|birinci|ikinci|son|benim|senin|bir
no: oldu|geldi|sınıf|kat|gün|sırada|ve|veya
announces: neden|sebep|plan|liste|adım|şey|nokta|görev|hedef|soru|fikir|konu
"""#,
"id": #"""
list: daftar(?: belanja| belanjaan| tugas| pekerjaan)?(?:ku| saya| kami| kita)?|daftarku
bare: daftar
points: bullet[ -]?points?|poin-poin|butir-butir
around: oke|okay|ok|baik|jadi|nah|dan|sekarang|juga|tolong|ini|inilah|berikut|adalah|kita|kami|saya|aku|butuh|perlu|membutuhkan|mau|ingin|punya|sebuah|satu|baru|singkat|sebagai|dalam|dengan|untuk|besok|hari|minggu|bisa
make: buat|buatkan|bikin|tulis|catat|tambahkan
mine: ini|itu
keep: butuh|perlu|membutuhkan|mau|untuk|ingin
is: adalah|yaitu|ialah|berisi
for: untuk
of: dari|dengan
and: dan|atau|serta
as: (?:sebagai daftar|dalam bentuk daftar|dalam daftar|sebagai poin-poin|dalam poin-poin|sebagai bullet points?)
goes: di|pada|ke|dari|dengan|untuk|dalam|atas|bawah
talks: tidak|bukan|juga|masih|sudah|hanya|sangat|terlalu|cukup|benar|jika|kalau|ketika|karena|tapi|tetapi|saya|aku|kamu|dia|kami|kita|mereka|apa|siapa|mana|bahwa|yang|terima|itu
adj: panjang|pendek|siap|kosong|penuh|lengkap|membosankan|besar|kecil|bagus|buruk|baru|lama|penting|benar|salah
need: (?:(?:kita|kami|saya|aku) (?:butuh|perlu|membutuhkan|harus(?: membeli)?|mau)(?: beli)?|ada)
ask: kirim|kirimkan|tunjukkan|beri|bisa|akan
filler: oke|okay|ok|baik|jadi|nah
art: sebagai|dalam|sebuah|dengan
ends: akhir daftar|daftar selesai|selesai daftar
number: nomor|poin
n: satu,dua,tiga,empat,lima,enam,tujuh,delapan,sembilan,sepuluh
o: pertama|pertama-tama,kedua,ketiga,keempat,kelima,keenam,ketujuh,kedelapan,kesembilan,kesepuluh
last: terakhir|akhirnya
about: yang|setiap|tiap|pertama|kedua|terakhir|itu
no: adalah|kali|kalinya|orang|tempat|dan|atau
announces: alasan|rencana|daftar|langkah|hal|poin|tugas|tujuan|pertanyaan|ide|topik
"""#,
"vi": #"""
list: danh sách(?: mua sắm| đi chợ| việc cần làm| công việc)?(?: của tôi| của mình| của chúng tôi| của chúng ta)?
bare: danh sách
points: bullet[ -]?points?|gạch đầu dòng|các gạch đầu dòng
around: okay|ok|được|rồi|vậy|và|bây|giờ|cũng|xin|hãy|đây|là|chúng|ta|tôi|mình|cần|muốn|có|một|mới|ngắn|sau|như|trong|với|cho|ngày|mai|hôm|nay|tuần|giúp|bạn|thể|các
make: làm|tạo|viết|lập|ghi|thêm
mine: này|đó
keep: cần|muốn|cho
is: là|gồm|bao gồm|như sau
for: cho
of: của|về
and: và|hoặc
as: (?:thành danh sách|dưới dạng danh sách|theo danh sách|dạng danh sách|thành gạch đầu dòng|theo gạch đầu dòng)
goes: trên|trong|ở|của|với|cho|từ|dưới|cạnh
talks: không|cũng|vẫn|đã|chỉ|rất|quá|khá|thật|nếu|khi|vì|nhưng|tôi|bạn|anh|chị|em|nó|họ|gì|ai|đâu|rằng|cảm|này
adj: dài|ngắn|xong|trống|đầy|chán|lớn|nhỏ|tốt|xấu|mới|cũ|đúng|sai
need: (?:(?:chúng ta|chúng tôi|tôi|mình) (?:cần|phải|muốn)(?: mua)?|cần mua|có)
ask: gửi|cho|đưa|sẽ|bạn
filler: okay|ok|được rồi|vậy|rồi
art: như|trong|một|với|các
ends: hết danh sách|kết thúc danh sách
number: số|điểm
n: một,hai,ba,bốn,năm,sáu,bảy,tám,chín,mười
o: thứ nhất|đầu tiên|trước tiên,thứ hai|thứ 2,thứ ba|thứ 3,thứ tư|thứ 4,thứ năm|thứ 5,thứ sáu|thứ 6,thứ bảy|thứ 7,thứ tám|thứ 8,thứ chín|thứ 9,thứ mười|thứ 10
last: cuối cùng
about: mỗi|các|những|cái|đầu|cuối
no: là|tuần|ngày|và|hoặc
announces: lý do|kế hoạch|danh sách|bước|điều|điểm|việc|mục tiêu|câu hỏi|ý tưởng|chủ đề
"""#,
"hi": #"""
list: (?:शॉपिंग |खरीदारी की |काम की |कामों की |टू डू )?(?:सूची|लिस्ट)
bare: सूची|लिस्ट
points: बुलेट[ -]?पॉइंट(?:स|्स)?|बिंदु
around: ठीक|है|तो|अच्छा|ओके|और|अब|भी|कृपया|यह|ये|यहाँ|यहां|हमें|मुझे|चाहिए|मेरी|हमारी|एक|नई|छोटी|कल|आज|के|लिए|की|हफ्ते|इस
make: बनाओ|बनाइए|बनाएं|बना|लिखो|लिखें
mine: मेरी|हमारी|यह|इस
keep: चाहिए|लिए|कल
is: है|में है|में हैं|में|यह है
for: (?!)
of: (?!)
and: और|या|तथा
as: (?:सूची के रूप में|लिस्ट के रूप में|सूची में|लिस्ट में|लिस्ट की तरह|सूची बनाकर)
goes: पर|से|को|का|के|की
talks: नहीं|बहुत|अभी|भी|सिर्फ|केवल|काफी|अगर|जब|क्योंकि|लेकिन|मैं|तुम|आप|वह|हम|वे|क्या|कौन|कहाँ|कि|जो|धन्यवाद|मेज|टेबल
adj: लंबी|लम्बी|छोटी|तैयार|खाली|पूरी|उबाऊ|बड़ी|अच्छी|बुरी|नई|पुरानी|सही|गलत
need: (?:हमें चाहिए|मुझे चाहिए|हमको चाहिए)
ask: भेजो|दिखाओ|दो
filler: ठीक है|तो|अच्छा|ओके
art: एक|यह
ends: सूची समाप्त|लिस्ट खत्म|सूची खत्म|लिस्ट समाप्त
number: नंबर|नम्बर|बिंदु
n: एक|वन,दो,तीन,चार,पाँच|पांच,छह|छः,सात,आठ,नौ,दस
o: पहला|पहले|पहली|सबसे पहले,दूसरा|दूसरे|दूसरी,तीसरा|तीसरे|तीसरी,चौथा|चौथे,पाँचवाँ|पांचवां,छठा,सातवाँ|सातवां,आठवाँ|आठवां,नौवाँ|नौवां,दसवाँ|दसवां
last: आखिर में|अंत में|आखिरी
about: यह|हर|पहला|दूसरा|आखिरी|मेरा
no: है|था|थी|थे|दिन|बार|स्थान|और|या
announces: कारण|योजना|सूची|लिस्ट|कदम|चीजें|चीज़ें|बातें|काम|लक्ष्य|सवाल|विचार|विषय
tail: है|हैं|चाहिए
"""#,
"ar": #"""
list: (?:ال)?قائم(?:ة|تي|تنا)(?: التسوق| المشتريات| المهام| الأشياء| تسوق| مشتريات| مهام)?
bare: قائمة|القائمة|قائمتي
points: نقاط|تعداد نقطي|بوليت بوينت[س]?
around: حسنا|حسناً|طيب|إذن|اذن|والآن|الآن|أيضا|أيضاً|من|فضلك|هذه|هنا|ها|هي|هو|نحتاج|أحتاج|احتاج|إلى|الى|أريد|نريد|لدينا|عندي|جديدة|قصيرة|التالية|كـ|في|مع|غدا|غداً|اليوم|الأسبوع|يمكنك|لي|لنا
make: اعمل|أنشئ|انشئ|اكتب|أضف|اصنع|جهز
mine: هذه|القائمة|قائمتي|قائمتنا
keep: نحتاج|أحتاج|احتاج|نريد|غدا|غداً
is: هي|تشمل|تتضمن|فيها
for: لـ?|من أجل
of: من|عن
and: و|أو
as: (?:كقائمة|على شكل قائمة|في قائمة|كنقاط|على شكل نقاط|بشكل قائمة)
goes: على|في|من|إلى|الى|مع|عن|تحت|فوق|بجانب
talks: ليست|ليس|لا|جدا|جداً|أيضا|أيضاً|فقط|إذا|اذا|عندما|لأن|لكن|أنا|أنت|هو|نحن|هم|ماذا|من|أين|أن|التي|الذي|شكرا|شكراً|كانت
adj: طويلة|قصيرة|جاهزة|فارغة|مليئة|كاملة|مملة|كبيرة|صغيرة|جيدة|سيئة|جديدة|قديمة|مهمة|صحيحة|خاطئة
need: (?:(?:نحن )?(?:نحتاج|أحتاج|احتاج)(?: إلى| الى| أن نشتري)?|نريد|أريد|يجب أن نشتري|ينقصنا)
ask: أرسل|ارسل|أرني|أعطني|سأرسل|هل
filler: حسنا|حسناً|طيب|إذن|اذن
art: في|هذه
ends: نهاية القائمة|انتهت القائمة|انتهى القائمة
number: رقم|النقطة|نقطة
n: واحد|1|١,اثنان|اثنين|٢,ثلاثة|٣,أربعة|اربعة|٤,خمسة|٥,ستة|٦,سبعة|٧,ثمانية|٨,تسعة|٩,عشرة|١٠
o: أولا|أولاً|اولا|اولاً|أولًا|اولًا,ثانيا|ثانياً|ثانيًا,ثالثا|ثالثاً|ثالثًا,رابعا|رابعاً|رابعًا,خامسا|خامساً|خامسًا,سادسا|سادساً|سادسًا,سابعا|سابعاً|سابعًا,ثامنا|ثامناً|ثامنًا,تاسعا|تاسعاً|تاسعًا,عاشرا|عاشراً|عاشرًا
last: أخيرا|أخيراً|اخيرا|وأخيرا|وأخيراً|أخيرًا|وأخيرًا
about: هذه|هذا|كل|أول|آخر|بعض
no: كان|كانت|هو|هي|مرة|يوم|أو
announces: أسباب|خطة|قائمة|خطوات|أشياء|نقاط|مهام|أهداف|أسئلة|أفكار|مواضيع
"""#,
"fa": #"""
list: لیست(?: خرید| کارها)?(?: من| ما|م)?|فهرست(?: خرید)?(?: من| ما)?
bare: لیست|فهرست
points: بولت[ ‌-]?پوینت|نکته‌ها|موارد
around: باشه|خب|خوب|پس|و|حالا|الان|هم|لطفا|لطفاً|این|اینجا|ما|من|به|نیاز|داریم|دارم|می‌خواهم|یک|یه|جدید|کوتاه|زیر|به‌عنوان|در|با|برای|فردا|امروز|هفته
make: بساز|درست|بنویس|کن|اضافه|تهیه
mine: این|من|ما
keep: نیاز|داریم|برای|فردا
is: اینه|این است|شامل|عبارت است از
for: برای
of: از|با
and: و|یا
as: (?:به صورت لیست|به‌صورت لیست|به شکل لیست|به عنوان لیست|به‌عنوان لیست|لیست‌وار|در لیست)
goes: روی|در|از|به|با|برای|زیر|کنار
talks: نیست|خیلی|هنوز|هم|فقط|واقعا|واقعاً|اگر|وقتی|چون|ولی|اما|من|تو|او|ما|شما|آنها|چه|کی|کجا|که|ممنون|بود
adj: طولانی|بلند|کوتاه|آماده|خالی|پر|کامل|بزرگ|کوچک|خوب|بد|جدید|قدیمی|مهم|درست|غلط
need: (?:(?:ما |من )?(?:نیاز داریم به|نیاز دارم به|لازم داریم|لازم دارم)|باید بخریم|باید بخرم)
ask: بفرست|نشان|بده
filler: باشه|خب|خوب|پس
art: یک|یه|این|در
ends: پایان لیست|لیست تمام|پایان فهرست
number: شماره|مورد
n: یک|۱,دو|۲,سه|۳,چهار|۴,پنج|۵,شش|۶,هفت|۷,هشت|۸,نه|۹,ده|۱۰
o: اول|اولا|اولاً|نخست,دوم|دوما|دوماً,سوم|سوما|سوماً,چهارم,پنجم,ششم,هفتم,هشتم,نهم,دهم
last: در آخر|در پایان|آخر
about: این|آن|هر|اولین|آخرین
no: بود|است|شد|بار|نفر|روز|و|یا
announces: دلیل|برنامه|لیست|قدم|مرحله|چیز|نکته|کار|هدف|سوال|سؤال|ایده|موضوع
tail: است|هست|هستند
"""#,
    ]
}
