import Foundation
import NaturalLanguage

/// "My email is Daniel at example.com" becomes "My email is daniel@example.com". The speech models write the dots, but rarely the @.
/// "He works at Apple.com" and "look at SayPill.com" stay sentences. The Mac app and the mobile app have the same file: changes belong in both.
enum SpokenEmail {
    static func apply(to text: String, keep: [String] = []) -> String {
        let clear = text.range(of: sign, options: [.regularExpression, .caseInsensitive]) == nil ? text : foreign(text, keep)
        // Without an ending such as ".com" there is no address.
        guard clear.range(of: "[\\p{L}\\p{N}](?:\\.|\(point))\\p{L}{2}", options: [.regularExpression, .caseInsensitive]) != nil else { return clear }
        let isGerman = Rewriting.tongue(text) == .german
        // The user's own addresses are written as they are saved.
        var out = Rewriting.apply(written, to: clear, keep: keep) { f in address(f.part("local"), f.part("domain"), isGerman) }
        out = Rewriting.apply(spoken, to: out, keep: keep) { f in
            let local = f.part("local"), at = f.part("at").trimmingCharacters(in: .whitespaces).lowercased(), domain = f.part("domain")
            guard hasEnding(domain), !isSentence(domain) else { return nil }
            guard at != "at" || isAddress(local, domain, f, isGerman) else { return nil }
            return named(f, domain, isGerman)
        }
        // "marie.dupont.gmail.com": the model left the "at" out. Only for the big providers, and only when someone talks about an address.
        return Rewriting.apply(lost, to: out, keep: keep) { f in
            isAboutMail(f.before) && !["www", "mail", "login", "web", "help", "support", "accounts"].contains { f.part("local").lowercased().hasPrefix($0) } ? address(f.part("local"), known(f.part("domain")), isGerman) : nil
        }
    }
    /// "John Smith at gmail.com": an address has no space, so both names belong to it. Not in "Email Sarah at example.org".
    private static func named(_ f: Rewriting.Found, _ domain: String, _ isGerman: Bool) -> String {
        let first = f.part("first"), local = f.part("local"), word = first.trimmingCharacters(in: .whitespaces)
        if first.isEmpty { return address(local, domain, isGerman) }
        let isName = local.first?.isUppercase == true && !never.contains(word.lowercased()) && !isCue(word.lowercased()) && !links.contains(word.lowercased()) && isPerson(word, in: f.before + first + local)
        return isName ? address(word + local, domain, isGerman) : first + address(local, domain, isGerman)
    }

    // MARK: The sign in other languages

    /// Its names, with the usual misspellings. The models often stick them to the name or the provider: "mariazavináč.gmail.com", "lauraafna hotmail.com".
    private static let sign = "arr?oba(?:se?)?|chio[cx]{1,2}iola|(?:@|@?(?:ap{0,2}|p)(?:en?)?)staartje|ma[łl]pa|maupa|zavin[aá][cč]|zawinacz|kuka[ckxt]|[sz]n[aä]b[ea]l(?:[\\s.-]?a(?:[tfg](?=\\s))?|(?=\(provider)))|arond|aron(?=\(provider))|af{1,2}na|к[лl][ьяо]о?мба|klomba|παπ[αά]κι|par?paki|соба(?:ка|чка)|s[ao]baka|s[ao]bochka|равлик|골뱅이|アットマーク|@mark(?=\\.\(provider))|(?<=\\s)[aà] c[oòôổ]ng?(?=\\s)|@còng|\(weak)"
    /// These are other words as well, or parts of them.
    private static let weak = "(?<=[\\sao])(?:at|ät|et|ett?[aāá])(?=[\\s.]?\(provider))|(?<=\\s)et[aāá](?=\\s)"
    private static let providers = [("gmail", "[gk][aei]?m[aei]i?l|jmail|дж[еи]ме?[ий]л|гм[ае][ий]л|지메일|ジーメール|gメール"), ("outlook", "outloo?[kg]|а[уо]тлук|отлог|아웃룩|アウトルック"), ("yahoo", "[yj][ae]c?h(?:oo?|u)|iah[ou]|yao|яху|γι?[αά]χου|야후|ヤフー"), ("hotmail", "hotm[ae][ij]l|hotmile|х[оа]тмейл|핫메일|허트메일|ホットメール"), ("icloud", "icloud|айклауд|아이클라우드"), ("yandex", "yandex|яндекс"), ("naver", "naver|네이버")]
    private static let provider = "(?:" + providers.map(\.1).joined(separator: "|") + ")"
    private static let ends = ["ком": "com", "kom": "com", "кам": "com", "kam": "com", "컴": "com", "コム": "com", "орг": "org", "нет": "net", "ру": "ru", "юа": "ua", "бг": "bg"]
    /// The dot. The first ones also stick to the next word: "gmailpika com", "Anna bodkaberg".
    private static let stuck = "bodk[aá]|botka|pika|piste|taškas|точка|кра[пф]т?ка|kra[pf]t?ka"
    private static let dot = "(?:\\s(?:dot|pun[ck]tum|punkt|punto|ponto|point|punt|punct|pont|kropka|tečka|točka|τελεία|chấm|점|ドット)\\s|\\s(?:\(stuck))\\s?)"
    private static let tight = "(?:[\\s.]|[\\s.]?(?:pun[ck]tum|punkt|kropka|tečka|točka|τελεία|chấm|\(stuck)|점|닷|ドット)[\\s.]?)"
    private static let end = "(?:com|kom|kam|net|org|ru|ua|ком|кам|нет|ру|юа|컴|コム)"
    private static let sound = "[\\p{Latin}\\p{Cyrillic}\\p{Greek}\\p{N}-]{1,60}"
    /// The shortest name that leaves a whole sign, so that nothing of the sign stays with it.
    private static let other = Rewriting.regex("(?<![\\p{L}\\p{N}@./_-])(?<first>(?-i:\\p{Lu})[\\p{L}'’-]+\\s(?!\(stuck)|[sz]n[aä]b))?(?<local>[\\p{L}\\p{N}]{1,60}?(?:(?:[._+-]|\(dot))[\\p{L}\\p{N}]{1,30}?){0,4})(?<gap>[\\s.-]?)(?<at>\(sign))(?:\\s?@)?(?<glue>[\\s.-]?)(?<domain>\(provider)\(tight)\(end)|\(sound)(?:(?:\\.|\(dot))\(sound)){1,4})(?![\\p{Latin}\\p{Cyrillic}\\p{Greek}\\p{N}@])")

    private static func foreign(_ text: String, _ keep: [String]) -> String {
        Rewriting.apply(other, to: text, keep: keep) { f in
            let at = f.part("at").lowercased(), name = f.part("local").lowercased(), last = Rewriting.words(f.before + f.part("first")).last ?? "", isGlued = f.part("gap").isEmpty, touches = f.part("glue").isEmpty
            let domain = known(f.part("domain")), isKnown = providers.contains { domain.hasPrefix($0.0 + ".") }
            guard name.count > 1, hasEnding(domain), domain.prefix(while: { $0 != "." }).count > 1, !never.contains(name), !small.contains(name) else { return nil }
            // "Maria at gmail.com" has its own rules. "Maria atgmail.com" is clear, "Maria et gmail.com" only when someone talks about an address.
            if matches(at, "at|ät|et|ett?[aāá]") { guard isKnown && (touches || isGlued) || !at.hasSuffix("t") && isAboutMail(f.before) || at == "et" && isKnown && isAboutMail(f.before) else { return nil } }
            // "Yesterday the snail example.com": in these languages the animal can stand there like this. "Мария собака gmail.com" can't be anything else.
            if !isGlued, !isKnown, matches(at, "соба.*|равлик|골뱅이|к[лl]\\w*мба"), !isAboutMail(f.before), !isAboutMail(f.after), !boxes.contains(name), at.hasPrefix("к") || (f.before + f.after).contains(where: \.isLetter) { return nil }
            // Of a company in other letters nobody knows the spelling.
            if !isKnown, domain.range(of: "[\\p{Cyrillic}\\p{Greek}]", options: .regularExpression) != nil { return nil }
            // "anarroba" can be "an" or "ana", and "arrobapple.com" is not pple.com. A wrong address is worse than none.
            if isGlued, let end = name.last, matches(at, "ar.*"), end == "i" || !at.hasPrefix("arobas") && !"aeou".contains(end) && !name.contains(".") { return nil }
            if isGlued, at.hasPrefix("s"), matches(name, "(?:.*\\.)?(?:th?oma|tobia|jona|luca|luka|andrea|elia|mat+h?ia|nikola|klau|rasmu|magnu|marku)") { return nil }  // "Thomasnabel"
            if touches, !isKnown, let a = at.last, "aeiaаι".contains(a), let b = domain.first, b == "x" || domain.dropFirst().first == b { return nil }
            // Vietnamese names come as syllables: "ma tiền" may be Martin.
            if at.hasSuffix("ng"), at.contains(" "), !last.isEmpty, !["là", "cho", "đến", "tới", "qua", "về"].contains(last) { return nil }
            // "snabel at email.com" and "snabelag email.com" are snabel-a and gmail.com.
            return named(f, matches(at, ".*l.?a[tg]") && domain == "email.com" ? "gmail.com" : domain, false)
        }
    }
    private static func matches(_ text: String, _ pattern: String) -> Bool { text.range(of: "^(?:\(pattern))$", options: .regularExpression) != nil }
    /// "джемейл точка ком", "jahu.com": the big providers are known, however they are spelled.
    private static func known(_ said: String) -> String {
        let said = said.lowercased()
        func latin(_ end: String) -> String { ends[end] ?? end }
        for (name, spellings) in providers { if let start = said.range(of: "^(?:\(spellings))(?=\(tight)\(end)$)", options: .regularExpression), let last = said.range(of: "\(end)$", options: .regularExpression, range: start.upperBound..<said.endIndex) { return name + "." + latin(String(said[last])) } }
        var parts = said.replacingOccurrences(of: dot, with: ".", options: .regularExpression).split(separator: ".").map(String.init)
        parts.append(latin(parts.removeLast()))
        return parts.joined(separator: ".")
    }
    /// Words before the animal or the thing the sign is named after: "our dog", "a snail".
    private static let small: Set = ["un", "una", "uma", "la", "el", "le", "il", "lo", "een", "het", "de", "die", "ta", "ten", "ma", "mi", "tu", "su", "az", "egy", "ez", "en", "ett", "se", "si", "som", "je", "jest", "na", "to", "moja", "nasza", "mała", "моя", "наша", "ваша", "твоя", "ваш", "его", "её", "их", "эта", "ця", "його", "її", "у", "ένα", "το", "este", "esta", "essa", "questa", "quella", "cette", "unui"]
    /// Someone talks about an address, in any of the languages.
    private static func isAboutMail(_ before: String) -> Bool { Rewriting.words(before).contains(where: isCue) || asks(before) }
    private static func asks(_ text: String) -> Bool { text.range(of: "(?:^|[^\\p{L}])(?:e-?post|adres|aadress|adress|endere|osoit|sähköpost|naslov|e-?pasts|paštas|почт|пошт|адрес|имейл|διεύθυνσ|cím|địa chỉ|escr[ie]|envía|écri|envoy(?:ez|er?|é)[^\\p{L}]|scriv|mand[ae](?:l[aeio]|mi)?\\s|schrijf|stuur|napi|wyślij|pošl|írj|küld|skriv|skicka|kirjoita|lähetä|напиш|отправ|надішл|пишете|scrie|trimite|piši|pošalj|rašy|siųs|kirjuta|saada|rakst|γράψ|στείλ|gửi|viết|conta[ck]t[aeo]|kontakt)|메일|주소|보내|연락|メール|アドレス", options: [.regularExpression, .caseInsensitive]) != nil }

    // MARK: What it looks like

    private static let point = "\\s(?:dot|punkt|punto|ponto|point|punt|kropka|tečka|piste|punct)\\s"
    /// What joins the parts of a name: "anna.miller", "anna dot miller", "john underscore smith".
    private static let joint = "(?:[._+-]|\(point)|\\s(?:underscore|unterstrich|dash|hyphen|minus|bindestrich|plus|tiret|guion|guión|trattino|underline)[\\s-])"
    private static let local = "(?<local>[\\p{L}\\p{N}]+(?:\(joint)[\\p{L}\\p{N}]+)*)"
    /// Up to three words before the dot, because names of companies often come apart: "at heavy example.io".
    private static let label = "(?!(?:at|ät)\\b)[\\p{L}\\p{N}]+(?:(?:-|\\s(?:dash|hyphen|minus|bindestrich)\\s)[\\p{L}\\p{N}]+)*"
    private static let domain = "(?<domain>(?:\(label)\\s){0,2}\(label)(?:(?:\\.|\(point))[\\p{L}\\p{N}-]+)+)"
    private static let ats = "\\s(?:at|ät|at sign|at-zeichen|klammeraffe)\\s"
    private static let spoken = Rewriting.regex("(?<![\\p{L}\\p{N}@./_-])(?<first>(?-i:\\p{Lu})[\\p{L}'’-]+\\s)?\(local)(?<at>\(ats))\(domain)(?![\\p{L}\\p{N}@])")
    private static let written = Rewriting.regex("(?<![\\p{L}\\p{N}@./_+-])(?<local>[\\p{L}\\p{N}]+(?:[._+-][\\p{L}\\p{N}]+)*)\\s?@\\s?(?<domain>[\\p{L}\\p{N}-]+(?:\\.[\\p{L}\\p{N}-]+)*\\.\\p{L}{2,})(?![\\p{L}\\p{N}@])")
    private static let lost = Rewriting.regex("(?<![\\p{L}\\p{N}@./_-])(?<local>[\\p{L}\\p{N}]+(?:[._-][\\p{L}\\p{N}]+)*)[.-](?<domain>(?:gmail|googlemail|outloo?[kg]|hotmail|yahoo|[yj]ahu|jahoo|icloud|gmx|proton|protonmail|t-online)\\.\\p{L}{2,3})(?![\\p{L}\\p{N}@.-]\\p{L})")

    private static func address(_ local: String, _ domain: String, _ isGerman: Bool) -> String {
        func plain(_ said: String, isDomain: Bool) -> String {
            var s = said.lowercased()
            s = s.replacingOccurrences(of: "\(point)|\(dot)", with: ".", options: .regularExpression)
            s = s.replacingOccurrences(of: "\\s(?:underscore|unterstrich|underline)[\\s-]", with: "_", options: .regularExpression)
            s = s.replacingOccurrences(of: "\\s(?:dash|hyphen|minus|bindestrich|tiret|guion|guión|trattino)[\\s-]", with: "-", options: .regularExpression)
            s = s.replacingOccurrences(of: "\\splus[\\s-]", with: "+", options: .regularExpression).filter { !$0.isWhitespace }
            // Hardly any address has letters like ü, and German names are written with ue then. Domains can have them.
            if isDomain { return s.replacingOccurrences(of: "^[yj]ah(?:u|oo?)\\.", with: "yahoo.", options: .regularExpression).replacingOccurrences(of: "^outlo(?:g|ck)\\.", with: "outlook.", options: .regularExpression) }
            if isGerman { for (a, b) in [("ä", "ae"), ("ö", "oe"), ("ü", "ue"), ("ß", "ss")] { s = s.replacingOccurrences(of: a, with: b) } }
            // "й" is a letter of its own.
            let latin = s.replacingOccurrences(of: "ł", with: "l").folding(options: .diacriticInsensitive, locale: nil)
            return latin.allSatisfy(\.isASCII) ? latin : ["инфо": "info", "인포": "info", "インフォ": "info"][s] ?? s
        }
        return plain(local, isDomain: false) + "@" + plain(domain, isDomain: true)
    }

    /// Endings of two letters are countries. "At night.We" has none.
    private static func hasEnding(_ domain: String) -> Bool {
        guard let end = domain.lowercased().replacingOccurrences(of: point, with: ".", options: .regularExpression).split(separator: ".").last else { return false }
        return end.count == 2 && Locale.Region.isoRegions.contains { $0.identifier.lowercased() == end } || endings.contains(String(end))
    }
    private static let endings: Set = ["com", "org", "net", "info", "app", "dev", "biz", "edu", "gov", "eu", "uk", "io", "ai", "xyz", "online", "shop", "store", "tech", "cloud", "email", "mail", "site", "website", "blog", "agency", "studio", "design", "digital", "company", "gmbh", "group", "team", "work", "works", "world", "global", "solutions", "systems", "network", "foundation", "berlin", "wien", "hamburg", "koeln", "swiss", "london", "nyc", "paris", "museum", "coop", "pro", "name", "me", "tv", "software", "consulting", "finance", "capital", "ventures", "media", "news", "social", "space", "live", "life", "health", "care", "house", "cafe", "club", "art", "academy", "school", "university", "church", "law", "legal", "tax"]

    /// "At home and visit example.com" is no domain. But "Universal Everything.io" is one: right before the dot, nearly any word can be a company.
    private static func isSentence(_ domain: String) -> Bool {
        let names = Rewriting.words(domain.replacingOccurrences(of: point, with: ".", options: [.regularExpression, .caseInsensitive]).split(separator: ".").first.map(String.init) ?? "")
        return names.dropLast().contains(where: never.contains) || names.count == 1 && never.contains(names[0]) && !brands.contains(names[0])
    }
    private static let brands: Set = ["everything", "something", "anything", "people", "friends", "folks", "stuff", "things", "love", "live", "better", "best", "free", "deals", "price", "prices", "team", "point", "aim", "engineer", "developer", "website"]

    // MARK: Is it one?

    private static func isAddress(_ local: String, _ domain: String, _ f: Rewriting.Found, _ isGerman: Bool) -> Bool {
        let name = local.lowercased(), said = f.before + f.part("first"), before = Rewriting.words(said), last = before.last ?? ""
        if never.contains(name) || name.allSatisfy({ $0.isNumber || ".,-".contains($0) }) { return false }
        // "anna.miller", "john_smith", "tom84": nothing else looks like this.
        if name.contains(where: { "._+".contains($0) }) || name.contains(" ") || name.contains(where: \.isNumber) && name.contains(where: \.isLetter) { return true }
        let company = String(domain.lowercased().replacingOccurrences(of: point, with: ".", options: .regularExpression).prefix { $0 != "." }).filter { !$0.isWhitespace }
        if name == company { return false }  // "Get SayPill at saypill.com"
        // German has no "at", so it can only be the sign. The same after "Lähetä se osoitteeseen".
        if isGerman || asks(f.before) { return true }
        // The names in "John Smith at gmail.com" count as one.
        let link = f.part("first").isEmpty || links.contains(last) || isCue(last) ? last : before.dropLast().last ?? ""
        let isFree = link.isEmpty || links.contains(link) || isCue(link)
        if isFree, before.contains(where: isCue) || Rewriting.words(f.after).prefix(4).contains(where: isNoun) || boxes.contains(name) { return true }
        // Only a few companies have an ending in their own name.
        if ["booking", "monday", "crypto", "amazon", "hotels", "cars", "match"].contains(company) { return false }
        let pause = said.last(where: { !$0.isWhitespace }).map { ",:;".contains($0) } == true, ends = f.after.first(where: { !$0.isWhitespace }).map { ",;:)".contains($0) } ?? true
        // "I met Sarah at stripe.com", but "you can use Sarah at stripe.com".
        if !pause, seen.contains(last), !(["use", "try"].contains(last) && (ends || ["for", "instead", "please", "and", "or"].contains(f.next)) && isFirstName(local)) { return false }
        // Nothing but the address, dictated into a field.
        if f.text.length - f.match.range.length <= 1 || last.isEmpty && f.after.range(of: "^(?:,| and| or) \\S+(?: \\S+)? at \\S+(?:\\.|\(point))\\p{L}{2,}$", options: .regularExpression) != nil { return isPerson(local, in: said + local) || !isVerb(local) || isFirstName(local) }
        // "I said this. Daniel at example.org." or "I said this: Daniel at example.org": nothing but the address in its own part of the text.
        if last.isEmpty || pause, ends, isFirstName(local) { return true }
        // "Give it to Peter at apple.com", but not "Peter at apple.com said yes".
        return !last.isEmpty && local.first?.isUppercase == true && isPerson(local, in: said + local)
    }
    /// "Daniel", "zdenka", but not "lunch". Names the system doesn't know as such are often missing in its dictionary, too.
    private static func isFirstName(_ word: String) -> Bool {
        let name = word.prefix(1).uppercased() + word.dropFirst()
        if ["claude", "alexa", "siri", "gemini", "brunch", "docs", "faq", "faqs"].contains(name.lowercased()) || name.count < 2 { return false }
        if isPerson(name, in: name) { return true }
        let tagger = NLTagger(tagSchemes: [.nameType, .lemma]); tagger.string = name + " and Peter are here."
        if tagger.tag(at: tagger.string!.startIndex, unit: .word, scheme: .nameType).0 == .personalName { return true }
        tagger.string = name.lowercased(); tagger.setLanguage(.english, range: tagger.string!.startIndex..<tagger.string!.endIndex)
        return name.count > 2 && name.allSatisfy(\.isLetter) && (tagger.tag(at: tagger.string!.startIndex, unit: .word, scheme: .lemma).0?.rawValue ?? "").isEmpty
    }
    /// "Email", "Mailadresse".
    private static func isNoun(_ word: String) -> Bool { nouns.contains(word) || word.hasSuffix("mail") || word.hasSuffix("mailadresse") || word.hasSuffix("mail-adresse") }
    private static let nouns: Set = ["emails", "e-mails", "mails", "address", "addresses", "adresse", "correo", "courriel", "dirección", "direccion", "indirizzo", "login", "username"]
    private static let boxes: Set = ["info", "hello", "hi", "contact", "support", "office", "sales", "billing", "admin", "press", "jobs", "team", "privacy", "legal", "security", "noreply", "no-reply", "help", "service", "accounting", "invoices", "partnerships", "marketing"]
    private static func isCue(_ word: String) -> Bool { isNoun(word) || cues.contains(word) }
    private static let cues: Set = ["emailed", "write", "wrote", "send", "sent", "forward", "forwarded", "reply", "contact", "reach", "cc", "bcc", "invite", "schreib", "schreibe", "schick", "schicke", "sende", "account"]
    private static let links: Set = ["to", "is", "at", "contact", "cc", "bcc", "and", "or", "from", "with", "invite", "write", "address", "was", "as", "it's", "that's", "an", "ist", "est", "es", "è", "é", "under", "using", "reach"]
    private static let seen: Set = ["met", "saw", "see", "know", "knew", "found", "visited", "interviewed", "hired", "joined", "the", "a", "this", "that", "our", "my", "your", "new", "buy", "get", "use", "try", "download", "install", "find", "order"]
    /// Words that are never the name in front of the @.
    private static let never: Set = ["me", "us", "him", "her", "it", "them", "you", "he", "she", "we", "they", "i", "this", "that", "these", "those", "here", "there", "one", "ones", "people", "someone", "everyone", "anyone", "somebody", "friends", "colleagues", "guys", "folks", "now", "up", "in", "out", "down", "over", "again", "today", "tomorrow", "yesterday", "tonight", "not", "only", "also", "just", "even", "still", "back", "online", "directly", "or", "and", "but", "is", "are", "was", "were", "be", "been", "being",
                                     "look", "looks", "looked", "looking", "browse", "watch", "listen", "talk", "click", "search", "sign", "signed", "shop", "shopping", "meet", "met", "work", "works", "worked", "working", "see", "available", "live", "more", "visit", "book", "booked", "buy", "bought", "order", "ordered", "download", "read", "try", "check", "hosted", "registered", "register", "learn", "started", "start", "stay", "stayed", "arrive", "arrived", "listed", "sold", "published", "found", "find", "apply", "applied", "posted", "stuff", "things", "everything", "something", "anything", "website", "site", "page", "link", "app", "version", "job", "day", "days", "time", "of", "for", "to", "with", "from", "by", "on", "the", "a", "an", "my", "your", "our", "his", "their", "its", "new", "old", "at", "ät", "located", "based", "aim", "point", "employee", "employees", "team", "engineer", "manager", "developer", "ceo", "price", "prices", "deal", "deals", "good", "better", "best", "cheaper", "free", "love", "ich", "du", "er", "sie", "es", "wir", "ihr", "mich", "mir", "dich", "dir", "uns", "euch", "ihn", "ihm", "ihnen", "schau", "schaut", "guck", "mal", "hier", "nicht", "auch"]

    /// Apple's own look at the sentence. Without the "apple.com" after it, which confuses it.
    private static func isPerson(_ name: String, in sentence: String) -> Bool {
        let text = sentence + " wrote to me.", tagger = NLTagger(tagSchemes: [.nameType]); tagger.string = text
        return text.range(of: name, options: .backwards).map { tagger.tag(at: $0.lowerBound, unit: .word, scheme: .nameType).0 == .personalName } ?? false
    }
    private static func isVerb(_ word: String) -> Bool {
        let text = word + " at home", tagger = NLTagger(tagSchemes: [.lexicalClass]); tagger.string = text
        return tagger.tag(at: text.startIndex, unit: .word, scheme: .lexicalClass).0.map { [.verb, .adverb, .adjective, .pronoun, .preposition, .determiner].contains($0) } ?? false
    }
}
