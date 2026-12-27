import Foundation

/// Both providers receive the same conversational task. Only the transport and
/// the mechanism for requesting structured output are provider-specific.
struct TutorPrompt: Sendable {
    enum Kind: Sendable { case dialogue, review, translation, help }
    let kind: Kind
    let instructions: String
    let input: String
    var history: [Message] = []
    var maxTokens = 160
    var temperature: Float = 0.2
    var guided = false

    func retrying(_ note: String) -> TutorPrompt {
        TutorPrompt(kind: kind, instructions: instructions + "\n" + note, input: input,
                    history: history, maxTokens: maxTokens, temperature: 0.35)
    }
}

enum ConversationFailure: Error { case invalidResponse }

struct ConversationCoach: Sendable {
    typealias Generator = @Sendable (TutorPrompt) async throws -> String
    let request: TutorRequest
    let lesson: Lesson?
    let language: String
    private let standard: String
    private let destination: String?
    private let messages: [Message]
    private let agreedTime: String?
    private let recall: Bool

    init(_ request: TutorRequest, catalog: Catalog) {
        self.request = request
        lesson = catalog.lesson(request.lesson)
        language = catalog.vocabulary(request.language.id).modelName
        standard = catalog.standards[request.band.rawValue] ?? ""
        destination = (request.explainIn ?? request.target).map { catalog.vocabulary($0).modelName }
        messages = request.messages
        agreedTime = request.rephrase == nil ? Wording.agreedTime(request.messages) : nil
        recall = request.rephrase == nil && request.messages.last.map {
            Wording.directQuestion($0.text) && Wording.asksAboutSelf($0.text)
        } == true
    }

    // Preserve the latest input intact. Prefer complete recent pairs. In long
    // exchanges retain the opening and a sample of earlier details in order.
    private var history: [Message] {
        let prior = Array(messages.dropLast())
        var budget = max(1600, 6400 - (messages.last?.text.utf8.count ?? 0))
        guard prior.reduce(0, { $0 + $1.text.utf8.count + 16 }) > budget else { return prior }
        var selected = [Int: Message]()
        func include(_ index: Int, limit: Int) {
            let source = prior[index]
            let available = min(limit, budget - 16)
            guard available >= 24 else { return }
            var value = source.text
            if value.utf8.count > available {
                var part = ""
                for character in value {
                    guard part.utf8.count + character.utf8.count + 3 <= available else { break }
                    part.append(character)
                }
                value = part + "…"
            }
            selected[index] = Message(role: source.role, text: value)
            budget -= value.utf8.count + 16
        }
        let reserve = budget / 4
        for index in prior.indices.reversed() {
            if budget <= reserve + 40 { break }
            include(index, limit: min(index == prior.count-1 ? 1000 : 560, budget-reserve-16))
        }
        let older = prior.indices.filter { selected[$0] == nil }
        for index in older.prefix(4) { include(index, limit: 160) }
        let rest = Array(older.dropFirst(4))
        let stride = max(1, rest.count / max(1, budget / 200))
        for i in Swift.stride(from: 0, to: rest.count, by: stride) {
            include(rest[i], limit: 180)
            if i + 1 < rest.count && selected[rest[i+1]] == nil && stride > 1 { include(rest[i+1], limit: 180) }
        }
        return selected.keys.sorted().compactMap { selected[$0] }
    }

    private var nameGiven: Bool {
        guard lesson?.id == 1 else { return false }
        for (i, item) in messages.enumerated() where item.role == "user" {
            if item.text.range(
                of: #"(?i)\b(my name('s| is)|i am|i['’]m|call me)\s+\p{L}|меня зовут|我叫|我姓|我個名係|私の名前は|と申します|私は.+です"#,
                options: .regularExpression) != nil { return true }
            if i > 0, Wording.asksName(messages[i-1].text), item.text.split(separator: " ").count <= 3,
               !item.text.contains("?"), !["hi","hello","yes","no","what","sorry"].contains(Wording.key(item.text)) {
                return true
            }
        }
        return false
    }

    private var voice: String {
        let style = request.band == .a1 ? "Short, simple sentences." : standard
        switch request.language {
        case .cantonese: return "用香港口語廣東話同對方傾偈，淨係用繁體粵文。\(style)"
        case .mandarin: return "用自然的中文口语对话。只用简体中文。\(style)"
        case .japanese: return "自然な日本語だけで会話してください。\(style)"
        case .russian: return "Говори только по-русски, как в обычной беседе. \(style)"
        case .english: return "Speak only English. \(style)"
        }
    }

    private var role: String {
        guard let lesson else { return "Chat as a friend. Follow the other person's interests." }
        guard lesson.id == 1 else { return "Play this role: \(lesson.scene)" }
        switch request.language {
        case .english: return "You are Sam, a new classmate."
        case .russian: return "Тебя зовут Сэм. Ты знакомишься с одноклассником."
        case .mandarin: return "你的名字是萨姆。你在跟新同学聊天。"
        case .cantonese: return "你叫阿森，你同新同學傾緊偈。記住你自己個名係阿森。"
        case .japanese: return "あなたの名前はサムです。新しいクラスメートと話しています。"
        }
    }

    private func direction(_ review: LessonReview?) -> String {
        guard let lesson else { return "" }
        let plan = LessonPlan(lesson, request: request, review: review)
        return plan.instruction(alreadyIntroduced: nameGiven)
    }

    func prompt(after review: LessonReview? = nil) -> TutorPrompt {
        if let app = destination, request.explainIn != nil, let question = messages.last {
            return TutorPrompt(kind: .help, instructions: """
            A learner asks how to say an expression in \(language). Return only a JSON object.
            First, "example" is the natural translation in \(language) in its native writing system.
            Then, "explanation" is one short usage tip in \(app) only. No romanization or follow-up.
            """, input: "\(app): " + Wording.expression(in: question.text), maxTokens: 240)
        }
        if let text = request.translateOnly, let target = destination {
            return TranslationQuality.prompt(source: language, target: target, text: text, context: messages)
        }
        let end = request.result(for: review)
        var rules = [voice, role]
        let input = messages.last?.text ?? "Begin the scene now."
        if let old = request.rephrase {
            return TutorPrompt(kind: .dialogue, instructions: """
            \(voice) Rewrite the following line as ONE simpler question. Keep the same facts and change the wording.
            Output only the new question. Do not reply to the question or repeat the greeting.
            """, input: old.text, history: Array(history.suffix(2)), maxTokens: 96, temperature: 0.6)
        } else if end != nil {
            rules.append("Answer the last point and say goodbye briefly. No questions or evaluation.")
        } else if lesson != nil {
            rules.append(direction(review))
            if let agreedTime {
                rules.append("Confirm the agreed time exactly as \(agreedTime). Do not propose another time.")
            } else if recall {
                rules.append("Refer to the speaker as 'you' when recalling the details they shared.")
            } else if !messages.isEmpty {
                rules.append("First respond to their exact words, answering any direct question. Respect their corrections, budget, timing and exclusions.")
            }
            rules.append("Finish with ONE concrete question about the LAST detail they gave. Stay on that topic. Use a question mark. No score or goodbye.")
        } else if let agreedTime {
            rules.append("You agreed on \(agreedTime). Confirm that exact time, written as \(agreedTime), with no new proposal.")
        } else if recall {
            rules.append("They ask about themselves. Refer to the speaker as 'you'. Recall only facts they gave in this chat. If unsure, ask them. Keep their identity separate from yours.")
        } else if !messages.isEmpty && Wording.directQuestion(input) {
            rules.append("Answer the specific question directly. Respect what the speaker already told you, including corrections and exclusions. Give a concrete answer. No follow-up question.")
        } else {
            if !messages.isEmpty {
                rules.append("React to a specific detail or feeling in their message. Ask one short question about something still unknown.")
            }
            if let last = messages.last, messages.dropLast().contains(where: { Wording.key($0.text) == Wording.key(last.text) }) {
                rules.append("They repeated themselves. Move on with a new detail or a simple choice.")
            }
        }
        rules.append("Only your next line. Keep names and facts consistent.")
        return TutorPrompt(kind: .dialogue, instructions: rules.joined(separator: " "), input: input,
                           history: history, maxTokens: request.band.index < 2 ? 112 : 196, temperature: 0.65,
                           guided: lesson != nil && end == nil)
    }

    // After an invalid response, change the task as well as the sampling.
    // Replaying the identical conversation often produces the identical failure.
    private func recovery(from prompt: TutorPrompt, attempt: Int, closing: Bool) -> TutorPrompt {
        if prompt.kind == .translation, let text = request.translateOnly, let target = destination {
            return TutorPrompt(kind: .translation, instructions: "Translate from \(language) to \(target). Return only the natural \(target) translation. Preserve names and numbers.",
                               input: text, maxTokens: 384, temperature: 0.15)
        }
        guard prompt.kind == .dialogue else {
            return prompt.retrying("Use only the requested language and format. Give a short answer.")
        }
        let instruction: String
        if closing { instruction = "Say a brief goodbye. No questions." }
        else if let agreedTime {
            instruction = "Answer with a short confirmation of \(agreedTime). No other time."
        } else if recall {
            instruction = "Answer about your partner using the second person. Use their own details from the earlier conversation."
        } else if request.rephrase != nil {
            instruction = "Reword this question using a different sentence structure. Keep the same topic. End with one question mark."
        } else if messages.isEmpty {
            instruction = "Start the scene with one short question. \(direction(nil))"
        } else if request.retryIndex > 0 && attempt == request.retryIndex {
            instruction = "Restart from the last thing your partner said. Answer them, then ask one specific question that is easy to answer. Keep your role."
        } else if attempt.isMultiple(of: 2) {
            instruction = "Reply to their exact words as a friend, then ask one new concrete question. Skip introductions."
        } else {
            instruction = "Respond with one short, specific comment about what they just said. Answer any question. No greeting."
        }
        let count = request.retryIndex > 0 && attempt == request.retryIndex ? 5 : (attempt.isMultiple(of: 2) ? 3 : 1)
        let memory = recall ? prompt.history : Array(prompt.history.suffix(count))
        let finish = prompt.guided ? " End with one new question about the situation. No farewell." : ""
        return TutorPrompt(kind: .dialogue, instructions: "\(voice) \(role) \(instruction)\(finish) Only your line.",
                           input: prompt.input, history: memory,
                           maxTokens: prompt.maxTokens, temperature: attempt.isMultiple(of: 2) ? 0.72 : 0.48, guided: prompt.guided)
    }

    private func keepsIdentity(_ line: String) -> Bool {
        guard lesson?.id == 1 else { return true }
        let key = Wording.key(line)
        switch request.language {
        case .english: return !key.contains("mynameis") || key.contains("mynameissam")
        case .russian: return !key.contains("менязовут") || key.contains("менязовутсэм")
        case .mandarin: return !key.contains("我叫") || key.contains("我叫萨姆")
        case .cantonese:
            if key.contains("我叫") { return key.contains("我叫阿森") }
            return !key.contains("我係阿") || key.contains("我係阿森")
        case .japanese: return !key.contains("私の名前は") || key.contains("私の名前はサム")
        }
    }

    func respond(using generate: Generator) async throws -> Reply {
        try Task.checkCancellation()
        if request.explainIn != nil, let help = reviewedHelp { return help }
        if request.target == "it", let source = request.translateOnly,
           let idiom = TranslationQuality.italianIdiom(source, language: request.language, context: messages) {
            return Reply(text: source, translation: idiom)
        }
        var review: LessonReview?
        if request.shouldReview && request.originalTurns.count >= request.band.minimum {
            do { review = try await assess(using: generate) }
            catch { try Task.checkCancellation() }
        } else if request.shouldReview {
            // A transcript with too few distinct replies cannot earn a pass.
            review = LessonReview(evidence: request.previous?.evidence ?? [:],
                                  levelMet: false, independent: false, feedback: "")
        }
        let end = request.result(for: review)
        let current = prompt(after: review)
        var past = messages.filter { $0.role == "assistant" }.map(\.text)
        if let old = request.rephrase { past.append(old.text) }
        var lead: String?
        var needsRepair = false
        let attempts = current.kind == .dialogue && end == nil ? 3 : 2
        for attempt in 0..<attempts {
            let index = request.retryIndex + attempt
            let next: TutorPrompt
            if current.guided, let lead {
                // Keep the useful answer. A repair must supply only the missing question.
                let exchange = messages.suffix(3).map(\.text).joined(separator: "\n")
                let strategy = attempt == 1 ? direction(review) : "Give a short choice of two possibilities."
                next = TutorPrompt(kind: .dialogue, instructions: """
                \(voice) \(role) \(strategy)
                Add just one simple follow-up QUESTION to your reply. No greeting or answer. End with a question mark.
                """, input: "\(exchange)\nYour reply so far: \(lead)", maxTokens: 72, temperature: 0.55)
            } else {
                next = index == 0 ? current : recovery(from: current, attempt: index, closing: end != nil)
            }
            try Task.checkCancellation()
            let raw: String
            do { raw = try await generate(next) }
            catch {
                try Task.checkCancellation()
                if end != nil { break }
                if needsRepair { break }
                if attempt == 0 { continue }
                throw error
            }
            try Task.checkCancellation()
            guard let answer = Self.content(raw) else { continue }
            switch current.kind {
            case .translation:
                if let source = request.translateOnly, let target = request.target,
                   let text = TranslationQuality.cleaned(answer, source: source, target: target) {
                    return Reply(text: source, translation: text)
                }
            case .help:
                if let code = request.explainIn, let help = Self.json(Help.self, answer),
                   Self.readable(help.explanation, in: code), Self.readable(help.example, in: request.language.id) {
                    return Reply(text: help.explanation, example: help.example)
                }
            case .dialogue:
                let direct = !current.guided && request.rephrase == nil && !messages.isEmpty && Wording.directQuestion(current.input)
                if current.guided && Self.readable(answer, in: request.language.id) {
                    needsRepair = true
                    if Wording.prematureEnd(answer) { continue }
                }
                guard let line = Wording.singleTurn(answer, past: past, nameGiven: nameGiven,
                                                   question: request.rephrase != nil, closing: end != nil || (direct && attempt == 0)),
                      keepsIdentity(line), Self.readable(line, in: request.language.id) else { continue }
                if end == nil, let last = messages.last, Wording.emptyEcho(line, of: last.text) { continue }
                if recall && Wording.swapsSpeakers(line) { continue }
                if let agreedTime, lead == nil {
                    let values = Wording.times(in: line).map(Wording.key)
                    guard !values.isEmpty, values.allSatisfy({ $0 == Wording.key(agreedTime) }) else { continue }
                }
                if current.guided {
                    guard let question = Wording.questionOnly(line), !Wording.repeats(question, in: past) else {
                        if lead == nil && !Wording.directQuestion(line) { lead = line }
                        continue
                    }
                    if let lead { return Reply(text: lead + " " + question, review: review) }
                    guard let end = line.firstIndex(where: { "?？".contains($0) }) else { continue }
                    return Reply(text: String(line[...end]), review: review)
                }
                return Reply(text: line, review: review)
            case .review: break
            }
        }
        if current.kind == .translation, request.language != .english, let target = request.target,
           target != "en", let destination, let text = request.translateOnly {
            // Last chance for language pairs for which the local model keeps
            // returning the source script. Never display the intermediate text.
            let bridge = TutorPrompt(kind: .translation,
                                     instructions: "Translate this into natural English. Output only the English translation.",
                                     input: text, maxTokens: 384, temperature: 0.1)
            let first = try await generate(bridge)
            try Task.checkCancellation()
            if let plain = Self.content(first),
               let english = TranslationQuality.cleaned(plain, source: text, target: "en") {
                let second = TranslationQuality.prompt(source: "English", target: destination, text: english, context: [])
                let raw = try await generate(second)
                try Task.checkCancellation()
                if let candidate = Self.content(raw),
                   let translated = TranslationQuality.cleaned(candidate, source: english, target: target) {
                    return Reply(text: text, translation: translated)
                }
            }
        }
        if let old = request.rephrase, Wording.asksName(old.text), !nameGiven {
            // A small model often returns "What's your name?" verbatim for every
            // rewrite. Offer an equivalent only on an explicit request for help.
            let variants: [Language: [String]] = [
                .english: ["What should I call you?", "Can you tell me your name?"],
                .russian: ["Как к вам обращаться?", "Как вас зовут?"],
                .mandarin: ["我怎么称呼你？", "你叫什么名字？"],
                .cantonese: ["我應該點稱呼你呀？", "你叫咩名呀？"],
                .japanese: ["何と呼べばいいですか？", "お名前は何ですか？"]
            ]
            if let option = variants[request.language]?.first(where: { !Wording.repeats($0, in: past) }) {
                return Reply(text: option)
            }
        }
        if needsRepair, current.guided, let lesson {
            let plan = LessonPlan(lesson, request: request, review: review)
            if let question = plan.repair(in: request.language, past: past, knowsName: nameGiven) {
                return Reply(text: (lead.map { $0 + " " } ?? "") + question, review: review)
            }
        }
        // A missing farewell must never strand a finished attempt.
        if end != nil { return Reply(text: "", review: review) }
        throw ConversationFailure.invalidResponse
    }

    static func json<T: Decodable>(_ type: T.Type, _ text: String) -> T? {
        guard let body = content(text) else { return nil }
        return try? JSONDecoder().decode(type, from: Data(body.utf8))
    }

    private struct Help: Decodable {
        let example: String
        let explanation: String
    }

    // Keep a small set of common Italian requests independent of the model's
    // handling of homographs (e.g. Italian "fame" versus English "fame").
    var reviewedHelp: Reply? {
        guard request.explainIn == "it", let question = messages.last else { return nil }
        let note: String
        let examples: [Language: String]
        switch Wording.key(Wording.expression(in: question.text)) {
        case "hofame":
            note = "Usa questa espressione per dire che hai voglia di mangiare."
            examples = [.english: "I’m hungry.", .russian: "Я хочу есть.", .mandarin: "我饿了。", .cantonese: "我肚餓喇。", .japanese: "お腹がすきました。"]
        case "hosete":
            note = "Usa questa frase per dire che hai bisogno di bere."
            examples = [.english: "I’m thirsty.", .russian: "Я хочу пить.", .mandarin: "我渴了。", .cantonese: "我口渴喇。", .japanese: "喉が渇きました。"]
        case "vorreiuntavoloperdue", "untavoloperdue", "untavoloperdueperfavore":
            note = "Al ristorante puoi chiedere un tavolo per due così."
            examples = [.english: "A table for two, please.", .russian: "Столик на двоих, пожалуйста.", .mandarin: "请给我们一张两人桌。", .cantonese: "唔該，兩位。", .japanese: "二人です。お願いします。"]
        case "noncapisco":
            note = "Puoi dirlo quando non riesci a seguire ciò che ti stanno dicendo."
            examples = [.english: "I don’t understand.", .russian: "Я не понимаю.", .mandarin: "我听不懂。", .cantonese: "我聽唔明。", .japanese: "分かりません。"]
        case "puoiripetere", "puoiripetereperfavore", "puòripetere":
            note = "È un modo cortese per chiedere di ripetere la frase."
            examples = [.english: "Could you say that again, please?", .russian: "Повторите, пожалуйста.", .mandarin: "请再说一遍，好吗？", .cantonese: "唔該，可唔可以再講一次？", .japanese: "もう一度言っていただけますか。"]
        case "quantocosta":
            note = "Quando indichi un oggetto, puoi chiederne il prezzo così."
            examples = [.english: "How much is this?", .russian: "Сколько это стоит?", .mandarin: "这个多少钱？", .cantonese: "呢個幾多錢呀？", .japanese: "これはいくらですか。"]
        default: return nil
        }
        guard let phrase = examples[request.language] else { return nil }
        return Reply(text: note, example: phrase)
    }

    private static func content(_ raw: String) -> String? {
        var answer = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if answer.hasPrefix("<think>") {
            guard let end = answer.range(of: "</think>") else { return nil }
            answer = String(answer[end.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if answer.hasPrefix("```"), answer.hasSuffix("```"), let line = answer.firstIndex(of: "\n") {
            answer = String(answer[line...].dropLast(3)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard !answer.isEmpty, !answer.contains("<think"), !answer.contains("</think"),
              !answer.contains("<|"), !answer.contains("```") else { return nil }
        return answer
    }

    // Prevent displaying romanization in place of an original, or reading a
    // Chinese explanation aloud with an Italian voice.
    static func readable(_ text: String, in code: String) -> Bool {
        guard !text.isEmpty, text.unicodeScalars.count <= 1200, !text.hasPrefix("{"),
              !text.hasPrefix("["), !text.contains("<|") else { return false }
        let pattern: String
        switch code {
        case "ru", "uk": pattern = #"\p{Cyrillic}"#
        case "zh-Hans", "yue": pattern = #"\p{Han}"#
        case "ja": pattern = #"[\p{Hiragana}\p{Katakana}\p{Han}]"#
        case "el": pattern = #"\p{Greek}"#
        default: pattern = #"\p{Latin}"#
        }
        let letters = text.filter(\.isLetter)
        guard !letters.isEmpty else { return text.contains(where: \.isNumber) }
        let remainder = letters.replacingOccurrences(of: pattern, with: "", options: .regularExpression)
        return remainder.count * 2 < letters.count
    }
}
