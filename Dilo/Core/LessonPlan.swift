import Foundation

/// One path per scene, shared by voice, text and both language models.
/// Planning a skill is never evidence that the learner has demonstrated it.
struct LessonPlan {
    let lesson: Lesson
    let turns: Int
    let focus: Int?
    let variation: Int?
    let support: Bool

    init(_ lesson: Lesson, request: TutorRequest, review: LessonReview?) {
        self.lesson = lesson
        let n = request.turns
        turns = n
        let minimum = lesson.band.minimum
        let answers = request.messages.filter { $0.role == "user" }.map(\.text)
        let last = answers.last ?? ""
        let unsure = Wording.requestsSupport(last) || (!last.isEmpty && !request.originalTurns.contains(n))
        let graded = review ?? request.previous
        let gaveName = lesson.id == 1 && answers.contains { response in
            response.range(of: #"(?i)\b(?:my name(?: is|'s|’s)|i am|i['’]m|call me)\s+\p{L}|меня зовут|我叫|我姓|我個名係|私の名前は|と申します|私は.+です"#,
                           options: .regularExpression) != nil
        }
        let remaining = lesson.steps.indices.filter { graded?.evidence[$0 + 1] == nil && !(gaveName && $0 == 0) }
        // The first three quarters introduce the three skills in sequence.
        // Weak answers get a second opportunity without looping on a single step.
        let step = min(3, max(0, n - (unsure ? 1 : 0)) * 4 / minimum)
        if n >= minimum, graded != nil, !remaining.isEmpty {
            focus = remaining[(n - minimum) % remaining.count]
        } else if gaveName && n > 0 && !unsure && step == 0 {
            focus = 1
        } else {
            focus = step < 3 ? step : nil
        }
        support = unsure || (n >= minimum && graded != nil && !remaining.isEmpty)
        if n < minimum / 2 { variation = nil }
        else if n < minimum - 1 { variation = 0 }
        else { variation = 1 }
    }

    var phase: String {
        if support { return "guidedHelp" }
        if let focus { return ["sceneStart", "sceneDetail", "sceneGoal"][focus] }
        return "sceneApply"
    }

    func instruction(alreadyIntroduced: Bool) -> String {
        var rules = [String]()
        if turns == 0 {
            rules.append("Open the scene in character.")
        }
        if lesson.id == 1 && alreadyIntroduced {
            rules.append("You know their name. Continue their topic as a classmate. Keep any plans you made together.")
        } else if let focus {
            let skill = lesson.steps[focus].skill
            rules.append("Give your partner a chance to \(skill). Build on information already given.")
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

    func caption(_ vocabulary: Vocabulary) -> String {
        if let focus, let goals = vocabulary.objectives {
            return goals[lesson.id - 1][focus]
        }
        return vocabulary[phase]
    }

    // Used only after the model repeatedly ends an open lesson or omits the
    // question. Preserve a useful response and invite the learner back in.
    func repair(in language: Language, past: [String], knowsName: Bool) -> String? {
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
            !(knowsName && Wording.asksName($0)) && !Wording.repeats($0, in: past)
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
        let parts = text[..<end].components(separatedBy: CharacterSet(charactersIn: ".!。！\n"))
        guard let last = parts.last?.trimmingCharacters(in: .whitespacesAndNewlines), !key(last).isEmpty else { return nil }
        return last + String(text[end])
    }
}
