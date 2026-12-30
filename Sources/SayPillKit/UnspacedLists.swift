import Foundation

/// Lists in languages that write words without spaces, or join small words to them: Japanese, Chinese, Korean and Thai.
/// The same idea as in SpokenLists and AnnouncedLists: someone counts, or says once that it is a list.
/// The Mac app and the mobile app have the same file: changes belong in both.
enum UnspacedLists {
    private struct Words {
        /// `opens`: may be before the word for a list. `list` stays in the text, `points` goes. `says`: "is", needed if there is no mark.
        var opens: String, list: String, points: String, says: String
        /// "As a list", at the end of the sentence. `need`: "we need" before the first item.
        var asList: String, need: String
        var and: String, tail: String, talks: String
        var ordinals: [String], number: String, noItem: String, colon: String
        var splitsAtSpaces = false
    }
    private static let words: [String: Words] = [
        "ja": Words(opens: "はい|では|じゃあ|えっと|これが|これは|以下が|以下は|私の|僕の|俺の|うちの|明日の|今日の|今週の|来週の|次の|明日は|今日は",
                    list: "(?:買い物|やること|やる事|買うもの|持ち物|タスク|to-?do|予定)?の?(?:リスト|一覧)|(?:必要なもの|買うもの|やること)(?=[はで：:、])", points: "[箇個]条書き(?:で|にして)?|ブレットポイント", says: "は|です|で",
                    asList: "(?:を|の)?(?:[箇個]条書き(?:で|に(?:して(?:ください)?)?)?|リスト(?:で|として|に(?:して(?:ください)?)?))", need: "(?:明日は?|今日は?|私たちは|私は)?(?:必要なのは|買うのは)|(?:明日|今日)は?、",
                    and: "と|や|および|そして|それと", tail: "です(?:ね)?|だ", talks: "長|短|古|新|空|まだ|もう|とても|私は|それは|これは|でも|から|ありがと",
                    ordinals: ["一つ目|1つ目|ひとつ目|第一|第1|まず|最初", "二つ目|2つ目|ふたつ目|第二|第2|次", "三つ目|3つ目|みっつ目|第三|第3", "四つ目|4つ目|よっつ目|第四|第4", "五つ目|5つ目|第五|第5", "六つ目|6つ目|第六|第6", "七つ目|7つ目|第七|第7", "八つ目|8つ目|第八|第8", "九つ目|9つ目|第九|第9", "十個目|10個目|第十|第10"],
                    number: "番号|ナンバー", noItem: "の|回|章|位|日|話|弾|に来|が", colon: "："),
        "zh": Words(opens: "好的?|嗯|那么?|那麼?|这是|這是|以下是|下面是|请|請|我们需要|我們需要|我需要|帮我|幫我|我的|我们的|我們的|明天的|今天的|本周的|本週的|明天|今天|做一个|做一個|列一个|列一個|写一个|寫一個|一个|一個",
                    list: "(?:购物|購物|待办(?:事项)?|待辦(?:事項)?|采购|採購|任务|任務|买菜|買菜)?(?:清单|清單|列表|名单|名單)", points: "要点|要點|项目符号|項目符號", says: "是|如下|有|为|為|包括",
                    asList: "(?:作为|作為|做成|列成|用|以)(?:一个|一個)?(?:列表|清单|清單|要点|要點)(?:的?形式)?", need: "(?:我们|我們|我|咱们)?(?:还|還)?(?:需要|要)(?:买|買)?|(?:明天|今天)[，,]",
                    and: "和|以及|还有|還有|跟|与|與", tail: "(?!)", talks: "不|很|太|在|最|非常|我|你|他|她|它|这|這|那|空|长|長|短|如果|但|因为|因為|谢谢|謝謝|已经|已經",
                    ordinals: ["第一|第1|首先", "第二|第2|其次", "第三|第3", "第四|第4", "第五|第5", "第六|第6", "第七|第7", "第八|第8", "第九|第9", "第十|第10"],
                    number: "数字|號碼|号码", noItem: "[个個次天年名位章页頁节節课課步届季部条條家批代场場期周週]|是", colon: "："),
        "ko": Words(opens: "자|네|그럼|좋아|오케이|여기|이게|이건|이것은|우리는|우리|저는|나는|제|내|나의|저의|오늘|내일|이번|주|다음은|필요한",
                    list: "(?:(?:쇼핑|장보기|할\\s?일|구매|준비물|살\\s?것)\\s*)?(?:목록|리스트)", points: "글머리\\s?기호|불릿\\s?포인트", says: "은|는|입니다|이에요|예요",
                    asList: "(?:을|를)?\\s*(?:목록으로|리스트로|글머리\\s?기호로|목록\\s?형식으로)", need: "(?:우리는|우리|저는|나는)?\\s*(?:필요한\\s?(?:것은|건)|살\\s?것은)\\s*|(?:내일은?|오늘은?),\\s*",
                    and: "그리고|및|또는", tail: "입니다|이에요|예요|이야|이고요", talks: "길|짧|아직|이미|매우|너무|아주|나는|저는|그것|이것|하지만|만약|감사|고마",
                    ordinals: ["첫째|첫\\s?번째|1번째|일단|먼저", "둘째|두\\s?번째|2번째", "셋째|세\\s?번째|3번째", "넷째|네\\s?번째|4번째", "다섯째|다섯\\s?번째|5번째", "여섯째|여섯\\s?번째|6번째", "일곱째|일곱\\s?번째|7번째", "여덟째|여덟\\s?번째|8번째", "아홉째|아홉\\s?번째|9번째", "열째|열\\s?번째|10번째"],
                    number: "번호|넘버", noItem: "주|날|아들|딸|시간|사람|줄|층", colon: ":"),
        "th": Words(opens: "โอเค|เอาล่ะ|นี่คือ|นี่|เราต้องการ|เราต้องซื้อ|เรา|ฉันต้องการ|ฉัน|ผมต้องการ|ผม|ช่วย|ทำ|สร้าง|เขียน|ต้องการ",
                    list: "(?:รายการ|ลิสต์|ลิสท์)(?:ซื้อของ|ช้อปปิ้ง|ของที่ต้องซื้อ|สิ่งที่ต้องทำ|งาน)?(?:ของ(?:ฉัน|ผม|เรา|หนู))?(?:สำหรับ)?(?:พรุ่งนี้|วันนี้)?", points: "บุลเล็ตพอยต์|บูลเล็ตพอยต์|หัวข้อย่อย", says: "คือ|มี|ได้แก่",
                    asList: "(?:เป็นรายการ|เป็นข้อ\\s?ๆ|เป็นลิสต์|เป็นข้อย่อย)", need: "(?:เรา|ฉัน|ผม)?(?:ต้องการ|ต้องซื้อ)|(?:พรุ่งนี้|วันนี้)\\s+",
                    and: "และ|กับ|แล้วก็", tail: "ครับ|ค่ะ|นะคะ|นะครับ", talks: "ไม่|ยาว|สั้น|อยู่|แล้ว|ยัง|มาก|ฉัน|ผม|คุณ|เขา|ถ้า|แต่|ขอบคุณ",
                    ordinals: ["ข้อ(?:ที่)?\\s?(?:หนึ่ง|1|แรก)|อันดับแรก|อย่างแรก|ประการแรก|หนึ่ง", "ข้อ(?:ที่)?\\s?(?:สอง|2)|อันดับ(?:ที่)?\\s?(?:สอง|2)|อย่างที่\\s?(?:สอง|2)|ประการที่\\s?(?:สอง|2)|สอง", "ข้อ(?:ที่)?\\s?(?:สาม|3)|อันดับ(?:ที่)?\\s?(?:สาม|3)|อย่างที่\\s?(?:สาม|3)|ประการที่\\s?(?:สาม|3)|สาม", "ข้อ(?:ที่)?\\s?(?:สี่|4)|อย่างที่\\s?(?:สี่|4)|สี่", "ข้อ(?:ที่)?\\s?(?:ห้า|5)|อย่างที่\\s?(?:ห้า|5)|ห้า", "ข้อ(?:ที่)?\\s?(?:หก|6)", "ข้อ(?:ที่)?\\s?(?:เจ็ด|7)", "ข้อ(?:ที่)?\\s?(?:แปด|8)", "ข้อ(?:ที่)?\\s?(?:เก้า|9)", "ข้อ(?:ที่)?\\s?(?:สิบ|10)"],
                    number: "หมายเลข|เบอร์", noItem: "คน|วัน|ครั้ง|อัน|ชิ้น|ปี|เดือน|บาท", colon: ":", splitsAtSpaces: true),
    ]
    static let codes: Set<String> = Set(words.keys)

    static func find(in text: String, language: String) -> SpokenLists.List? {
        guard text.count > 4, let read = reader(language) else { return nil }
        return read.counted(text) ?? read.announced(text) ?? read.afterwards(text)
    }
    private static let lock = NSLock()
    nonisolated(unsafe) private static var readers: [String: Reader] = [:]
    private static func reader(_ code: String) -> Reader? {
        lock.withLock { if let known = readers[code] { return known }; let new = words[code].map(Reader.init); readers[code] = new; return new }
    }

    private static let start = "(?:^|(?<=[。．.!！?？,，、:：;；\\n]))\\s*", end = Rewriting.regex("[。！？!?\\n]|[.](?=\\s|$)"), mark = Rewriting.regex("[、，,；;]\\s*")

    private struct Reader {
        let words: Words, ordinal: NSRegularExpression, cue: NSRegularExpression, last: NSRegularExpression, and: NSRegularExpression
        init(_ w: Words) {
            words = w
            let gap = w.splitsAtSpaces ? "|(?<=\\s)" : ""
            let order = (1...10).map { "(?<n\($0)>\(w.ordinals[$0 - 1])|(?:\(w.number))\\s*\($0)(?!\\d)|\($0)[.、](?!\\d))" }.joined(separator: "|")
            ordinal = Rewriting.regex("(?:\(start)\(gap))(?:(?:\(w.and))\\s*)?(?:\(order))(?!\\s*(?:\(w.noItem)))(?:は|에는|에|는|로는|로|是)?[、，,.:：]?\\s*(?=\\S)")
            cue = Rewriting.regex(start + "(?<opens>(?:(?:\(w.opens))[，,、\\s]*)*)(?:(?<points>\(w.points))|(?<list>\(w.list)))(?<says>\\s*(?:\(w.says)))?(?<mark>\\s*[:：、，,。.])?(?<space>\\s*)(?=\\S)")
            last = Rewriting.regex("(?<comma>[，,、])?\\s*(?:\(w.asList))\\s*(?=[。.!！]|$|\\n)")
            and = Rewriting.regex("^(?:\(w.and))\\s*")
        }

        /// "第一，买牛奶。第二，…": at least three, or two with a number.
        func counted(_ text: String) -> SpokenLists.List? {
            let source = text as NSString
            var marks: [NSRange] = [], isDigits = true
            for match in ordinal.matches(in: text, range: NSRange(location: 0, length: source.length)) {
                guard let n = (1...10).first(where: { match.range(withName: "n\($0)").location != NSNotFound }) else { continue }
                if n == marks.count + 1 { marks.append(match.range); if source.substring(with: match.range(withName: "n\(n)")).first(where: \.isNumber) == nil { isDigits = false } } else if n > marks.count + 1 { return nil }
            }
            guard marks.count > (isDigits ? 1 : 2) else { return nil }
            var items = marks.indices.map { i in source.substring(with: NSRange(location: marks[i].upperBound, length: (i + 1 < marks.count ? marks[i + 1].location : source.length) - marks[i].upperBound)) }, after = ""
            if items.dropLast().allSatisfy({ sentence($0).rest.isEmpty }) { let last = sentence(items[items.count - 1]); items[items.count - 1] = last.first; after = last.rest }
            return list(source.substring(to: marks[0].location), items, isNumbered: true, after)
        }
        func announced(_ text: String) -> SpokenLists.List? {
            let source = text as NSString
            for match in cue.matches(in: text, range: NSRange(location: 0, length: source.length)) {
                func has(_ name: String) -> Bool { match.range(withName: name).location != NSNotFound }
                guard has("says") || has("mark") || has("points") || match.range(withName: "space").length > 0 && match.range(withName: "opens").length == 0 else { continue }
                let from = match.range.upperBound, stop = end.firstMatch(in: text, range: NSRange(location: from, length: min(2_000, source.length - from)))?.range.upperBound ?? min(source.length, from + 2_000)
                // The rest of the text is only copied for a real list, so that very long texts stay quick.
                let first = source.substring(with: NSRange(location: from, length: stop - from)), mark = has("mark") ? source.substring(with: match.range(withName: "mark")).trimmingCharacters(in: .whitespaces) : ""
                if ![":", "："].contains(mark), first.range(of: "^\\s*(?:\(words.talks))", options: .regularExpression) != nil { continue }
                let items = split(first)
                guard items.count > ([":", "："].contains(mark) || has("points") ? 1 : 2) else { continue }
                var before = source.substring(to: match.range(withName: has("points") ? "points" : has("says") ? "says" : "list").location)
                if !has("points") { before = source.substring(to: has("says") ? match.range(withName: "says").upperBound : match.range(withName: "list").upperBound) }
                return list(before, items, isNumbered: false, source.substring(from: stop).trimmingCharacters(in: .whitespacesAndNewlines))
            }
            return nil
        }
        func afterwards(_ text: String) -> SpokenLists.List? {
            let source = text as NSString
            for match in last.matches(in: text, range: NSRange(location: 0, length: source.length)) {
                let all = source.substring(to: match.range.location) as NSString
                let from = end.matches(in: all as String, range: NSRange(location: max(0, all.length - 2_000), length: min(2_000, all.length))).last?.range.upperBound ?? 0
                guard all.length - from < 2_000 else { continue }
                var said = all.substring(from: from), before = all.substring(to: from)
                if let range = said.range(of: "^\\s*(?:\(words.need))", options: .regularExpression) { before += said[range]; said.removeSubrange(range) } else if said.range(of: "^\\s*(?:\(words.talks))", options: .regularExpression) != nil { continue }
                let items = split(said)
                guard items.count > 1 else { continue }
                return list(before, items, isNumbered: false, source.substring(from: match.range.upperBound))
            }
            return nil
        }

        private func sentence(_ text: String) -> (first: String, rest: String) {
            let source = text as NSString
            guard let stop = end.firstMatch(in: text, range: NSRange(location: 0, length: source.length))?.range else { return (text, "") }
            return (source.substring(to: stop.upperBound), source.substring(from: stop.upperBound).trimmingCharacters(in: .whitespacesAndNewlines))
        }
        private func split(_ sentence: String) -> [String] {
            func parts(_ regex: NSRegularExpression) -> [String] { regex.stringByReplacingMatches(in: sentence, range: NSRange(location: 0, length: (sentence as NSString).length), withTemplate: "\u{1}").components(separatedBy: "\u{1}") }
            var items = parts(mark)
            if items.count == 1, words.splitsAtSpaces { items = parts(Rewriting.regex("\\s+")) }
            items = items.map { and.stringByReplacingMatches(in: $0, range: NSRange(location: 0, length: ($0 as NSString).length), withTemplate: "") }
            // "卵とパン": only if both sides are short, since these small words are also parts of others.
            if let final = items.last, final.count < 16, let cut = final.range(of: words.colon == "：" ? "(?<=\\S)\\s*(?:\(words.and))\\s*(?=\\S)" : words.splitsAtSpaces ? "(?<=\\S)\\s*(?:\(words.and))(?=\\S)" : "\\s(?:\(words.and))\\s|(?<=[^사\\s])(?:과|와|하고)\\s", options: .regularExpression) { items[items.count - 1] = String(final[..<cut.lowerBound]); items.append(String(final[cut.upperBound...])) }
            return items.map(plain).filter { !$0.isEmpty }
        }
        private func plain(_ item: String) -> String {
            var item = item.trimmingCharacters(in: .whitespacesAndNewlines)
            while let last = item.last, "、，,；;。.：:".contains(last) || last.isWhitespace { item.removeLast() }
            return item
        }
        private func list(_ before: String, _ items: [String], isNumbered: Bool, _ after: String) -> SpokenLists.List? {
            var items = items.map(plain), before = before.trimmingCharacters(in: .whitespacesAndNewlines), after = after.trimmingCharacters(in: .whitespacesAndNewlines)
            if !isNumbered, let last = items.last, let range = last.range(of: "(?:\(words.tail))$", options: .regularExpression), range.lowerBound > last.startIndex { items[items.count - 1] = String(last[..<range.lowerBound]).trimmingCharacters(in: .whitespaces) }
            guard items.allSatisfy({ $0.contains { $0.isLetter || $0.isNumber } && $0.count < 120 }) else { return nil }
            while let first = after.first, "。.，,、".contains(first) || first.isWhitespace { after.removeFirst() }
            if let last = before.last, !"！!？?：:\n".contains(last), !("。.".contains(last) && before.count > 14) {
                while let last = before.last, "、，,。.；;".contains(last) || last.isWhitespace { before.removeLast() }
                if !before.isEmpty { before += words.colon }
            }
            return SpokenLists.List(before: before, items: items, isNumbered: isNumbered, after: after)
        }
    }
}
