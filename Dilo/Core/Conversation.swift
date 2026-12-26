import Foundation

// Both engines return suggestions. Only this layer can add a line or finish an exercise.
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
            "askyourname", "mayihaveyourname", "whatshouldicallyou", "whatcanicallyou",
            "whatdotheycallyou", "whatnamedoyougoby", "whatdoyougoby", "canihaveyourname",
            "кактебязовут", "каквасзовут", "кактвоёимя", "каквашеимя",
            "你叫什么", "你叫什麼", "你的名字", "怎么称呼", "你叫咩", "點稱呼你", "你個名",
            "お名前は", "名前を教え", "名前は何", "なんと呼", "何と呼"
        ]
        return nameQuestions.contains(where: { value.contains($0) })
    }

    private static func questions(_ text: String) -> [String] {
        let sentences = text.components(separatedBy: CharacterSet(charactersIn: ".!。！\n"))
        return sentences.flatMap { sentence in
            sentence.components(separatedBy: CharacterSet(charactersIn: "?？")).dropLast()
                .map(key).filter { !$0.isEmpty }
        }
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

    // These are positive clues for a very short first exchange, never a pass on their own.
    static func introClues(_ text: String, language: Language) -> Set<Int> {
        let value = text.lowercased().replacingOccurrences(of: "’", with: "'")
        var found = Set<Int>()
        let patterns: (String, String, String)
        switch language {
        case .english:
            patterns = (#"\b(my name('s| is)|call me|(?:i'm|i am)(?!\s+(?:a|an|the|from|fine|well|happy|sorry|here|good|new|not|in|at|ready|doing|tired|glad)\b))\s+\p{L}"#,
                        #"\b(and you|what about you|yours)\b"#,
                        #"\b(hi|hello|hey|good (morning|evening|afternoon)|nice to meet|pleased to meet|likewise|you too)\b"#)
        case .russian:
            patterns = (#"(меня зовут|мо[её] имя)\s+\p{L}"#, #"а (тебя|вас|ты|вы)\b"#, "привет|здравств|познаком|очень приятно")
        case .mandarin:
            patterns = ("我叫|我的名字是|我姓", "你呢|您呢|你叫什么", "你好|您好|认识你|认识您")
        case .cantonese:
            patterns = ("我叫|我個名係|我姓", "你呢|你叫咩", "你好|識到你|幸會")
        case .japanese:
            patterns = ("と申します|私の名前は|私は.+です", "あなたは|そちらは|お名前", "こんにちは|初めまして|はじめまして|よろしく")
        }
        func matches(_ pattern: String) -> Bool { value.range(of: pattern, options: .regularExpression) != nil }
        if matches(patterns.0) { found.insert(1) }
        if matches(patterns.1) || asksName(text) { found.insert(2) }
        if matches(patterns.2) { found.insert(3) }
        return found
    }
}

extension Wording {
    // Match direct requests only. A phrase quoted in a story is still dialogue.
    private static let howToSayPrefix = "^¿?(?:" + [
        #"(?:per (?:favore|piacere)[ ,!]+|(?:scusa|scusami|ciao|senti|allora)[ ,!]+)?"# +
            #"(?:(?:dimmi|mi (?:dici|diresti|spieghi|puoi dire|potresti dire|sa(?:i|presti) dire)|(?:puoi|potresti|sai|sapresti) (?:dirmi|spiegarmi)|vorrei sapere|sai)(?: per favore)?[ ,:]+)?"# +
            #"come (?:si (?:dice|traduce|direbbe|pu[oò] dire|fa a dire)|(?:posso|potrei|faccio a|devo) dire|diresti|dico|dire)"#,
        #"(?:(?:please |(?:can|could|would) you (?:please )?tell me |tell me )?how (?:do (?:you|i|we)|can (?:you|i|we)|would (?:you|i)|to) say)"#,
        #"(?:(?:скажи(?:те)?|подскажи(?:те)?)[ ,]+)?как (?:сказать|будет по-[а-яё]+|говорят|перевести)"#,
        #"(?:dime )?c[oó]mo (?:se dice|digo|puedo decir)"#,
        #"comment (?:dit[- ]on|on dit|dire|est-ce qu'on dit|je peux dire)"#,
        #"wie (?:sagt man|sage ich|sagst du)"#, #"como (?:se diz|digo|posso dizer)"#,
        #"hoe zeg (?:je|ik)"#, #"jak (?:się mówi|powiedzieć)"#,
        #"як (?:сказати|буде [а-яіїє]+ською)"#, #"cum (?:se spune|zic)"#,
        #"hur säger (?:man|jag)"#, #"hvordan (?:siger man|sier man)"#,
        "miten sanotaan", "jak se řekne", #"hogy(?:an)? mondják"#, #"π[ωώ]ς (?:λέμε|λέγεται|να πω)"#
    ].joined(separator: "|") + #")(?=[\s:«“"'‘])"#

    static func expression(in text: String) -> String {
        let line = text.trimmingCharacters(in: .whitespacesAndNewlines)
        for pair in [("«", "»"), ("“", "”"), ("「", "」"), ("\"", "\"")] {
            if let start = line.range(of: pair.0),
               let end = line.range(of: pair.1, range: start.upperBound..<line.endIndex),
               end.lowerBound > start.upperBound {
                return String(line[start.upperBound..<end.lowerBound])
            }
        }
        if let prefix = line.range(of: howToSayPrefix, options: [.regularExpression, .caseInsensitive]) {
            let phrase = line[prefix.upperBound...].trimmingCharacters(in: .init(charactersIn: " :\t\n"))
            if !phrase.isEmpty { return phrase }
        }
        return line
    }

    static func asksHowToSay(_ text: String) -> Bool {
        let value = text.lowercased().replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if let match = value.range(of: howToSayPrefix, options: .regularExpression) {
            return value[match.upperBound...].rangeOfCharacter(from: .alphanumerics) != nil
        }
        let prefix = #"^(?:请问|請問|教我|请告诉我|請話我知)?(?:怎么说|怎麼說|点讲|點講|如何说|如何說)[：:\s「“"]*[\p{L}\p{N}]"#
        let suffix = #".+(?:怎么说|怎麼說|点讲|點講|点样讲|點樣講|"# +
            #"(?:って|は|を)(?:何て|なんて|どう)(?:言う|言います|いう|いいます)(?:の|か)?|"# +
            #" nasıl (?:denir|söylenir|derim))[？?。.!]*$"#
        return value.range(of: prefix, options: .regularExpression) != nil ||
            value.range(of: suffix, options: .regularExpression) != nil
    }
}

extension Dialog {
    // After two different hints, leave the last prompt visible and invite a new attempt.
    func needsNewAnswer(_ text: String) -> Bool {
        guard lesson != nil else { return false }
        let recent = lines.reversed().lazy.filter { $0.user && $0.helpLanguage == nil }.prefix(3)
        let key = Wording.key(text)
        return recent.count == 3 && recent.allSatisfy { Wording.key($0.text) == key }
    }
}

extension TutorRequest {
    private var latest: String? {
        guard translateOnly == nil, let last = messages.last, last.role == "user" else { return nil }
        return last.text
    }
    private var previousTutor: [String] { messages.filter { $0.role == "assistant" }.map(\.text) }
    private var attempts: [String] {
        messages.filter { $0.role == "user" }.map { Wording.key($0.text) }.filter { !$0.isEmpty }
    }
    var repeated: Bool {
        guard let latest else { return false }
        let key = Wording.key(latest)
        return key.isEmpty || messages.dropLast().contains { Wording.key($0.text) == key }
    }
    var eligible: Bool {
        lesson != nil && latest != nil && !repeated && Set(attempts).count >= band.minimum
    }

    private var justGaveName: Bool {
        guard lesson == 1, language == .english, let latest, !known.contains(2) else { return false }
        return latest.lowercased().range(of: #"^\s*(my name( is|['’]s)|i am|i['’]m|call me)\s+[\p{L}.’' -]+\s*[!.]?\s*$"#,
                                       options: .regularExpression) != nil
    }

    // A name alone has one unambiguous follow-up. Skip inference for that turn.
    var needsGeneration: Bool {
        if lesson == nil || translateOnly != nil { return true }
        if repeated || (lesson == 1 && messages.isEmpty) { return false }
        return !(justGaveName && known == [1] && covered.isEmpty)
    }

    var known: [Int] {
        var result = Set(covered)
        if lesson == 1, let latest, !repeated {
            result.formUnion(Wording.introClues(latest, language: language))
        }
        return result.sorted()
    }

    // Preserve the newest reply and both ends of long turns. Bound the text instead of truncating each reply at 115 characters.
    func boundedMessages(byteBudget: Int) -> [Message] {
        var remaining = byteBudget
        var recent: [Message] = []
        for item in messages.reversed() {
            if remaining < 72 { break }
            let limit = min(remaining, recent.isEmpty ? 1200 : (recent.count == 1 ? 430 : 230))
            let text: String
            if item.text.utf8.count <= limit {
                text = item.text
            } else {
                let bytes = item.text.utf8
                let half = (limit - 5) / 2
                let start = String(decoding: bytes.prefix(half), as: UTF8.self).trimmingCharacters(in: .init(charactersIn: "\u{FFFD}"))
                let end = String(decoding: bytes.suffix(half), as: UTF8.self).trimmingCharacters(in: .init(charactersIn: "\u{FFFD}"))
                text = start + " … " + end
            }
            recent.append(Message(role: item.role, text: text))
            remaining -= text.utf8.count
        }
        return Array(recent.reversed())
    }

    func localInput(byteBudget: Int = 2300) throws -> String {
        String(decoding: try JSONEncoder().encode(boundedMessages(byteBudget: byteBudget)), as: UTF8.self)
    }

    func instructions(in catalog: Catalog) -> String {
        var rules = catalog.dialogueRules
        let languageName = catalog.vocabulary(language.id).modelName
        rules.append("Use only \(languageName) in text. CEFR \(band.rawValue). \(catalog.standards[band.rawValue] ?? "")")
        if let plan = catalog.lesson(lesson) {
            rules += catalog.lessonRules
            rules.append("Your role: \(plan.scene) Learner goal: \(plan.goal)")
            let skills = plan.steps.enumerated().map { i, step in
                "\(i+1). \(known.contains(i+1) ? "DONE" : "check"): \(step.skill)"
            }
            rules.append(skills.joined(separator: "\n"))
            if messages.isEmpty {
                rules.append("Open in role. Invite ONE concrete response. Mark all skills and assessments false.")
            } else {
                rules.append("Continue the same scene. DONE items are settled, never ask them again. Assess the last reply before choosing your next move.")
                if (repeated || stalls >= 1) && known.count < 3 {
                    rules.append("The learner may be stuck. Previous focus \(lastFocus). Switch tactics: offer a short sentence starter, choice or clue for a missing skill. Never ask the same thing again.")
                }
                if eligible {
                    rules.append("If all skills are demonstrated and levelMet and independent are true, answer any question, then close with brief specific praise and no question. Otherwise continue naturally.")
                } else {
                    rules.append("Record skills now, but do not close yet. More independent evidence is needed. Never ask for details already given.")
                }
            }
        } else {
            rules.append("Free conversation. Follow their interests and change topic naturally if stuck. No assessment. All flags false, focus 0.")
        }
        rules.append(target.map { "Translate the final text faithfully into \(catalog.vocabulary($0).modelName) in translation only." } ?? "Leave translation empty.")
        return rules.joined(separator: "\n")
    }

    // Replace unusable turns before speech, display or translation. Never attach the old
    // translation to a new line. StudyModel translates missing languages in the usual way.
    func resolve(_ proposed: Reply?, catalog: Catalog) -> Reply? {
        guard translateOnly == nil, proposed != nil || !needsGeneration else { return nil }
        let plan = catalog.lesson(lesson)
        let past = previousTutor
        var earned = Set(known)
        if let proposed, plan != nil, latest != nil, !repeated {
            let reported = proposed.evidence ?? (proposed.goalMet ? [1, 2, 3] : [])
            if !justGaveName { earned.formUnion(reported.filter { (1...3).contains($0) }) }
        }
        let complete = plan != nil && earned.count == 3
        let passed = complete && eligible && proposed?.levelMet == true &&
            proposed?.independent == true && proposed?.goalMet == true
        let intro = lesson == 1
        let firstNameExchange = intro && !covered.contains(2) && earned.contains(2)
        let freshName = intro && earned.contains(1) && !earned.contains(2) && !covered.contains(1)
        let opening = intro && messages.isEmpty
        if let proposed, needsGeneration, !firstNameExchange, !freshName {
            let focus = proposed.focus ?? 0
            let asks = proposed.text.contains("?") || proposed.text.contains("？")
            let asksAgain = intro && earned.contains(1) && Wording.asksName(proposed.text)
            let settled = focus != 0 && (earned.contains(focus) || (focus == lastFocus && stalls >= 1))
            if !asksAgain && !settled && !(passed && asks) && !Wording.repeats(proposed.text, in: past) {
                return Reply(text: proposed.text, translation: proposed.translation, goalMet: complete && proposed.goalMet,
                             levelMet: proposed.levelMet, independent: proposed.independent,
                             evidence: earned.sorted(), focus: focus)
            }
        }

        var options = [(String, Int)]()
        if opening {
            options.append(("open", 1))
        } else if passed {
            if firstNameExchange { options.append(("samDone", 0)) }
            if intro { options.append(("introDone", 0)) }
            options.append(("finish", 0))
        } else if let plan {
            if firstNameExchange { options.append(("nameReply", 0)) }
            if intro && earned.contains(1) && !earned.contains(2) {
                options += [("askName", 2), ("nameHint", 2), ("askAgain", 2)]
            }
            for (i, step) in plan.steps.enumerated() where !earned.contains(i+1) {
                options.append((step.cue, i+1))
            }
            let extras: [String]
            switch band {
            case .a1: extras = ["simple", "response", "extend"]
            case .a2: extras = ["shortExample", "reason", "extend"]
            case .b1: extras = ["example", "alternative", "effect", "revisit"]
            case .b2: extras = ["counter", "trade", "condition", "revisit"]
            case .c1: extras = ["qualify", "perspective", "reframe", "revisit"]
            }
            let completedCues = Set(earned.map { plan.steps[$0-1].cue })
            options += extras.filter { !completedCues.contains($0) }.map { ($0, 0) }
        } else {
            options = [("extend", 0), ("free", 0), ("example", 0), ("feel", 0)]
        }
        for (cue, nextFocus) in options {
            guard let phrases = catalog.cues[cue], let text = phrases[language.id],
                  !Wording.repeats(text, in: past) else { continue }
            return Reply(text: text, translation: target.flatMap { phrases[$0] } ?? "",
                         goalMet: passed, levelMet: passed, independent: passed,
                         evidence: earned.sorted(), focus: nextFocus)
        }
        return nil
    }
}
