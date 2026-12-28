import Foundation

private actor Script {
    private var outputs: [String]
    private(set) var prompts: [TutorPrompt] = []
    init(_ values: [String]) { outputs = values }
    func generate(_ prompt: TutorPrompt) throws -> String {
        prompts.append(prompt)
        guard !outputs.isEmpty else { throw ConversationFailure.invalidResponse }
        return outputs.removeFirst()
    }
}

enum ConversationTests {
    private static let pass = LessonReview(evidence: [1:1, 2:2, 3:3], levelMet: true, independent: true, feedback: "")
    private static let partial = LessonReview(evidence: [1:1, 2:2], levelMet: true, independent: true, feedback: "")

    static func checkLimits(_ lesson: Lesson, language: Language) throws {
        for expected in [LessonOutcome.passed, .practice, .ungraded] {
            var d = Dialog(lesson: lesson)
            let start = d.request(language: language, level: .c1, translateTo: nil)
            precondition(start.turns == 0 && d.append(Reply(text: "Opening?", review: pass), to: start))
            precondition(d.review == nil && !d.finished)
            let end = expected == .passed ? lesson.band.minimum : lesson.band.maximum
            var checks = 0
            for n in 1...end {
                precondition(d.addUser("Reply \(n)", interface: "it"))
                let request = d.request(language: language, level: .c1, translateTo: nil)
                precondition(request.turns == n && request.band == lesson.band)
                if request.shouldReview { checks += 1 }
                let mark = expected == .ungraded ? nil : (expected == .passed ? pass : partial)
                precondition(d.append(Reply(text: n == end ? "" : "Detail \(n)?", review: mark), to: request))
                precondition(d.finished == (n == end))
            }
            precondition(d.outcome == expected && checks == (expected == .passed ? 1 : 3))
            precondition(!d.addUser("Another message", interface: "it") && !d.canRephrase)
            let restored = try JSONDecoder().decode(Dialog.self, from: JSONEncoder().encode(d))
            precondition(restored.outcome == expected && restored.lastUser?.id == d.lastUser?.id)
        }
    }

    static func run(_ catalog: Catalog) async throws {
        try await LessonEvidenceTests.run(catalog)
        precondition(Band.allCases.map(\.minimum) == [6, 8, 12, 16, 20])
        precondition(Band.allCases.map(\.maximum) == [10, 14, 18, 24, 30])
        precondition(Set(catalog.lessons.map(\.scene)).count == 100)
        try await guidance(catalog)
        try await objectiveAlignment(catalog)
        try await qwenNeighbour(catalog)
        try contextualSuggestions(catalog)
        try await continuingLesson(catalog)
        try await adaptiveDialogue(catalog)
        try await recordedIntroduction(catalog)
        try await recovery(catalog)
        try await expressions(catalog)
        try await rememberedDetails(catalog)
        try await review(catalog)
        try longContext(catalog)
        print("OK · real conversation state, retries, rephrasing, malformed output, evidence and context")
    }

    static func contextualSuggestions(_ catalog: Catalog) throws {
        let it = catalog.vocabulary("it")
        for locale in catalog.locales {
            for cue in QuestionCue.allCases {
                precondition(locale.words[cue.key]?.isEmpty == false, "\(locale.id) \(cue.key)")
            }
        }
        let questions: [(QuestionCue, [String])] = [
            (.name, ["Hi, I'm Sam. What's your name?", "Как вас зовут?", "你叫什么名字？", "你叫咩名呀？", "お名前は何ですか？"]),
            (.subject, ["Luca. What school subject do you like?", "Какой предмет тебе нравится?", "你喜欢什么课？", "你鍾意邊一科呀？", "好きな科目は何ですか？"]),
            (.choice, ["Tea or coffee?", "Чай или кофе?", "你喝茶还是咖啡？", "你飲茶定係咖啡呀？", "どちらがいいですか？"]),
            (.price, ["How much does it cost?", "Сколько стоит билет?", "多少钱？", "幾多錢？", "いくらですか？"]),
            (.time, ["I know where to go. When should we meet?", "Во сколько встретимся?", "你几点方便？", "你幾點方便呀？", "何時に会いましょうか？"]),
            (.place, ["The ticket costs $4.50. Where are you going?", "Куда вы едете?", "你去哪里？", "我哋喺邊度見呀？", "どこで会いましょうか？"]),
            (.reason, ["Why did you choose tea or coffee?", "Почему вы так решили?", "为什么选这个？", "點解你咁諗？", "どうしてそう思いますか？"]),
            (.example, ["Can you give me a concrete example?", "Можете привести пример?", "能举个例子吗？", "可唔可以舉個例子？", "具体例を挙げてもらえますか？"]),
            (.proposal, ["Would 7 p.m. work?", "Вам подойдёт вечер?", "我们一起去好吗？", "一齊去好唔好？", "一緒に行きませんか？"]),
            (.count, ["How many tickets do you need?", "Сколько билетов вам нужно?", "你需要几张票？", "你要幾多張飛呀？", "切符は何枚必要ですか？"]),
            (.frequency, ["How often do you run?", "Как часто ты бегаешь?", "多久一次？", "幾耐一次？", "どのくらいの頻度で走りますか？"])
        ]
        for (cue, lines) in questions {
            for line in lines {
                let result = QuestionCue.classify(line)
                precondition(result == cue, "\(line) -> \(result) expected \(cue)")
            }
        }
        precondition(QuestionCue.classify("How long does it take?") == .duration)
        precondition(QuestionCue.classify("Would you like me to give you an example?") == .proposal)
        precondition(QuestionCue.classify("What's something you've done that made a difference?") == .example)
        precondition(QuestionCue.classify("What do you think about this plan?") == .opinion)
        precondition(QuestionCue.classify("What grade are you in?") == .grade)
        precondition(QuestionCue.classify("А какая у тебя школа?") == .school)
        precondition(QuestionCue.classify("What does it look like?") == .description)
        precondition(QuestionCue.classify("Who will you invite?") == .person)
        precondition(QuestionCue.classify("How old is your sister?") == .age)
        precondition(QuestionCue.classify("What is the difference between the two?") == .compare)
        precondition(QuestionCue.classify("My name is Sam. What's yours?") == .name)
        precondition(QuestionCue.classify("My name’s Sam. What’s yours?") == .name)
        precondition(Wording.questionOnly("Would $3.50 work?") == "Would $3.50 work?")
        precondition(!Wording.repeats("Would $3.50 work?", in: ["Would $4.50 work?"]))
        precondition(Wording.questionOnly("小杯咖啡要20元，你想要什么点心吗？") == "你想要什么点心吗？")
        var intro = Dialog(lesson: catalog.lesson(1))
        intro.lines = [Line(user: true, text: "I love art. Which subject do you like?"),
                       Line(user: false, text: "I like maths. And you?")]
        precondition(intro.suggestion(in: it) == it["cue_subject"])
        var d = Dialog(lesson: catalog.lesson(17))
        d.lines.append(Line(user: false, text: "What time works for you?"))
        precondition(d.suggestion(in: it) == "Concorda un orario")
        let first = d.rephraseRequest(language: .english, level: .a1, translateTo: nil)!
        precondition(d.append(Reply(text: "Do you prefer 5 pm or 6 pm?"), to: first))
        precondition(d.turns == 0 && d.suggestion(in: it) == it["cue_choice"])
        d.addUser("Come si dice ho fame?", interface: "it")
        precondition(d.suggestion(in: it) == it["cue_choice"])
        let aside = d.request(language: .english, level: .a1, translateTo: nil)
        precondition(d.append(Reply(text: "Per dire che hai fame.", example: "I'm hungry."), to: aside))
        precondition(d.suggestion(in: it) == it["cue_choice"])
        d.addUser("I prefer 6 pm.", interface: "it")
        precondition(d.suggestion(in: it) == it["cue_choice"])
        let answer = d.request(language: .english, level: .a1, translateTo: nil)
        precondition(d.append(Reply(text: "Six it is. Where shall we meet?"), to: answer))
        let restored = try JSONDecoder().decode(Dialog.self, from: JSONEncoder().encode(d))
        precondition(restored.suggestion(in: it) == "Scegli un luogo")
        precondition(restored.suggestion(in: catalog.vocabulary("fr")) == "Précise le lieu")
        var other = Dialog(lesson: catalog.lesson(7))
        other.lines.append(Line(user: false, text: "$6.00. Would you like a snack?"))
        precondition(other.suggestion(in: it) == "Scegli uno spuntino")
        other.lines.append(Line(user: false, text: "Hmm?"))
        precondition(other.suggestion(in: it) == it["cue_detail"])
        precondition(Dialog.free().suggestion(in: it) == nil)
        print("OK · contextual suggestions, 55 multilingual questions, 22 interfaces, rephrasing, help and restoration")
    }

    // A perfectly grammatical question about stamps must not replace a task
    // about a ticket, a bill or a compromise. Run the actual coach and dialog.
    static func objectiveAlignment(_ catalog: Catalog) async throws {
        let it = catalog.vocabulary("it"), en = catalog.vocabulary("en")
        let distractions: [Language: String] = [
            .english: "Do you collect stamps?", .russian: "Вы коллекционируете марки?",
            .mandarin: "你集邮吗？", .cantonese: "你有冇集郵呀？", .japanese: "切手を集めていますか？"
        ]
        for language in Language.allCases {
            let irrelevant = distractions[language]!
            for lesson in catalog.lessons {
                let invites = catalog.vocabulary(language.id).invitations![lesson.id - 1]
                var dialog = Dialog(lesson: lesson)
                var reached = Set<Int>()
                for n in 0..<lesson.band.minimum {
                    let r = dialog.request(language: language, level: .a1, translateTo: "it")
                    let plan = LessonPlan(lesson, request: r, review: nil)
                    if let index = plan.focus {
                        let coach = ConversationCoach(r, catalog: catalog, tutor: n.isMultiple(of: 2) ? .apple : .qwen)
                        precondition(coach.prompt().instructions.contains(lesson.steps[index].skill))
                        let result = try await coach.respond { _ in irrelevant }
                        precondition(result.text == invites[index] && result.objective == index + 1,
                                     "\(language) \(lesson.id) \(n) \(result.text)")
                        precondition(ConversationCoach.readable(result.text, in: language.id))
                        precondition(dialog.append(result, to: r) && dialog.activeObjective == index + 1)
                        for locale in [it, en] {
                            precondition(dialog.suggestion(in: locale) == locale.objectives![lesson.id - 1][index])
                        }
                        for locale in catalog.locales where locale.objectives == nil {
                            precondition(dialog.suggestion(in: locale) == locale[lesson.steps[index].cue!.key])
                        }
                        reached.insert(index)
                    } else {
                        precondition(dialog.append(Reply(text: "Follow up \(n)?"), to: r))
                    }
                    precondition(dialog.addUser("Detail \(n + 1)", interface: "it"))
                }
                precondition(reached == [0, 1, 2] && dialog.review == nil)
                let check = dialog.request(language: language, level: .a1, translateTo: nil)
                precondition(check.shouldReview)
                let completed = LessonPlan(lesson, request: check, review: pass)
                for question in invites {
                    precondition(completed.repeatsTask(Wording.questionOnly(question)!, invitations: invites, language: language),
                                 "Reopened skill \(language) \(lesson.id) \(question)")
                }
                for gap in 1...3 {
                    let proof = [1: 1, 2: 2, 3: 3].filter { $0.key != gap }
                    let review = LessonReview(evidence: proof, levelMet: true, independent: true, feedback: "")
                    let plan = LessonPlan(lesson, request: check, review: review)
                    precondition(plan.focus == gap - 1 && plan.support, "\(language) \(lesson.id) \(gap)")
                }
                // An unsuccessful review must give every missing skill a
                // chance, even across A1's next checkpoint two answers later.
                var practice = dialog
                let noCredit = LessonReview(evidence: [:], levelMet: false, independent: true, feedback: "")
                var revisited = Set<Int>()
                for i in 1...3 {
                    let r = practice.request(language: language, level: .a1, translateTo: nil)
                    let plan = LessonPlan(lesson, request: r, review: r.shouldReview ? noCredit : nil)
                    guard let focus = plan.focus else { preconditionFailure("Missed opportunity \(i)") }
                    revisited.insert(focus)
                    let retry = Reply(text: invites[focus], review: r.shouldReview ? noCredit : nil, objective: focus + 1)
                    precondition(practice.append(retry, to: r) && !practice.finished)
                    precondition(practice.addUser("Another try \(i)", interface: "it"))
                }
                precondition(revisited == [0, 1, 2] && practice.review?.evidence.isEmpty == true)
            }
        }
        for provider in [TutorKind.apple, .qwen] {
            var intro = Dialog(lesson: catalog.lesson(1))
            let statements = ["", "Which school subject do you like?", "What color are your pencils?",
                              "I like history. Shall we sit together?", "What do you do after school?",
                              "Where shall we meet tomorrow?", "See you tomorrow!"]
            let student = ["My name is Luca.", "I like art.", "What subject do you like?",
                           "Yes, let's sit by the window.", "Me too!", "At the bus stop."]
            for n in 0...student.count {
                let r = intro.request(language: .english, level: .a1, translateTo: "it")
                let reply = try await ConversationCoach(r, catalog: catalog, tutor: provider).respond { p in
                    if p.kind == .review {
                        return #"{"a":"My name is Luca","b":"What subject do you like","c":"Me too","levelMet":true,"independent":true}"#
                    }
                    return statements[n]
                }
                precondition(intro.append(reply, to: r))
                if n == 2 {
                    precondition(reply.text == "What would you like to ask me?" && intro.suggestion(in: it) == "Fai una domanda al compagno")
                }
                if n < student.count { precondition(intro.addUser(student[n], interface: "it")) }
            }
            precondition(intro.outcome == .passed && intro.review?.evidence == [1: 1, 2: 3, 3: 5])

            var d = Dialog(lesson: catalog.lesson(7))
            let answers = ["A large tea, please.", "No sugar.", "A muffin, please.", "Blueberry.",
                           "That's all.", "I can pay now.", "How much is it?", "I'll pay by card."]
            for n in 0...8 {
                let req = d.request(language: .english, level: .a1, translateTo: nil)
                let coach = ConversationCoach(req, catalog: catalog, tutor: provider)
                let response = try await coach.respond { p in
                    if p.kind == .review {
                        precondition(p.input.contains("Prompt for skill 3"))
                        let quote = p.input.contains("Student 7:") ? "How much is it?" : ""
                        return #"{"a":"A large tea","b":"A muffin","c":"\#(quote)","levelMet":true,"independent":true}"#
                    }
                    if n == 8 { return "Thank you!" }
                    return n == 7 ? "It's four pounds. Would you like to pay by card?" : "Do you collect stamps \(n)?"
                }
                precondition(d.append(response, to: req))
                if n == 4 || n == 6 {
                    precondition(d.activeObjective == 3 && d.suggestion(in: it) == "Chiedi il prezzo")
                    precondition(!response.text.contains("stamps") && !d.finished)
                    if n == 4 {
                        d.addUser("Come si dice ho fame?", interface: "it")
                        let aside = d.request(language: .english, level: .a1, translateTo: nil)
                        precondition(d.append(Reply(text: "Per dire che hai fame.", example: "I'm hungry."), to: aside))
                        d = try JSONDecoder().decode(Dialog.self, from: JSONEncoder().encode(d))
                        precondition(d.turns == 4 && d.activeObjective == 3 && d.suggestion(in: it) == "Chiedi il prezzo")
                        let retry = d.rephraseRequest(language: .english, level: .a1, translateTo: nil)!
                        let simpler = try await ConversationCoach(retry, catalog: catalog, tutor: provider).respond { _ in
                            "Any questions about the price before you pay?"
                        }
                        precondition(d.append(simpler, to: retry) && d.turns == 4 && d.activeObjective == 3)
                    } else {
                        precondition(d.review?.evidence == [1: 1, 2: 3])
                    }
                }
                if n < answers.count { precondition(d.addUser(answers[n], interface: "it")) }
            }
            precondition(d.outcome == .passed && d.review?.evidence == [1: 1, 2: 3, 3: 7])
        }
        print("OK · 1500 delivered invitations, matching hints, missed objectives, cafe recovery and verified pass on both coach paths")
    }

    static func qwenNeighbour(_ catalog: Catalog) async throws {
        let lesson = catalog.lessons[1]
        let it = catalog.vocabulary("it")
        var d = Dialog(lesson: lesson)
        let answers = ["I live in Florence.", "It's in Italy.", "Where do you live?",
                       "I live near a school.", "The shops are nice.", "Let's meet at the park."]
        let generated = ["", "Where do you live?", "Which city in Italy do you live in?",
                         "I live near the park. What city do you live in?", "Where is Italy located?",
                         "Where shall we meet?", "See you later!"]
        for n in 0...6 {
            let r = d.request(language: .english, level: .a1, translateTo: nil)
            let coach = ConversationCoach(r, catalog: catalog, tutor: .qwen)
            if n == 6 {
                for broken in ["not JSON", #"{"a":"","b":"","c":"","levelMet":false,"independent":false}"#] {
                    let attempt = try await coach.respond { p in
                        p.kind == .review ? broken : "Which city do you live in?"
                    }
                    precondition(attempt.objective == nil && !attempt.text.contains("city"))
                    precondition(r.result(for: attempt.review) == nil)
                }
            }
            let reply = try await coach.respond { p in
                if p.kind == .review {
                    // The CPU reproduction cited the meeting point for the question.
                    // Also omit the city to check that the first goal isn't restarted.
                    return #"{"a":"","b":"It's in Italy.","c":"Let's meet at the park.","levelMet":true,"independent":true}"#
                }
                return generated[n]
            }
            precondition(d.append(reply, to: r))
            if n < 3 {
                precondition(d.activeObjective == n + 1 && d.suggestion(in: it) == it.objectives![1][n], "\(n): \(reply.text)")
            } else {
                precondition(d.activeObjective == nil && !reply.text.contains("city") && !reply.text.contains("Italy"))
            }
            if n == 3 { precondition(reply.text.hasPrefix("I live near the park.")) }
            if n < 6 { precondition(!d.finished && d.addUser(answers[n], interface: "it")) }
        }
        precondition(d.outcome == .passed && d.review?.evidence == [1: 1, 2: 2, 3: 3])
        for (language, city, country, question) in [
            (Language.english, "Florence", "Italy", "Where do you live?"),
            (.russian, "Я живу в Москве.", "В России.", "А где ты живёшь?"),
            (.mandarin, "我住在上海。", "中国。", "你住在哪里？"),
            (.cantonese, "我住喺廣州。", "中國。", "你住喺邊度呀？"),
            (.japanese, "東京に住んでいます。", "日本です。", "どこに住んでいますか？")
        ] {
            var sample = Dialog(lesson: lesson)
            for (i, answer) in [city, country, question].enumerated() {
                sample.lines.append(Line(user: false, text: catalog.vocabulary(language.id).invitations![1][i], objective: i+1))
                sample.addUser(answer, interface: "it")
            }
            let r = sample.request(language: language, level: .a1, translateTo: nil)
            let state = QwenLessonState(r)
            precondition(state.places == [1: 1, 2: 2, 3: 3], "\(language) \(state.places)")
            precondition(!r.shouldReview && r.result(for: pass) == nil)
        }
        var early = Dialog(lesson: lesson)
        early.lines = [Line(user: false, text: "Which city do you live in?", objective: 1)]
        early.addUser("I live in Florence, Italy. And you?", interface: "it")
        let both = early.request(language: .english, level: .a1, translateTo: nil)
        precondition(QwenLessonState(both).places == [1: 1, 2: 1, 3: 1])
        var unsupported = both
        unsupported.messages[1] = Message(role: "user", text: "I don't know.")
        precondition(QwenLessonState(unsupported).places.isEmpty)
        unsupported.messages[1] = Message(role: "user", text: "Let's meet at the park.")
        let empty = QwenLessonState(unsupported)
        precondition(empty.places.isEmpty)
        let fabricated = LessonReview(evidence: [3: 1], levelMet: true, independent: true, feedback: "")
        precondition(empty.reconcile(fabricated).evidence.isEmpty)
        print("OK · Qwen neighbourhood: five languages, duplicate city, merged facts, invalid grades and misattributed citations")
    }

    static func continuingLesson(_ catalog: Catalog) async throws {
        let it = catalog.vocabulary("it")
        var d = Dialog(lesson: catalog.lesson(1))
        let pairs = [
            ("Hi, I'm Sam. What's your name?", "I'm Luca. Nice to meet you!"),
            ("Which subject do you like?", "I like art. What about you?"),
            ("I like science. Shall we sit together?", "Yes, let's sit by the window.")
        ]
        for (question, answer) in pairs {
            let r = d.request(language: .english, level: .a1, translateTo: nil)
            precondition(d.append(Reply(text: question), to: r))
            let hint = d.suggestion(in: it)
            precondition(hint != nil && d.addUser(answer, interface: "it") && d.suggestion(in: it) == hint)
        }
        let third = d.request(language: .english, level: .a1, translateTo: nil)
        let apple = ConversationCoach(third, catalog: catalog, tutor: .apple)
        let prompt = apple.prompt()
        precondition(third.turns == 3 && prompt.guided && !third.shouldReview)
        precondition(!prompt.instructions.contains(d.lesson!.developments[0]))
        precondition(prompt.instructions.contains("already chosen"))
        let history = prompt.appleDialogue
        precondition(history.past.map(\.response) == pairs.map(\.0))
        precondition(history.past.map(\.prompt) == [TutorPrompt.opening, pairs[0].1, pairs[1].1])
        precondition(history.input == pairs[2].1)

        let salutations = [
            ("Hi, Luca! I brought some pencils. What shall we draw?", "I brought some pencils. What shall we draw?"),
            ("You: Hello Luca. I'm Sam. How about some music?", "How about some music?"),
            ("Hi Luca, what did you draw yesterday?", "What did you draw yesterday?"),
            ("Привет, Лука! Что будем рисовать?", "Что будем рисовать?"),
            ("你好，卢卡！你喜欢画什么？", "你喜欢画什么？"),
            ("你好呀，阿明！你想畫咩呀？", "你想畫咩呀？"),
            ("ルカさん、こんにちは！何を描きますか？", "何を描きますか？")
        ]
        for (raw, wanted) in salutations {
            precondition(TurnContext(third).continuation(raw) == wanted, raw)
        }
        precondition(TurnContext(third).continuation("High on the shelf. Can you see it?") == "High on the shelf. Can you see it?")
        let first = Dialog(lesson: catalog.lesson(1)).request(language: .english, level: .a1, translateTo: nil)
        precondition(TurnContext(first).continuation(pairs[0].0) == pairs[0].0)
        let raw = Script(["Hi, Luca! What brings you here today?", "Hi, Luca!", "Hi Luca, what did you draw yesterday?"])
        let response = try await apple.respond { try await raw.generate($0) }
        precondition(response.text == "What did you draw yesterday?" && d.append(response, to: third))
        let calls = await raw.prompts
        precondition(calls.count == 3 && calls.allSatisfy { $0.history == prompt.history && $0.input == third.messages.last!.text })
        precondition(d.turns == 3 && d.lines.count == 7 && d.suggestion(in: it) == it["cue_detail"])
        for language in catalog.locales { precondition(d.suggestion(in: language) == language["cue_detail"]) }
        let recovery = try await apple.respond { _ in "Hi, Luca!" }
        precondition(!recovery.text.contains("Luca") && recovery.text.hasSuffix("?"))
        let secondIntro = try await apple.respond { _ in "Hi, Luca! I'm Sam. Shall we sit together?" }
        precondition(!secondIntro.text.contains("Sam") && !secondIntro.text.contains("sit together"))
        d.addUser("Come si dice ho fame?", interface: "it")
        let aside = d.request(language: .english, level: .a1, translateTo: nil)
        precondition(d.append(Reply(text: "Per dire che hai fame.", example: "I'm hungry."), to: aside))
        var restored = try JSONDecoder().decode(Dialog.self, from: JSONEncoder().encode(d))
        restored.addUser("I drew my cat.", interface: "it")
        let fourth = restored.request(language: .english, level: .a1, translateTo: nil)
        let resumed = ConversationCoach(fourth, catalog: catalog, tutor: .apple).prompt().appleDialogue
        precondition(resumed.past.count == 4 && resumed.past.last?.response == response.text && resumed.input == "I drew my cat.")
        precondition(resumed.past.first?.response == pairs[0].0 && resumed.past[1].prompt == pairs[0].1)
        precondition(!resumed.past.contains { $0.response.contains("Luca!") || $0.prompt.contains("fame") })
        let fifth = try await ConversationCoach(fourth, catalog: catalog).respond { _ in "Hello, Luca! What color is your cat?" }
        precondition(fifth.text == "What color is your cat?" && restored.append(fifth, to: fourth))
        restored.addUser("She is white.", interface: "it")
        let memory = TurnContext(restored.request(language: .english, level: .a1, translateTo: nil))
        precondition(memory.redundant("Which school subject is your favourite?"))
        precondition(memory.redundant("Where should we sit?"))
        precondition(!memory.redundant("Where could we meet after school?"))
        let free = TutorPrompt(kind: .dialogue, instructions: "", input: "What about tomorrow?",
                               history: [.init(role: "user", text: "I'm busy."), .init(role: "assistant", text: "Let's wait.")])
        precondition(free.appleDialogue.past.count == 1 && free.appleDialogue.past[0].prompt == "I'm busy.")
        precondition(free.appleDialogue.input == free.input)
        var chat = Dialog.free()
        chat.lines = [Line(user: true, text: "I'm Luca."), Line(user: false, text: "Hello Luca, where do you live?"),
                      Line(user: true, text: "In Turin."), Line(user: false, text: "Where do you go at weekends?")]
        chat.addUser("I go hiking.", interface: "it")
        let request = chat.request(language: .english, level: .a1, translateTo: nil)
        let reply = try await ConversationCoach(request, catalog: catalog).respond { _ in "Hi, Luca! I go hiking near Turin too." }
        precondition(reply.text == "I go hiking near Turin too." && chat.append(reply, to: request))
        precondition(chat.turns == 3 && chat.suggestion(in: it) == nil)
        print("OK · Apple dialogue roles, turn 3 continuity, resumed facts, greeting recovery and stable cues")
    }

    static func adaptiveDialogue(_ catalog: Catalog) async throws {
        func exchange(_ id: Int?, _ lines: [String]) -> TutorRequest {
            let messages = lines.enumerated().map { i, line in
                Message(role: i % 2 == 0 ? "assistant" : "user", text: line)
            }
            return TutorRequest(language: .english, band: .a1, lesson: id, target: nil, messages: messages, translateOnly: nil)
        }
        let name = exchange(1, ["Hi! What's your name?", "My name is Luca."])
        let subject = exchange(1, ["What subject do you like?", "I love art."])
        let cafe = exchange(7, ["Small or large?", "Small, please. How much is it?"])
        let travel = exchange(13, ["Where are you going?", "Bristol.", "What time would you like to leave?", "Actually, Bath instead, after 6 pm."])
        let change = exchange(17, ["Does 6 pm work for you?", "No, I can't leave work before 7 pm."])
        let free = exchange(nil, ["What are you painting?", "A portrait of my dog."])
        let stuck = exchange(2, ["Where do you live?", "I don't understand."])
        precondition(TurnContext(name).move == .ask && TurnContext(subject).move == .explore)
        precondition(TurnContext(change).move == .adapt && TurnContext(cafe).move == .answer)
        precondition(TurnContext(free).move == .share && TurnContext(stuck).move == .help)
        precondition(!Wording.introduced(in: exchange(1, ["How are you?", "I'm fine."]).messages))
        precondition(Wording.introduced(in: exchange(1, ["What's your name?", "Paolo."]).messages))
        precondition(!TurnContext(stuck).redundant("Which city do you live in?"))
        precondition(TurnContext(exchange(2, ["Where are you from?", "Italy."])).redundant("Which country do you come from?"))
        precondition(TurnContext(exchange(2, ["Where do you live?", "Rome."])).redundant("What city do you live in?"))
        precondition(!TurnContext(change).redundant("Would 8 pm work?"))
        let offered = exchange(17, ["いつ会いましょうか？","土曜日の午後がいいです。"])
        precondition(TurnContext(offered).changesDay("今日はどこで会いましょうか？"))
        precondition(!TurnContext(offered).changesDay("土曜日の何時に会いますか？"))
        let continued = exchange(1, ["I'm in class 2B too. What's your favorite subject?", "I like art. What about you?"])
        let seats = exchange(1, ["Shall we sit together?", "Yes, let's sit near the window."])
        precondition(TurnContext(seats).redundant("Where should we sit?"))
        precondition(!TurnContext(seats).redundant("Where shall we meet after class?"))
        precondition(TurnContext(seats).cleaned("Okay, let's sit near the window. What do you do after school?") == "What do you do after school?")
        precondition(TurnContext.asksAgain("Do you play football in your free time?", after: "I play football after school."))
        precondition(!TurnContext.asksAgain("Do you play football with friends?", after: "I play football after school."))
        precondition(TurnContext.asksAgain("你喜欢画画吗？", after: "我喜欢画画。"))
        precondition(!TurnContext.asksAgain("你喜欢画画吗？", after: "我喜欢唱歌。"))
        precondition(TurnContext(exchange(7, ["What would you like?", "A small coffee."])).redundant("What size would you like?"))
        precondition(TurnContext(exchange(17, ["Can we meet?", "Let's meet at 7 pm."])).redundant("When should we meet?"))
        precondition(!TurnContext(exchange(17, ["Can we meet?", "Let's meet at 7 pm."])).redundant("What time does the train arrive?"))
        precondition(TurnContext(continued).mirrorsAgain("I like art too. What do you draw?"))
        precondition(!TurnContext(continued).mirrorsAgain("I like history. Shall we sit together?"))
        let advanced = exchange(96, ["What do you think of that?", "We should spend more time with family."])
        let deep = TutorRequest(language: .english, band: .c1, lesson: 96, target: nil, messages: advanced.messages, translateOnly: nil)
        precondition(TurnContext(deep).instruction.contains("consequence"))
        let again = exchange(16, ["What do you like about music?", "The rhythm.", "What do you like about dancing?", "The movement."])
        precondition(TurnContext(again).redundant("What do you like about running?"))
        precondition(MeetingTime("Before 7 pm.") == nil && MeetingTime("After 6 pm and before 8 pm.") == nil)
        precondition(MeetingTime("Not before 7 pm.")?.conflicts(with: "What about 7 pm?") == false)
        precondition(MeetingTime("After 7 pm.")?.conflicts(with: "What about 7 pm?") == true)
        precondition(MeetingTime("После 19:00.")?.conflicts(with: "В 18:30?") == true)
        precondition(MeetingTime("我七点以后有空。") == nil)
        precondition(MeetingTime("我19点以后有空。")?.conflicts(with: "18点？") == true)
        precondition(MeetingTime("19時以降です。")?.conflicts(with: "20時はどうですか？") == false)
        for tutor in [TutorKind.apple, .qwen] {
            func play(_ input: TutorRequest, _ options: [String]) async throws -> String {
                let script = Script(options)
                let reply = try await ConversationCoach(input, catalog: catalog, tutor: tutor).respond { try await script.generate($0) }
                return reply.text
            }
            let natural = try await play(name, ["Great! Luca. What school subject do you like?"])
            precondition(natural == "What school subject do you like?")
            let grade = try await play(name, ["Luca? What grade are you in?"])
            precondition(grade == "What grade are you in?")
            let chosen = try await play(seats, ["Yes. Where should we sit?"])
            precondition(chosen == "What do you do after school?")
            let mirror = Script(["I like art too. What do you draw?", "History is my favourite."])
            let independent = try await ConversationCoach(continued, catalog: catalog, tutor: tutor).respond { try await mirror.generate($0) }
            let prompts = await mirror.prompts
            precondition(prompts.count == 2 && prompts[1].input == "What's your favorite subject?")
            precondition(continued.messages.last?.text == "I like art. What about you?")
            precondition(independent.text == "History is my favourite. Shall we sit together?")
            let keepAnswer = try await play(continued, ["I love maths. What's your favorite subject?"])
            precondition(keepAnswer == "I love maths. Shall we sit together?")
            let next = try await play(subject, ["Which subject do you prefer?", "Shall we sit together?"])
            precondition(next == "Shall we sit together?")
            let price = try await play(cafe, ["Would you like a snack?", "It's $4.50. Would you like a snack?"])
            precondition(price == "It's $4.50. Would you like a snack?")
            let later = try await play(change, ["Let's try at 6:30. Would that work?", "Would 8 pm work?"])
            precondition(later == "Would 8 pm work?")
            let train = try await play(travel, Array(repeating: "What time would you like to leave?", count: 3))
            precondition(train == "How many tickets do you need?")
            let chat = try await play(free, ["That's nice! I use charcoal for the fur. What's your dog's name?"])
            precondition(chat == "I use charcoal for the fur.")
            let recall = exchange(nil, ["Do you have any pets?", "My cat's name is Luna.", "How old is Luna?", "I meant Lila, not Luna.", "Does she like fish?", "What is my cat's name?"])
            let correction = DialogueContext.correction(in: Array(recall.messages.dropLast()), for: "What is my cat's name?")
            precondition(correction?.value == "Lila" && correction?.replaced == "Luna")
            precondition(correction?.contradicts("Your cat is Lunar.") == false)
            precondition(DialogueContext.correction(in: recall.messages, for: "Where do I live?") == nil)
            let cat = try await play(recall, ["The person said their cat's name is Lila.", "Your cat's name is Luna.", "Your cat is called Lila."])
            precondition(cat == "Your cat is called Lila.")
        }
        print("OK · both tutors, conversational variety, answer before follow-up, user constraints and repeated questions")
    }

    // Replay a recorded Qwen exchange and the examiner's real numbered citations.
    static func recordedIntroduction(_ catalog: Catalog) async throws {
        var d = Dialog(lesson: catalog.lesson(1))
        let pairs = [
            ("My name is Sam. What's yours?", "My name is Luca."),
            ("Luca. What class are you in?", "Nice to meet you, Sam! I'm in class 2B. What class are you in?"),
            ("I'm in class 2B too. What subject do you like?", "I like art. I draw dogs and cats. Do you like art too?"),
            ("Yes, I like art. What's your favorite drawing?", "A picture of my cat Ginger. Shall we sit together by the window?"),
            ("Yes, by the window. What do you do after school?", "I play football after school. Would you like to play with me tomorrow?"),
            ("Yes, I would. When do you want to play?", "Let's meet at four tomorrow, in the park near our school.")
        ]
        for (partner, learner) in pairs {
            d.lines.append(Line(user: false, text: partner))
            d.addUser(learner, interface: "it")
        }
        let report = """
        {
          "a": "Student 1: My name is Luca.",
          "b": "Student 2: Nice to meet you, Sam! I'm in class 2B. What class are you in?",
          "c": "Student 4: A picture of my cat Ginger. Shall we sit together by the window?",
          "levelMet": true, "independent": true,
          "feedback": "Student 4 provided a warm response to the invitation to sit by the window, demonstrating good social interaction."
        }
        """
        let responses = Script([report, "See you in the park!"])
        let r = d.request(language: .english, level: .a1, translateTo: nil)
        let answer = try await ConversationCoach(r, catalog: catalog).respond { try await responses.generate($0) }
        precondition(d.append(answer, to: r) && d.turns == 6 && d.outcome == .passed)
        precondition(d.review?.evidence == [1:1, 2:2, 3:2] && d.review?.feedback.isEmpty == true)
        for stale in ["What's your favorite animal?", "What's your favourite season?", "What's your favorite food?"] {
            precondition(Wording.repeats(stale, in: ["Yes, I like art. What's your favorite drawing?"]))
        }
    }

    static func guidance(_ catalog: Catalog) async throws {
        let question = "Hello, I'm Sam. What's your name?"
        var d = Dialog(lesson: catalog.lesson(1))
        d.lines.append(Line(user: false, text: question))
        let intro = d.rephraseRequest(language: .english, level: .a1, translateTo: nil)!
        let repeated = try await ConversationCoach(intro, catalog: catalog).respond { _ in question }
        precondition(repeated.text != question && repeated.text.hasSuffix("?"))
        d.addUser("I am Luca.", interface: "it")
        let req = d.request(language: .english, level: .a1, translateTo: nil)
        let coach = ConversationCoach(req, catalog: catalog)
        let declarative = Script(["Nice to meet you, Luca.", "Would you like to sit here?"])
        let next = try await coach.respond { try await declarative.generate($0) }
        precondition(next.text == "Nice to meet you, Luca. Would you like to sit here?")
        let givingUp = try await coach.respond { _ in "Goodbye, you passed!" }
        precondition(!givingUp.text.contains("passed") && givingUp.text.hasSuffix("?") && !Wording.asksName(givingUp.text))
        let unsupported = try await coach.respond { _ in "Welcome to the class." }
        precondition(unsupported.text.hasPrefix("Welcome to the class.") && unsupported.text.hasSuffix("?"))
        let free = TutorRequest(language: .english, band: .a1, lesson: nil, target: nil,
                                messages: [Message(role: "user", text: "How are you?")], translateOnly: nil)
        let peer = try await ConversationCoach(free, catalog: catalog).respond { _ in "I'm fine." }
        precondition(peer.text == "I'm fine.")
        let prompts = await declarative.prompts
        precondition(prompts.first?.guided == true && prompts.last?.input.contains("Luca") == true)
        for lesson in catalog.lessons {
            var r = TutorRequest(language: .english, band: lesson.band, lesson: lesson.id,
                                 target: nil, messages: [], translateOnly: nil)
            var stages = Set<Int>()
            for n in 0..<lesson.band.minimum {
                let plan = LessonPlan(lesson, request: r, review: nil)
                if let focus = plan.focus { stages.insert(focus) }
                precondition(plan.instruction(alreadyIntroduced: false).contains("question") || plan.focus != nil || plan.variation != nil)
                r.messages.append(Message(role: "user", text: "detail \(n)"))
            }
            precondition(stages == [0,1,2])
            let missing = LessonPlan(lesson, request: r, review: partial)
            precondition(missing.focus == 2 && missing.support)
            r.messages.append(Message(role: "user", text: "I don't understand"))
            precondition(LessonPlan(lesson, request: r, review: nil).support)
            for language in Language.allCases {
                let option = missing.repair(in: language, past: [], knowsName: true)!
                precondition(ConversationCoach.readable(option, in: language.id) && Wording.questionOnly(option) != nil)
            }
        }
        print("OK · 100 learning paths, statement repair, early farewells, 500 question fallbacks")
    }

    static func recovery(_ catalog: Catalog) async throws {
        var d = Dialog(lesson: catalog.lesson(1))
        let first = d.request(language: .english, level: .c1, translateTo: nil)
        precondition(d.append(Reply(text: "Hi, I'm Sam. What is your name?"), to: first))
        precondition(d.addUser("My name is Luca.", interface: "it"))
        let request = d.request(language: .english, level: .a1, translateTo: nil)
        let script = Script(["Hello! What's your name?", "What should I call you?", "Hi Luca. Shall we sit together?"])
        let answer = try await ConversationCoach(request, catalog: catalog).respond { try await script.generate($0) }
        let prompts = await script.prompts
        precondition(Set(prompts.map(\.instructions)).count == 3)
        precondition(prompts.allSatisfy { $0.input == "My name is Luca." && $0.kind == .dialogue })
        precondition(answer.text == "Hi Luca. Shall we sit together?" && d.append(answer, to: request))
        precondition(!d.finished && !d.append(answer, to: request))
        d.draft = "A draft"
        let revised = d.rephraseRequest(language: .english, level: .c1, translateTo: nil)!
        let new = Script(["Shall we sit together?", "Do you want the seat near the window?"])
        let replacement = try await ConversationCoach(revised, catalog: catalog).respond { try await new.generate($0) }
        precondition(!revised.shouldReview && d.append(replacement, to: revised))
        precondition(d.draft == "A draft" && d.turns == 1 && d.lines.count == 3)
        precondition(d.lastTutor?.text.contains("window") == true && !d.append(replacement, to: revised))
        precondition(d.addUser("I prefer the back.", interface: "it"))
        let failed = d.request(language: .english, level: .a1, translateTo: nil)
        let broken = Script(["", "<think>Truncated", "这是中文。"])
        do {
            _ = try await ConversationCoach(failed, catalog: catalog).respond { try await broken.generate($0) }
            preconditionFailure("An unusable response advanced the dialogue")
        } catch ConversationFailure.invalidResponse {}
        precondition(d.needsReply && d.turns == 2 && d.addUser("Near the door.", interface: "it"))
        precondition(!d.append(answer, to: failed))
        let recovery = d.request(language: .english, level: .a1, translateTo: nil)
        precondition(recovery.turns == 2 && recovery.messages.last?.text == "I prefer the back.\nNear the door.")
        precondition(d.append(Reply(text: "There are two seats by the door."), to: recovery))
        precondition(d.addUser("Come si dice ho fame?", interface: "it"))
        let help = d.request(language: .english, level: .a1, translateTo: "de")
        let tip = try await ConversationCoach(help, catalog: catalog).respond { _ in preconditionFailure("Known example") }
        precondition(d.append(tip, to: help) && d.canRephrase && d.turns == 2)
        let after = d.rephraseRequest(language: .english, level: .a1, translateTo: nil)!
        precondition(after.messages == recovery.messages && after.rephrase?.text.contains("two seats") == true)
        precondition(d.append(Reply(text: "Would you like the seat on the left?"), to: after))
        precondition(d.turns == 2 && d.lastTutor?.text.contains("left") == true)
        let cancelled = Task { () throws -> Reply in
            try await ConversationCoach(request, catalog: catalog).respond { _ in
                try await Task.sleep(for: .seconds(1))
                return "Unwanted response"
            }
        }
        cancelled.cancel()
        do { _ = try await cancelled.value; preconditionFailure("Ignored cancellation") }
        catch is CancellationError {}
        let translation = TutorRequest(language: .english, band: .a1, lesson: nil, target: "it",
                                       messages: [], translateOnly: "How are you?")
        let translated = try await ConversationCoach(translation, catalog: catalog).respond { _ in "Come stai?" }
        precondition(translated.translation == "Come stai?" && !d.append(translated, to: translation))
        let afterDinner = TutorRequest(language: .english, band: .a1, lesson: nil, target: "it",
            messages: [Message(role: "user", text: "More pasta?")], translateOnly: "No, thanks. I'm full.")
        let idiom = try await ConversationCoach(afterDinner, catalog: catalog).respond { _ in preconditionFailure() }
        precondition(idiom.translation == "No, grazie. Ho mangiato abbastanza.")
        precondition(TranslationQuality.italianIdiom("I'm full.", language: .english, context: []) == nil)
        let cantonese = TutorRequest(language: .cantonese, band: .a1, lesson: nil, target: "it",
            messages: [], translateOnly: "轉左就見到喇。")
        let pivot = Script(["轉左就見到喇。", "向左轉。", "Turn left and you'll see it.", "Gira a sinistra e lo vedrai."])
        let bridged = try await ConversationCoach(cantonese, catalog: catalog).respond { try await pivot.generate($0) }
        precondition(bridged.translation == "Gira a sinistra e lo vedrai.")
        let asked = Wording.singleTurn("Assistant: Good. Are we ready?\nUser: Yes", past: [], nameGiven: false,
                                       question: false, closing: false)
        precondition(asked == "Good. Are we ready?")
        precondition(Wording.singleTurn("今天去公园了吗？好玩吗？", past: [], nameGiven: false,
                                        question: false, closing: false) == "好玩吗？")
        precondition(!Wording.repeats("Would 8 work?", in: ["Would 7 work?"]))
        let plan = TutorRequest(language: .english, band: .a2, lesson: 25, target: nil, messages: [
            Message(role: "assistant", text: "What about 4 pm?"),
            Message(role: "user", text: "I'm working until six."),
            Message(role: "assistant", text: "Let's say 7 pm then."),
            Message(role: "user", text: "Yes. What time did we agree on again?")
        ], translateOnly: nil)
        let times = Script(["We agreed on 6 pm.", "Let's meet at 7 pm.", "Is the front door OK?"])
        let actual = try await ConversationCoach(plan, catalog: catalog).respond { try await times.generate($0) }
        precondition(actual.text == "Let's meet at 7 pm. Is the front door OK?")
        precondition(Wording.agreedTime([Message(role: "assistant", text: "6 pm or 7 pm?"), plan.messages.last!]) == nil)
        precondition(Wording.singleTurn("我叫萨姆，你呢？", past: [], nameGiven: true,
                                        question: false, closing: true) == "我叫萨姆。")
        precondition(Wording.emptyEcho("No.", of: "No"))
        precondition(!Wording.emptyEcho("No.", of: "Do you like it?"))
        let memory = TutorRequest(language: .english, band: .a1, lesson: nil, target: nil, messages: [
            Message(role: "user", text: "I'm Anna and I live in Naples."),
            Message(role: "assistant", text: "I live in Rome."),
            Message(role: "user", text: "What is my name and where do I live?")
        ], translateOnly: nil)
        let identities = Script(["My name is Anna and I live in Naples.", "You are Anna and you live in Naples."])
        let recalled = try await ConversationCoach(memory, catalog: catalog).respond { try await identities.generate($0) }
        precondition(recalled.text == "You are Anna and you live in Naples.")
        var side = Dialog(lesson: catalog.lesson(2))
        side.lines.append(Line(user: false, text: "Where do you live?"))
        side.addUser("I live in Turin.", interface: "it")
        side.addUser("Come si dice ho fame?", interface: "it")
        let aside = side.request(language: .english, level: .a1, translateTo: "it")
        precondition(side.append(tip, to: aside) && side.needsReply && side.turns == 1)
        let continuing = side.request(language: .english, level: .a1, translateTo: "it")
        precondition(continuing.messages.last?.text == "I live in Turin.")
        precondition(side.append(Reply(text: "What is your neighbourhood like?"), to: continuing))
        precondition(side.turns == 1 && !side.needsReply)
    }

    static func review(_ catalog: Catalog) async throws {
        var d = Dialog(lesson: catalog.lesson(1))
        let inputs = ["My name is Luca.", "And you?", "Nice to meet you.", "I like art.", "I draw cats.", "Let's sit together."]
        for (i, text) in inputs.enumerated() {
            d.lines.append(Line(user: false, text: "Partner \(i)?"))
            d.addUser(text, interface: "it")
        }
        let req = d.request(language: .english, level: .a1, translateTo: nil)
        let coach = ConversationCoach(req, catalog: catalog)
        let mark = #"{"a":"Luca","b":"And you?","c":"Nice to meet you","levelMet":true,"independent":true,"feedback":"A friendly introduction."}"#
        let script = Script(["bad JSON", mark, "Goodbye, Luca."])
        let answer = try await coach.respond { try await script.generate($0) }
        let prompts = await script.prompts
        precondition(prompts.map(\.kind) == [.review, .review, .dialogue] && prompts[0].input.contains("Partner 1?"))
        precondition(answer.review?.evidence == pass.evidence && req.result(for: answer.review) == .passed)
        let poor = Script(["{}", "invalid", "Let's sit by the door."])
        let next = try await coach.respond { try await poor.generate($0) }
        precondition(next.review == nil && d.append(next, to: req) && !d.finished)
        let alt = d.rephraseRequest(language: .english, level: .a1, translateTo: nil)!
        precondition(!alt.shouldReview && alt.result(for: pass) == nil)
        let forged = ReviewPage.Assessment(a: "Partner", b: "nice", c: "ghost", levelMet: true,
                                           independent: true, feedback: nil)
        precondition(ReviewPage.split(req.messages)[0].verify(forged, request: req).isEmpty)
        let brief = ReviewPage.Assessment(a: "", b: "", c: "Me too!", levelMet: true,
                                          independent: true, feedback: nil)
        for target in [true, false] {
            var response = req
            response.messages = [Message(role: "assistant", text: target ? "I'm glad we're classmates! How about you?" : "I like art. And you?", objective: target ? 3 : nil),
                                 Message(role: "user", text: "Me too!")]
            let evidence = ReviewPage.split(response.messages)[0].verify(brief, request: response)
            precondition(evidence == (target ? [3: 1] : [:]))
        }
        let fragment = ReviewPage.Assessment(a: "Luca", b: "And you?", c: "meet yo", levelMet: true,
                                             independent: true, feedback: nil)
        precondition(ReviewPage.split(req.messages)[0].verify(fragment, request: req) == [1:1, 2:2])
        let misplaced = ReviewPage.Assessment(a: "Luca", b: "And you?", c: "I draw cats", levelMet: true,
                                              independent: true, feedback: nil)
        precondition(ReviewPage.split(req.messages)[0].verify(misplaced, request: req) == pass.evidence)
        let tagged = ReviewPage.Assessment(a: "Student 1: My name is Luca.", b: "Student 2: And you?",
                                         c: "Student 3: Nice to meet you.", levelMet: true, independent: true, feedback: nil)
        precondition(ReviewPage.split(req.messages)[0].verify(tagged, request: req) == pass.evidence)
        let wrong = ReviewPage.Assessment(a: "Student 4: My name is Luca.", b: "Student 1: And you?",
                                        c: "Student 2: Nice to meet you.", levelMet: true, independent: true, feedback: nil)
        precondition(ReviewPage.split(req.messages)[0].verify(wrong, request: req).isEmpty)
        let fake = LessonReview(evidence: [1:1,2:2,3:18], levelMet: true, independent: true, feedback: "")
        precondition(req.result(for: fake) == nil)
        let duplicated = TutorRequest(language: .english, band: .a1, lesson: 1, target: nil,
            messages: (1...10).map { _ in Message(role: "user", text: "YES!") }, translateOnly: nil)
        precondition(duplicated.result(for: pass) == .practice)
        let repeated = Script(["See you later."])
        let retry = try await ConversationCoach(duplicated, catalog: catalog).respond { try await repeated.generate($0) }
        precondition(duplicated.result(for: retry.review) == .practice)
        let failure = Script(["bad", "invalid", "What now?", "Another question?"])
        var atLimit = req
        atLimit.messages += (7...10).map { Message(role: "user", text: "Response \($0)") }
        let ungraded = try await ConversationCoach(atLimit, catalog: catalog).respond { try await failure.generate($0) }
        precondition(ungraded.text.isEmpty && atLimit.result(for: ungraded.review) == .ungraded)
        let farewell = Script([mark, "More questions?", "One more?"])
        let done = try await coach.respond { try await farewell.generate($0) }
        precondition(done.text.isEmpty && req.result(for: done.review) == .passed)
    }

    static func expressions(_ catalog: Catalog) async throws {
        for (line, expected) in [
            ("  Mi   puoi dire come si dice in inglese: ho fame?", "ho fame"),
            ("Come si dice ho fame in inglese?", "ho fame"),
            ("Come si dice questo: ho fame?", "ho fame"),
            ("Come si dice, vorrei un caffè", "vorrei un caffè"),
            ("Dimmi, come si dice, ho fame?", "ho fame"),
            ("Come, si dice. In inglese, il conto, per favore.", "il conto, per favore."),
            ("Come si dice? Vorrei prenotare un tavolo per due.", "Vorrei prenotare un tavolo per due."),
            ("Come si dice, quanto costa, in inglese?", "quanto costa?"),
            ("Come si dice in inglese，il conto, per favore", "il conto, per favore"),
            ("Come posso dire, non ho tempo", "non ho tempo"),
            ("Come si traduce, «Potrei pagare con la carta?»", "Potrei pagare con la carta?"),
            ("How do you say, good morning", "good morning"),
            ("Come si dice in russo dov’è il bagno?", "dov’è il bagno?"),
            ("«Ho fame», come si dice in inglese?", "Ho fame"),
            ("Come si dice «Posso sedermi qui?» in inglese?", "Posso sedermi qui?"),
            ("Come si dice 'non c'è tempo'?", "non c'è tempo"),
            ("How do you say good night in Russian?", "good night"),
            ("早晨點講？", "早晨"), ("ありがとうって何て言いますか？", "ありがとう")
        ] {
            precondition(Wording.asksHowToSay(line) && Wording.expression(in: line) == expected, line)
        }
        for (text, expected) in [
            ("Hello. Hello!", "Hello."), ("Я опаздываю.\nЯ опаздываю.", "Я опаздываю."),
            ("我需要帮助。我需要帮助。", "我需要帮助。"), ("No time No time", "No time"),
            ("I'm very, very tired.", "I'm very, very tired.")
        ] { precondition(ExpressionTutor.once(text) == expected, text) }
        for tutor in [TutorKind.apple, .qwen] {
            for lang in Language.allCases {
                for source in ["Mi dai un passaggio", "Ti do un passaggio", "Ho fame", "Sono in ritardo", "Posso pagare con la carta"] {
                    var d = Dialog(lesson: catalog.lesson(1))
                    d.lines.append(Line(user: false, text: "A question?"))
                    d.addUser("Come si dice «\(source)»?", interface: "it")
                    let r = d.request(language: lang, level: .a1, translateTo: "de")
                    let result = try await ConversationCoach(r, catalog: catalog, tutor: tutor).respond { _ in preconditionFailure() }
                    precondition(d.append(result, to: r) && d.turns == 0 && !d.finished && d.canRephrase)
                    let restored = try JSONDecoder().decode(Dialog.self, from: JSONEncoder().encode(d))
                    let parts = restored.lastTutor!.parts(in: lang)
                    let slow = restored.lastTutor!.playbackParts(in: lang, speed: .slow)
                    precondition(slow.map(\.text) == [result.example!] && slow.map(\.code) == [lang.id])
                    precondition(restored.lastTutor!.playbackParts(in: lang, speed: .normal).map(\.text) == parts.map(\.text))
                    precondition(parts.map(\.code) == [lang.id, "it"] && parts.map(\.text) == [result.example!, result.text])
                    precondition(parts[0].id == .example && ConversationCoach.readable(parts[0].text, in: lang.id))
                    if source == "Mi dai un passaggio" && lang == .english {
                        precondition(parts[0].text == "Could you give me a lift?")
                    }
                }
            }
        }
        let old = Line(user: false, text: "Hello!", helpLanguage: "en", example: "Hello.")
        precondition(old.parts(in: .english).count == 1)
        let r = TutorRequest(language: .english, band: .a1, lesson: nil, target: nil,
                             messages: [.init(role: "user", text: "Come si dice «mi sono perso»?")],
                             translateOnly: nil, explainIn: "it")
        let apple = ConversationCoach(r, catalog: catalog)
        let qwen = ConversationCoach(r, catalog: catalog, tutor: .qwen)
        let italian = "Puoi dirlo quando hai bisogno di indicazioni."
        for explanation in ["Use this when you're lost.", "I'm lost.", "Puoi dire «I’m lost» se ti serve aiuto."] {
            let script = Script([#"{"example":"I'm lost. I'm lost.","explanation":"\#(explanation)"}"#, italian])
            let result = try await apple.respond { try await script.generate($0) }
            let prompts = await script.prompts
            precondition(result.text == italian && result.example == "I'm lost." && prompts.map(\.kind) == [.help, .usage])
        }
        let local = Script([italian])
        let installed = try await qwen.respond(installedExample: "I'm lost.") { try await local.generate($0) }
        let prompts = await local.prompts
        precondition(installed.text == italian && prompts.map(\.kind) == [.usage])
        var unrelated = r
        unrelated.messages = [.init(role: "user", text: "Come si dice «Un cane dorme sul divano»?")]
        let offTopic = try await ConversationCoach(unrelated, catalog: catalog, tutor: .qwen)
            .respond(installedExample: "A dog sleeps on the sofa.") { _ in
                "Puoi dirlo quando hai terminato di preparare la tazza del tè."
            }
        precondition(offTopic.example == "A dog sleeps on the sofa." && offTopic.text == catalog.vocabulary("it")["usagePractice"])
        let wrong = Script(["Mi sono perso.", "I'm lost!", "Used in English."])
        let recovered = try await qwen.respond { try await wrong.generate($0) }
        let retries = await wrong.prompts
        precondition(recovered.example == "I'm lost!" && recovered.text == catalog.vocabulary("it")["usagePractice"])
        precondition(retries.map(\.kind) == [.translation, .translation, .usage])
        precondition(retries[0].instructions != retries[1].instructions && retries.allSatisfy { $0.history.isEmpty })
        let broken = Script(["not JSON", "I'm lost!", italian])
        let fixed = try await apple.respond { try await broken.generate($0) }
        precondition(fixed.example == "I'm lost!" && fixed.text == italian)
        let directions = TutorRequest(language: .russian, band: .a1, lesson: nil, target: nil,
                                      messages: [.init(role: "user", text: "Come si dice «Dov’è il bagno?»")],
                                      translateOnly: nil, explainIn: "it")
        let answerInsteadOfTranslation = Script(["Туалет в конце коридора.", "Где туалет?"])
        let correct = try await ConversationCoach(directions, catalog: catalog, tutor: .qwen).respond {
            try await answerInsteadOfTranslation.generate($0)
        }
        precondition(correct.example == "Где туалет?" && correct.text.contains("luogo"))
        for (lang, source, generated, expected) in [
            (Language.english, "Vorrei una tazza di tè", "A cup of tea.", "I’d like a cup of tea."),
            (.english, "Il mio cane dorme sul divano", "My dog sleeps on the sofa.", "My dog sleeps on the sofa."),
            (.mandarin, "Posso entrare?", "我可以進去吗？", "我可以进去吗？"),
            (.cantonese, "Grazie mille", "嘅謝", "多謝晒！"),
            (.japanese, "Vorrei un bicchiere d’acqua", "ウォーターカップをください", "お水を一杯お願いします。")
        ] {
            let test = TutorRequest(language: lang, band: .a1, lesson: nil, target: nil,
                                    messages: [.init(role: "user", text: "Come si dice «\(source)»?")],
                                    translateOnly: nil, explainIn: "it")
            let result = try await ConversationCoach(test, catalog: catalog, tutor: .qwen).respond {
                precondition($0.kind == .translation)
                return generated
            }
            precondition(result.example == expected && result.text != catalog.vocabulary("it")["usagePractice"], source)
        }
        for locale in catalog.locales {
            precondition(["usagePractice", "autoTutor", "autoTutorInfo"].allSatisfy { locale.words[$0]?.isEmpty == false })
        }
        var french = r
        french.explainIn = "fr"
        french.messages = [.init(role: "user", text: "Comment dit-on «je suis perdu» ?")]
        let f = Script(["I'm lost.", "Use this to ask for directions."])
        let localized = try await ConversationCoach(french, catalog: catalog, tutor: .qwen).respond { try await f.generate($0) }
        precondition(localized.text == catalog.vocabulary("fr")["usagePractice"])
        do {
            _ = try await apple.respond(installedExample: "I'm lost.") { _ in throw CancellationError() }
            preconditionFailure("Cancelled help was displayed")
        } catch is CancellationError {}
        print("OK · expression order, voice codes, isolated help, broken output, duplicates, language repair and cancellation")
    }

    static func rememberedDetails(_ catalog: Catalog) async throws {
        var prefs = Preferences()
        prefs.tutor = .automatic
        let decoded = try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(prefs))
        precondition(decoded.tutor == .automatic)
        for ready in [false, true] {
            precondition(TutorKind.automatic.resolved(appleReady: ready) == (ready ? .apple : .qwen))
            for forced in [TutorKind.apple, .qwen] { precondition(forced.resolved(appleReady: ready) == forced) }
        }
        var d = Dialog(lesson: catalog.lesson(22))
        for (i, fact) in ["My name is Luca.", "I live in Naples.", "I'm a student.", "I prefer the window."].enumerated() {
            d.lines.append(Line(user: false, text: "Question \(i)?"))
            d.addUser(fact, interface: "it")
        }
        var r = d.request(language: .english, level: .a2, translateTo: nil)
        let script = Script(["", "It's a nice view.", "Shall I open the window?"])
        _ = try await ConversationCoach(r, catalog: catalog, tutor: .qwen).respond { try await script.generate($0) }
        let attempts = await script.prompts
        precondition(attempts.count == 3 && attempts.allSatisfy { $0.history == Array(r.messages.dropLast()) })
        r.retryIndex = 1
        let retry = Script(["Do you want to sit there?"])
        _ = try await ConversationCoach(r, catalog: catalog, tutor: .qwen).respond { try await retry.generate($0) }
        let resumed = await retry.prompts
        precondition(resumed[0].history == attempts[0].history)
        let memory = TutorRequest(language: .english, band: .a1, lesson: nil, target: nil, messages: [
            .init(role: "user", text: "My name is Luca. I live in Naples. My cat's name is Luna."),
            .init(role: "assistant", text: "Nice to meet you. How old is Luna?"),
            .init(role: "user", text: "She's three. I made a mistake, her name is Lila, not Luna."),
            .init(role: "assistant", text: "Oh, Lila! Does she like to play?"),
            .init(role: "user", text: "She loves a ball of yarn. I play with her every day."),
            .init(role: "assistant", text: "I have a dog called Max. Do you like dogs?"),
            .init(role: "user", text: "What is my cat's name?")
        ], translateOnly: nil)
        let peer = ConversationCoach(memory, catalog: catalog, tutor: .qwen)
        let prompt = peer.prompt()
        precondition(prompt.input.contains("Lila, not Luna") && !prompt.input.contains("Max"))
        precondition(prompt.input.hasSuffix("They ask: What is my cat's name?") && prompt.history.isEmpty)
        let answer = try await peer.respond { _ in "Your cat's name is Lila." }
        precondition(answer.text == "Your cat's name is Lila.")
        precondition(!Wording.asksAboutSelf("What do you think of my drawing?"))
        precondition(Wording.asksAboutSelf("How old is my cat?"))
        precondition(Wording.asksAboutSelf("What colour is my suitcase?"))
        let opening = DialogueContext.partnerFacts([.init(role: "assistant", text: "What is your name?"),
                                                   .init(role: "user", text: "Luca.")], question: "Do you remember my name?")
        precondition(opening.contains("What is your name?") && opening.contains("They said: Luca."))
        var long = [Message]()
        for i in 1...35 {
            let text = i == 11 ? "Actually, the suitcase is purple." : String(repeating: "雑談 \(i) ", count: 32)
            long.append(.init(role: "assistant", text: "Topic \(i)?"))
            long.append(.init(role: "user", text: text))
        }
        long.append(.init(role: "assistant", text: "Any questions?"))
        long.append(.init(role: "user", text: "What colour is my suitcase?"))
        let full = DialogueContext.history(long, tutor: .qwen)
        let small = DialogueContext.history(long, tutor: .apple)
        precondition(full.count > small.count && full.count < long.count - 1)
        for kept in [full, small] {
            precondition(kept.first == long.first && kept.last == long[long.count - 2])
            precondition(kept.contains(long[20]) && kept.contains(long[21]))
            precondition(zip(kept, kept.dropFirst()).allSatisfy { $0.role != $1.role })
            precondition(kept.allSatisfy { !$0.text.contains("�") })
        }
        print("OK · manual/automatic tutor choice, retry memory, speaker roles and older relevant details")
    }

    static func longContext(_ catalog: Catalog) throws {
        var d = Dialog(lesson: catalog.lesson(100))
        for n in 1...29 {
            d.lines.append(Line(user: false, text: "Question \(n)?"))
            d.addUser("Student \(n) " + String(repeating: "日本語", count: 70), interface: "it")
        }
        let r = d.request(language: .japanese, level: .a1, translateTo: nil)
        let pages = ReviewPage.split(r.messages)
        let pairs = pages.flatMap(\.exchanges)
        precondition(pages.count > 1 && pairs.map(\.number) == Array(1...29))
        precondition(pairs.enumerated().allSatisfy { $1.partner == "Question \($0+1)?" && $1.learner.hasSuffix("日本語") })
        let prompt = ConversationCoach(r, catalog: catalog).prompt()
        precondition(prompt.history.first?.text == "Question 1?" && prompt.history.last?.text == "Question 29?")
        precondition(prompt.input == d.lastUser?.text && prompt.history.count < r.messages.count - 1)
        var free = Dialog.free()
        for i in 1...60 {
            free.addUser("Talk \(i)", interface: "it")
            let input = free.request(language: .russian, level: .c1, translateTo: nil)
            precondition(!input.shouldReview && free.append(Reply(text: "Next \(i)", review: pass), to: input))
        }
        precondition(!free.finished && free.lines.count == 80 && free.turns == 40)
    }
}
