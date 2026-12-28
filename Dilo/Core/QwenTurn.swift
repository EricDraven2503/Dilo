import Foundation

/// Both providers receive the same conversational task. Only the transport and
/// the mechanism for requesting structured output are provider-specific.
struct TutorPrompt: Sendable {
    enum Kind: Sendable { case dialogue, review, translation, help, usage }
    static let opening = "Begin the scene now."
    let kind: Kind
    let instructions: String
    let input: String
    var history: [Message] = []
    var maxTokens = 160
    var temperature: Float = 0.2
    var guided = false

    // Foundation Models expects pairs of prompts and accepted responses.
    // A lesson begins with the tutor, so restore the request that elicited
    // that opening. Keep the current input outside the completed turns.
    var appleDialogue: (past: [(prompt: String, response: String)], input: String) {
        var turns = [(prompt: String, response: String)]()
        var pending = [String]()
        for message in history {
            if message.role == "user" {
                pending.append(message.text)
            } else if message.role == "assistant" {
                let prior = pending.isEmpty ? (guided && turns.isEmpty ? Self.opening : "Continue our conversation.")
                                            : pending.joined(separator: "\n")
                turns.append((prior, message.text))
                pending.removeAll(keepingCapacity: true)
            }
        }
        // A repair can have a final unanswered learner line.
        return (turns, (pending + [input]).joined(separator: "\n"))
    }

    func retrying(_ note: String) -> TutorPrompt {
        TutorPrompt(kind: kind, instructions: instructions + "\n" + note, input: input,
                    history: history, maxTokens: maxTokens, temperature: 0.35, guided: guided)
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
    private let context: TurnContext
    private let agreedTime: String?
    private let recall: Bool
    private let correction: DialogueContext.Correction?
    let tutor: TutorKind
    private let qwenLesson: QwenLessonState?
    let invitations: [String]
    let help: ExpressionTutor?

    init(_ request: TutorRequest, catalog: Catalog, tutor: TutorKind = .apple) {
        self.request = request
        self.tutor = tutor
        qwenLesson = tutor == .qwen && request.lesson != nil ? QwenLessonState(request) : nil
        lesson = catalog.lesson(request.lesson)
        invitations = lesson.flatMap { catalog.vocabulary(request.language.id).invitations?[$0.id - 1] } ?? []
        let name = catalog.vocabulary(request.language.id).modelName
        language = name
        if let code = request.explainIn, let question = request.messages.last {
            help = ExpressionTutor(source: Wording.expression(in: question.text), study: request.language,
                                   language: name, app: catalog.vocabulary(code), tutor: tutor,
                                   sourceCode: request.translateFrom ?? code)
        } else {
            help = nil
        }
        standard = catalog.standards[request.band.rawValue] ?? ""
        destination = (request.explainIn ?? request.target).map { catalog.vocabulary($0).modelName }
        messages = request.messages
        context = TurnContext(request)
        agreedTime = request.rephrase == nil ? Wording.agreedTime(request.messages) : nil
        recall = request.rephrase == nil && request.messages.last.map {
            Wording.directQuestion($0.text) && Wording.asksAboutSelf($0.text)
        } == true
        correction = recall ? DialogueContext.correction(in: Array(request.messages.dropLast()),
                                                           for: request.messages.last?.text ?? "") : nil
    }

    private var history: [Message] {
        DialogueContext.history(messages, tutor: tutor)
    }

    private var nameGiven: Bool {
        lesson?.id == 1 && Wording.introduced(in: messages)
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
        guard context.ongoing else { return sceneRole }
        return "\(sceneRole) This conversation is already in progress. Answer the latest message. Keep earlier decisions. Do not greet, introduce yourself or restart the scene."
    }

    private var sceneRole: String {
        guard let lesson else { return "Chat as a friend. Follow the other person's interests." }
        guard lesson.id == 1 else { return "Play this role: \(lesson.scene)" }
        switch request.language {
        case .english: return context.ongoing ? "You are Sam, their classmate." : "You are Sam, a new classmate."
        case .russian: return context.ongoing ? "Ты Сэм. Продолжай разговор с одноклассником." : "Тебя зовут Сэм. Ты знакомишься с одноклассником."
        case .mandarin: return context.ongoing ? "你叫萨姆。继续和同学刚才的对话。" : "你的名字是萨姆。你在跟新同学聊天。"
        case .cantonese: return context.ongoing ? "你係阿森，繼續同同學傾頭先嘅話題。" : "你叫阿森，你同新同學傾緊偈。記住你自己個名係阿森。"
        case .japanese: return context.ongoing ? "あなたはサムです。クラスメートとの会話を続けてください。" : "あなたの名前はサムです。新しいクラスメートと話しています。"
        }
    }

    private func hasPrice(_ line: String) -> Bool {
        line.range(of: #"(?i)[£$€¥￥₽]|\b(?:pounds?|dollars?|euros?|quid|roubles?|рубл\w*)\b|[元円蚊]|(?:costs?|price is|стоит)\s+\d+"#,
                   options: .regularExpression) != nil
    }

    private func invitation(for focus: Int) -> String {
        let original = invitations[focus]
        if focus == 2, let lesson, messages.contains(where: { $0.objective == 3 }),
           let alternative = LessonPlan.clarification(lesson.id, language: request.language),
           !messages.contains(where: { $0.text.hasSuffix(alternative) }) { return alternative }
        if lesson?.id == 23, focus == 2, messages.contains(where: { $0.role == "assistant" && hasPrice($0.text) }) {
            return Wording.questionOnly(original) ?? original
        }
        guard messages.contains(where: { $0.objective == focus + 1 }) || request.rephrase != nil ||
                (lesson?.id == 1 && focus == 0 && nameGiven) else { return original }
        // Returning to a missing skill should never reopen the conversation.
        let variants: [String]
        switch (lesson?.id, focus) {
        case (1, 0):
            variants = ["What name should I put on your class card?", "Какое имя написать на твоей карточке?", "你的名牌上写什么名字？", "你張名牌要寫咩名呀？", "名札には何と書きますか？"]
        case (1, 1):
            variants = ["Do you have a question for me about school?", "Что хочешь спросить у меня о школе?", "关于学校，你想问我什么？", "關於學校你想問我咩呀？", "学校のことで私に何を聞きたいですか？"]
        case (1, 2):
            variants = ["I'm happy we met. Are you glad too?", "Я рад нашему знакомству. А ты?", "认识你我很开心，你呢？", "識到你好開心，你呢？", "知り合えてうれしいです。あなたはどうですか？"]
        default: return original
        }
        guard let column = Language.allCases.firstIndex(of: request.language) else { return original }
        return variants[column]
    }

    private func direction(_ review: LessonReview?) -> String {
        guard let lesson else { return "" }
        let plan = LessonPlan(lesson, request: request, review: review, qwen: qwenLesson)
        var instruction = plan.instruction(alreadyIntroduced: nameGiven)
        if let qwenLesson, !qwenLesson.instruction.isEmpty { instruction += " " + qwenLesson.instruction }
        if let focus = plan.focus {
            return instruction + " Answer their latest point briefly, then ask this in character: " + invitation(for: focus)
        }
        if tutor == .qwen, plan.turns > 0 {
            // Quote the learner's choices with the speaker identified. A list of
            // imperative goals easily makes a small model play the other part.
            let settled = plan.discussedAnswers(in: messages, review: review ?? request.previous)
            if !settled.isEmpty {
                instruction += " Your partner already said (their words, never yours): " + settled
            }
        }
        if request.language != .english, plan.variation == nil, plan.turns > 0, context.move != .answer,
           let pivot = plan.pivot(in: request.language) {
            instruction += " If it fits, ask in your own words: \(pivot)"
        }
        return instruction
    }

    // If a model keeps asking for a settled detail, first try a follow-up
    // about the outstanding part of this same exchange.
    private func pivot(_ review: LessonReview?, afterAnswer: Bool = false) -> String? {
        guard let lesson, !messages.isEmpty, !recall, afterAnswer || context.move != .answer,
              request.rephrase == nil else { return nil }
        let plan = LessonPlan(lesson, request: request, review: review, qwen: qwenLesson)
        guard plan.focus == nil else { return nil }
        if let next = qwenLesson?.nextLine(lead: "", invitations: invitations, review: review ?? request.previous) {
            return Wording.questionOnly(next) ?? next
        }
        return plan.pivot(in: request.language)
    }

    func prompt(after review: LessonReview? = nil) -> TutorPrompt {
        if let help { return help.prompt }
        if let text = request.translateOnly, let target = destination {
            return TranslationQuality.prompt(source: language, target: target, text: text, context: messages)
        }
        let end = request.result(for: review)
        var rules = [voice, role]
        let input = messages.last?.text ?? TutorPrompt.opening
        if tutor == .qwen, recall, end == nil, agreedTime == nil {
            let output = request.language == .english && request.band == .a1 ? "simple English" : language
            var instruction = "Speak directly to your friend in \(output). Answer their question in one short sentence using 'you' or 'your'. Use the corrected fact only. No reasoning or reported speech. If unknown, ask them."
            if lesson != nil {
                instruction += " \(role) \(direction(review)) End with one short follow-up question."
            }
            return TutorPrompt(kind: .dialogue, instructions: instruction,
                               input: DialogueContext.partnerFacts(history, question: input, correction: correction),
                               maxTokens: 112, temperature: 0.35, guided: lesson != nil)
        }
        if let old = request.rephrase {
            let goal: String
            if let lesson, let number = old.objective, (1...lesson.steps.count).contains(number) {
                goal = " The learner must still be invited to \(lesson.steps[number - 1].skill)."
            } else { goal = "" }
            return TutorPrompt(kind: .dialogue, instructions: """
            \(voice) Rewrite the following line as ONE simpler question. Keep the same facts and change the wording.\(goal)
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
            } else {
                rules.append(context.instruction)
            }
            rules.append("End with ONE short question about something still open in this exchange. Use a question mark. No praise, recap or goodbye.")
        } else if let agreedTime {
            rules.append("You agreed on \(agreedTime). Confirm that exact time, written as \(agreedTime), with no new proposal.")
        } else if recall {
            rules.append("They ask about themselves. Refer to the speaker as 'you'. Recall only facts they gave in this chat. If unsure, ask them. Keep their identity separate from yours.")
        } else {
            rules.append(context.instruction)
            if context.move == .answer { rules.append("No follow-up question.") }
            rules.append("Skip praise and summaries. Respect corrections and previous choices.")
        }
        if let correction { rules.append("Use the speaker's corrected value «\(correction.value)».") }
        if end == nil, let constraint = context.availability { rules.append(constraint.instruction) }
        rules.append("Only your next line. Keep names and facts consistent.")
        return TutorPrompt(kind: .dialogue, instructions: rules.joined(separator: " "), input: input,
                           history: history, maxTokens: request.band.index < 2 ? 112 : 196,
                           temperature: tutor == .qwen ? 0.7 : 0.65,
                           guided: lesson != nil && end == nil)
    }

    // After an invalid response, change the task as well as the sampling.
    // Replaying the identical conversation often produces the identical failure.
    private func recovery(from prompt: TutorPrompt, attempt: Int, closing: Bool, review: LessonReview?) -> TutorPrompt {
        if prompt.kind == .translation, let text = request.translateOnly, let target = destination {
            return TutorPrompt(kind: .translation, instructions: "Translate from \(language) to \(target). Return only the natural \(target) translation. Preserve names and numbers.",
                               input: text, maxTokens: 384, temperature: 0.15)
        }
        guard prompt.kind == .dialogue else { return prompt }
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
        } else {
            let adjustment = attempt.isMultiple(of: 2)
                ? "Make a concrete suggestion for this situation. Skip greetings."
                : "Use a different opening. Move past what is already known. No praise."
            instruction = context.instruction + " " + adjustment
        }
        // Retrying changes the instructions, not what the partner has said.
        var finish = prompt.guided ? " \(direction(review)) End with one new question about the situation. No farewell." : ""
        if prompt.guided, let pivot = pivot(review) {
            finish = " Follow their latest message. Ask about this missing point: \(pivot)"
        }
        if let constraint = context.availability, !closing { finish += " " + constraint.instruction }
        if let correction { finish += " Use their corrected value «\(correction.value)»." }
        return TutorPrompt(kind: .dialogue, instructions: "\(voice) \(role) \(instruction)\(finish) Only your line.",
                           input: prompt.input, history: prompt.history,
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

    func respond(installedExample: String? = nil, using generate: Generator) async throws -> Reply {
        try Task.checkCancellation()
        if let help {
            if let reviewedHelp { return reviewedHelp }
            return try await help.respond(installedExample: installedExample, retry: request.retryIndex > 0, using: generate)
        }
        if request.target == "it", let source = request.translateOnly,
           let idiom = TranslationQuality.italianIdiom(source, language: request.language, context: messages) {
            return Reply(text: source, translation: idiom)
        }
        var review: LessonReview?
        if request.shouldReview && request.originalTurns.count >= request.band.minimum {
            do { review = try await assess(using: generate) }
            catch { try Task.checkCancellation() }
            if let qwenLesson, let assessed = review { review = qwenLesson.reconcile(assessed) }
        } else if request.shouldReview {
            // A transcript with too few distinct replies cannot earn a pass.
            review = LessonReview(evidence: request.previous?.evidence ?? [:],
                                  levelMet: false, independent: false, feedback: "")
        }
        let end = request.result(for: review)
        guard let lesson, end == nil, request.translateOnly == nil else {
            return try await generateTurn(review: review, end: end, using: generate)
        }
        let plan = LessonPlan(lesson, request: request, review: review, qwen: qwenLesson)
        let focus = plan.focus
        if let focus, request.rephrase == nil, messages.isEmpty || qwenLesson?.nextObjective == focus + 1 {
            // Start in the right role, including when it is the learner who
            // must ask a question. No model round trip for a fixed opening.
            return Reply(text: invitations[focus], review: review, objective: focus + 1)
        }
        let reply = try await generateTurn(review: review, end: nil, using: generate)
        guard let focus else {
            var followUp = reply
            if request.rephrase == nil, let question = Wording.questionOnly(reply.text) {
                let exact = qwenLesson == nil ? nil : invitations.firstIndex { reply.text.hasSuffix($0) }
                let implied = QuestionCue.classify(question).objective(for: question, lesson: lesson)
                if let index = exact ?? implied, !plan.discussed.contains(index + 1),
                   (review ?? request.previous)?.evidence[index + 1] == nil,
                   qwenLesson?.places[index + 1] == nil,
                   exact != nil || matchesObjective(question, index: index, lesson: lesson) {
                    followUp.objective = index + 1
                }
            }
            return followUp
        }
        let invitation = invitation(for: focus)
        let question = Wording.questionOnly(reply.text)
        let matches = question.map { matchesObjective($0, index: focus, lesson: lesson) } ?? false
        // Keep the answer to the learner before replacing a wandering follow-up.
        // Store the objective on the exact line shown and spoken, never on a
        // tentative plan or a failed generation.
        var text = reply.text
        if lesson.id == 23, focus == 2, hasPrice(invitation), !hasPrice(text), request.rephrase == nil {
            // A customer cannot confirm a price the hairdresser never quoted.
            return Reply(text: invitation, review: review, objective: focus + 1)
        }
        if !matches {
            let lead = question.flatMap { reply.text.range(of: $0) }.map {
                reply.text[..<$0.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
            } ?? ""
            if request.rephrase != nil || plan.support,
               let question, LessonPlan.sameTopic(question, as: invitations[focus], language: request.language),
               lesson.steps[focus].cue != .ask || QuestionCue.classify(question) == .ask {
                text = reply.text
            } else if request.rephrase != nil {
                text = Wording.questionOnly(invitation) ?? invitation
                if text == request.rephrase?.text { throw ConversationFailure.invalidResponse }
            } else {
                let useful = !lead.isEmpty && !Wording.repeats(lead, in: [invitation]) &&
                    (context.move == .answer || recall || context.move == .adapt || agreedTime != nil)
                text = useful ? lead + " " + invitation : invitation
            }
        }
        return Reply(text: text, review: review, objective: focus + 1)
    }

    private func matchesObjective(_ question: String, index: Int, lesson: Lesson) -> Bool {
        let reference = invitation(for: index)
        if Wording.key(question) == Wording.key(Wording.questionOnly(reference) ?? reference) { return true }
        let cue = QuestionCue.classify(question)
        guard cue.objective(for: question, lesson: lesson) == index else { return false }
        // A generic "where" or "when" could refer to a different place or
        // event. Only a specific match can replace a scheduled invitation.
        switch (lesson.id, cue) {
        case (1, .ask), (1, .name), (2, .origin), (7, _), (13, .count): return true
        default: return LessonPlan.sameTopic(question, as: reference, language: request.language)
        }
    }

    private func generateTurn(review: LessonReview?, end: LessonOutcome?, using generate: Generator) async throws -> Reply {
        let current = prompt(after: review)
        let plan = current.guided ? lesson.map { LessonPlan($0, request: request, review: review, qwen: qwenLesson) } : nil
        func alreadyAnswered(_ question: String) -> Bool {
            context.redundant(question) ||
                plan?.repeatsTask(question, invitations: invitations, language: request.language) == true
        }
        var past = messages.filter { $0.role == "assistant" }.map(\.text)
        if let old = request.rephrase { past.append(old.text) }
        var lead: String?
        var needsRepair = false
        var reciprocalQuestion: String?
        let alternative = current.guided ? pivot(review) : nil
        let attempts = current.kind == .dialogue && end == nil ? 3 : 2
        for attempt in 0..<attempts {
            let index = request.retryIndex + attempt
            let next: TutorPrompt
            if let question = reciprocalQuestion, attempt == 1 {
                // Resolve "And you?" from the tutor's own previous question.
                // For this one sentence, let the character pick an answer
                // without copying the learner's preference. The next exchange
                // still has the entire original transcript.
                next = TutorPrompt(kind: .dialogue, instructions: """
                \(voice) \(role) Answer for yourself with a specific detail and a brief reason. One short statement.
                """, input: question, history: Array(current.history.dropLast()),
                                  maxTokens: 80, temperature: 0.72)
            } else if current.guided, let lead {
                // Keep the useful answer. A repair must supply only the missing question.
                let strategy = attempt == 1 ? direction(review) : "Offer a choice that respects their last answer."
                next = TutorPrompt(kind: .dialogue, instructions: """
                \(voice) \(role) \(strategy)
                Add just one simple follow-up QUESTION to your reply. No greeting or answer. End with a question mark.
                """, input: "\(current.input)\nYour reply so far: \(lead)", history: current.history,
                                  maxTokens: 72, temperature: 0.55)
            } else {
                next = index == 0 ? current : recovery(from: current, attempt: index, closing: end != nil, review: review)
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
            case .dialogue:
                let ordinary = request.rephrase == nil && end == nil
                if current.guided && Self.readable(answer, in: request.language.id) {
                    needsRepair = true
                    if Wording.prematureEnd(answer) { continue }
                }
                let body = context.continuation(answer)
                // The echo stripper below can leave a perfectly grammatical
                // question from the wrong side of the exchange.
                if current.guided && context.takesLearnersRole(body) { continue }
                let candidate = ordinary ? context.cleaned(body) : body
                guard !candidate.isEmpty else { continue }
                if ordinary, context.availability?.conflicts(with: candidate) == true { continue }
                if ordinary, let qwenLesson, let ask = Wording.questionOnly(candidate),
                   qwenLesson.repeatsLocation(ask, review: review ?? request.previous) {
                    let prefix = candidate.range(of: ask).map {
                        candidate[..<$0.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
                    } ?? ""
                    let useful = !prefix.isEmpty && Self.readable(prefix, in: request.language.id) &&
                        !Wording.repeats(prefix, in: past) && !Wording.emptyEcho(prefix, of: context.latest)
                    if let line = qwenLesson.nextLine(lead: lead ?? (useful ? prefix : ""), invitations: invitations,
                                                     review: review ?? request.previous) {
                        return Reply(text: line, review: review)
                    }
                    continue
                }
                if ordinary, attempt == 0, !recall, context.mirrorsAgain(candidate),
                   let question = Wording.questionOnly(context.previous) {
                    reciprocalQuestion = question
                    continue
                }
                let turn = Wording.singleTurn(candidate, past: past, nameGiven: nameGiven,
                                              question: request.rephrase != nil,
                                              closing: end != nil || (ordinary && context.avoidQuestion && attempt < 2))
                if let alternative, let ask = Wording.questionOnly(turn ?? candidate),
                   Self.readable(candidate, in: request.language.id), !Wording.repeats(alternative, in: past),
                   !alreadyAnswered(alternative) {
                    let cue = QuestionCue.classify(ask)
                    let missed = lesson?.id == 1 && nameGiven && Wording.asksName(context.previous) && cue == .detail
                    let repeated = alreadyAnswered(ask) ||
                        (context.move == .adapt || attempt > 0) && Wording.repeats(ask, in: past)
                    if missed || (repeated && context.move != .answer) || context.changesDay(candidate) {
                        return Reply(text: (lead.map { $0 + " " } ?? "") + alternative, review: review)
                    }
                }
                guard var line = turn, keepsIdentity(line), Self.readable(line, in: request.language.id) else { continue }
                if end == nil, let last = messages.last, Wording.emptyEcho(line, of: last.text) { continue }
                if ordinary, let question = Wording.questionOnly(line), let start = line.range(of: question)?.lowerBound {
                    let reply = line[..<start].trimmingCharacters(in: .whitespacesAndNewlines)
                    if lead == nil && context.move == .answer && reply.isEmpty && !recall { continue }
                    if alreadyAnswered(question) || (context.move == .share && !reply.isEmpty) {
                        guard !reply.isEmpty, !Wording.repeats(reply, in: past) else { continue }
                        line = reply
                    }
                }
                if recall && (Wording.swapsSpeakers(line) || correction?.contradicts(line) == true) { continue }
                if tutor == .qwen, recall, !current.guided,
                   let extra = line.range(of: #"(?i)\.\s+(?:they asked|the question|the correct response|they ask)\b"#, options: .regularExpression) {
                    line = String(line[...extra.lowerBound])
                }
                if let agreedTime, lead == nil {
                    let values = Wording.times(in: line).map(Wording.key)
                    guard !values.isEmpty, values.allSatisfy({ $0 == Wording.key(agreedTime) }) else { continue }
                }
                if current.guided {
                    guard let question = Wording.questionOnly(line), !Wording.repeats(question, in: past) else {
                        if lead == nil && !Wording.directQuestion(line) { lead = line }
                        if let lead, let qwenLesson, qwenLesson.answeringNeighbourQuestion,
                           let next = qwenLesson.nextLine(lead: lead, invitations: invitations, review: review ?? request.previous) {
                            return Reply(text: next, review: review)
                        }
                        let oldQuestion = Wording.questionOnly(candidate)
                        if let lead, reciprocalQuestion != nil || oldQuestion.map({ Wording.repeats($0, in: past) || alreadyAnswered($0) }) == true,
                           let newQuestion = pivot(review, afterAnswer: true),
                           !alreadyAnswered(newQuestion), !Wording.repeats(newQuestion, in: past) {
                            return Reply(text: lead + " " + newQuestion, review: review)
                        }
                        continue
                    }
                    if let lead {
                        let completed = TurnContext.completedLead(lead, with: line, before: question)
                        return Reply(text: completed + " " + question, review: review)
                    }
                    guard let end = line.firstIndex(where: { "?？".contains($0) }) else { continue }
                    return Reply(text: String(line[...end]), review: review)
                }
                return Reply(text: line, review: review)
            case .review, .help, .usage: break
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
        if needsRepair, let plan {
            if let next = qwenLesson?.nextLine(lead: lead ?? "", invitations: invitations, review: review ?? request.previous) {
                return Reply(text: next, review: review)
            }
            if let question = plan.repair(in: request.language, past: past, knowsName: nameGiven,
                                          alreadyAnswered: alreadyAnswered) {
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

    var reviewedHelp: Reply? { help?.reviewed }

    static func content(_ raw: String) -> String? {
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
