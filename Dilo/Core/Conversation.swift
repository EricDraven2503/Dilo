import Foundation

// Text checks shared by both providers and both input modes.
enum Wording {
    static func key(_ text: String) -> String {
        text.lowercased().replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: "what's", with: "what is")
            .filter { $0.isLetter || $0.isNumber }
    }

    static func asksName(_ text: String) -> Bool {
        let value = key(text)
        let nameQuestions = [
            "whatisyourname", "whatsyourname", "yournameplease", "tellmeyourname",
            "whatisyourfirstname", "whatisyourfullname", "whatsyourfirstname", "whatwasyourname",
            "askyourname", "mayihaveyourname", "whatshouldicallyou", "whatcanicallyou",
            "whatdotheycallyou", "whatnamedoyougoby", "whatdoyougoby", "canihaveyourname",
            "кактебязовут", "каквасзовут", "кактвоёимя", "каквашеимя", "какквамобращаться",
            "你叫什么", "你叫什麼", "你的名字", "怎么称呼", "你叫咩", "點稱呼你", "你個名",
            "お名前は", "名前を教え", "名前は何", "なんと呼", "何と呼"
        ]
        if (value.contains("mynameis") || value.contains("mynames")) && value.hasSuffix("whatisyours") { return true }
        return nameQuestions.contains(where: { value.contains($0) })
    }

    static func directQuestion(_ text: String) -> Bool {
        if text.contains("?") || text.contains("？") { return true }
        // Dictation can lose the question mark.
        return text.range(of: #"(?i)(?:^|[.!]\s*)(?:how|when|where|why|who|what|which|can you|could you|would you|do you|are you|как|куда|когда|почему|где|сколько)\b|(?:吗|呢|咩|ですか|ますか)[。！]*$"#,
                          options: .regularExpression) != nil
    }

    static func asksAboutSelf(_ text: String) -> Bool {
        let cues = [
            "whatismy", "whatwasmy", "wheredoilive", "whereamiliving", "whereamifrom",
            "whatsmy", "doyouremembermy", "rememberaboutme", "whatdiditell", "whatpetsdoihave",
            "howoldismy", "howoldami", "whatdidisay",
            "какменязовут", "гдеяживу", "откудая", "тыобомнепомнишь",
            "我叫什么", "我叫什麼", "我叫咩", "我的名字", "我個名", "我住在哪", "我住喺邊",
            "私の名前", "私はどこ", "私の出身", "私のことを覚え"
        ]
        let value = key(text)
        return cues.contains(where: value.contains) ||
            text.range(of: #"(?i)\b(?:what|which) \w+ (?:is|was|are|were) my\b|\b(?:как|какой|где|кто)\b.{0,30}\bмо(?:й|я|ю|ё|и)\b|我的.+(?:什么|什麼|哪)|我隻.+(?:叫|幾)|私の.+(?:何|どこ|覚え)"#,
                       options: .regularExpression) != nil
    }

    static func swapsSpeakers(_ answer: String) -> Bool {
        let value = key(answer)
        return ["mynameis", "mynames", "ilivein", "iamfrom", "imfrom", "менязовут", "яживу",
                "thepersonisasked", "thepersonsaid", "thecorrectresponse", "thecorrectanswer", "theyask", "thepartner",
                "thespeaker", "theuser", "thelearner", "theysaid", "theytoldme",
                "我叫", "我住在", "我住喺", "我個名係", "私の名前は"].contains(where: value.hasPrefix)
    }

    static func times(in text: String) -> [String] {
        let pattern = #"(?i)(?<!\d)(?:[01]?\d|2[0-3])(?::[0-5]\d(?:\s*[ap]\.?m\.?)?|\s*(?:[ap]\.?m\.?|o'clock|時|点|點|час(?:а|ов)?))(?![\d\p{Latin}])"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap {
            Range($0.range, in: text).map { String(text[$0]) }
        }
    }

    // A request to recall a settled time is different from a request to
    // negotiate a new one. Only constrain the former, with one unambiguous time.
    static func agreedTime(_ messages: [Message]) -> String? {
        guard let latest = messages.last?.text, times(in: latest).isEmpty,
              latest.range(of: #"(?i)(?:what time|when).*(?:agree|say|decide|again|settle|arrange)|во сколько.*(?:договор|решил)|(?:约好|約好|約咗|说好).*(?:几点|幾點)|何時.*(?:決め|約束|だっ)"#,
                           options: .regularExpression) != nil else { return nil }
        for message in messages.dropLast().suffix(4).reversed() {
            let values = times(in: message.text)
            if !values.isEmpty { return values.count == 1 ? values[0] : nil }
        }
        return nil
    }

    // Do not let a short acknowledgment or a verbatim echo become a dead end.
    // A short direct answer ("Yes" / "No") can be perfectly appropriate.
    static func emptyEcho(_ answer: String, of input: String) -> Bool {
        let value = key(answer)
        if value == key(input) { return true }
        guard !directQuestion(input) else { return false }
        return ["yes", "no", "sure", "right", "да", "нет", "хорошо", "是", "好", "係", "唔係",
                "はい", "いいえ", "そうです"].contains(value)
    }

    // A decimal point or the abbreviation in "5 p.m." is part of the
    // question, not a boundary between the preceding reply and the question.
    static func questionStart(in prefix: Substring) -> String.Index {
        for i in prefix.indices.reversed() where ".!。！\n，".contains(prefix[i]) {
            if prefix[i] == "，" {
                let next = prefix[prefix.index(after: i)...]
                if !["你","您","要不要","想唔想","可唔可以","要幾多","一齊","我哋","可以"].contains(where: next.hasPrefix) { continue }
            }
            if prefix[i] == "." {
                let after = prefix.index(after: i)
                if after < prefix.endIndex, !prefix[after].isWhitespace { continue }
                let tail = prefix[...i].suffix(4).lowercased()
                if tail == "p.m." || tail == "a.m." {
                    if prefix[after...].first(where: { !$0.isWhitespace })?.isUppercase != true { continue }
                }
            }
            return prefix.index(after: i)
        }
        return prefix.startIndex
    }

    private static func questions(_ text: String) -> [String] {
        var start = text.startIndex
        var result = [String]()
        for end in text.indices where "?？".contains(text[end]) {
            if let question = questionOnly(String(text[start...end])) { result.append(key(question)) }
            start = text.index(after: end)
        }
        return result
    }

    private static func similar(_ a: String, _ b: String) -> Bool {
        if a == b { return true }
        // A different price, platform or appointment can make the same wording meaningful.
        if a.filter(\.isNumber) != b.filter(\.isNumber) { return false }
        let length = min(a.count, b.count)
        if length >= 7 && (a.hasSuffix(b) || b.hasSuffix(a)) { return true }
        guard length >= 12, max(a.count, b.count) < length * 2 else { return false }
        func pairs(_ s: String) -> Set<String> {
            Set(zip(s, s.dropFirst()).map { String([$0.0, $0.1]) })
        }
        let x = pairs(a), y = pairs(b)
        return Double(2 * x.intersection(y).count) >= 0.87 * Double(x.count + y.count)
    }

    static func repeats(_ text: String, in past: [String]) -> Bool {
        let candidate = key(text)
        let asks = questions(text)
        if candidate.isEmpty || asks.count > 1 { return true }
        // A string of unrelated "favourite X?" questions is still a loop.
        func preference(_ s: String) -> Bool {
            ["whatisyourfavorite", "whatisyourfavourite", "какойтвойлюбимый", "тебебольшевсего",
             "你最喜欢", "你最鍾意", "一番好きな"].contains(where: s.contains)
        }
        if let question = asks.first, preference(question),
           past.suffix(4).contains(where: { questions($0).contains(where: preference) }) { return true }
        return past.contains { previous in
            let old = key(previous)
            if candidate == old { return true }
            let previousQuestions = questions(previous)
            if let question = asks.first {
                if previousQuestions.contains(where: { similar(question, $0) }) { return true }
                if question.count >= 6 && old.hasSuffix(question) { return true }
            }
            return previousQuestions.contains { $0.count >= 6 && candidate.hasSuffix($0) }
        }
    }

    static func speakerLine(_ answer: String) -> String {
        var text = answer.replacingOccurrences(
            of: #"(?i)^\s*(assistant|tutor|partner|you)\s*:\s*"#, with: "", options: .regularExpression)
        if let next = text.range(of: #"(?im)^\s*(assistant|user|tutor|student|learner|partner(?: \(latest\))?|you)\s*:"#,
                                 options: .regularExpression) {
            text = String(text[..<next.lowerBound])
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // A second question, a speaker label or an echoed question should not cost
    // the learner an otherwise useful reply. Keep complete sentences only.
    static func singleTurn(_ answer: String, past: [String], nameGiven: Bool,
                           question: Bool, closing: Bool) -> String? {
        let text = speakerLine(answer)
        var choices = [String]()
        if let mark = text.firstIndex(where: { "?？".contains($0) }) {
            let through = String(text[...mark])
            let prefix = text[..<mark]
            let boundary = questionStart(in: prefix)
            if boundary > prefix.startIndex, prefix[prefix.index(before: boundary)] == "，" {
                choices.append(String(prefix[..<prefix.index(before: boundary)]) + "。")
            } else if boundary > prefix.startIndex {
                choices.append(String(prefix[..<boundary]).trimmingCharacters(in: .whitespacesAndNewlines))
            }
            let after = String(text[text.index(after: mark)...]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !closing {
                if !after.contains("?") && !after.contains("？") { choices.insert(text, at: 0) }
                else {
                    // Often the first question merely echoes the student's words.
                    let followups = after.split(whereSeparator: { "?？".contains($0) })
                    if let last = followups.last, after.last == "?" || after.last == "？" {
                        let followup = last.trimmingCharacters(in: .whitespacesAndNewlines) + (after.last == "?" ? "?" : "？")
                        choices.insert(followup, at: 0)
                    }
                    // Preserve the response to their question or concern before a follow-up.
                    if prefix.contains(where: { ".!。！".contains($0) }) { choices.insert(through, at: 0) }
                    else { choices.append(through) }
                }
            }
        } else if !question { choices = [text] }
        return choices.first { value in
            let key = key(value)
            return !key.isEmpty && !["hi", "hello", "ok", "okay"].contains(key) &&
                (!question || value.contains("?") || value.contains("？")) &&
                (!nameGiven || !asksName(value)) && !repeats(value, in: past)
        }
    }

}

extension Wording {
    // Match direct requests only. A phrase quoted in a story is still dialogue.
    private static let howToSayPrefix = "^¿?(?:" + [
        #"(?:per (?:favore|piacere)[ ,!]+|(?:scusa|scusami|ciao|senti|allora)[ ,!]+)?"# +
            #"(?:(?:dimmi|mi (?:dici|diresti|spieghi|puoi dire|potresti dire|sa(?:i|presti) dire)|(?:puoi|potresti|sai|sapresti) (?:dirmi|spiegarmi)|vorrei sapere|sai)(?: per favore)?[ ,:]+)?"# +
            #"come[ ,，]+(?:si[ ,，]+(?:dice|traduce|direbbe|pu[oò] dire|fa a dire)|(?:posso|potrei|faccio a|devo)[ ,，]+dire|diresti|dico|dire(?![,，]))"#,
        #"(?:(?:please |(?:can|could|would) you (?:please )?tell me |tell me )?how (?:do (?:you|i|we)|can (?:you|i|we)|would (?:you|i)|to) say)"#,
        #"(?:(?:скажи(?:те)?|подскажи(?:те)?)[ ,]+)?как (?:сказать|будет по-[а-яё]+|говорят|перевести)"#,
        #"(?:dime )?c[oó]mo (?:se dice|digo|puedo decir)"#,
        #"comment (?:dit[- ]on|on dit|dire|est-ce qu'on dit|je peux dire)"#,
        #"wie (?:sagt man|sage ich|sagst du)"#, #"como (?:se diz|digo|posso dizer)"#,
        #"hoe zeg (?:je|ik)"#, #"jak (?:się mówi|powiedzieć)"#,
        #"як (?:сказати|буде [а-яіїє]+ською)"#, #"cum (?:se spune|zic)"#,
        #"hur säger (?:man|jag)"#, #"hvordan (?:siger man|sier man)"#,
        "miten sanotaan", "jak se řekne", #"hogy(?:an)? mondják"#, #"π[ωώ]ς (?:λέμε|λέγεται|να πω)"#
    ].joined(separator: "|") + #")(?=$|[\s,.:;!?…，：。？！«“"'‘])"#

    private static let studyLanguage = #"in (?:inglese|russo|(?:cinese )?mandarino|(?:cinese )?cantonese|cinese|giapponese|english|russian|mandarin|cantonese|chinese|japanese)"#
    private static let quotedRequest = #"^[«“"‘「].+[»”"’」],?\s+come si (?:dice|traduce)(?: "# + studyLanguage + #")?[?.!]*$"#

    // Dictation may put a pause or even a sentence break immediately after
    // the command. Remove punctuation at that boundary only.
    private static let commandBoundary = CharacterSet(charactersIn: " \t\n,.:;!?…，：。？！")
    private static func withoutCommand(_ value: Substring) -> String {
        var phrase = String(value.unicodeScalars.drop(while: { commandBoundary.contains($0) }))
        phrase = phrase.replacingOccurrences(of: #"(?i)^(?:questo|questa frase|questa cosa)\s*[:,，：]\s*"#,
                                             with: "", options: .regularExpression)
        return phrase.replacingOccurrences(of: "(?i)^" + studyLanguage + #"(?:[\s,:;.?!…，：。？！]+|$)|[ ,，]+"# + studyLanguage + #"[?.!。？！]*$"#,
                                            with: "", options: .regularExpression)
    }

    static func expression(in text: String) -> String {
        let line = text.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let prefix = line.range(of: howToSayPrefix, options: [.regularExpression, .caseInsensitive])
        // A bare expression may contain quoted words. Keep the whole sentence.
        if prefix == nil && !asksHowToSay(line) { return line }
        for pair in [("«", "»"), ("“", "”"), ("「", "」"), ("\"", "\""), ("‘", "’")] {
            if let start = line.range(of: pair.0),
               let end = line.range(of: pair.1, range: start.upperBound..<line.endIndex),
               end.lowerBound > start.upperBound {
                return line[start.upperBound..<end.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        if let prefix {
            // A question mark outside a quotation belongs to the request. Preserve
            // punctuation inside quotes, including the learner's own questions.
            let phrase = withoutCommand(line[prefix.upperBound...])
                .trimmingCharacters(in: .init(charactersIn: " \t\n?？"))
            if phrase.hasPrefix("'"), phrase.hasSuffix("'"), phrase.count > 2 {
                return String(phrase.dropFirst().dropLast())
            }
            if line.hasSuffix("?"), phrase.range(of: #"(?i)^(?:come|dove|dov['’]è|perché|quanto|chi|quando|a che ora|quale|cosa|che cosa|puoi|potresti|potrei|posso|mi dai)\b"#, options: .regularExpression) != nil {
                return phrase + "?"
            }
            return phrase
        }
        return line.replacingOccurrences(of: #"^(?:请问|請問|教我|请告诉我|請話我知)?(?:怎么说|怎麼說|点讲|點講|如何说|如何說)[：:\s]*"#,
                                         with: "", options: .regularExpression)
            .replacingOccurrences(of: howToSaySuffix, with: "", options: [.regularExpression, .caseInsensitive])
    }

    private static let howToSaySuffix = #"(?:怎么说|怎麼說|点讲|點講|点样讲|點樣講|"# +
        #"(?:って|は|を)(?:何て|なんて|どう)(?:言う|言います|いう|いいます)(?:の|か)?|"# +
        #" nasıl (?:denir|söylenir|derim))[？?。.!]*$"#

    static func asksHowToSay(_ text: String) -> Bool {
        let value = text.lowercased().replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if let match = value.range(of: howToSayPrefix, options: .regularExpression) {
            return withoutCommand(value[match.upperBound...]).rangeOfCharacter(from: .alphanumerics) != nil
        }
        let prefix = #"^(?:请问|請問|教我|请告诉我|請話我知)?(?:怎么说|怎麼說|点讲|點講|如何说|如何說)[：:\s「“"]*[\p{L}\p{N}]"#
        return value.range(of: prefix, options: .regularExpression) != nil ||
            value.range(of: ".+" + howToSaySuffix, options: .regularExpression) != nil ||
            value.range(of: quotedRequest, options: .regularExpression) != nil
    }
}
