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

    init(_ lesson: Lesson, request: TutorRequest, review: LessonReview?) {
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
        let remaining = lesson.steps.indices.filter { graded?.evidence[$0 + 1] == nil && !(gaveName && $0 == 0) }
        // Tentative coverage keeps the partner from asking for known information.
        // It is never evidence for passing. An actual review takes precedence.
        var covered = Set<Int>()
        if gaveName { covered.insert(0) }
        if lesson.id == 1 {
            if answers.contains(where: { Wording.directQuestion($0) && !Wording.requestsSupport($0) }) { covered.insert(1) }
            if answers.contains(where: { text in
                let key = Wording.key(text)
                return ["hello","nice to meet","pleased to meet","привет","приятно","你好","幸会","幸會","はじめまして","よろしく"]
                    .contains { key.contains(Wording.key($0)) }
            }) { covered.insert(2) }
        } else if !unsure {
            for (a,b) in zip(request.messages, request.messages.dropFirst())
                where a.role == "assistant" && b.role == "user" && !Wording.requestsSupport(b.text) && !Wording.directQuestion(b.text) {
                guard let question = Wording.questionOnly(a.text),
                      let index = QuestionCue.classify(a.text).objective(for: question, lesson: lesson) else { continue }
                covered.insert(index)
            }
        }
        let step = min(3, max(0, n - (unsure ? 1 : 0)) * 4 / minimum)
        if n >= minimum, graded != nil, !remaining.isEmpty {
            focus = remaining[(n - minimum) % remaining.count]
        } else {
            focus = remaining.first { $0 >= step && !covered.contains($0) }
        }
        support = unsure || (n >= minimum && graded != nil && !remaining.isEmpty)
        // Introduce a development once. The next turn can follow the learner's
        // reaction without being told to restart that development.
        let scheduled = n == minimum / 2 ? 0 : n == minimum - 1 ? 1 : nil
        // Lesson 1's first development suggests choosing seats and sharing
        // a favourite subject. Either can already have happened by turn 3.
        if lesson.id == 1 && scheduled == 0 && (choseSeat || asked.contains(.subject)) {
            variation = nil
        } else {
            variation = scheduled
        }
    }

    func instruction(alreadyIntroduced: Bool) -> String {
        var rules = [String]()
        if support, lastQuestion != nil, turns < lesson.band.minimum {
            return "Help with your previous question. Offer a simpler choice within that same topic."
        }
        if turns == 0 {
            rules.append("Open the scene in character.")
        }
        if lesson.id == 1 && alreadyIntroduced {
            rules.append("You already know their name. Keep your shared plans.")
        }
        if choseSeat { rules.append("The seats are already chosen. Keep that choice.") }
        if let focus, !(alreadyIntroduced && lesson.id == 1 && focus == 0) {
            let skill = lesson.steps[focus].skill
            if lesson.id == 1 && focus == 1 {
                rules.append("Get to know each other at school. Leave them room to ask about you.")
            } else if lesson.id == 1 && focus == 2 {
                rules.append("Show warmth by building on what they just said. Keep any invitation you already agreed on.")
            } else {
                rules.append("When it fits, let them \(skill). Skip what they already did.")
            }
        } else if variation == nil {
            rules.append("Use a new practical question to carry their idea forward in this scene.")
        }
        if support {
            rules.append("Simplify. Offer two concrete options or a hint, then let them choose. Do not give their answer.")
        } else if let variation {
            rules.append("Develop this situation if still relevant: \(lesson.developments[variation])")
        }
        if turns + 1 >= lesson.band.maximum {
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
    static func requestsSupport(_ text: String) -> Bool {
        let value = key(text)
        let cues = ["idontknow","idontunderstand","imnotsure","canyourepeat","noncapisco","nonloso",
                    "незнаю","непонимаю","непонял","不知道","不明白","听不懂","唔明","唔知","わからない","わかりません"]
        return cues.contains(where: value.contains)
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
