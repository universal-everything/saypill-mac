import Foundation

/// "In Spanish, …" or "Translate into Spanish: …" at the start of a dictation: everything after it comes out in that language.
/// Works in every language SayPill understands, whatever language it thinks it hears. No system calls, so it can be tested.
struct SpokenCommand: Equatable {
    /// Such as "es".
    let target: String
    /// The language the command was given in.
    let language: String
    /// What the user wants to say.
    let rest: String
    /// "Translate into …", which can't be just a sentence about a language.
    var isOrder = false

    /// `available`: languages this Mac can translate into. `isBeginning`: the user is still talking, so nothing has to follow yet.
    /// `alone`: the language of an order that was followed by a pause. Speech models often leave out the comma, in most languages nearly always.
    static func find(in text: String, available: Set<String>, isBeginning: Bool = false, alone: String? = nil) -> SpokenCommand? {
        let whole = text.trimmingCharacters(in: .whitespacesAndNewlines), isQuoted = whole.first.map(Quotes.all.contains) ?? false
        let text = isQuoted ? String(whole.dropFirst()).trimmingCharacters(in: .whitespaces) : whole, start = String(text.prefix(120))
        for grammar in grammars {
            guard let (target, length, isOrder, hasObject) = grammar.match(start), available.contains(target) else { continue }
            var after = text.dropFirst(length).drop(while: \.isWhitespace)
            if isQuoted, let next = after.first, Quotes.all.contains(next) { after = after.dropFirst().drop(while: \.isWhitespace) }  // only the order was in quotation marks
            // Speech models like to write what follows as a quotation: "In English: “I’m coming tomorrow.”"
            let said = String(after.drop { $0.isWhitespace || breaks.contains($0) }), rest = Quotes.remove(around: said)
            let hasPause = grammar.code == "th" && text.dropFirst(length).first?.isWhitespace == true
            let isApart = hasPause || alone == target || alone == anything || (after.first.map { breaks.contains($0) || Quotes.all.contains($0) && rest.first != $0 } ?? isBeginning)
            if rest.isEmpty {
                guard isBeginning, isApart else { return nil }
                return SpokenCommand(target: target, language: grammar.code, rest: "")
            }
            guard rest.contains(where: \.isLetter) else { return nil }
            let first = String(rest.prefix { !".!?。।！？؟\n".contains($0) }), isQuestion = rest.dropFirst(first.count).first.map { "?？؟".contains($0) } ?? false
            if isOrder {
                // "Translate into Spanish and send it to Ana" is for someone else, and so is "Translate this into Spanish. Thanks!"
                if grammar.and.matches(first) || hasObject && rest.split(whereSeparator: \.isWhitespace).count < 3 && Translation.isLatin(String(rest)) { return nil }
            } else {
                // "In German, we say …" is about the language. "In German: That means we'll be late" isn't.
                let isSure = after.first.map { stops.contains($0) || Quotes.all.contains($0) } ?? false
                if grammar.talks(first, within: !isApart ? .max : isSure ? 0 : 2) { return nil }
                if !isApart, skills[grammar.code]?.matches(first) == true { return nil }
                guard isApart || grammar.starts?.matches(first) == true || isQuestion && grammar.asks?.matches(first) == true else { return nil }
            }
            return SpokenCommand(target: target, language: grammar.code, rest: rest.prefix(1).uppercased(with: grammar.code == "tr" ? Locale(identifier: "tr") : nil) + rest.dropFirst(), isOrder: isOrder)
        }
        return nil
    }
    /// The language of what follows. A few words could be many languages, but most people give the command in the one they go on in.
    static func source(of rest: String, _ command: SpokenCommand, chosen: SpokenLanguage) -> String? {
        let letters = rest.filter(\.isLetter).count
        if chosen == .auto, command.language != command.target, letters < (Translation.isLatin(rest) ? 25 : 8), ChatLanguage.isAlready(rest, in: command.language) { return command.language }
        return ChatLanguage.spoken(rest, chosen: chosen, own: [command.language] + Translation.ownLanguages)
    }
    /// Quotation marks around everything the user said, or what is left of them. Those around a name or a word in it stay.
    enum Quotes {
        static let all: Set<Character> = ["\"", "„", "“", "”", "«", "»", "「", "」", "『", "』", "‹", "›", "‚"]
        /// Also apostrophes, so these only count as a pair.
        private static let single: Set<Character> = ["'", "‘", "’"]
        private static let ends: Set<Character> = [".", "!", "?", "…", "。", "।", "！", "？", "؟"]

        static func remove(around text: String) -> String {
            let letters = Array(text.trimmingCharacters(in: .whitespacesAndNewlines))
            guard let first = letters.first else { return "" }
            let last = letters.lastIndex { !$0.isWhitespace && !ends.contains($0) && $0 != "," && $0 != "،" } ?? 0
            if single.contains(first) || first == "‚", last > 0, single.contains(letters[last]) { return without([0, last], letters) }
            // Which belong together. The same mark can open in one language and close in another, so its place decides.
            var open: [Int] = [], pairs: [Int: Int] = [:], alone: [Int] = []
            for i in letters.indices where all.contains(letters[i]) {
                let before = i > 0 ? letters[i - 1] : " ", next = i + 1 < letters.count ? letters[i + 1] : " "
                let opens = if i == 0 { true } else if i >= last { false } else if "「『„‚".contains(letters[i]) { true } else if "」』".contains(letters[i]) { false }
                    else if before.isWhitespace, next.isWhitespace { letters[i] == "«" } else { before.isWhitespace || "([".contains(before) }
                if opens { open.append(i) } else if let start = open.popLast() { pairs[start] = i } else { alone.append(i) }
            }
            var gone: [Int] = []
            if all.contains(first) {
                if let end = pairs[0] { if end >= last || isSentence(letters, end) { gone = [0, end] } } else { gone = [0] }
            }
            // 27" is a size.
            if let end = alone.last, end >= last, !(letters[end] == "\"" && letters[end - 1].isNumber) { gone.append(end) }
            return gone.isEmpty ? String(letters) : without(gone, letters)
        }
        /// “Are you coming?” That is all in quotation marks, unlike “Are you coming?” in the middle of a sentence.
        private static func isSentence(_ letters: [Character], _ end: Int) -> Bool {
            let next = end + 1 < letters.count ? letters[end + 1] : " "
            guard ends.contains(letters[end - 1]) || ends.contains(next) else { return false }
            return letters[(end + 1)...].first { !$0.isWhitespace && !ends.contains($0) }.map { !$0.isLowercase && ($0.isLetter || $0.isNumber || all.contains($0)) } ?? true
        }
        private static func without(_ gone: [Int], _ letters: [Character]) -> String {
            var new: [Character] = []
            for (i, letter) in letters.enumerated() {
                if gone.contains(i) { if i > 0 { while new.last?.isWhitespace == true { new.removeLast() } } }
                else if gone.contains(i - 1), i > 1, letter == ".", new.last.map(ends.contains) ?? false { continue }  // “I’m coming.”.
                else { new.append(letter) }
            }
            return String(new).trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }
    /// The language of an order that isn't set apart in `text`, if there was a pause after it in the sound. `hear` is only asked when it matters.
    /// A few words alone are easily taken for another language. Then it counts that the user's own words begin right after the pause.
    static func alone(in text: String, _ samples: [Float], available: Set<String>, hear: ([Float]) async -> String?) async -> String? {
        func find(_ text: String, _ isBeginning: Bool, _ alone: String?) -> SpokenCommand? { Self.find(in: text, available: available, isBeginning: isBeginning, alone: alone) }
        guard find(text, false, nil) == nil, let command = find(text, false, anything) else { return nil }
        let target = command.target
        for cut in pauses(in: samples) {
            if let first = await hear(Array(samples[..<cut])), let order = find(first, true, nil), order.target == target, order.rest.isEmpty { return target }
            if let rest = await hear(Array(samples[cut...].prefix(5 * 16_000))), isSame(rest, command.rest) { return target }
        }
        return nil
    }
    private static let anything = "*"
    /// Only the first word or so.
    private static func isSame(_ a: String, _ b: String) -> Bool {
        func start(_ text: String) -> [Character] { Array(text.lowercased().filter { $0.isLetter || $0.isNumber }.prefix(7)) }
        let a = start(a), b = start(b)
        return a.count > 1 && b.count > 1 && a.difference(from: b).insertions.count <= 2 && a.first == b.first
    }
    /// Where the user paused near the beginning, the longest pause first: samples up to its middle. An order in front of it was said on its own.
    /// Measured in January 2027 with 145 orders in 30 languages, each followed by a pause: 142 were understood, and 108 by the text alone.
    public static func pauses(in samples: [Float]) -> [Int] {
        let step = 160, shortest = 14  // hundredths of a second
        let loud = stride(from: 0, to: min(samples.count, 5 * 16_000) - step, by: step).map { at in 10 * log10(samples[at..<at + step].reduce(Float(1e-10)) { $0 + $1 * $1 } / Float(step)) }
        guard loud.count > 50 else { return [] }
        let order = loud.sorted(), high = order[order.count * 9 / 10], low = max(order[order.count / 20], high - 45), limit = low + 0.3 * (high - low)
        guard high - low > 10, let begin = loud.firstIndex(where: { $0 > limit }) else { return [] }
        var found: [(from: Int, length: Int)] = [], from: Int?
        for i in begin..<loud.count {
            if loud[i] <= limit { from = from ?? i } else if let start = from { if i - start >= shortest { found.append((start, i - start)) }; from = nil }
        }
        return found.filter { $0.from - begin > 25 && $0.from - begin < 350 }.sorted { $0.length > $1.length }.prefix(2).map { ($0.from + $0.length / 2) * step }
    }
    /// After these, nobody goes on with a sentence about the language. A comma can also stand in one.
    private static let stops: Set<Character> = [".", ":", "!", "?", "…", "。", "।", "：", "！", "？", "؟"]
    private static let breaks: Set<Character> = [",", ".", ":", ";", "!", "?", "…", "-", "–", "—", "、", "。", "।", "，", "：", "；", "！", "？", "،", "؛", "؟"]

    /// "In English I speak badly." Without a comma, such a sentence starts like a command.
    private static let skills: [String: NSRegularExpression] = [
        "en": "speak|talk|read|write|understand|learn", "de": "sprech|lese|schreib|versteh|lerne", "fr": "parl|lis|écri|compren|appren", "es": "habl|leo|escrib|entiend|aprend", "it": "parl|legg|scriv|capisc|impar", "pt": "fal|leio|escrev|entend|aprend", "nl": "spreek|praat|lees|schrijf|begrijp|leer",
        "pl": "mówi|czyta|pisz|rozumi|ucz", "el": "μιλ|διαβάζ|γράφ|καταλαβ|μαθαίν", "ar": "أتحدث|أتكلم|أقرأ|أكتب|أفهم|أتعلم", "ja": "話|読|書|理解|勉強", "zh": "说|說|读|讀|写|寫|理解|学|學", "vi": "nói|đọc|viết|hiểu|học", "ko": "말하|읽|쓰|이해|배우", "bg": "говор|чета|пиш|разбир|уч", "hr": "govor|čita|piš|razumi|uči",
        "cs": "mluv|čtu|píš|rozum|uč", "da": "taler|læser|skriver|forstår|lærer", "et": "räägi|loen|kirjuta|mõista|õpi", "fi": "puhu|lue|kirjoit|ymmärr|opi", "hu": "beszél|olvas|ír|ért|tanul", "lv": "runā|las|rakst|saprot|māc", "lt": "kalb|skait|raš|suprant|mok", "mt": "nitkellem|naqra|nikteb|nifhem|nitgħallem",
        "ro": "vorb|cit|scri|înțeleg|învăț", "ru": "говор|чита|пиш|понима|уч", "sk": "hovor|číta|píš|rozum|uč", "sl": "govor|bere|piš|razum|uči", "sv": "pratar|talar|läser|skriver|förstår|lär", "uk": "говор|розмовля|чита|пиш|розумі|вч",
        "tr": "konuş|oku|yaz|anl|öğren", "hi": "बोल|बात|पढ़|लिख|समझ|सीख", "id": "bicara|berbicara|baca|membaca|tulis|menulis|mengerti|paham|belajar", "nb": "snakker|prater|leser|skriver|forstår|lærer", "fa": "حرف|صحبت|می[\u{200C} ]?(?:خوان|نویس|فهم)|یاد", "sr": "говор|прича|чита|пиш|разум|уч|govor|priča|čita|piš|razum|uč", "th": "พูด|อ่าน|เขียน|เข้าใจ|เรียน"
    ].mapValues { try! NSRegularExpression(pattern: "(?<![\\p{Latin}\\p{Cyrillic}\\p{Greek}\\p{Arabic}\\p{Devanagari}\\p{M}])(?:\($0))", options: [.caseInsensitive]) }

    /// The order of the names in every grammar.
    static let targets = ["en", "de", "fr", "es", "it", "pt", "nl", "pl", "ar", "ja", "zh", "vi", "ko", "da", "sv", "nb", "fi", "ru", "uk", "tr", "hi", "id", "th", "he", "ms", "bg", "cs", "el", "et", "hr", "hu", "lt", "lv", "ro", "sk", "sl"]

    struct Grammar: @unchecked Sendable {
        let code: String, isSpaced: Bool
        fileprivate let and: NSRegularExpression, talk: NSRegularExpression?, starts: NSRegularExpression?, asks: NSRegularExpression?
        private let short: NSRegularExpression, orders: [NSRegularExpression], names: [NSRegularExpression]

        /// `forms`: how "in Spanish" is said, with % for the name. `verbs`: "translate". `objects`: "this". `and`: what continues an order to someone else.
        /// `talk`: someone speaks about the language. `starts` and `asks`: beginnings of a sentence or a question, for speech models that leave out the comma.
        init(_ code: String, forms: String, verbs: String, objects: String, please: String, and: String, names: String, talk: String? = nil, starts: String? = nil, asks: String? = nil) {
            func regex(_ pattern: String) -> NSRegularExpression { try! NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) }
            let list = names.split(separator: ",").map { "(?:\($0))" }
            precondition(list.count == SpokenCommand.targets.count, "names in \(code): \(list.count)")
            let spaced = !["ja", "zh", "ko", "th"].contains(code), gap = spaced ? "\\s+" : "\\s*", end = spaced ? "(?![\\p{L}\\p{M}\\p{N}])" : ""
            func open(_ part: String) -> String { part.replacingOccurrences(of: " ?", with: "\\s*").replacingOccurrences(of: " ", with: gap) }
            let form = "(?<form>\(open(forms).replacingOccurrences(of: "%", with: "(?:\(list.joined(separator: "|")))")))", ask = "(?:(?:\(open(please)))[,]?\(gap))*", asked = "(?:,?\(gap)(?:\(open(please))))?"
            let verb = "(?:\(open(verbs)))", object = "(?<it>(?:\(open(objects)))\(gap))?"
            self.code = code; isSpaced = spaced
            short = regex("^\(ask)\(form)\(asked)\(end)")
            orders = ["^\(ask)\(verb)\(gap)\(object)\(ask)\(form)\(asked)\(end)", "^\(ask)\(object)\(form)\(gap)\(ask)\(verb)\(asked)\(end)", "^\(ask)\(object)\(verb)\(gap)\(form)\(asked)\(end)"].map(regex)
            self.names = list.map { regex("^\(open(forms).replacingOccurrences(of: "%", with: $0))$") }
            func beginning(_ words: String?) -> NSRegularExpression? { words.map { regex("^(?:\(open($0)))\(end)") } }
            self.and = beginning(and)!; self.starts = beginning(starts); self.asks = beginning(asks)
            self.talk = talk.map { regex("(?<![\\p{L}\\p{N}])(?:\(open($0)))\(end)") }
        }

        /// Someone speaks about the language, with at most so many words in front of it: "In Spanish, this is called …".
        /// Further back, the same words belong to what they want to say: "In Spanish, I wanted to tell you how much this means to me."
        fileprivate func talks(_ text: String, within most: Int) -> Bool {
            guard let talk, let found = talk.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)), let range = Range(found.range, in: text) else { return false }
            if !isSpaced { return most > 0 }  // there, these words come last
            return text[..<range.lowerBound].split(whereSeparator: \.isWhitespace).count <= most
        }

        fileprivate func match(_ text: String) -> (target: String, length: Int, isOrder: Bool, hasObject: Bool)? {
            let all = NSRange(text.startIndex..., in: text)
            for (n, pattern) in (orders + [short]).enumerated() {
                guard let found = pattern.firstMatch(in: text, range: all), let range = Range(found.range, in: text), let form = Range(found.range(withName: "form"), in: text) else { continue }
                let said = String(text[form])
                guard let i = names.firstIndex(where: { $0.matches(said) }) else { continue }
                let isOrder = n < orders.count
                return (SpokenCommand.targets[i], text[range].count, isOrder, isOrder && found.range(withName: "it").location != NSNotFound)
            }
            return nil
        }
    }

    static let grammars: [Grammar] = [
        Grammar("en", forms: "(?:in|into|to) %", verbs: "translate|translation", objects: "(?:this|that|it|everything|the following|the rest)(?: text| message| sentence)?", please: "please|now|okay|ok", and: "and|or|but|because|if",
                names: "English,German,French,Spanish,Italian,Portuguese,Dutch,Polish,Arabic,Japanese,Chinese|Mandarin,Vietnamese,Korean,Danish,Swedish,Norwegian,Finnish,Russian,Ukrainian,Turkish,Hindi,Indonesian,Thai,Hebrew,Malay,Bulgarian,Czech,Greek,Estonian,Croatian,Hungarian,Lithuanian,Latvian,Romanian,Slovak|Slovakian,Slovenian|Slovene",
                talk: "(?:we|you|they|people|i|one)(?: would| can| often| usually)? (?:say|call|use)|(?:is|are|it’s|it's) called|means?|(?:the|a|this) words?|translat\\p{L}*|pronounc\\p{L}*|grammar|verbs?|nouns?",
                starts: "i’m|i'm|i’ll|i'll|i will|i am|i have|i need|i can|we are|we’re|we're|we’ll|we'll|we will|hi|hey|hello|dear|good morning|good evening|thanks|thank you|please|let’s|let's|see you", asks: "can|could|would|will|do|does|did|are|is|have|has|what|when|where|how|why|who|shall|should|may"),
        Grammar("de", forms: "(?:auf|in|ins|im|nach)(?: die| das)? %(?:e|en|er|es)?(?: Sprache)?", verbs: "übersetz(?:e|en|t|ung)?", objects: "das|dies|dieses|es|alles|folgendes|den Rest|das Folgende|den Text|die Nachricht|diesen Text|diese Nachricht|diesen Satz", please: "bitte|jetzt|okay|ok|mal", and: "und|oder|aber|weil|wenn|damit",
                names: "Englisch,Deutsch,Französisch,Spanisch,Italienisch,Portugiesisch,Niederländisch|Holländisch,Polnisch,Arabisch,Japanisch,Chinesisch|Mandarin,Vietnamesisch,Koreanisch,Dänisch,Schwedisch,Norwegisch,Finnisch,Russisch,Ukrainisch,Türkisch,Hindi,Indonesisch,Thailändisch|Thai,Hebräisch,Malaiisch|Malaysisch,Bulgarisch,Tschechisch,Griechisch,Estnisch,Kroatisch,Ungarisch,Litauisch,Lettisch,Rumänisch,Slowakisch,Slowenisch",
                talk: "(?:sagt|nennt|schreibt|spricht|benutzt|verwendet) man|sag(?:e|en) (?:ich|wir)|hei(?:ß|ss)t|bedeutet|(?:das|ein|dieses) Wort|Wörter|Grammatik|Verb(?:en)?|Aussprache|übersetzt",
                starts: "ich|wir|du|er|sie|hallo|hi|hey|moin|servus|liebe|lieber|guten (?:Morgen|Tag|Abend)|danke|vielen Dank|bitte|bis (?:morgen|später|bald|dann|gleich)|das ist|es ist", asks: "kann|kannst|können|könnt|könntest|könnten|könntet|hast|habt|haben|hättest|willst|wollt|wollen|soll|sollen|sollte|bist|seid|sind|ist|darf|magst|möchtest|kommst|kommt|gehst|weißt|was|wann|wo|wie|warum|wer|welche|welcher|welches|wohin"),
        Grammar("fr", forms: "(?:en|vers le|au) %|(?:vers l|à l)[’'] ?%", verbs: "tradui(?:s|re|sez|t)|traduction", objects: "ça|ceci|cela|ce qui suit|ce texte|ce message|le texte|tout|la suite", please: "s[’']il te plaît|s[’']il vous plaît|maintenant|ok", and: "et|ou|mais|parce que|si",
                names: "anglais,allemand,français,espagnol,italien,portugais,néerlandais|hollandais,polonais,arabe,japonais,chinois|mandarin,vietnamien,coréen,danois,suédois,norvégien,finnois|finlandais,russe,ukrainien,turc,hindi,indonésien,thaï|thaïlandais,hébreu,malais,bulgare,tchèque,grec,estonien,croate,hongrois,lituanien,letton,roumain,slovaque,slovène",
                talk: "on (?:dit|appelle|utilise|écrit)|(?:ça )?s[’']appelle|veut dire|signifie|le mot|les mots|grammaire|verbes?|prononc\\p{L}*",
                starts: "je|j[’'](?:ai|arrive|arriverai|irai)|nous|demain|aujourd[’']hui|bonjour|bonsoir|salut|coucou|merci|cher|chère|est-ce que|peux-tu|pouvez-vous|à demain|à bientôt"),
        Grammar("es", forms: "(?:en|al|a) %", verbs: "tradu(?:ce|cir|zca|zcan|cción)(?:lo|la|me)?|tradúce(?:lo|la|me)", objects: "esto|eso|todo|lo siguiente|este texto|este mensaje|el texto|el mensaje", please: "por favor|ahora|vale", and: "y|e|o|pero|porque|si",
                names: "inglés,alemán,francés,español|castellano,italiano,portugués,neerlandés|holandés,polaco,árabe,japonés,chino|mandarín,vietnamita,coreano,danés,sueco,noruego,finlandés|finés,ruso,ucraniano,turco,hindi,indonesio,tailandés,hebreo,malayo,búlgaro,checo,griego,estonio,croata,húngaro,lituano,letón,rumano,eslovaco,esloveno",
                talk: "se (?:dice|llama|escribe|usa)|decimos|significa|quiere decir|la palabra|las palabras|gramática|verbos?|pronunci\\p{L}*",
                starts: "yo|mañana|hoy|hola|buenos días|buenas|gracias|querido|querida|estoy|voy|llego|llegaré|puedes|podrías|nos vemos|hasta"),
        Grammar("it", forms: "(?:in|a|al) %|all[’'] ?%", verbs: "tradu(?:ci|cilo|cila|rre|ca|cete|zione)", objects: "questo|quello|tutto|quanto segue|questo testo|questo messaggio|il testo|il messaggio", please: "per favore|per piacere|adesso|ora|ok", and: "e|ed|o|ma|perché|se",
                names: "inglese,tedesco,francese,spagnolo,italiano,portoghese,olandese|nederlandese,polacco,arabo,giapponese,cinese|mandarino,vietnamita,coreano,danese,svedese,norvegese,finlandese,russo,ucraino,turco,hindi,indonesiano,thailandese|tailandese,ebraico,malese,bulgaro,ceco,greco,estone,croato,ungherese,lituano,lettone,rumeno|romeno,slovacco,sloveno",
                talk: "si (?:dice|chiama|scrive|usa)|diciamo|significa|vuol dire|la parola|le parole|grammatica|verb[oi]|pronunci\\p{L}*",
                starts: "io|domani|oggi|ciao|buongiorno|buonasera|grazie|caro|cara|sono|arrivo|puoi|potresti|ci vediamo|a domani"),
        Grammar("pt", forms: "(?:em|para|para o|ao) %", verbs: "tradu(?:z|za|zir|zam|ção)", objects: "isto|isso|tudo|o seguinte|este texto|esse texto|esta mensagem|essa mensagem|o texto|a mensagem", please: "por favor|se faz favor|agora|ok", and: "e|ou|mas|porque|se",
                names: "inglês,alemão,francês,espanhol|castelhano,italiano,português,holandês|neerlandês,polaco|polonês|polonés,árabe,japonês,chinês|mandarim,vietnamita,coreano,dinamarquês,sueco,norueguês,finlandês,russo,ucraniano,turco,hindi,indonésio,tailandês,hebraico,malaio,búlgaro,tcheco|checo,grego,estoniano|estónio|estônio,croata,húngaro,lituano,letão,romeno,eslovaco,esloveno",
                talk: "(?:se diz|diz-se|dizemos|chama-se|se chama|usa-se)|significa|quer dizer|a palavra|as palavras|gramática|verbos?|pronúncia",
                starts: "eu|amanhã|hoje|olá|oi|bom dia|boa tarde|boa noite|obrigado|obrigada|querido|querida|estou|vou|chego|podes|você pode|pode|até"),
        Grammar("nl", forms: "(?:in het|naar het|in|naar) %", verbs: "vertaal|vertalen|vertaling", objects: "dit|dat|het|alles|het volgende|deze tekst|dit bericht|de tekst", please: "alsjeblieft|alstublieft|graag|nu|oké", and: "en|of|maar|omdat|als",
                names: "Engels,Duits,Frans,Spaans,Italiaans,Portugees,Nederlands|Hollands,Pools,Arabisch,Japans,Chinees|Mandarijn,Vietnamees,Koreaans,Deens,Zweeds,Noors,Fins,Russisch,Oekraïens,Turks,Hindi,Indonesisch,Thai|Thais,Hebreeuws,Maleis,Bulgaars,Tsjechisch,Grieks,Ests|Estisch|Estlands,Kroatisch,Hongaars,Litouws,Lets,Roemeens,Slowaaks,Sloveens",
                talk: "(?:zeg|zegt|noem|noemt|schrijf|zeggen) (?:je|men|we)|heet|betekent|het woord|woorden|grammatica|werkwoord\\p{L}*|uitspraak",
                starts: "ik|wij|we|morgen|vandaag|hallo|hoi|hé|goedemorgen|goedemiddag|goedenavond|dank je|bedankt|beste|lieve|kun je|kan je|tot"),
        Grammar("pl", forms: "(?:po|na|w)(?: języku?)? %\\p{L}*", verbs: "przetłumacz(?:cie|yć)?|tłumacz(?:enie)?", objects: "to|wszystko|następujący tekst|ten tekst|tę wiadomość", please: "proszę|teraz|ok", and: "i|oraz|lub|albo|ale|bo|jeśli",
                names: "angielsk,niemieck,francusk,hiszpańsk,włosk,portugalsk,niderlandzk|holendersk,polsk,arabsk,japońsk,chińsk,wietnamsk,koreańsk,duńsk,szwedzk,norwesk,fińsk,rosyjsk,ukraińsk,tureck,hindi|hinduk,indonezyjsk,tajsk,hebrajsk,malajsk,bułgarsk,czesk,greck,estońsk,chorwack,węgiersk,litewsk,łotewsk,rumuńsk,słowack,słoweńsk",
                talk: "mówi się|mówimy|nazywa się|znaczy|oznacza|słow[oa]|gramatyk\\p{L}*|czasownik\\p{L}*",
                starts: "ja|jutro|dzisiaj|dziś|cześć|hej|dzień dobry|dobry wieczór|dziękuję|dzięki|jestem|będę|czy|możesz|do zobaczenia|do jutra"),
        Grammar("el", forms: "(?:στα|σε) %", verbs: "μετάφρασε|μεταφράστε|μετέφρασε|μετάφραση", objects: "αυτό|το|όλα|το παρακάτω|το κείμενο|το μήνυμα", please: "παρακαλώ|τώρα|οκ", and: "και|ή|αλλά|γιατί|αν",
                names: "αγγλικά,γερμανικά,γαλλικά,ισπανικά,ιταλικά,πορτογαλικά,ολλανδικά,πολωνικά,αραβικά,ιαπωνικά|γιαπωνέζικα,κινέζικα|κινεζικά,βιετναμέζικα|βιετναμικά,κορεάτικα|κορεατικά,δανέζικα|δανικά,σουηδικά|σουηδέζικα,νορβηγικά,φινλανδικά,ρωσικά|ρώσικα,ουκρανικά|ουκρανέζικα,τουρκικά|τούρκικα,χίντι,ινδονησιακά,ταϊλανδικά|ταϊλανδέζικα,εβραϊκά,μαλαισιανά|μαλαϊκά,βουλγαρικά|βουλγάρικα,τσεχικά|τσέχικα,ελληνικά,εσθονικά,κροατικά|κροάτικα,ουγγρικά|ουγγαρέζικα,λιθουανικά,λετονικά,ρουμανικά|ρουμάνικα,σλοβακικά|σλοβάκικα,σλοβενικά|σλοβένικα",
                talk: "λέμε|λένε|λέγεται|σημαίνει|η λέξη|λέξεις|γραμματική",
                starts: "εγώ|αύριο|σήμερα|γεια|καλημέρα|καλησπέρα|ευχαριστώ|είμαι|θα|μπορείς|μπορείτε|τα λέμε"),
        Grammar("ar", forms: "(?:ب|إلى |الى |ل)(?:اللغة |للغة )?(?:ال|ل)?%ة?", verbs: "ترجم|ترجمي|ترجموا|ترجمة", objects: "هذا|هذه|ذلك|ما يلي|النص|هذا النص|هذه الرسالة", please: "من فضلك|لو سمحت|رجاء|الآن", and: "و|أو|لكن|لأن",
                names: "[إا]نجليزي|[إا]نكليزي,[أا]لماني,فرنسي,[إا]سباني,[إا]يطالي,برتغالي,هولندي,بولندي,عربي,ياباني,صيني,فيتنامي,كوري,دنماركي|دانمركي|دانماركي|دنمركي,سويدي,نرويجي,فنلندي,روسي,[أا]وكراني,تركي,هندي,[إا]ندونيسي,تايلاندي|تايلندي,عبري,ماليزي|ملايوي|مالاوي,بلغاري,تشيكي,يوناني,[إا]ستوني,كرواتي,مجري|هنغاري,ليتواني,لاتفي,روماني,سلوفاكي,سلوفيني|سلوفاني",
                talk: "نقول|يقال|يقولون|تعني|يعني|كلمة|الكلمات",
                starts: "أنا|غدا|غدًا|اليوم|مرحبا|مرحبًا|السلام عليكم|صباح الخير|مساء الخير|شكرا|شكرًا|هل|سوف|سأ\\p{L}+|أراك"),
        Grammar("ja", forms: "%(?:で|に|へ)", verbs: "(?:翻訳|訳)(?:してください|して|する|せよ|お願いします)?|訳してください|訳して", objects: "これを|それを|次を|以下を|次の文を|この文を", please: "お願いします|ください|今", and: "そして|それから",
                names: "英語,ドイツ語,フランス語,スペイン語,イタリア語,ポルトガル語,オランダ語,ポーランド語,アラビア語,日本語,中国語,ベトナム語,韓国語,デンマーク語,スウェーデン語,ノルウェー語,フィンランド語,ロシア語,ウクライナ語,トルコ語,ヒンディー語,インドネシア語,タイ語,ヘブライ語,マレー語,ブルガリア語,チェコ語,ギリシャ語|ギリシア語,エストニア語,クロアチア語,ハンガリー語,リトアニア語,ラトビア語,ルーマニア語,スロバキア語|スロヴァキア語,スロベニア語|スロヴェニア語",
                talk: ".*(?:と言い|と言う|といい|という|意味|単語|発音)",
                starts: "明日|今日|昨日|今から|来週|私|僕|俺|こんにちは|こんばんは|おはよう|ありがとう|すみません|ごめん|お疲れ|もしもし|また明日"),
        Grammar("zh", forms: "(?:用|以|成|为|為|到)(?:%)[语語文话話]", verbs: "(?:翻译|翻譯|译|譯|翻)", objects: "(?:把|将|將)?(?:这个|這個|这|這|以下|下面)(?:的)?(?:内容|內容|句子|话|話|文字)?", please: "请|請|现在|現在|麻烦|麻煩", and: "然后|然後|并且|並且|和",
                names: "英,德,法,西班牙,意大利|義大利,葡萄牙,荷[兰蘭],波[兰蘭],阿拉伯,日|日本,中|[汉漢]|普通|[国國],越南,[韩韓]|[韩韓][国國]|朝[鲜鮮],丹[麦麥],瑞典,挪威,芬[兰蘭],俄|俄[罗羅]斯,[乌烏]克[兰蘭],土耳其,印地|印度,印尼|印度尼西[亚亞],泰|泰[国國],希伯[来來],[马馬][来來],保加利[亚亞],捷克,希[腊臘],[爱愛]沙尼[亚亞],克[罗羅]地[亚亞]|克[罗羅][埃艾]西[亚亞],匈牙利,立陶宛,拉[脱脫][维維][亚亞],[罗羅][马馬]尼[亚亞],斯洛伐克,斯洛文尼[亚亞]|斯洛[维維]尼[亚亞]",
                talk: ".*(?:怎么说|怎麼說|的意思|叫做|这个词|這個詞|单词|單詞)",
                starts: "我|你好|您好|明天|今天|昨天|谢谢|謝謝|早上好|晚上好|对不起|對不起|请|請|能不能|可以"),
        Grammar("vi", forms: "(?:bằng|sang|ra|qua|thành) tiếng %", verbs: "dịch|hãy dịch|phiên dịch", objects: "cái này|điều này|câu này|đoạn này|đoạn sau|văn bản này|tin nhắn này", please: "xin|làm ơn|vui lòng|bây giờ", and: "và|hoặc|nhưng|vì|nếu",
                names: "Anh,Đức,Pháp,Tây Ban Nha,Ý|Italia|Italy,Bồ Đào Nha,Hà Lan,Ba Lan,Ả Rập,Nhật(?: Bản)?,Trung(?: Quốc)?|Hoa,Việt,Hàn(?: Quốc)?,Đan Mạch,Th[ụu][yỵ] Điển,Na Uy,Phần Lan,Nga,Ukraina|Ukraine|U-crai-na,Thổ Nhĩ Kỳ,Hindi,Indonesia,Thái(?: Lan)?,Do Thái|Hebrew,Mã Lai|Malaysia,Bungari|Bun-ga-ri|Bulgaria,Séc|Tiệp,Hy Lạp,Estonia|E-xtô-ni-a,Croatia|Crô-a-ti-a,Hungary|Hung-ga-ri|Hungari,Litva|Lít-va,Latvia|Lát-vi-a,Rumani|Ru-ma-ni|Romania,Slovakia|Xlô-va-ki-a|Slovak,Slovenia|Xlô-ven-ni-a",
                talk: "người ta nói|gọi là|nghĩa là|có nghĩa|từ này|ngữ pháp",
                starts: "tôi|mình|em|anh|chị|ngày mai|hôm nay|xin chào|chào|cảm ơn|bạn có thể|hẹn gặp"),
        Grammar("ko", forms: "%(?:으로|로)", verbs: "번역(?:해 ?줘|해 ?주세요|해 ?줄래|하세요|하기|해)?", objects: "이걸|이것을|이거|다음을|이 문장을|이 글을", please: "제발|지금|부탁해|부탁해요|부탁합니다", and: "그리고|하지만",
                names: "영어,독일어,프랑스어|불어,스페인어,이탈리아어,포르투갈어,네덜란드어,폴란드어,아랍어,일본어|일어,중국어,베트남어,한국어,덴마크어,스웨덴어,노르웨이어,핀란드어,러시아어,우크라이나어,터키어|튀르키예어,힌디어,인도네시아어,태국어,히브리어,말레이어,불가리아어,체코어,그리스어,에스토니아어,크로아티아어,헝가리어,리투아니아어,라트비아어,루마니아어,슬로바키아어,슬로베니아어",
                talk: ".*(?:라고 (?:해|말|하|부)|뜻|의미|단어|발음)",
                starts: "저는|나는|제가|내가|내일|오늘|어제|안녕|감사|고마|죄송|미안|지금|우리|혹시"),
        Grammar("bg", forms: "(?:на|в) %\\p{L}*(?: език)?", verbs: "преведи|преведете|превеждай|превод", objects: "това|всичко|следното|този текст|това съобщение", please: "моля|моля те|сега|ок", and: "и|или|но|защото|ако",
                names: "английск,немск,френск,испанск,италианск,португалск,нидерландск|холандск,полск,арабск,японск,китайск,виетнамск,корейск,датск,шведск,норвежк,финск,руск,украинск,турск,хинди,индонезийск,тайландск|тайск,иврит,малайск,българск,чешк,гръцк,естонск,хърватск,унгарск,литовск,латвийск,румънск,словашк,словенск",
                talk: "се казва|казваме|казват|означава|дума(?:та)?|граматика\\p{L}*",
                starts: "аз|утре|днес|здравей|здравейте|здрасти|добро утро|добър ден|благодаря|ще|можеш ли|можете ли|до утре"),
        Grammar("hr", forms: "(?:na|u) %\\p{L}*(?: jezik\\p{L}*)?", verbs: "prevedi|prevedite|prijevod", objects: "ovo|to|sve|sljedeće|ovaj tekst|ovu poruku", please: "molim|molim te|molim vas|sada|ok", and: "i|ili|ali|jer|ako",
                names: "englesk,njemačk,francusk,španjolsk,talijansk,portugalsk,nizozemsk,poljsk,arapsk,japansk,kinesk,vijetnamsk,korejsk,dansk,švedsk,norvešk,finsk,rusk,ukrajinsk,tursk,hindsk|hindi,indonezijsk,tajlandsk|tajsk,hebrejsk,malajsk|malezijsk,bugarsk,češk,grčk,estonsk,hrvatsk,mađarsk,litavsk|litvansk,latvijsk|letonsk,rumunjsk,slovačk,slovensk",
                talk: "kaže se|se kaže|kažemo|zove se|znači|riječ|riječi|gramatik\\p{L}*",
                starts: "ja|sutra|danas|bok|pozdrav|dobro jutro|dobar dan|hvala|možeš li|možete li|vidimo se|bit ću"),
        Grammar("cs", forms: "(?:do|v|ve|na) %\\p{L}*[čt]in\\p{L}*|%(?:s|c)?ky", verbs: "přelož(?:it|te)?|překlad", objects: "to|tohle|toto|vše|následující|tento text|tuto zprávu", please: "prosím|teď|ok", and: "a|nebo|ale|protože|pokud",
                names: "angli,něme|něm,francouz,španěl,ital,portugal,nizozem|holand,pol,arab,japon,čín,vietnam,korej,dán,švéd,nor,fin,rus|ruš,ukrajin,ture|turec,hind,indonés|indonéš,thaj,hebrej,malaj,bulhar,če,ře,eston,chorvat,maďar,litev,loty|lotyš,rumun,sloven(?!ščin),slovin",
                talk: "se řekne|říkáme|říká se|znamená|slovo|slova|gramatik\\p{L}*",
                starts: "já|zítra|dnes|ahoj|čau|dobrý den|dobré ráno|děkuji|díky|můžeš|můžete|budu|uvidíme se"),
        Grammar("da", forms: "(?:på|til) %", verbs: "oversæt|oversætte|oversættelse", objects: "det|dette|det her|alt|følgende|teksten|denne tekst|denne besked", please: "tak|venligst|nu|ok", and: "og|eller|men|fordi|hvis",
                names: "engelsk,tysk,fransk,spansk,italiensk,portugisisk,hollandsk|nederlandsk,polsk,arabisk,japansk,kinesisk,vietnamesisk,koreansk,dansk,svensk,norsk,finsk,russisk,ukrainsk,tyrkisk,hindi,indonesisk,thai|thailandsk,hebraisk,malajisk|malaysisk,bulgarsk,tjekkisk,græsk,estisk,kroatisk,ungarsk,litauisk,lettisk,rumænsk,slovakisk,slovensk",
                talk: "siger (?:man|vi)|hedder|betyder|ordet|grammatik\\p{L}*",
                starts: "jeg|vi|i morgen|i dag|hej|godmorgen|goddag|tak|kære|kan du|kunne du|vi ses"),
        Grammar("et", forms: "% (?:keeles|keelde)", verbs: "tõlgi|tõlkige|tõlkida|tõlge", objects: "see|kõik|järgnev|see tekst|see sõnum", please: "palun|nüüd|okei", and: "ja|või|aga|sest|kui",
                names: "inglise,saksa,prantsuse,hispaania,itaalia,portugali,hollandi|madalmaade,poola,araabia,jaapani,hiina,vietnami,korea,taani,rootsi,norra,soome,vene,ukraina,türgi,hindi,indoneesia,tai,heebrea,malai,bulgaaria,tšehhi,kreeka,eesti,horvaadi,ungari,leedu,läti,rumeenia,slovaki,sloveeni",
                talk: "öeldakse|ütleme|tähendab|sõna|sõnad|grammatika",
                starts: "ma|mina|homme|täna|tere|tsau|hommikust|aitäh|kas|palun|näeme"),
        Grammar("fi", forms: "%(?:ksi|n kielellä|n kielelle)", verbs: "käännä|kääntäkää|kääntää|käännös", objects: "tämä|se|kaikki|seuraava|tämä teksti|tämä viesti", please: "ole hyvä|kiitos|nyt|ok", and: "ja|tai|mutta|koska|jos",
                names: "englanni,saksa,ranska,espanja,italia,portugali,hollanni,puola,arabia,japani,kiina,vietnami,korea,tanska,ruotsi,norja,suome,venäjä,ukraina,turki,hindi,indonesia,thai,heprea,malaiji,bulgaria,t[šs]h?eki,kreika,viro|eesti,kroatia,unkari,liettua,latvia,romania,slovaki,sloveeni",
                talk: "sanotaan|sanomme|tarkoittaa|sana|sanat|kielioppi",
                starts: "minä|mä|huomenna|tänään|hei|moi|huomenta|päivää|kiitos|olen|tulen|voitko|voisitko|voitteko|nähdään"),
        Grammar("hu", forms: "%(?:ul|ül|ra|re)", verbs: "fordítsd(?: le)?|fordítsa(?: le)?|fordítás|fordítani", objects: "ezt|azt|mindent|a következőt|ezt a szöveget|ezt az üzenetet", please: "kérlek|kérem|most|oké", and: "és|vagy|de|mert|ha",
                names: "angol,német,franciá|francia,spanyol,olasz,portugál,holland,lengyel,arab,japán,kínai,vietnámi,koreai,dán,svéd,norvég,finn,orosz,ukrán,török,hindi,indonéz,thai|thaiföldi,héber,maláj,bolgár,cseh,görög,észt,horvát,magyar,litván,lett,román,szlovák,szlovén",
                talk: "úgy mondjuk|mondják|mondjuk|úgy hívják|azt jelenti|jelent|a szó|szavak|nyelvtan\\p{L}*",
                starts: "én|holnap|ma|szia|sziasztok|helló|jó napot|jó reggelt|köszönöm|köszi|tudsz|tudnál|kedves|viszlát"),
        Grammar("lv", forms: "(?:uz )?%u? valod\\p{L}+|%iski", verbs: "tulko|tulkojiet|iztulko|iztulkojiet|pārtulko|tulkojums", objects: "to|šo|visu|šo tekstu|šo ziņu", please: "lūdzu|tagad|labi", and: "un|vai|bet|jo|ja",
                names: "angļ|angl,vāc,franč|franc,spāņ|spān,itāļ|itāl,portugāļ|portugāl,holandieš|holand|nīderlandieš,poļ|pol,arāb,japāņ|japān,ķīnieš|ķīn,vjetnamieš|vjetnam,korejieš|korej,dāņ|dān,zviedr,norvēģ|norvēg,som,kriev,ukraiņ|ukrain,turk,hindi,indonēzieš|indonēz,taju|taj|taizemieš,ivrits?|ebrej,malajieš|malaj,bulgār,čeh,grieķ,igauņ|igaun,horvāt,ungār,lietuvieš|lietuv,latvieš|latv,rumāņ|rumān,slovāk,slovēņ|slovēn",
                talk: "saka|sakām|nozīmē|vārds|vārdi|gramatik\\p{L}*",
                starts: "es|rīt|šodien|sveiki|čau|labdien|labrīt|paldies|vai|tiksimies"),
        Grammar("lt", forms: "(?:į )?%ų? kalb\\p{L}+|%i?škai", verbs: "išversk|išverskite|versk|verskite|vertimas", objects: "tai|šį|viską|šį tekstą|šią žinutę", please: "prašau|dabar|gerai", and: "ir|arba|bet|nes|jei",
                names: "angl,vokieči|vok,prancūz,ispan,ital,portugal,oland|nyderland,lenk,arab,japon,kin,vietnamieči|vietnamiet,korėjieči|korėjiet,dan,šved,norveg,suomi|suom,rus,ukrainieči|ukrainiet,turk,hindi,indonezieči|indoneziet,tajų|taj|tailandieči,hebraj,malajieči|malajiet,bulgar,ček,graik,est,kroat,vengr,lietuvi|lietuv,latvi|latv,rumun,slovak,slovėn",
                talk: "sakoma|sakome|reiškia|žodis|žodžiai|gramatik\\p{L}*",
                starts: "aš|rytoj|šiandien|labas|sveiki|sveikas|laba diena|labas rytas|ačiū|ar|iki"),
        Grammar("mt", forms: "(?:bi?|għa)\\p{L}{1,2}- ?%", verbs: "ittraduċi|traduċi|ittraduċu|traduzzjoni", objects: "dan|din|kollox|dan it-test|dan il-messaġġ", please: "jekk jogħġbok|issa|ok", and: "u|jew|imma|għax|jekk",
                names: "Ingliż,Ġermaniż,Franċiż,I?Spanjol,Taljan,Portugiż,Olandiż,Pollakk,Għarbi,Ġappuniż,Ċiniż,Vjetnamiż,Korean,Daniż,Żvediż,Norveġiż,Finlandiż,Russu,Ukren|Ukrain,Tork,Ħindi|Hindi,Indoneżjan,Tajlandiż,Ebrajk,Malajan|Malay,Bulgaru,Ċek,Grieg,Estonjan,Kroat,Ungeriż,Litwan,Latvjan,Rumen,Slovakk,Sloven",
                talk: "ngħidu|jgħidu|jissejjaħ|tfisser|il-kelma|grammatika",
                starts: "jien|għada|illum|bonġu|bongu|ħello|grazzi|tista[’']|narak"),
        Grammar("ro", forms: "(?:în|in|la)(?: limba)? %[ăa]?", verbs: "tradu|traduce|traduceți|traducere|traducerea", objects: "asta|aceasta|acest text|acest mesaj|tot|următoarele|textul", please: "te rog|vă rog|acum|ok", and: "și|sau|dar|pentru că|dacă",
                names: "englez,german,francez,spaniol,italian,portughez,olandez|neerlandez,polonez|polon,arab,japonez,chinez|mandarin,vietnamez,corean|coreean,danez,suedez,norvegian,finlandez|finez,rus,ucrainean|ucrainian,turc,hindi,indonezian,thailandez|thai,ebraic,malaez|malaiezian,bulgar,ceh,greac|grec,eston|estonian,croat,maghiar|ungar,lituanian,leton,român|roman,slovac,sloven",
                talk: "se (?:spune|zice|numește|scrie)|spunem|înseamnă|cuvântul|cuvinte\\p{L}*|gramatic\\p{L}*",
                starts: "eu|mâine|azi|astăzi|bună|salut|bună ziua|bună dimineața|mulțumesc|mersi|dragă|poți|puteți|voi|o să|ne vedem"),
        Grammar("ru", forms: "(?:на|в|по)[ -]%\\p{L}*(?: язык\\p{L}*)?", verbs: "переведи|переведите|перевести|перевод", objects: "это|всё|все|следующее|этот текст|это сообщение|текст", please: "пожалуйста|сейчас|теперь|окей", and: "и|или|но|потому что|если",
                names: "английск,немецк,французск,испанск,итальянск,португальск,нидерландск|голландск,польск,арабск,японск,китайск,вьетнамск,корейск,датск,шведск,норвежск,финск,русск,украинск,турецк,хинди,индонезийск,тайск,иврит,малайск,болгарск,чешск,греческ,эстонск,хорватск,венгерск,литовск,латышск,румынск,словацк,словенск",
                talk: "говорят|говорим|называется|означает|значит|слово|слова|граммати\\p{L}*",
                starts: "я|мы|завтра|сегодня|привет|здравствуй|здравствуйте|добрый день|доброе утро|добрый вечер|спасибо|можешь|можете|увидимся|до завтра"),
        Grammar("sk", forms: "(?:do|v|vo|na) %\\p{L}*[čt]in\\p{L}*|(?:po )?%(?:s|c)?ky", verbs: "prelož|preložte|preložiť|preklad", objects: "to|toto|všetko|nasledujúce|tento text|túto správu", please: "prosím|teraz|ok", and: "a|alebo|ale|pretože|ak",
                names: "angli,neme|nem,francúz,španiel,talian,portugal,holand,poľ,arab,japon,čín,vietnam,kórej,dán,švéd,nór,fín,rus|ruš,ukrajin,ture|turec,hind,indonéz|indonéš,thaj,hebrej,malaj,bulhar,če,gré,estón,chorvát,maďar,litov,loty|lotyš,rumun,sloven(?!ščin),slovin",
                talk: "sa povie|hovoríme|hovorí sa|znamená|slovo|slová|gramatik\\p{L}*",
                starts: "ja|zajtra|dnes|ahoj|čau|dobrý deň|dobré ráno|ďakujem|vďaka|môžeš|môžete|budem|vidíme sa"),
        Grammar("sl", forms: "(?:v|na|po) %(?:ščin|šk|sk)\\p{L}*", verbs: "prevedi|prevedite|prevod", objects: "to|vse|naslednje|to besedilo|to sporočilo", please: "prosim|zdaj|ok", and: "in|ali|ampak|ker|če",
                names: "angle,nem,franco,špan,italijan,portugal,nizozem,polj,arab,japon,kitaj,vietnam,korej,dan,šved,norve,fin,ru,ukrajin,tur,hindij,indonezij,taj,hebrej,malaj,bolgar,če,gr,eston,hrva,madžar,litov,latvij|leton,romun,slova,sloven",
                talk: "se reče|rečemo|pravimo|pomeni|beseda|besede|slovnic\\p{L}*",
                starts: "jaz|jutri|danes|živjo|zdravo|dober dan|dobro jutro|hvala|ali|lahko|se vidimo"),
        Grammar("sv", forms: "(?:på|till) %", verbs: "översätt|översätta|översättning", objects: "det|detta|det här|allt|följande|texten|den här texten|det här meddelandet", please: "tack|snälla|nu|okej", and: "och|eller|men|för att|om",
                names: "engelska,tyska,franska,spanska,italienska,portugisiska,nederländska|holländska,polska,arabiska,japanska,kinesiska,vietnamesiska,koreanska,danska,svenska,norska,finska,ryska,ukrainska,turkiska,hindi,indonesiska,thai|thailändska,hebreiska,malajiska,bulgariska,tjeckiska,grekiska,estniska|estländska,kroatiska,ungerska,litauiska,lettiska,rumänska,slovakiska,slovenska",
                talk: "säger (?:man|vi)|heter|betyder|ordet|grammatik\\p{L}*",
                starts: "jag|vi|imorgon|i morgon|idag|i dag|hej|god morgon|tack|kära|kan du|skulle du|vi ses"),
        Grammar("uk", forms: "(?:(?:на|в|у|по)[ -])?%(?:у|ою|ій|и|ом|і)?(?: мов\\p{L}*)?", verbs: "переклади|перекладіть|перекласти|переклад", objects: "це|все|усе|наступне|цей текст|це повідомлення|текст", please: "будь ласка|зараз|тепер|окей", and: "і|й|та|або|але|бо|якщо",
                names: "англійськ,німецьк,французьк,іспанськ,італійськ,португальськ,нідерландськ|голландськ,польськ,арабськ,японськ,китайськ,в[ʼ’'`]?єтнамськ,корейськ,данськ,шведськ,норвезьк,фінськ,російськ,українськ,турецьк,гінді,індонезійськ,тайськ,іврит,малайськ,болгарськ,чеськ,грецьк,естонськ,хорватськ,угорськ,литовськ,латиськ|латвійськ,румунськ,словацьк,словенськ",
                talk: "кажуть|кажемо|називається|означає|слово|слова|граматик\\p{L}*",
                starts: "я|ми|завтра|сьогодні|привіт|вітаю|добрий день|доброго дня|доброго ранку|дякую|можеш|можете|побачимось|до завтра"),
        Grammar("tr", forms: "%(?:['’]?y[ea]| olarak| dilinde| diline)", verbs: "çevirin|çevirir misin|çevir|tercüme (?:edin|et)|çeviri", objects: "bunu|şunu|hepsini|her şeyi|bu metni|bu mesajı|bu cümleyi", please: "lütfen|şimdi|tamam", and: "ve|veya|ama|çünkü|eğer",
                names: "[İIi]ngilizce,Almanca,Frans[ıi]zca,[İIi]spanyolca,[İIi]talyanca,Portekizce,Felemenkçe|Hollandaca|Flemenkçe,Lehçe|Polonyaca,Arapça,Japonca,Çince|Mandarin,Vietnamca,Korece,Danca|Danimarkaca,[İIi]sveççe,Norveççe,Fince,Rusça,Ukraynaca,Türkçe,Hintçe,Endonezce|Endonezyaca,Tayca,[İIi]branice,Malayca,Bulgarca,Çekçe,Yunanca,Estonca|Estonyaca,H[ıi]rvatça,Macarca,Litvanca|Litvanyaca,Letonca|Letonyaca,Rumence|Romence,Slovakça,Slovence",
                talk: "denir|deniyor|diyoruz|derler|demek|anlamına|kelime\\p{L}*|sözcük\\p{L}*|gramer\\p{L}*|dil bilgisi",
                starts: "ben|biz|yarın|bugün|merhaba|selam|günaydın|iyi (?:günler|akşamlar|geceler)|teşekkürler|teşekkür|lütfen|görüşürüz|canım|sevgili", asks: "nasılsın|nasıl|ne|nerede|kim|neden|niye|kaç|hangi|yarın|bana|bize"),
        Grammar("hi", forms: "%(?: भाषा)? में", verbs: "(?:अनुवाद|अनुवादित|ट्रांसलेट|ट्रान्सलेट)(?: (?:करो|करें|करिए|कीजिए|कर दो|कर दीजिए|कर))?", objects: "इसे|इसी|इसको|यह|ये|इसका|सब कुछ|यह संदेश|इस संदेश को|इस वाक्य को", please: "कृपया|प्लीज़|प्लीज|अब|ठीक है|अभी", and: "और|या|लेकिन|क्योंकि|अगर",
                names: "अंग्रेज़?ी|अंग्रे\u{095B}ी|इंग्लिश,जर्मन,फ़?्रें?च|\u{095E}्रेंच|फ़?्रांसीसी,स्पे?ै?निश,इतालवी|इटालियन|इटैलियन,पुर्तगाली,डच,पोलिश,अरबी,जापानी,चीनी|मंदारिन|चाइनीज़?,वियतनामी,कोरियाई|कोरियन,डेनिश,स्वीडिश,नॉर्वे(?:जियाई|जियन|ई),फ़?िनिश|फिनलैंडी,रूसी|रशियन,यूक्रेनियाई|यूक्रेनी,तुर्की|तुर्किश,हिन्दी|हिंदी,इंडोने?ी?शियाई|इंडोनेशियन,थाई,हिब्रू,मलय,बुल्गारियाई|बल्गेरियाई|बल्गेरियन,चेक,यूनानी|ग्रीक,एस्टोनियाई|एस्टोनियन,क्रोएशियाई|क्रोएशियन,हंगेरियाई|हंगेरियन,लिथुआनियाई|लिथुआनियन,लातवियाई|लातवियन,रोमानियाई|रोमानियन,स्लोवाक,स्लोवेनियाई|स्लोवेनियन",
                talk: "कहते हैं|कहा जाता|बोलते हैं|मतलब|अर्थ|शब्द|व्याकरण",
                starts: "मैं|हम|कल|आज|नमस्ते|नमस्कार|हैलो|हेलो|धन्यवाद|शुक्रिया|सुप्रभात|मुझे|आप|कृपया|मेरा|मेरी", asks: "क्या|कब|कहाँ|कहां|कैसे|क्यों|कौन|कितना|कितने"),
        Grammar("id", forms: "(?:ke dalam|dalam|ke|pakai) bahasa %", verbs: "terjemahkan|tolong terjemahkan|terjemahan|translate", objects: "ini|itu|semuanya|semua|teks ini|pesan ini|kalimat ini|yang berikut", please: "tolong|mohon|silakan|sekarang|ya|oke", and: "dan|atau|tapi|tetapi|karena|kalau|jika",
                names: "Inggris,Jerman,Prancis|Perancis,Spanyol,Italia,Portugis,Belanda,Polandia|Polski,Arab,Jepang,Tionghoa|Mandarin|Cina|China|Tiongkok,Vietnam,Korea,Denmark|Dansk,Swedia,Norwegia,Finlandia|Suomi|Finlan,Rusia,Ukraina,Turki,Hindi,Indonesia,Thai|Thailand,Ibrani,Melayu|Malaysia,Bulgaria|Bulgar,Ceko|Cek,Yunani,Estonia|Esti,Kroasia|Kroat,Hungaria|Hongaria|Magyar,Lituania|Lituavi|Lithuania,Latvia|Latvi,Rumania|Romania,Slovakia|Slowakia|Slovak,Slovenia|Sloven",
                talk: "disebut|dibilang|kita bilang|artinya|berarti|kata|kata-kata|tata bahasa",
                starts: "saya|aku|kami|kita|besok|hari ini|halo|hai|selamat (?:pagi|siang|sore|malam)|terima kasih|makasih|tolong|sampai jumpa", asks: "apa|apakah|kapan|di mana|bagaimana|kenapa|mengapa|siapa|berapa|bisakah|bisa|boleh"),
        Grammar("nb", forms: "(?:på|til) %", verbs: "oversett|oversette|oversettelse", objects: "det|dette|det her|alt|følgende|teksten|denne teksten|denne meldingen", please: "takk|vennligst|nå|ok", and: "og|eller|men|fordi|hvis",
                names: "engelsk,tysk,fransk,spansk,italiensk,portugisisk,nederlandsk|hollandsk,polsk,arabisk,japansk,kinesisk,vietnamesisk,koreansk,dansk,svensk,norsk,finsk,russisk,ukrainsk,tyrkisk,hindi,indonesisk,thai|thailandsk,hebraisk,malayisk|malaysisk,bulgarsk,tsjekkisk,gresk,estisk,kroatisk,ungarsk,litauisk,latvisk|lettisk,rumensk,slovakisk,slovensk",
                talk: "sier (?:man|vi)|heter|betyr|ordet|grammatikk\\p{L}*",
                starts: "jeg|vi|i morgen|i dag|hei|god morgen|god kveld|takk|kjære|kan du|kunne du|vi ses|vi sees"),
        Grammar("fa", forms: "(?:به|در) (?:زبان )?%", verbs: "ترجمه (?:کنید|کنین|کن)|ترجمه‌?اش کن|ترجمه", objects: "این را|این رو|اینو|این متن را|این پیام را|این جمله را|همه را|متن زیر را", please: "لطفا|لطفاً|الان|حالا", and: "و|یا|ولی|اما|چون|اگر",
                names: "انگلیسی,آلمانی,فرانسوی,اسپانیایی|اسپانیولی|اسپانیائی,ایتالیایی|ایتالیائی,پرتغالی,هلندی,لهستانی,عربی,ژاپنی,چینی|ماندارین,ویتنامی,کره[\u{200C} ]?ای,دانمارکی,سوئدی,نروژی,فنلاندی,روسی,اوکراینی,ترکی استانبولی|ترکی,هندی,اندونزیایی|اندونزیائی,تایلندی,عبری,مالایی|مالزیایی,بلغاری,چکی|چک,یونانی,استونیایی|استونیائی,کرواتی|کروات,مجاری|مجارستانی,لیتوانیایی|لیتوانیائی,لتونیایی|لتونیائی,رومانیایی|رومانیائی,اسلواکی|اسلواک,اسلوونیایی|اسلوونیائی",
                talk: "می[\u{200C} ]?گوییم|می[\u{200C} ]?گویند|می[\u{200C} ]?گن|یعنی|به معنی|معنی|کلمه|کلمات|واژه|دستور زبان",
                starts: "من|ما|فردا|امروز|سلام|صبح بخیر|شب بخیر|ممنون|مرسی|متشکرم|لطفا|لطفاً|می[\u{200C} ]?توانی|خداحافظ", asks: "آیا|چه|کجا|چطور|کی|چرا|چند|می[\u{200C} ]?شود|می[\u{200C} ]?شه"),
        // In both alphabets.
        Grammar("sr", forms: "(?:на|у|na|u) %\\p{L}*(?: (?:језик|jezik)\\p{L}*)?", verbs: "преведите|преведи|превод|prevedite|prevedi|prevod", objects: "ово|то|све|следеће|овај текст|ову поруку|ovo|to|sve|sledeće|ovaj tekst|ovu poruku", please: "молим те|молим вас|молим|сада|ок|molim te|molim vas|molim|sada|ok", and: "и|или|али|јер|ако|i|ili|ali|jer|ako",
                names: "енглеск|englesk,немачк|nemačk,француск|francusk,шпанск|španisk|špansk,италијанск|italijansk,португалск|portugalsk,холандск|holandsk,пољск|poljsk,арапск|arapsk,јапанск|japansk,кинеск|kinesk,вијетнамск|vijetnamsk,корејск|korejsk,данск|dansk,шведск|švedsk,норвешк|norvešk,финск|finsk,руск|rusk,украјинск|ukrajinsk,турск|tursk,хинди|hindi,индонежанск|indonežansk|индонезијск|indonezijsk,тајландск|tajlandsk|тајск|tajsk,хебрејск|hebrejsk,малајск|malajsk,бугарск|bugarsk,чешк|češk,грчк|grčk,естонск|estonsk,хрватск|hrvatsk,мађарск|mađarsk,литванск|litvansk,летонск|letonsk,румунск|rumunsk,словачк|slovačk,словеначк|slovenačk",
                talk: "каже се|се каже|кажемо|зове се|значи|реч|речи|граматик\\p{L}*|kaže se|se kaže|kažemo|zove se|znači|reč|reči|gramatik\\p{L}*",
                starts: "ја|сутра|данас|здраво|ћао|добро јутро|добар дан|добро вече|хвала|можеш ли|можете ли|видимо се|ja|sutra|danas|zdravo|ćao|dobro jutro|dobar dan|dobro veče|hvala|možeš li|možete li|vidimo se"),
        // No comma in Thai: a space is the pause.
        Grammar("th", forms: "(?:ให้)?(?:เป็น|ด้วย)ภาษา%", verbs: "ช่วยแปล|แปลก|แปล", objects: "ข้อความนี้|ประโยคนี้|อันนี้|สิ่งนี้|นี่|ทั้งหมด", please: "กรุณา|ช่วย|หน่อย|ที|ตอนนี้", and: "และ|แล้ว|หรือ|แต่|เพราะ|ถ้า",
                names: "อังกฤษ,เยอรมัน,ฝรั่งเศส,สเปน,อิตาลี|อิตาเลียน,โปรตุเกส,ดัตช์|เนเธอร์แลนด์|ฮอลแลนด์,โปแลนด์|โปลิช,อาหรับ|อารบิก,ญี่ปุ่น,จีน,เวียดนาม,เกาหลี,เดนมาร์ก,สวีเดน,นอร์เวย์,ฟินแลนด์|ฟินนิช,รัสเซีย,ยูเครน,ตุรกี,ฮินดี,อินโดนีเซีย,ไทย,ฮีบรู|ฮิบรู,มาเลย์|มลายู|มาเลเซีย,บัลแกเรีย,เช็ก|เช็ค,กรีก,เอสโตเนีย,โครเอเชีย,ฮังการี,ลิทัวเนีย,ลัตเวีย,โรมาเนีย,สโลวัก|สโลวาเกีย,สโลวีเนีย",
                talk: ".*(?:เรียกว่า|แปลว่า|หมายถึง|หมายความว่า|คำว่า|ไวยากรณ์)",
                starts: "ฉัน|ผม|ดิฉัน|เรา|พรุ่งนี้|วันนี้|เมื่อวาน|สวัสดี|ขอบคุณ|ขอโทษ|คุณ|กรุณา|แล้วเจอกัน|เจอกัน"),
    ]
}

private extension NSRegularExpression {
    func matches(_ text: String) -> Bool { firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil }
}
