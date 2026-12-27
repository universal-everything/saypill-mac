import Foundation
import NaturalLanguage

/// "My email is Fabian at example.com" becomes "My email is fabian@example.com". The speech models write the dots, but rarely the @.
/// "He works at Apple.com" and "look at SayPill.com" stay sentences. The Mac app and the mobile app have the same file: changes belong in both.
enum SpokenEmail {
    static func apply(to text: String, keep: [String] = []) -> String {
        // Without an ending such as ".com" there is no address.
        guard text.range(of: "[\\p{L}\\p{N}](?:\\.|\(point))\\p{L}{2}", options: [.regularExpression, .caseInsensitive]) != nil else { return text }
        let isGerman = Rewriting.tongue(text) == .german
        // The user's own addresses are written as they are saved.
        var out = Rewriting.apply(written, to: text, keep: keep) { f in address(f.part("local"), f.part("domain"), isGerman) }
        out = Rewriting.apply(spoken, to: out, keep: keep) { f in
            let first = f.part("first"), local = f.part("local"), at = f.part("at").trimmingCharacters(in: .whitespaces).lowercased(), domain = f.part("domain")
            guard hasEnding(domain), !Rewriting.words(domain).dropLast().contains(where: never.contains) else { return nil }
            guard at != "at" || isAddress(local, domain, f, isGerman) else { return nil }
            if first.isEmpty { return address(local, domain, isGerman) }
            // "John Smith at gmail.com": an address has no space, so both names belong to it. Not in "Email Sarah at example.org".
            let word = first.trimmingCharacters(in: .whitespaces), isName = local.first?.isUppercase == true && !never.contains(word.lowercased()) && !isCue(word.lowercased()) && !links.contains(word.lowercased()) && isPerson(word, in: f.before + first + local)
            return isName ? address(word + local, domain, isGerman) : first + address(local, domain, isGerman)
        }
        // "marie.dupont.gmail.com": the model left the "at" out. Only for the big providers, and only when someone talks about an address.
        return Rewriting.apply(lost, to: out, keep: keep) { f in
            Rewriting.words(f.before).contains(where: isCue) && !f.part("local").lowercased().hasPrefix("www") ? address(f.part("local"), f.part("domain"), isGerman) : nil
        }
    }

    // MARK: What it looks like

    private static let point = "\\s(?:dot|punkt|punto|ponto|point|punt|kropka|tečka|piste|punct)\\s"
    /// What joins the parts of a name: "anna.miller", "anna dot miller", "john underscore smith".
    private static let joint = "(?:[._+-]|\(point)|\\s(?:underscore|unterstrich|dash|hyphen|minus|bindestrich|plus|tiret|guion|guión|trattino|underline)[\\s-])"
    private static let local = "(?<local>[\\p{L}\\p{N}]+(?:\(joint)[\\p{L}\\p{N}]+)*)"
    /// Up to three words before the dot, because names of companies often come apart: "at universe heavy.io".
    private static let label = "(?!(?:at|ät)\\b)[\\p{L}\\p{N}]+(?:(?:-|\\s(?:dash|hyphen|minus|bindestrich)\\s)[\\p{L}\\p{N}]+)*"
    private static let domain = "(?<domain>(?:\(label)\\s){0,2}\(label)(?:(?:\\.|\(point))[\\p{L}\\p{N}-]+)+)"
    private static let ats = "\\s(?:at|ät|at sign|at-zeichen|klammeraffe|arobase|arroba|chiocciola|apenstaartje|małpa|zavináč|snabel-a|snabela|kukac|собака|собачка)\\s"
    private static let spoken = Rewriting.regex("(?<![\\p{L}\\p{N}@./_-])(?<first>(?-i:\\p{Lu})[\\p{L}'’-]+\\s)?\(local)(?<at>\(ats))\(domain)(?![\\p{L}\\p{N}@])")
    private static let written = Rewriting.regex("(?<![\\p{L}\\p{N}@./_+-])(?<local>[\\p{L}\\p{N}]+(?:[._+-][\\p{L}\\p{N}]+)*)\\s?@\\s?(?<domain>[\\p{L}\\p{N}-]+(?:\\.[\\p{L}\\p{N}-]+)*\\.\\p{L}{2,})(?![\\p{L}\\p{N}@])")
    private static let lost = Rewriting.regex("(?<![\\p{L}\\p{N}@./_-])(?<local>[\\p{L}\\p{N}]+(?:[._-][\\p{L}\\p{N}]+)*)[.-](?<domain>(?:gmail|googlemail|outlook|hotmail|yahoo|icloud|gmx|proton|protonmail|t-online)\\.\\p{L}{2,3})(?![\\p{L}\\p{N}@.-]\\p{L})")

    private static func address(_ local: String, _ domain: String, _ isGerman: Bool) -> String {
        func plain(_ said: String, isDomain: Bool) -> String {
            var s = said.lowercased()
            s = s.replacingOccurrences(of: point, with: ".", options: .regularExpression)
            s = s.replacingOccurrences(of: "\\s(?:underscore|unterstrich|underline)[\\s-]", with: "_", options: .regularExpression)
            s = s.replacingOccurrences(of: "\\s(?:dash|hyphen|minus|bindestrich|tiret|guion|guión|trattino)[\\s-]", with: "-", options: .regularExpression)
            s = s.replacingOccurrences(of: "\\splus[\\s-]", with: "+", options: .regularExpression).filter { !$0.isWhitespace }
            // Hardly any address has letters like ü, and German names are written with ue then. Domains can have them.
            if isDomain { return s }
            if isGerman { for (a, b) in [("ä", "ae"), ("ö", "oe"), ("ü", "ue"), ("ß", "ss")] { s = s.replacingOccurrences(of: a, with: b) } }
            return s.folding(options: .diacriticInsensitive, locale: nil)
        }
        return plain(local, isDomain: false) + "@" + plain(domain, isDomain: true)
    }

    /// Endings of two letters are countries. "At night.We" has none.
    private static func hasEnding(_ domain: String) -> Bool {
        guard let end = domain.lowercased().replacingOccurrences(of: point, with: ".", options: .regularExpression).split(separator: ".").last else { return false }
        return end.count == 2 && Locale.Region.isoRegions.contains { $0.identifier.lowercased() == end } || endings.contains(String(end))
    }
    private static let endings: Set = ["com", "org", "net", "info", "app", "dev", "biz", "edu", "gov", "eu", "uk", "io", "ai", "xyz", "online", "shop", "store", "tech", "cloud", "email", "mail", "site", "website", "blog", "agency", "studio", "design", "digital", "company", "gmbh", "group", "team", "work", "works", "world", "global", "solutions", "systems", "network", "foundation", "berlin", "wien", "hamburg", "koeln", "swiss", "london", "nyc", "paris", "museum", "coop", "pro", "name", "me", "tv", "software", "consulting", "finance", "capital", "ventures", "media", "news", "social", "space", "live", "life", "health", "care", "house", "cafe", "club", "art", "academy", "school", "university", "church", "law", "legal", "tax"]

    // MARK: Is it one?

    private static func isAddress(_ local: String, _ domain: String, _ f: Rewriting.Found, _ isGerman: Bool) -> Bool {
        let name = local.lowercased(), said = f.before + f.part("first"), before = Rewriting.words(said), last = before.last ?? ""
        if never.contains(name) || name.allSatisfy({ $0.isNumber || ".,-".contains($0) }) { return false }
        // "anna.miller", "john_smith", "tom84": nothing else looks like this.
        if name.contains(where: { "._+".contains($0) }) || name.contains(" ") || name.contains(where: \.isNumber) && name.contains(where: \.isLetter) { return true }
        let company = String(domain.lowercased().prefix { $0 != "." }).filter { !$0.isWhitespace }
        if name == company { return false }  // "Get SayPill at saypill.com"
        // German has no "at", so it can only be the sign.
        if isGerman { return true }
        // The names in "John Smith at gmail.com" count as one.
        let link = f.part("first").isEmpty || links.contains(last) || isCue(last) ? last : before.dropLast().last ?? ""
        let isFree = link.isEmpty || links.contains(link) || isCue(link)
        if isFree, before.contains(where: isCue) || Rewriting.words(f.after).prefix(4).contains(where: isNoun) || boxes.contains(name) { return true }
        // Only a few companies have an ending in their own name.
        if ["booking", "monday", "crypto", "amazon", "hotels", "cars", "match"].contains(company) || seen.contains(last) { return false }
        // Nothing but the address, dictated into a field.
        if f.text.length - f.match.range.length <= 1 || last.isEmpty && f.after.range(of: "^(?:,| and| or) \\S+(?: \\S+)? at \\S+\\.\\p{L}{2,}$", options: .regularExpression) != nil { return isPerson(local, in: said + local) || !isVerb(local) }
        // "Give it to Peter at apple.com", but not "Peter at apple.com said yes".
        return !last.isEmpty && local.first?.isUppercase == true && isPerson(local, in: said + local)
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
