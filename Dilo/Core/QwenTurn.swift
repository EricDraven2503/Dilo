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

    init(_ request: TutorRequest, catalog: Catalog) {
        self.request = request
        lesson = catalog.lesson(request.lesson)
        language = catalog.vocabulary(request.language.id).modelName
        standard = catalog.standards[request.band.rawValue] ?? ""
        destination = (request.explainIn ?? request.target).map { catalog.vocabulary($0).modelName }
        messages = request.messages
        agreedTime = request.rephrase == nil ? Wording.agreedTime(request.messages) : nil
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
        let n = request.turns
        if n == 0 {
            return lesson.id == 1
                ? "Greet a new classmate and ask their name. Save your own introduction for later."
                : "Open with one specific question or offer. The other person's goal: \(lesson.goal)"
        }
        if n + 1 >= request.band.maximum { return "Invite one last detail to finish this conversation." }
        if lesson.id == 1 && nameGiven && n < 3 {
            return "The introductions are over. Get to know each other before class. Ask about school or sitting together."
        }
        if let evidence = (review ?? request.previous)?.evidence,
           let i = lesson.steps.indices.first(where: { evidence[$0+1] == nil }),
           !(lesson.id == 1 && nameGiven && i == 0) {
            return "If it makes sense, give the other person a new opportunity to \(lesson.steps[i].skill)."
        }
        if n * 3 < request.band.minimum { return "Help the other person \(lesson.goal)" }
        let i = n * 3 >= request.band.minimum * 2 ? 1 : 0
        return "If relevant: \(lesson.developments[i]) Skip anything already settled."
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
            return TutorPrompt(kind: .translation, instructions: """
            Translate this \(language) sentence into \(target). Preserve who is speaking and who is addressed. Output the \(target) translation only.
            """, input: text, maxTokens: 384)
        }
        let end = request.result(for: review)
        var rules = [voice, role]
        let input = messages.last?.text ?? "Begin the scene now."
        if let old = request.rephrase {
            rules.append("Replace your last line with ONE simpler question in different words. Keep the facts and the same topic. Your old line was: \(old.text)")
        } else if end != nil {
            rules.append("Answer the last point and say goodbye briefly. No questions or evaluation.")
        } else if let agreedTime {
            rules.append("You agreed on \(agreedTime). Confirm that exact time, written as \(agreedTime), with no new proposal.")
        } else if !messages.isEmpty && Wording.directQuestion(input) {
            rules.append("Answer the specific question directly. Respect what the speaker already told you, including corrections and exclusions. Give a concrete answer. No follow-up question.")
        } else {
            if !messages.isEmpty {
                rules.append("React to a specific detail or feeling in their message. Ask one short question about something still unknown.")
            }
            rules.append(direction(review))
            if let last = messages.last, messages.dropLast().contains(where: { Wording.key($0.text) == Wording.key(last.text) }) {
                rules.append("They repeated themselves. Move on with a new detail or a simple choice.")
            }
        }
        rules.append("Only your next line. Keep names and facts consistent.")
        return TutorPrompt(kind: .dialogue, instructions: rules.joined(separator: " "), input: input,
                           history: history, maxTokens: request.band.index < 2 ? 112 : 196, temperature: 0.65)
    }

    // After an invalid response, change the task as well as the sampling.
    // Replaying the identical conversation often produces the identical failure.
    private func recovery(from prompt: TutorPrompt, attempt: Int, closing: Bool) -> TutorPrompt {
        guard prompt.kind == .dialogue else {
            return prompt.retrying("Use only the requested language and format. Give a short answer.")
        }
        let instruction: String
        if closing { instruction = "Say a brief goodbye. No questions." }
        else if let agreedTime {
            instruction = "Answer with a short confirmation of \(agreedTime). No other time."
        } else if let old = request.rephrase {
            instruction = "Ask a simpler question instead of this one: \(old.text) Use different words and end with a question mark."
        } else if messages.isEmpty {
            instruction = "Start the scene with one short question. \(direction(nil))"
        } else if attempt.isMultiple(of: 2) {
            instruction = "Reply to their exact words as a friend, then ask one new concrete question. Skip introductions."
        } else {
            instruction = "Respond with one short, specific comment about what they just said. Answer any question. No greeting."
        }
        let count = attempt.isMultiple(of: 2) ? 3 : 1
        return TutorPrompt(kind: .dialogue, instructions: "\(voice) \(role) \(instruction) Only your line.",
                           input: prompt.input, history: Array(prompt.history.suffix(count)),
                           maxTokens: prompt.maxTokens, temperature: attempt.isMultiple(of: 2) ? 0.72 : 0.48)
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
        let attempts = current.kind == .dialogue && end == nil ? 3 : 2
        for attempt in 0..<attempts {
            let index = request.retryIndex + attempt
            let next = index == 0 ? current : recovery(from: current, attempt: index, closing: end != nil)
            try Task.checkCancellation()
            let raw: String
            do { raw = try await generate(next) }
            catch {
                try Task.checkCancellation()
                if end != nil { break }
                if attempt == 0 { continue }
                throw error
            }
            try Task.checkCancellation()
            guard let answer = Self.content(raw) else { continue }
            switch current.kind {
            case .translation:
                if let target = request.target, Self.readable(answer, in: target) {
                    return Reply(text: current.input, translation: answer)
                }
            case .help:
                if let code = request.explainIn, let help = Self.json(Help.self, answer),
                   Self.readable(help.explanation, in: code), Self.readable(help.example, in: request.language.id) {
                    return Reply(text: help.explanation, example: help.example)
                }
            case .dialogue:
                let direct = request.rephrase == nil && !messages.isEmpty && Wording.directQuestion(current.input)
                guard let line = Wording.singleTurn(answer, past: past, nameGiven: nameGiven,
                                                   question: request.rephrase != nil, closing: end != nil || (direct && attempt == 0)),
                      keepsIdentity(line), Self.readable(line, in: request.language.id) else { continue }
                if let agreedTime {
                    let values = Wording.times(in: line).map(Wording.key)
                    guard !values.isEmpty, values.allSatisfy({ $0 == Wording.key(agreedTime) }) else { continue }
                }
                return Reply(text: line, review: review)
            case .review: break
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
