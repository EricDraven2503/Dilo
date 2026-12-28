import Foundation

extension TutorRequest {
    // Keep a record of what has already been discussed without telling the
    // examiner that merely answering an invitation earns credit.
    var attemptedSkills: Set<Int> {
        let original = originalTurns
        var attempted = Set<Int>()
        var number = messages.first?.role == "user" ? 1 : 0
        for (prompt, answer) in zip(messages, messages.dropFirst()) where answer.role == "user" {
            number += 1
            if prompt.role == "assistant", let skill = prompt.objective, original.contains(number),
               !Wording.onlyRequestsSupport(answer.text) { attempted.insert(skill) }
        }
        return attempted
    }
}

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
    let discussed: Set<Int>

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
        let graded = review?.retaining(request.previous) ?? request.previous
        let gaveName = lesson.id == 1 && Wording.introduced(in: request.messages)
        let remaining = lesson.steps.indices.filter {
            graded?.evidence[$0 + 1] == nil && qwen?.places[$0 + 1] == nil
        }
        // Only an invitation that actually reached the learner occupies a slot.
        // Never infer mastery from the topic of an unrelated follow-up.
        let questionsByTurn = request.messages.filter { $0.role == "assistant" }
        let invitations = questionsByTurn.compactMap(\.objective)
        let offered = Set(invitations)
        let attempted = qwen?.attempted ?? request.attemptedSkills
        discussed = attempted.union(graded?.evidence.keys.map { $0 } ?? [])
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
            if graded == nil || graded?.independent == false || request.shouldReview && review == nil {
                gaps.removeAll { attempted.contains($0 + 1) }
            } else {
                gaps.removeAll { attempted.contains($0 + 1) && graded?.uncertain?.contains($0 + 1) == true }
            }
            let oldest = gaps.min { (recent.lastIndex(of: $0 + 1) ?? -1) < (recent.lastIndex(of: $1 + 1) ?? -1) }
            // Only go straight back to the last prompt if we can offer a
            // different question. Otherwise let the dialogue breathe first.
            let canClarify = Self.clarification(lesson.id, language: request.language) != nil &&
                oldest == 2 && lastOffer == 3 && !recent.contains(3)
            if let oldest, lastOffer != oldest + 1 || unsure || canClarify,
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

    static func clarification(_ id: Int, language: Language) -> String? {
        let row: [String]
        switch id {
        case 7:
            row = ["What would you like to ask about the total?", "Что вы хотите спросить о сумме заказа?", "您想问问总价吗？", "你想唔想問吓埋單幾錢呀？", "合計金額について何か聞きたいですか？"]
        case 9:
            row = ["What would you like to know about my favourite food?", "Что хочешь узнать о моём любимом блюде?", "你想问问我最喜欢吃什么吗？", "你想唔想問吓我最鍾意食咩呀？", "好きな食べ物について私に何を聞きたいですか？"]
        case 14:
            row = ["How will those clothes help in this weather?", "Чем эта одежда хороша в такую погоду?", "这种天气穿这些衣服有什么好处？", "咁嘅天氣著呢啲衫有咩好處呀？", "この天気にその服がいいのはなぜですか？"]
        case 23:
            row = ["Is that amount all right with you?", "Вас устраивает эта сумма?", "这个价钱您能接受吗？", "呢個價你覺得點呀？", "この金額で大丈夫ですか？"]
        case 43:
            row = ["Which train should I book so you arrive in time?", "На какой поезд оформить билет, чтобы вы успели?", "要订哪班车才能及时到达？", "要訂邊班車先至趕得切呀？", "間に合うようにどの列車を予約しましょうか？"]
        case 67:
            row = ["Given the risk, would you repair it or replace it, and why?", "Учитывая риск, вы бы выбрали ремонт или замену и почему?", "考虑到风险，你会修还是换，为什么？", "考慮埋風險，你會揀維修定換新，點解呀？", "リスクを考えると修理と買い替えのどちらを選び、なぜそうしますか？"]
        case 100:
            row = ["Which tasks will each of us take on, and by what deadlines?", "За какие задачи отвечаем мы с тобой и к каким срокам?", "我们各自负责哪些任务，什么时候完成？", "我哋各自負責邊啲工作，幾時要做完呀？", "それぞれの担当と期限を具体的にどう決めましょうか？"]
        default: return nil
        }
        return Language.allCases.firstIndex(of: language).map { row[$0] }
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
        } else if !discussed.isEmpty {
            rules.append("Respect the answers already given. Take the next practical step from YOUR side of the conversation. Ask for one new detail.")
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

    func discussedAnswers(in messages: [Message], review: LessonReview?) -> String {
        var answers = [Int: String]()
        var number = 0
        var prompt: Int?
        for line in messages {
            if line.role == "assistant" { prompt = line.objective; continue }
            number += 1
            let skill = review?.evidence.first(where: { $0.value == number })?.key ?? prompt
            prompt = nil
            guard let skill, discussed.contains(skill), !Wording.onlyRequestsSupport(line.text) else { continue }
            let brief = line.text.replacingOccurrences(of: "\n", with: " ").prefix(88)
            answers[skill] = "«\(brief)»"
        }
        return answers.keys.sorted().compactMap { answers[$0] }.joined(separator: " ")
    }

    // Identify a reworded invitation by both topic and intent. An explicit
    // request for help or a planned retry of a missing skill remains possible.
    func repeatsTask(_ question: String, invitations: [String], language: Language) -> Bool {
        guard !discussed.isEmpty, !support else { return false }
        let cue = QuestionCue.classify(question)
        if discussed.contains(3) && focus != 2 {
            if [13, 43].contains(lesson.id),
               question.range(of: #"(?i)departure time|when does .{0,30}(?:depart|leave)|время отправления|发车时间|開車時間|発車時刻"#, options: .regularExpression) != nil {
                return true
            }
            switch (lesson.id, cue) {
            case (5, .time), (27, .time), (43, .time), (13, .time):
                let q = Wording.key(question)
                if Wording.times(in: question).isEmpty &&
                    !["arriv","getthere","приб","到","着","return","обратно","帰"].contains(where: q.contains) { return true }
            case (10, .place):
                if ["box","короб","箱","盒"].contains(where: Wording.key(question).contains) { return true }
            case (21, .feeling), (50, .reason): return true
            case (26, _):
                if question.range(of: #"(?i)what (?:should|shall|can) (?:we|i) (?:tell|say)|что .{0,8}передать|转告|轉告|伝えれば"#, options: .regularExpression) != nil { return true }
            case (56, _):
                if question.range(of: #"(?i)what would you do differently|что бы .{0,10}сделали иначе|会怎么做|會點做|どうしますか"#, options: .regularExpression) != nil { return true }
            case (73, _):
                if question.range(of: #"(?i)(?:what|which).{0,24}(?:new agreement|new commitment|new deal)|новая договорённость|新约定|新約定|新しい約束"#, options: .regularExpression) != nil { return true }
            case (77, _):
                if question.range(of: #"(?i)time difference|разница во времени|时差|時差"#, options: .regularExpression) != nil { return true }
            case (91, _):
                if question.range(of: #"(?i)(?:memories|interpretations|versions|accounts).{0,24}(?:align|fit together|agree|coincide)|совместить воспоминания|记忆.{0,8}吻合|記憶.{0,8}一致"#, options: .regularExpression) != nil { return true }
            default: break
            }
        }
        if let index = cue.objective(for: question, lesson: lesson), index != focus,
           discussed.contains(index + 1) { return true }
        for index in invitations.indices where index != focus && discussed.contains(index + 1) {
            let prompt = invitations[index]
            let sameCue = cue == QuestionCue.classify(prompt) || cue == lesson.steps[index].cue
            if Wording.repeats(question, in: [prompt]) { return true }
            if sameCue && ![.detail, .next, .confirm, .clarify, .opinion, .example, .description].contains(cue) &&
                Self.sameTopic(question, as: prompt, language: language) { return true }
        }
        return false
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
        case 9 where discussed.contains(3):
            row = ["Shall we cook lunch together?", "Приготовим обед вместе?", "我们一起做午饭好吗？", "我哋一齊整午餐好唔好呀？", "一緒にお昼を作りませんか？"]
        case 10 where discussed.contains(3):
            row = ["Is there room for a lamp by the bed?", "У кровати есть место для лампы?", "床边能放一盏灯吗？", "床邊擺唔擺到盞燈呀？", "ベッドの横にランプを置けますか？"]
        case 13 where discussed.contains(3):
            row = ["Would you prefer a window seat?", "Хотите место у окна?", "您想坐靠窗的座位吗？", "你想唔想坐窗口位呀？", "窓側の席がよろしいですか？"]
        case 18 where discussed.contains(3):
            row = ["Here's your bill. Will you be paying by card?", "Вот ваш счёт. Будете платить картой?", "这是您的账单。您要刷卡吗？", "呢張係你張單。你係咪碌卡呀？", "こちらが伝票です。カードでお支払いですか？"]
        case 13 where turns > 0 && focus == 1 && !asked.contains(.count):
            row = ["How many tickets do you need?", "Сколько билетов вам нужно?", "你需要几张票？", "你要幾多張飛呀？", "切符は何枚必要ですか？"]
        case 13 where turns > 0 && !asked.contains(.choice):
            row = ["One way or return?", "В одну сторону или туда и обратно?", "单程还是往返？", "單程定來回呀？", "片道と往復のどちらですか？"]
        case 5, 17, 25, 27:
            if lastQuestion == .time && !asked.contains(.place) && lesson.id != 25 {
                row = ["Where shall we meet?", "Где встретимся?", "我们在哪儿见？", "我哋喺邊度見呀？", "どこで会いましょうか？"]
            } else if turns > 0 && !asked.contains(.time) && !discussed.contains(lesson.id == 5 ? 3 : 2) {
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
                                "will","make","help","other","else","change",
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
        if discussed.count == 3, focus == nil, !support,
           let question = continuation(in: language), !Wording.repeats(question, in: past),
           !alreadyAnswered(question) { return question }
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

    // When the generated scene stalls after all three invitations, move to
    // a concrete consequence. Never use one of these lines to assess a skill.
    private func continuation(in language: Language) -> String? {
        let options: [String]
        switch lesson.id {
        case 14:
            options = ["Can we still go for a walk?", "Мы всё ещё можем пойти гулять?", "我们还能出去散步吗？", "我哋仲可唔可以出去散步呀？", "それでも散歩に行けそうですか？"]
        case 15:
            options = ["How does this one fit?", "Как вам этот размер?", "这件合身吗？", "呢件啱唔啱身呀？", "こちらのサイズはいかがですか？"]
        case 21:
            options = ["Would you do it again next weekend?", "Повторите это в следующие выходные?", "下周末还想再去吗？", "下個週末想唔想再去呀？", "来週末もやってみたいですか？"]
        case 26:
            options = ["Which number should we call?", "На какой номер перезвонить?", "我们该打哪个号码？", "我哋打邊個電話號碼搵你呀？", "何番にお電話しましょうか？"]
        case 27:
            options = ["Would you like a reminder the day before?", "Напомнить вам накануне?", "需要提前一天提醒您吗？", "要唔要早一日提你呀？", "前日にご連絡しましょうか？"]
        case 43:
            options = ["Would you like me to reserve a seat?", "Забронировать вам место?", "需要帮您预订座位吗？", "使唔使幫你留個位呀？", "座席を予約しましょうか？"]
        case 45:
            options = ["Shall I send you the exact location?", "Прислать тебе точную геолокацию?", "要我把具体位置发给你吗？", "使唔使我傳個定位畀你呀？", "正確な場所を地図で送りましょうか？"]
        case 50:
            options = ["How will you fit the homework into your week?", "Когда ты будешь делать домашние задания?", "你打算什么时候做作业？", "你打算幾時做功課呀？", "宿題の時間はどう確保しますか？"]
        case 55:
            options = ["Where should I leave the collection details?", "Где мне оставить данные для получения посылки?", "我把取件信息放在哪里合适？", "我將取件資料擺喺邊度好呀？", "受け取りに必要な情報はどこに置いておきましょうか？"]
        case 56:
            options = ["Who could help you find a similar opportunity?", "Кто мог бы помочь найти похожую возможность?", "谁能帮你找到类似的机会？", "邊個可以幫你搵到類似嘅機會呀？", "似た機会を探すのに誰が力になってくれそうですか？"]
        case 73, 77:
            options = ["What should we do if there's another delay?", "Как поступим, если снова будет задержка?", "如果又有延误，我们怎么办？", "如果又有延誤，我哋點算好呀？", "また遅れた場合はどうしましょうか？"]
        case 81:
            options = ["Would it be all right if I got back to you next week?", "Можно я напишу тебе на следующей неделе?", "我下周再联系你，可以吗？", "我下個禮拜再搵你得唔得呀？", "来週こちらから連絡してもいいですか？"]
        case 87:
            options = ["How can we keep this between us in future?", "Как нам в будущем сохранить это в тайне?", "以后怎样才能让这件事只留在我们之间？", "以後我哋點先可以守住呢個秘密呀？", "今後、二人だけの秘密をどう守っていきましょうか？"]
        case 88:
            options = ["Who else should I ask to cover the shift?", "Кого ещё мне попросить выйти на смену?", "我还能找谁来替班？", "我仲可以搵邊個頂更呀？", "ほかに誰にシフトの交代を頼めそうですか？"]
        case 91:
            options = ["Would looking at our old photos help?", "Нам помогут старые фотографии?", "看看以前的照片会有帮助吗？", "睇返舊相有冇幫助呀？", "昔の写真を見れば何か思い出せそうですか？"]
        case 92:
            options = ["Could you stay with me for a little while?", "Побудешь со мной ещё немного?", "你能再陪我一会儿吗？", "你可唔可以陪多我一陣呀？", "もう少し一緒にいてくれますか？"]
        default: return nil
        }
        return Language.allCases.firstIndex(of: language).map { options[$0] }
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
