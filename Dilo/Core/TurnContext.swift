import Foundation

/// A short-lived description of the current exchange. Keep conversational
/// choices out of both the saved transcript and the examiner's evidence.
struct TurnContext {
    enum Move { case open, answer, help, adapt, advance, share, ask, explore }

    let move: Move
    let latest: String
    let previous: String
    let availability: MeetingTime?
    let ongoing: Bool
    private let answeredFacts: Set<Int>
    private let seatChosen: Bool
    private let recent: [String]
    private let guided: Bool
    private let discussion: Bool

    init(_ request: TutorRequest) {
        let messages = request.messages
        let input = messages.last?.text ?? ""
        // Only styling (such as a repeated opening) uses a short window.
        // Factual questions count for as long as the exchange is in the chat.
        let lines = messages.reversed().lazy.filter { $0.role == "assistant" }.prefix(3).map(\.text)
        ongoing = !lines.isEmpty && messages.dropLast().contains { $0.role == "user" }
        var answered = Set<Int>()
        var seat = false
        for (question, answer) in zip(messages, messages.dropFirst())
            where question.role == "assistant" && answer.role == "user" && !Wording.requestsSupport(answer.text) {
            if request.lesson == 1 && Self.choseSeat(answer.text) { seat = true }
            guard let ask = Wording.questionOnly(question.text), let fact = Self.fact(ask) else { continue }
            if Wording.directQuestion(answer.text) {
                guard let followup = Wording.questionOnly(answer.text), Wording.reciprocal(followup),
                      Wording.key(answer.text) != Wording.key(followup) else { continue }
            }
            answered.insert(fact)
        }
        answeredFacts = answered
        seatChosen = seat
        let last = lines.first ?? ""
        latest = input
        previous = last
        availability = MeetingTime(input)
        recent = Array(lines)
        guided = request.lesson != nil
        discussion = guided && request.band.index >= Band.b1.index
        if input.isEmpty { move = .open }
        else if Wording.requestsSupport(input) { move = .help }
        else if Wording.directQuestion(input) { move = .answer }
        else if availability != nil || Self.revises(input) { move = .adapt }
        else if messages.dropLast().suffix(8).contains(where: { $0.role == "user" && Wording.key($0.text) == Wording.key(input) }) {
            move = .advance
        } else if request.lesson == nil && Wording.directQuestion(last) {
            move = .share
        } else if let question = Wording.questionOnly(last), Wording.key(last) != Wording.key(question) {
            move = .ask
        } else if Wording.directQuestion(last), [.confirm, .proposal, .choice].contains(QuestionCue.classify(last)) {
            move = .advance
        } else {
            move = .explore
        }
    }

    private static func revises(_ text: String) -> Bool {
        text.range(of: #"(?i)^\s*(?:no\b|нет\b|不|唔|いいえ)|\b(?:actually|instead|i meant|i mean|rather|without|except|allergic|can['’]t|cannot|not .+ but|budget|changed my mind|вместо|точнее|без|не могу|передумал\w*|аллерги\w*)\b|其实|其實|不是|唔係|改成|改做|过敏|過敏|やっぱり|じゃなく|ではなく|アレルギー"#,
                   options: .regularExpression) != nil
    }

    var instruction: String {
        if discussion && (move == .explore || move == .ask) {
            switch QuestionCue.classify(previous) {
            case .reason, .opinion:
                return "Take their viewpoint seriously. Explore a practical consequence or a concrete example of their point."
            case .example, .activity, .description:
                return "Connect an aspect of their story to the decision or issue in this scene."
            case .compare, .preference:
                return "Use the trade-off they described to make a proposal they can refine."
            case .feeling:
                return "Acknowledge what matters to them. Let them steer what happens next."
            default: break
            }
        }
        switch move {
        case .open:
            return "Start with one natural question that fits your role."
        case .answer:
            if Wording.reciprocal(latest) {
                if QuestionCue.classify(previous) == .subject {
                    return "Name a different school subject you enjoy and say why in a few words. Keep any preference you already stated. Move on to a shared activity."
                }
                return "They are asking the same thing back. Give your OWN specific answer to the question you just asked. Share a different detail instead of echoing theirs."
            }
            return "Answer their question first, in character, with the requested information. Do not turn it back on them."
        case .help:
            return "Stay on the previous question. Make it easier with a short clue or a choice. Keep the facts."
        case .adapt:
            return "Use their latest correction or constraint in place of the old detail. Offer a compatible alternative or act on their choice."
        case .advance:
            return "Take their answer as given. Carry out the next practical step together. Do not ask them to confirm it again."
        case .share:
            return "Share a related experience, observation or practical idea of your own. Mention their specific topic. One or two sentences, without a question."
        case .ask:
            return "Go straight to a short question that uses their answer. Skip the introductory comment."
        case .explore:
            return "Build on a specific detail in their message. Add something of your own that they can react to."
        }
    }

    var avoidQuestion: Bool { !guided && move == .answer }

    // A repair sometimes completes a vague lead before asking its question.
    // Keep that extra detail only when it restates the same unfinished thought.
    static func completedLead(_ lead: String, with line: String, before question: String) -> String {
        guard let start = line.range(of: question)?.lowerBound, start != line.startIndex else { return lead }
        let addition = line[..<start].trimmingCharacters(in: .whitespacesAndNewlines)
        guard let last = lead.split(whereSeparator: { ".!。！".contains($0) }).last else { return lead }
        let fragment = last.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let range = lead.range(of: fragment, options: .backwards) else { return lead }
        let topic = fragment.replacingOccurrences(of: #"(?i)^(?:but |and |но |でも|但是|但係)|(?:something|one thing|кое-что|一件事|一つ)$"#,
                                                  with: "", options: .regularExpression)
        let key = Wording.key(topic)
        guard key.count >= 9, Wording.key(addition).hasPrefix(key),
              addition.count > fragment.count + 8 else { return lead }
        return String(lead[..<range.lowerBound]) + addition
    }

    // Avoid accepting a copied action as the other speaker's contribution.
    // Short repetitions such as confirming a name or a number remain possible.
    func takesLearnersRole(_ line: String) -> Bool {
        let beforeQuestion = Wording.questionOnly(line).flatMap { line.range(of: $0) }.map {
            String(line[..<$0.lowerBound])
        } ?? line
        let key = Wording.key(beforeQuestion)
        let answer = Wording.key(latest)
        if answer.count >= 20 && key.contains(answer) { return true }
        if discussion {
            if !Self.commitments(latest).isDisjoint(with: Self.commitments(beforeQuestion)) { return true }
            if answer.contains("giveyouthespace") || answer.contains("giveyousomespace") {
                if key.contains("youlltake") || key.contains("giveyouspace") ||
                    key.contains("illtrytobemorecareful") { return true }
            }
            if answer.contains("listen") && (key.contains("justlisten") || key.contains("stoptrying")) {
                return true
            }
        }
        // A response to "could I ...?" must not assign that action to the
        // speaker who was asked, or send a clarification straight back.
        if move == .answer {
            let switched = [
                ("coulditry", "letmetry"), ("canitry", "illtry"),
                ("which", "whichoneyoumeant"), ("можнопримерить", "япримерю"),
                ("可以试", "我来试"), ("可唔可以試", "等我試"), ("試着しても", "試着します")
            ]
            if switched.contains(where: { answer.contains($0.0) && key.contains($0.1) }) { return true }
        }
        if move == .answer, let request = Wording.questionOnly(latest) {
            let subject = Wording.key(request)
            if subject.count >= 9 && subject.contains(key) && key.count >= 3 &&
                !["yes","sure","certainly","please","да","конечно","はい"].contains(key) { return true }
        }
        return false
    }

    func mirrorsAgain(_ line: String) -> Bool {
        guard move == .answer, Wording.reciprocal(latest) else { return false }
        let agreement = #"(?i)(?:\btoo\b|me too|same here|я тоже|мне тоже|我也|我都|私も)[^.!?。！？\n]{0,16}[.!。！]"#
        return previous.range(of: agreement, options: .regularExpression) != nil &&
               line.range(of: agreement, options: .regularExpression) != nil
    }

    // Match explicit personal commitments with the same verb and object,
    // allowing articles and possessives to vary.
    private static let actionPattern = try! NSRegularExpression(pattern:
        #"(?i)\b(i|you)(?:['’]ll| can| will| (?:am|are) going to| could| volunteer to) (?:make sure to )?(\p{L}+) (?:(?:me|us|you) )?(?:the |a |an |our |your |my )?(\p{L}{4,})"#)

    private static func commitments(_ text: String) -> Set<String> {
        let range = NSRange(text.startIndex..., in: text)
        return Set(actionPattern.matches(in: text, range: range).compactMap { match in
            guard let speaker = Range(match.range(at: 1), in: text),
                  let verb = Range(match.range(at: 2), in: text),
                  let object = Range(match.range(at: 3), in: text) else { return nil }
            return "\(text[speaker]) \(text[verb]) \(text[object])".lowercased()
        })
    }

    /// Remove only the grammatical framing of a statement and its polar
    /// question. Additional details such as "with friends" still matter.
    static func asksAgain(_ question: String, after text: String) -> Bool {
        let questionCore = question.lowercased().replacingOccurrences(
            of: #"^(?:yes[ ,]+|okay[ ,]+|ok[ ,]+|sure[ ,]+|да[ ,]+|好的?，|係呀，|はい、)|^(?:so[ ,]+)?(?:do you |are you |ты |вы |你|您|あなたは)|(?:吗|嗎|呀|ですか|ますか|か)[?？]$"#,
            with: "", options: .regularExpression)
        let statement = text.lowercased().replacingOccurrences(
            of: #"^(?:yes[ ,]+|okay[ ,]+|ok[ ,]+|sure[ ,]+|да[ ,]+|好的?，|係呀，|はい、)?(?:i am |i['’]m |i |я |мы |我|私は)?|(?:です|ます)[。！]?$"#,
            with: "", options: .regularExpression)
        let q = Wording.key(questionCore)
        let a = Wording.key(statement)
        guard q.count >= 2, a.count >= 2 else { return false }
        if q == a { return true }
        // A time outside the school/work day has already been volunteered.
        for suffix in ["afterschool","afterwork","inmyfreetime","inmysparetime"] where a.hasSuffix(suffix) {
            let activity = String(a.dropLast(suffix.count))
            if activity.count >= 5 && (q == activity || q == activity + "inyourfreetime" || q == activity + "inyoursparetime") {
                return true
            }
        }
        return false
    }

    // A date proposed by the learner can be used as-is. The model has no
    // calendar information with which to silently convert it to "today".
    func changesDay(_ line: String) -> Bool {
        guard QuestionCue.classify(previous) == .time else { return false }
        let weekday = #"(?i)\b(?:monday|tuesday|wednesday|thursday|friday|saturday|sunday|понедельник|вторник|сред[уа]|четверг|пятниц[ау]|суббот[уа]|воскресенье)\b|(?:星期|周|週)[一二三四五六日天]|[月火水木金土日]曜"#
        let relative = #"(?i)\b(?:today|tomorrow|сегодня|завтра)\b|今天|明天|今日|聽日|明日"#
        return latest.range(of: weekday, options: .regularExpression) != nil &&
            latest.range(of: relative, options: .regularExpression) == nil &&
            line.range(of: relative, options: .regularExpression) != nil
    }

    // Remove only a new salutation at the beginning of a continuing exchange.
    // Do not turn "Hi, Luca!" into the saved first half of a repaired reply.
    private static let salutation = try! NSRegularExpression(pattern:
        #"(?i)^(?:(?:hi|hello|hey|good (?:morning|afternoon|evening)|привет|здравствуй(?:те)?|добрый (?:день|вечер)|доброе утро)\b(?: again)?(?:[ \t]*,?[ \t]+(?!i\b|how\b|what\b|we\b|you\b|я\b|как\b)[\p{L}’'-]{1,26}(?:[ \t]+[\p{L}’'-]{1,26})?)?|(?:你好|您好|哈囉|嗨|早晨|早上好)[啊呀]?(?:[，, ]?[\p{Han}\p{Latin}]{1,10}(?=[!！。]))?|(?:[\p{L}]{1,16}さん[、, ]*)?(?:こんにちは|こんばんは|おはよう(?:ございます)?)(?:[、, ]*[\p{L}]{1,16}さん)?)(?:[,，、.。!！:：\n]+\s*|$)"#)

    func continuation(_ response: String) -> String {
        guard ongoing else { return response }
        var line = Wording.speakerLine(response)
        let original = line
        if let match = Self.salutation.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
           let span = Range(match.range, in: line) {
            line.removeSubrange(span)
            if let first = line.first, first.isLowercase {
                line = first.uppercased() + line.dropFirst()
            }
        }
        let restarted = line != original
        if restarted && guided {
            let question = Wording.key(Wording.questionOnly(line) ?? line)
            let openings = ["whatbringsyouheretoday","whatbringsyouhere","howcanihelpyou","howcanihelpyoutoday",
                            "whatwouldyouliketotalkabout","whatwouldyouliketotalkabouttoday","howareyoutoday",
                            "чемвампомочь","очёмхотитепоговорить","有什么可以帮你的","有咩可以幫到你","今日は何を話しましょうか"]
            if openings.contains(question) { return "" }
        }
        guard move != .answer || Wording.reciprocal(latest) else { return line }
        for _ in 0..<2 {
            guard let end = line.firstIndex(where: { ".!。！?？\n".contains($0) }), !"?？".contains(line[end]) else { break }
            let first = Wording.key(String(line[...end]))
            let welcome = ["nicetomeetyou","pleasedtomeetyou","greattomeetyou","nicetoseeyouagain","welcomeback","приятнопознакомиться",
                           "很高兴认识你","好高興識到你","はじめまして"].contains(where: first.hasPrefix)
            let intro = ["imsam","iamsam","mynameissam","менязовутсэм","我叫萨姆","我叫阿森","サムです"].contains(first)
            guard welcome || intro && (restarted || recent.contains { Wording.key($0).contains(first) }) else { break }
            line = line[line.index(after: end)...].trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return line
    }

    // Acknowledgements can be natural. Drop empty praise, parroted words and
    // repeated filler, preserving information such as "Yes, the train is late."
    func cleaned(_ text: String) -> String {
        var line = text
        for _ in 0..<3 {
            guard let end = line.firstIndex(where: { ".!。！？?\n".contains($0) }),
                  !"?？".contains(line[end]) else { break }
            let opening = String(line[...end])
            let key = Wording.key(opening)
            let rest = line[line.index(after: end)...].trimmingCharacters(in: .whitespacesAndNewlines)
            let praise = ["great","greatjob","welldone","perfect","excellent","goodjob","goodanswer","awesome","nice","fantastic","amazing",
                          "отлично","молодец","прекрасно","很好","太好了","真棒","好叻","好嘢","いいですね","すごいですね","素晴らしい"].contains(key)
            let filler = key.range(of: #"^(?:thats|thatsounds|sounds|itis)(?:really|so|very)?(?:good|great|fun|nice|interesting|fantastic|exciting|amazing|cool|adorable|cute|lovely|wonderful)$"#, options: .regularExpression) != nil ||
                         ["greatchoice","goodchoice","nicechoice","greatidea","thatsagreatidea","thanksforsharing","greatquestion",
                          "isee","gotit","okay","ok","понимаю","интересно","понятно","原来如此","明白了","原來係咁","明白晒",
                          "なるほど","そうですね","そうですか"].contains(key)
            let introduction = !key.isEmpty && Wording.asksName(previous) &&
                ["mynameis","iam","im","менязовут","我叫","我個名係"].contains { Wording.key(latest) == $0 + key }
            let echoed = move != .answer && (introduction || key.count >= 3 && key == Wording.key(latest) ||
                !rest.isEmpty && key.count > 6 && Self.asksAgain(opening, after: latest))
            let repeated = recent.contains { Wording.key($0).hasPrefix(key) }
            if move == .answer && rest.isEmpty { break }
            let repeatedIntro = guided && repeated && key.count >= 12 && !rest.isEmpty && !Wording.directQuestion(opening)
            guard praise || echoed || repeatedIntro || (filler && (repeated || move == .ask || move == .share || rest.isEmpty)) else { break }
            line = rest
        }
        return line
    }

    // Filter only narrow, high-confidence repeats. Two different times,
    // destinations or alternatives can be legitimate negotiation.
    func redundant(_ question: String) -> Bool {
        guard move != .help, move != .open else { return false }
        let type = QuestionCue.classify(question)
        let prior = QuestionCue.classify(previous)
        if !Wording.directQuestion(latest) && Self.asksAgain(question, after: latest) { return true }
        if guided && question.range(of: #"(?i)^have you ever (?:felt|been|tried|had|done)\b"#, options: .regularExpression) != nil {
            let core = question.split(separator: " ").dropFirst(3).joined(separator: " ")
            if Wording.key(core).count >= 5 && Wording.key(latest).contains(Wording.key(core)) { return true }
        }
        // The learner may volunteer more than we asked for, e.g. "Yes,
        // let's sit by the window." Asking where to sit would undo the choice.
        if seatChosen && question.range(of: #"(?i)\b(?:shall we sit|would you like to sit|do you want to sit|сядем вместе|сесть вместе)\b|坐在一起|坐埋一齊|一緒に座"#, options: .regularExpression) != nil { return true }
        if type == .place && (seatChosen || Self.choseSeat(latest)) &&
            question.range(of: #"(?i)\b(?:sit|seat\w*|сесть|сядем|место)\b|坐|座"#, options: .regularExpression) != nil { return true }
        if type == .time, !Wording.times(in: latest).isEmpty,
           let subject = Self.clockTopic(question), Self.clockTopic(latest) == subject { return true }
        if type == .size && latest.range(of: #"(?i)\b(?:small|medium|large|маленьк\w*|средн\w*|больш\w*)\b|[小中大]杯|[SML]サイズ"#,
                                          options: .regularExpression) != nil { return true }
        if type == .origin && prior == .origin && !Wording.directQuestion(latest) { return true }
        if type == .subject && prior == .subject { return true }
        if type == .time, prior == .time, !Wording.times(in: latest).isEmpty,
           Wording.times(in: question).isEmpty, let topic = Self.clockTopic(previous),
           topic == Self.clockTopic(question) { return true }
        if type == .ask && move == .answer && prior == .ask { return true }
        if type == .reason && prior == .reason && Self.genericWhy(question) { return true }
        if let topic = Self.fact(question), answeredFacts.contains(topic) { return true }
        // A third near-identical question opening is especially noticeable
        // even if the model varies only the final noun.
        guard recent.count >= 2, !question.contains(where: \.isNumber),
              let pattern = Self.stem(question) else { return false }
        return recent.prefix(2).allSatisfy { Self.stem(Wording.questionOnly($0) ?? "") == pattern }
    }

    static func choseSeat(_ text: String) -> Bool {
        text.range(of: #"(?i)\b(?:sit|seats?)\b.{0,30}\b(?:by|near|next to|at|in|on)\b|\b(?:by|near) the (?:window|door)\b|у окна|у двери|в первом ряду|靠窗|窗邊|坐前面|窓側|窓の近く|前の席"#,
                   options: .regularExpression) != nil && !Wording.directQuestion(text)
    }

    private static func clockTopic(_ line: String) -> Int? {
        let key = Wording.key(line)
        return [["arriv","getthere","приб","到","着"], ["leave","depart","отправ","出发","出發","出発"],
                ["meet","встреч","见","見","会"]].firstIndex { $0.contains(where: key.contains) }
    }

    private static func genericWhy(_ question: String) -> Bool {
        ["why","whyisthat","whyso","howcome","почему","почемуэто","为什么","點解","なぜ","どうして"]
            .contains(Wording.key(question))
    }

    private static func fact(_ question: String) -> Int? {
        let key = Wording.key(question)
        let prompts = [
            ["wheredoyoulive","whatcitydoyoulivein","whichcitydoyoulivein","гдетыживёшь","гдевыживёте","你住在哪里","你住在哪儿","你住喺邊度","どこに住んでいますか"],
            ["howoldareyou","whatisyourage","сколькотебелет","скольковамлет","你几岁","你多大","你幾歲","何歳ですか","おいくつですか"],
            ["whatsubjectdoyoulike","whatschoolsubjectdoyoulike","whichsubjectdoyoulike","whatisyourfavoritesubject","whatisyourfavouritesubject","whichsubjectdoyouprefer","whatsubjectdoyoulikebest","whichschoolsubjectisyourfavourite","whichschoolsubjectisyourfavorite","whichsubjectisyourfavorite","whichsubjectisyourfavourite","какойпредметтебенравится","你喜欢什么课","你鍾意邊一科呀","好きな科目は何ですか"],
            ["whereareyougoing","wherewouldyouliketogo","whatisthedestination","whatisyourdestination","кудавыедете","кудаедете","你去哪里","你要去哪里","你去邊度","你想去邊度","どこまでですか","どこへ行きますか"]
        ]
        return prompts.firstIndex { $0.contains(key) }
    }

    private static func stem(_ question: String) -> String? {
        let key = Wording.key(question)
        return ["whatdoyoulike","whatdoyouthink","whatisyour","whatwouldyoulike","howdoyoufeel","canyoutellme",
                "wouldyouliketo","doyouwantto","whatabout","howabout","чтотебенравится","каквыдумаете","тылюбишь",
                "你觉得","你喜欢","你想不想","你最鍾意","你覺得","你想唔想","あなたは","どんな","どう思いますか"]
            .first(where: key.hasPrefix)
    }
}

extension Wording {
    static func reciprocal(_ line: String) -> Bool {
        let text = questionOnly(line) ?? line
        return ["andyou","howaboutyou","whataboutyou","авы","аты","你呢","你呢呀","你呢啊","您呢","あなたは","そちらは"]
            .contains(key(text))
    }

    static func introduced(in messages: [Message]) -> Bool {
        for (i, item) in messages.enumerated() where item.role == "user" {
            let text = item.text
            guard !requestsSupport(text) else { continue }
            if text.range(of: #"(?i)\b(?:my name(?: is|['’]s)|call me)\s+\p{L}|меня зовут\s+\p{L}|我叫|我姓|我個名係|私の名前は|と申します"#,
                          options: .regularExpression) != nil { return true }
            let asked = i > 0 && messages[i-1].role == "assistant" && asksName(messages[i-1].text)
            let words = text.split(whereSeparator: \.isWhitespace)
            let first = text.prefix { !".!?。！？\n".contains($0) }
            let value = key(String(first))
            guard !["hi","hello","yes","no","what","sorry","fine","great","ok","okay","imfine","iamfine",
                    "imgood","iamgood","imok","iamok","imhere","iamhere","yesplease","привет","你好","こんにちは"].contains(value),
                  !value.isEmpty, !directQuestion(String(first)) else { continue }
            if first.range(of: #"(?i)^(?:hi[,! ]+)?i(?: am|['’]m)\s+(?!from\b|a\b|an\b|in\b|not\b|new\b|happy\b|ready\b|sorry\b|tired\b)\p{L}[\p{L}'’-]*(?:\s+(?:and|from)\s+.*)?$"#,
                           options: .regularExpression) != nil { return true }
            if asked, first.range(of: #"^[Яя] [А-ЯЁ][а-яё-]+$"#, options: .regularExpression) != nil { return true }
            if asked && words.count <= 3 && !directQuestion(text) &&
                text.range(of: #"(?i)^(?:i |i['’]|я |can |please |私の|我不|我唔)"#, options: .regularExpression) == nil {
                return true
            }
        }
        return false
    }
}
