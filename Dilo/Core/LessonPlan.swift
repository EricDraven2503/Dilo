import Foundation

/// One path per scene, shared by voice, text and both language models.
/// Planning a skill is never evidence that the learner has demonstrated it.
struct LessonPlan {
    let lesson: Lesson
    let turns: Int
    let focus: Int?
    let variation: Int?
    let support: Bool
    private let lastQuestion: QuestionCue?
    private let asked: Set<QuestionCue>
    private let choseSeat: Bool
    private let lastSkill: String?

    init(_ lesson: Lesson, request: TutorRequest, review: LessonReview?, qwen: QwenLessonState? = nil) {
        self.lesson = lesson
        let n = request.turns
        turns = n
        let minimum = lesson.band.minimum
        let answers = request.messages.filter { $0.role == "user" }.map(\.text)
        let last = answers.last ?? ""
        choseSeat = lesson.id == 1 && answers.contains(where: TurnContext.choseSeat)
        let questions = request.messages.compactMap { line -> QuestionCue? in
            guard line.role == "assistant", Wording.directQuestion(line.text) else { return nil }
            return QuestionCue.classify(line.text)
        }
        lastQuestion = questions.last
        asked = Set(questions)
        let unsure = Wording.requestsSupport(last) || (!last.isEmpty && !request.originalTurns.contains(n))
        let graded = review ?? request.previous
        let gaveName = lesson.id == 1 && Wording.introduced(in: request.messages)
        let remaining = lesson.steps.indices.filter {
            graded?.evidence[$0 + 1] == nil && qwen?.places[$0 + 1] == nil
        }
        // Only an invitation that actually reached the learner occupies a slot.
        // Never infer mastery from the topic of an unrelated follow-up.
        let questionsByTurn = request.messages.filter { $0.role == "assistant" }
        let invitations = questionsByTurn.compactMap(\.objective)
        let offered = Set(invitations)
        lastSkill = invitations.last.flatMap { (1...lesson.steps.count).contains($0) ? lesson.steps[$0 - 1].skill : nil }
        let lastOffer = questionsByTurn.last?.objective
        var spontaneous = Set<Int>()
        if lesson.id == 1 {
            if gaveName { spontaneous.insert(0) }
            if answers.contains(where: { Wording.directQuestion($0) && !Wording.requestsSupport($0) }) {
                spontaneous.insert(1)
            }
            if answers.contains(where: { text in
                text.range(of: #"(?i)\b(hi|hello|hey|nice to meet|pleased to meet|привет|приятно)\b|你好|幸会|幸會|はじめまして|よろしく"#,
                           options: .regularExpression) != nil
            }) { spontaneous.insert(2) }
        }
        // Space the three invitations out, but leave room for all of them even
        // when resuming an older chat or helping with a difficult exchange.
        let pending = remaining.filter { !offered.contains($0 + 1) && !spontaneous.contains($0) }
        let urgent = !pending.isEmpty && pending.count >= minimum - n
        if let old = request.rephrase {
            focus = old.objective.flatMap { (1...lesson.steps.count).contains($0) ? $0 - 1 : nil }
        } else if n >= minimum {
            // A review can leave one, two or three skills unverified. Revisit
            // the least recently offered first, even across the next review.
            let recent = questionsByTurn.dropFirst(minimum).compactMap(\.objective)
            var gaps = graded == nil ? remaining.filter { !spontaneous.contains($0) } : remaining
            // No readable assessment is not a finding that all three skills
            // failed. Continue the scene until the next checkpoint.
            if let qwen, graded == nil || graded?.evidence.isEmpty == true && graded?.independent == false {
                gaps.removeAll { qwen.attempted.contains($0 + 1) }
            }
            let oldest = gaps.min { (recent.lastIndex(of: $0 + 1) ?? -1) < (recent.lastIndex(of: $1 + 1) ?? -1) }
            if let oldest, lastOffer != oldest + 1 || unsure,
               request.shouldReview || !recent.contains(oldest + 1) || unsure {
                focus = oldest
            } else {
                focus = nil
            }
        } else if let next = qwen?.nextObjective, pending.contains(next - 1) {
            focus = next - 1
        } else if unsure, !urgent, let lastOffer, remaining.contains(lastOffer - 1),
                  questionsByTurn.dropLast().last?.objective != lastOffer {
            focus = lastOffer - 1
        } else {
            let due = pending.first { n == ($0 * minimum + 2) / 3 }
            focus = due ?? (urgent && !questionsByTurn.isEmpty ? pending.first : nil)
        }
        support = unsure || (n >= minimum && focus != nil)
        // Introduce a development once. The next turn can follow the learner's
        // reaction without being told to restart that development.
        let scheduled = n == minimum / 2 ? 0 : n == minimum - 1 ? 1 : nil
        // Lesson 1's first development suggests choosing seats and sharing
        // a favourite subject. Either can already have happened by turn 3.
        if focus != nil || support || (lesson.id == 1 && scheduled == 0 && (choseSeat || asked.contains(.subject))) {
            variation = nil
        } else {
            variation = scheduled
        }
    }

    func instruction(alreadyIntroduced: Bool) -> String {
        var rules = [String]()
        if support, focus == nil, lastQuestion != nil, turns < lesson.band.minimum {
            return "Help with your previous question. Offer a simpler choice within that same topic."
        }
        if turns == 0 {
            rules.append("Open the scene in character.")
        }
        if lesson.id == 1 && alreadyIntroduced && focus != 0 {
            rules.append("You already know their name. Keep your shared plans.")
        }
        if choseSeat { rules.append("The seats are already chosen. Keep that choice.") }
        if let focus {
            rules.append("Your one question must invite the learner to \(lesson.steps[focus].skill). Keep the roles straight. Do not perform the task for them.")
        } else if variation == nil, let lastSkill {
            rules.append("Their last task was to \(lastSkill). Build on their response with a related question. Do not ask for the same information again.")
        } else if variation == nil {
            rules.append("Use a new practical question to carry their idea forward in this scene.")
        }
        if support && focus == nil {
            rules.append("Simplify. Offer two concrete options or a hint, then let them choose. Do not give their answer.")
        } else if let variation {
            rules.append("Develop this situation if still relevant: \(lesson.developments[variation])")
        }
        if focus == nil && turns + 1 >= lesson.band.maximum {
            rules.append("Ask for a final concrete detail so the scene can end next turn.")
        }
        return rules.joined(separator: " ")
    }

    // Concrete pivots for common dead ends. Use the remaining need in the
    // exchange, rather than the turn number, to choose a possible question.
    func pivot(in language: Language) -> String? {
        guard !support, let column = Language.allCases.firstIndex(of: language) else { return nil }
        let row: [String]
        switch lesson.id {
        case 1 where choseSeat && !asked.contains(.activity):
            row = ["What do you do after school?", "Что ты делаешь после школы?", "你放学后做什么？", "你放學之後做咩呀？", "放課後は何をしますか？"]
        case 1 where lastQuestion == .activity && !asked.contains(.place):
            row = ["Where can we meet before the next class?", "Где встретимся перед следующим уроком?", "下次上课前我们在哪儿见？", "下堂之前我哋喺邊度見呀？", "次の授業の前にどこで会いましょうか？"]
        case 1 where lastQuestion == .name && !asked.contains(.subject):
            row = ["Which subject do you like?", "Какой предмет тебе нравится?", "你喜欢什么课？", "你鍾意邊一科呀？", "好きな科目は何ですか？"]
        case 1 where lastQuestion == .subject && !asked.contains(.proposal) && !choseSeat:
            row = ["Shall we sit together?", "Сядем вместе?", "我们坐在一起好吗？", "我哋坐埋一齊好唔好？", "一緒に座りませんか？"]
        case 2 where lastQuestion == .place && !asked.contains(.origin):
            row = ["Which country is that in?", "В какой это стране?", "那是在哪个国家？", "嗰度喺邊個國家呀？", "それはどの国にありますか？"]
        case 7 where focus == 1 && !asked.contains(.proposal):
            row = ["Would you like a snack?", "Хотите что-нибудь перекусить?", "你想吃点心吗？", "想唔想食啲點心呀？", "軽食はいかがですか？"]
        case 7 where turns > 0 && !asked.contains(.choice):
            row = ["Is that for here or to go?", "Здесь или с собой?", "在这儿吃还是带走？", "喺度食定係外賣呀？", "店内ですか、それともお持ち帰りですか？"]
        case 13 where turns > 0 && focus == 1 && !asked.contains(.count):
            row = ["How many tickets do you need?", "Сколько билетов вам нужно?", "你需要几张票？", "你要幾多張飛呀？", "切符は何枚必要ですか？"]
        case 13 where turns > 0 && !asked.contains(.choice):
            row = ["One way or return?", "В одну сторону или туда и обратно?", "单程还是往返？", "單程定來回呀？", "片道と往復のどちらですか？"]
        case 5, 17, 25, 27:
            if lastQuestion == .time && !asked.contains(.place) && lesson.id != 25 {
                row = ["Where shall we meet?", "Где встретимся?", "我们在哪儿见？", "我哋喺邊度見呀？", "どこで会いましょうか？"]
            } else if turns > 0 && !asked.contains(.time) {
                row = ["What time works for you?", "Во сколько вам удобно?", "你几点方便？", "你幾點方便呀？", "何時がいいですか？"]
            } else if lesson.id == 25 && !asked.contains(.place) {
                row = ["Where can I leave the parcel?", "Где оставить посылку?", "包裹可以放在哪里？", "件包裹可以擺喺邊度呀？", "荷物はどこに置きましょうか？"]
            } else { return nil }
        case 16 where turns > 0 && !asked.contains(.frequency):
            row = ["How often do you do that?", "Как часто ты этим занимаешься?", "你多久做一次？", "你幾耐做一次呀？", "どのくらいの頻度でしますか？"]
        default: return nil
        }
        return row[column]
    }

    // A rewrite can change the wording, but sharing "would you like" or
    // a question mark is not enough to inherit a specific lesson objective.
    static func sameTopic(_ question: String, as invitation: String, language: Language) -> Bool {
        let original = Wording.questionOnly(invitation) ?? invitation
        func terms(_ text: String) -> Set<String> {
            switch language {
            case .english, .russian:
                let stop = Set(["would","what","which","where","could","about","your","that","this","have","does",
                                "like","want","tell","think","with","when","much","more","should","some","there",
                                "тебя","меня","какой","какая","какие","хочешь","можно","можешь","будет","есть"])
                return Set(text.lowercased().split(whereSeparator: { !$0.isLetter }).map(String.init)
                    .filter { $0.count > 3 && !stop.contains($0) })
            case .mandarin, .cantonese, .japanese:
                let letters = text.filter { $0.isLetter && !"你我的是吗呀呢咩點想怎了麼么なはのにをがですかましうど".contains($0) }
                return Set(zip(letters, letters.dropFirst()).map { String($0) + String($1) })
            }
        }
        let topic = terms(original)
        return !topic.isEmpty && topic.intersection(terms(question)).count >= min(2, topic.count)
    }

    // Used only after the model repeatedly ends an open lesson or omits the
    // question. Preserve a useful response and invite the learner back in.
    func repair(in language: Language, past: [String], knowsName: Bool,
                alreadyAnswered: (String) -> Bool = { _ in false }) -> String? {
        if let question = pivot(in: language), !Wording.repeats(question, in: past), !alreadyAnswered(question) { return question }
        let options: [[String]]
        if lesson.id == 1 {
            options = [
                ["What should I call you?", "Как тебя зовут?", "你叫什么名字？", "你叫咩名呀？", "お名前は何ですか？"],
                ["Which subject do you like?", "Какой предмет тебе нравится?", "你喜欢什么课？", "你鍾意邊一科呀？", "好きな科目は何ですか？"],
                ["Shall we sit together?", "Сядем вместе?", "我们坐在一起好吗？", "我哋坐埋一齊好唔好？", "一緒に座りませんか？"],
                ["Do you like the seat by the window?", "Тебе нравится место у окна?", "你喜欢靠窗的座位吗？", "你鍾唔鍾意坐窗邊呀？", "窓側の席は好きですか？"],
                ["What do you do after school?", "Что ты делаешь после школы?", "你放学后做什么？", "你放學之後做咩呀？", "放課後は何をしますか？"],
                ["Where can we meet before the next class?", "Где встретимся перед следующим уроком?", "下次上课前我们在哪儿见？", "下堂之前我哋喺邊度見呀？", "次の授業の前にどこで会いましょうか？"]
            ]
        } else if lesson.band.index < 2 {
            options = [
                ["What would you like?", "Чего бы вы хотели?", "你想要什么？", "你想要咩呀？", "何がいいですか？"],
                ["Which do you prefer?", "Что вы предпочитаете?", "你更喜欢哪一个？", "你鍾意邊個多啲呀？", "どちらがいいですか？"],
                ["Is there anything else you need?", "Вам ещё что-нибудь нужно?", "你还需要什么吗？", "你仲需要啲咩呀？", "ほかに何か必要ですか？"],
                ["What should we do next?", "Что нам делать дальше?", "我们接下来做什么？", "跟住我哋做咩好呀？", "次は何をしましょうか？"]
            ]
        } else {
            options = [
                ["Could you give me a concrete example?", "Можете привести конкретный пример?", "能举个具体的例子吗？", "可唔可以舉個實例呀？", "具体的な例を挙げてもらえますか？"],
                ["Which part matters most to you?", "Что для вас важнее всего?", "对你来说，哪一点最重要？", "對你嚟講邊一點最重要呀？", "どの点を一番重視していますか？"],
                ["How would you handle it differently?", "Как бы вы поступили иначе?", "换一种方式，你会怎么处理？", "換個做法，你會點處理呀？", "別の方法ならどう対応しますか？"],
                ["What might change your mind?", "Что могло бы изменить ваше мнение?", "什么会让你改变看法？", "咩情況會令你改變主意呀？", "どんなことがあれば考えが変わりますか？"]
            ]
        }
        guard let column = Language.allCases.firstIndex(of: language) else { return nil }
        let start = lesson.id == 1 && !knowsName && turns == 0 ? 0 : min(turns, options.count - 1)
        return (Array(options.dropFirst(start)) + Array(options.prefix(start))).map { $0[column] }.first {
            !(knowsName && Wording.asksName($0)) && !Wording.repeats($0, in: past) && !alreadyAnswered($0)
        }
    }
}

extension Wording {
    private static let supportCues = ["idontknow","idontunderstand","imnotsure","canyourepeat","noncapisco","nonloso",
                                      "незнаю","янезнаю","непонимаю","янепонимаю","непонял","不知道","我不知道",
                                      "不明白","听不懂","唔明","唔知","わからない","わかりません"]

    static func requestsSupport(_ text: String) -> Bool {
        let value = key(text)
        return supportCues.contains(where: value.contains)
    }

    static func onlyRequestsSupport(_ text: String) -> Bool {
        supportCues.contains(key(text))
    }

    static func prematureEnd(_ text: String) -> Bool {
        let value = key(text)
        let cues = ["youpassed","youhavepassed","lessoncomplete","lessonisover","endoflesson",
                    "conversationisover","wearedone","goodbye","seeyounexttime","endthelesson",
                    "досвидания","урококончен","выпрошлиурок","再见","再見","课程结束","課程結束","下次見",
                    "さようなら","レッスン終了","合格です","また今度"]
        return cues.contains(where: value.contains)
    }

    static func questionOnly(_ text: String) -> String? {
        guard let end = text.firstIndex(where: { "?？".contains($0) }) else { return nil }
        let last = text[questionStart(in: text[..<end])..<end].trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key(last).isEmpty else { return nil }
        return last + String(text[end])
    }
}
