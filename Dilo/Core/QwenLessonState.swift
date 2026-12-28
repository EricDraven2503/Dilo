import Foundation

/// Rebuilt from accepted turns only. An attempt is useful for planning when a
/// review fails, but doesn't entitle the learner to credit.
struct QwenLessonState: Sendable {
    let attempted: Set<Int>
    private(set) var places: [Int: Int] = [:]
    private let neighbour: Bool
    private let language: Language
    private let history: [Message]
    private let turns: Int

    init(_ request: TutorRequest) {
        neighbour = request.lesson == 2
        language = request.language
        history = request.messages
        turns = request.turns
        attempted = request.attemptedSkills
        guard neighbour else { return }
        let original = request.originalTurns
        var previous: Message?
        var number = 0
        for line in request.messages {
            if line.role == "assistant" { previous = line; continue }
            number += 1
            guard original.contains(number), !Wording.onlyRequestsSupport(line.text) else { continue }
            let asked = previous?.objective ?? previous.flatMap { Self.locationTopic($0.text) }
            let statement = String(line.text.prefix { !".!?。！？\n".contains($0) })
            let answer = statement.trimmingCharacters(in: .whitespacesAndNewlines)
            if !Wording.directQuestion(answer), !Wording.requestsSupport(answer) {
                if places[2] == nil && Self.containsCountry(answer, language: language) { places[2] = number }
                if places[1] == nil && Self.namesCity(answer, prompted: asked == 1, language: language) {
                    places[1] = number
                }
            }
            if places[3] == nil, Self.asksNeighbour(line.text, after: asked) { places[3] = number }
        }
    }

    // Keep the model's judgement of level and independence. Restore omitted
    // citations only from original, identifiable learner contributions.
    func reconcile(_ review: LessonReview) -> LessonReview {
        guard neighbour, review.independent else { return review }
        var evidence = review.evidence.merging(places) { _, actual in actual }
        if places[3] == nil, let n = evidence[3] {
            // "Let's meet at the park" is a real quote but not a question
            // about the neighbour's home.
            let answers = history.filter { $0.role == "user" }
            if !answers.indices.contains(n - 1) || !Wording.directQuestion(answers[n - 1].text) {
                evidence[3] = nil
            }
        }
        return LessonReview(evidence: evidence, levelMet: review.levelMet,
                            independent: review.independent, feedback: review.feedback,
                            uncertain: review.uncertain?.subtracting(evidence.keys))
    }

    var instruction: String {
        guard neighbour else { return "" }
        var rules = [String]()
        if places[1] != nil { rules.append("You already know their city. Never ask where they live again.") }
        if places[2] != nil { rules.append("The country is known. No more geography questions.") }
        if places[3] != nil { rules.append("They asked where you live. Your home is near the park. Continue with local activities or meeting plans, not more questions about homes.") }
        return rules.joined(separator: " ")
    }

    func repeatsLocation(_ question: String, review: LessonReview?) -> Bool {
        guard neighbour, let skill = Self.locationTopic(question) else { return false }
        return places[skill] != nil || review?.evidence[skill] != nil
    }

    var answeringNeighbourQuestion: Bool { neighbour && places[3] == turns }

    // In the neighbour exercise a supplied city leads naturally to the
    // country, then it's the learner's turn to ask. Don't let a short model
    // start the introductions again between these linked questions.
    var nextObjective: Int? {
        guard neighbour, places[1] != nil, let last = history.last, last.role == "user",
              !Wording.directQuestion(last.text), !Wording.requestsSupport(last.text) else { return nil }
        if places[2] == nil { return attempted.contains(2) ? nil : 2 }
        if places[3] == nil && !attempted.contains(3) { return 3 }
        return nil
    }

    // Keep a useful answer to a reciprocal question even if the generated
    // follow-up asks for the city again. Never put the student's city in the
    // neighbour's mouth.
    func nextLine(lead: String, invitations: [String], review: LessonReview?) -> String? {
        guard neighbour, let column = Language.allCases.firstIndex(of: language) else { return nil }
        let past = history.filter { $0.role == "assistant" }.map(\.text)
        let last = history.last?.text ?? ""
        let replying = Self.asksNeighbour(last, after: history.dropLast().last?.objective)
        let home = ["I live near the park.", "Я живу рядом с парком.", "我住在公园附近。", "我住喺公園附近。", "公園の近くに住んでいます。"][column]
        let prefix = !lead.isEmpty ? lead : (replying ? home : "")
        let followUps = [
            ["What's near your home?", "Что есть рядом с твоим домом?", "你家附近有什么？", "你屋企附近有咩呀？", "家の近くに何がありますか？"],
            ["What do you like about your neighbourhood?", "Что тебе нравится в твоём районе?", "你喜欢小区的什么地方？", "你鍾意你住嗰區啲咩呀？", "近所のどんなところが好きですか？"],
            ["Where shall we meet?", "Где встретимся?", "我们在哪儿见？", "我哋喺邊度見呀？", "どこで会いましょうか？"],
            ["What time would suit you?", "Во сколько тебе удобно?", "你几点方便？", "你幾點方便呀？", "何時がいいですか？"],
            ["How will you get there?", "Как ты туда доберёшься?", "你怎么去那儿？", "你點去嗰度呀？", "そこまでどうやって行きますか？"],
            ["What shall we do there?", "Чем займёмся там?", "我们到那儿做什么？", "我哋去到做咩呀？", "そこで何をしましょうか？"]
        ]
        let missing = invitations.indices.compactMap { index -> String? in
            let number = index + 1
            guard !attempted.contains(number), places[number] == nil, review?.evidence[number] == nil,
                  !history.contains(where: { $0.objective == number }) else { return nil }
            return invitations[index]
        }
        guard let question = (missing + followUps.map { $0[column] }).first(where: { !Wording.repeats($0, in: past) }) else { return nil }
        return prefix.isEmpty ? question : prefix + " " + question
    }

    private static func locationTopic(_ line: String) -> Int? {
        let question = Wording.questionOnly(line) ?? line
        let text = question.lowercased()
        if text.range(of: #"\b(?:ask me|ask about|like to ask|question for me|спросить|узнать)\b|想问|想問|聞きたい"#, options: .regularExpression) != nil { return 3 }
        if text.range(of: #"\b(?:what|which|your|the) country\b|\bwhere (?:is|are) .{1,40}located|\bстран[ауые]\b|哪个国家|哪個國家|邊個國家|どの国"#, options: .regularExpression) != nil { return 2 }
        if text.range(of: #"\b(?:what|which) (?:city|town)\b|\byour (?:home ?town|city|town)\b|\b(?:city|town) (?:that |where )?you live\b|\bwhere (?:in .{1,28} |exactly )?(?:do you (?:currently )?(?:live|stay)|are you (?:living|based|from))\b|\b(?:где (?:ты|вы) жив|в каком городе|твой город|ваш город)|住在(?:哪|什么城市)|住哪|住喺邊|どこに住|どの(?:町|街|都市)"#, options: .regularExpression) != nil { return 1 }
        return nil
    }

    private static func asksNeighbour(_ line: String, after goal: Int?) -> Bool {
        let text = (Wording.questionOnly(line) ?? line).lowercased()
        if goal == 1 || goal == 3 {
            if Wording.reciprocal(text) || ["andyou","whataboutyou","howaboutyou"].contains(Wording.key(text)) { return true }
        }
        return text.range(of: #"\bwhere (?:exactly )?(?:do you (?:currently )?(?:live|stay)|are you (?:living|based)|is your (?:home|house))\b|\b(?:which|what) (?:city|town|neighbou?rhood).{0,24}\byou live\b|\b(?:где (?:ты |вы )?жив[её]|в каком городе (?:ты|вы))|[你您]住在?哪|你住喺邊|どこに住|どの(?:町|街|都市)に住"#, options: .regularExpression) != nil
    }

    private static let countries: [Language: Set<String>] = {
        var result: [Language: Set<String>] = [:]
        for language in Language.allCases {
            let locale = Locale(identifier: language == .cantonese ? "zh-Hant" : language.id)
            let names = Locale.Region.isoRegions.compactMap { locale.localizedString(forRegionCode: $0.identifier) }
            result[language] = Set(names.map { $0.lowercased() })
        }
        result[.english, default: []].formUnion(["uk", "usa", "the uk", "england", "scotland", "wales"])
        result[.mandarin, default: []].insert("中国")
        result[.cantonese, default: []].insert("中國")
        result[.japanese, default: []].insert("日本")
        result[.russian, default: []].formUnion(["италии", "россии", "франции", "германии", "англии", "китае", "японии", "испании"])
        return result
    }()

    private static func containsCountry(_ text: String, language: Language) -> Bool {
        let lower = text.lowercased()
        let names = countries[language] ?? []
        if language == .english || language == .russian {
            let words = lower.split { !$0.isLetter && $0 != "-" }
            for i in words.indices {
                for count in 1...min(5, words.count - i) {
                    if names.contains(words[i..<(i + count)].joined(separator: " ")) { return true }
                }
            }
            return false
        }
        return names.contains { !$0.isEmpty && lower.contains($0) }
    }

    private static func namesCity(_ text: String, prompted: Bool, language: Language) -> Bool {
        let prefix = #"(?i)^(?:i (?:live|am living) in |my (?:home ?town|city) is |i['’]m (?:from|in) |я живу в |я из |我住在|我住喺|我住|私は)"#
        let place = text.replacingOccurrences(of: prefix, with: "", options: .regularExpression)
        guard prompted || place != text || text.contains("に住んで") else { return false }
        let city = place.components(separatedBy: CharacterSet(charactersIn: ",，。、「")).first?
            .components(separatedBy: " in ").first?.components(separatedBy: "に住").first?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard city.count >= 2 && city.count <= 48, !containsCountry(city, language: language),
              city.range(of: #"^[\p{L}][\p{L}’'-]*(?: [\p{L}’'-]+){0,3}$"#, options: .regularExpression) != nil,
              !["yes","no","nope","ok","okay","fine","hi","hello","here","nowhere","idontknow","acity","thecity","avillage","asmalltown","город","да","нет","不知道","唔知","はい","いいえ"].contains(Wording.key(city)) else { return false }
        if language == .english || language == .russian {
            return (place != text || city.first?.isUppercase == true) &&
                city.range(of: #"(?i)^(?:i|it|you|my|we|a|the|yes|no|this|that|я|это|мы)\b"#, options: .regularExpression) == nil
        }
        return ConversationCoach.readable(city, in: language.id)
    }
}
