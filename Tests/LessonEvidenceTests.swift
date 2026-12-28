import Foundation

enum LessonEvidenceTests {
    private static func transcript(_ lesson: Lesson, _ language: Language = .english,
                                   _ exchanges: [(Int?, String, String)]) -> TutorRequest {
        var d = Dialog(lesson: lesson)
        for (skill, prompt, answer) in exchanges {
            d.lines.append(Line(user: false, text: prompt, objective: skill))
            precondition(d.addUser(answer, interface: "it"))
        }
        return d.request(language: language, level: lesson.band, translateTo: nil)
    }

    private static func grade(_ a: String, _ b: String, _ c: String) -> ReviewPage.Assessment {
        ReviewPage.Assessment(a: a, b: b, c: c, levelMet: true, independent: true, feedback: nil)
    }

    static func run(_ catalog: Catalog) async throws {
        try citations(catalog)
        try await multilingual(catalog)
        try await continuity(catalog)
        try await judgement(catalog)
        try await negotiatedPrice(catalog)
        print("OK · evidence, missed skills, reciprocal questions, role and progress across checks in five languages")
    }

    static func citations(_ c: Catalog) throws {
        let r = transcript(c.lessons[22], .english, [
            (1, "How would you like your hair cut?", "I'd like a short bob with a straight fringe."),
            (nil, "Do you have a photo?", "Yes, here's a picture of the style I like."),
            (nil, "What do you like about that style?", "The ends turn in a little, so it looks tidy."),
            (2, "How much should I take off?", "Please take two centimetres off the ends."),
            (nil, "How do you wear it?", "I wear it straight down."),
            (nil, "How do you dry it?", "I let it dry naturally."),
            (3, "It will cost twenty pounds. Does that work?", "Twenty pounds is fine with me."),
            (nil, "When should we meet?", "In about six weeks.")
        ])
        let page = ReviewPage.split(r.messages)[0]
        let quoted = grade("Student 1 specifies a 'short bob with a straight fringe', explaining the style.",
                           "Student 4 says ‘Please take two centimetres off the ends’ to clarify length.",
                           "Student 7 agrees by saying «Twenty pounds is fine with me».")
        precondition(page.verify(quoted, request: r) == [1: 1, 2: 4, 3: 7])
        let mixed = grade("Student 1: 'I'd like a short bob with a straight fringe.'",
                          "The ends turn in a little", "Twenty pounds is fine with me.")
        precondition(page.verify(mixed, request: r) == [1: 1, 2: 4, 3: 7])
        let falseQuotes = grade("Student 2 says 'a short bob' about the style.",
                                "Student 4: 'two centimetres' and 'six weeks'",
                                "Partner: 'Twenty pounds is fine with me.'")
        precondition(page.verify(falseQuotes, request: r).isEmpty)
        let fake = grade("Student 1: 'long bob'", "Student 4: 'centimet'", "Student 7: 'fifty pounds'")
        precondition(page.verify(fake, request: r).isEmpty)
        let wrongPage = ReviewPage(exchanges: Array(page.exchanges.prefix(3)))
        precondition(wrongPage.verify(quoted, request: r) == [1: 1])
        let timing = ReviewPage.Exchange(number: 2, partner: "When did this start?",
                                         learner: "It started after lunch yesterday.", objective: 2)
        precondition(SkillEvidence.contextualFit(.time, pair: timing, skill: 2,
                                                pairs: [timing], language: .english) == .clear)
        for (id, irrelevant) in [(43, "Yes, since I don't know when the interview will end."),
                                  (67, "The technician can identify this fault but can't rule out other problems."),
                                  (100, "It could if each handover relied on memory, which is why a short written note would be worthwhile.")] {
            let q = transcript(c.lessons[id - 1], .english, [(nil, "Could you explain?", irrelevant),
                (3, "What have we decided?", "I saw my neighbour on the way to the cinema.")])
            let bad = grade("", "", irrelevant)
            precondition(ReviewPage.split(q.messages)[0].verify(bad, request: q).isEmpty)
        }
    }

    static func multilingual(_ c: Catalog) async throws {
        let cases: [(Language, String, String, String, String, String)] = [
            (.english, "Student", "A small coffee, please.", "A cheese sandwich.", "How much do I owe you?", "My friend went to the cinema."),
            (.russian, "Ученик", "Маленький кофе, пожалуйста.", "Ещё бутерброд с сыром.", "Сколько стоит весь заказ?", "Моя сестра вчера ходила в кино."),
            (.mandarin, "学生", "请给我一小杯咖啡。", "我还要一个奶酪三明治。", "一共多少钱？", "我姐姐昨天去看电影了。"),
            (.cantonese, "學生", "唔該，我想要杯細杯咖啡。", "我仲想要個芝士三文治。", "一共幾多錢呀？", "我家姐尋日去咗睇戲。"),
            (.japanese, "生徒", "コーヒーをＳサイズでお願いします。", "チーズサンドイッチもください。", "全部でいくらですか？", "昨日、姉は映画を見に行きました。")
        ]
        for (lang, label, drink, food, price, other) in cases {
            let q = c.vocabulary(lang.id).invitations!
            for correct in [true, false] {
                let last = correct ? price : other
                let r = transcript(c.lessons[6], lang, [
                    (1, q[6][0], drink), (nil, "Milk?", "1"), (2, q[6][1], food),
                    (nil, "Sugar?", "2"), (nil, "Takeaway?", "3"), (3, q[6][2], last)
                ])
                let mark = grade("\(label) 1: \(drink)", "\(label)3：\(food)", "\(label) 6: 「\(last)」")
                let text = String(decoding: try JSONEncoder().encode(mark), as: UTF8.self)
                for provider in [TutorKind.apple, .qwen] {
                    let coach = ConversationCoach(r, catalog: c, tutor: provider)
                    let result = try await coach.assess { _ in text }
                    precondition(result?.evidence == (correct ? [1: 1, 2: 3, 3: 6] : [1: 1, 2: 3]), "\(lang) \(String(describing: result))")
                    precondition(r.result(for: result) == (correct ? .passed : nil))
                    if !correct {
                        let reply = try await coach.respond { p in p.kind == .review ? text : q[6][0] }
                        precondition(reply.objective == 3 && reply.text != q[6][2])
                    }
                }
            }
            let taste = q[8]
            let ask = transcript(c.lessons[8], lang, [(1, taste[0], drink), (3, taste[2], taste[0]),
                                                       (3, taste[2], taste[0]), (1, taste[0], taste[0])])
            precondition(ask.originalTurns == [1, 2], "\(lang) \(ask.originalTurns)")
            let echo = transcript(c.lessons[8], lang, [(3, taste[2], taste[2])])
            precondition(echo.originalTurns.isEmpty)
        }
    }

    static func continuity(_ c: Catalog) async throws {
        let lead = "I'll do that. But I need you to promise me something."
        let expanded = "I need you to promise me that you'll be honest with me. Can you do that?"
        precondition(TurnContext.completedLead(lead, with: expanded, before: "Can you do that?") ==
                     "I'll do that. I need you to promise me that you'll be honest with me.")
        precondition(TurnContext.completedLead(lead, with: "Let's move on. Any news?", before: "Any news?") == lead)
        let trains = c.lessons[12], q = c.vocabulary("en").invitations![12]
        let ticket = transcript(trains, .english, [
            (1, q[0], "Bristol, please."), (2, q[1], "Two tickets."), (3, q[2], "I'll take the eleven o'clock train.")
        ])
        for kind in [TutorKind.qwen, .apple] {
            let coach = ConversationCoach(ticket, catalog: c, tutor: kind)
            let reply = try await coach.respond { _ in "What time do you depart?" }
            precondition(reply.objective == nil && reply.text.contains("window seat"), reply.text)
        }
        let r = transcript(c.lessons[54], .english, [(3, "What's the plan?", "Send me the code and I'll drop it off at six.")])
        precondition(TurnContext(r).takesLearnersRole("Okay. Send me the code and I'll drop it off at six. Anything else?"))
        precondition(!TurnContext(r).takesLearnersRole("I'll send the code now. Can I leave it at your door?"))
        let swapped = transcript(c.lessons[54], .english, [(3, "What should we do?", "You can send me the collection code.")])
        precondition(TurnContext(swapped).takesLearnersRole("You mentioned you can send the collection code. Is that right?"))
        precondition(!TurnContext(swapped).takesLearnersRole("I'll send you the collection code. Will that work?"))
        let errand = transcript(c.lessons[54], .english, [
            (1, "Could you help?", "I could collect your parcel."),
            (2, "Could you stay?", "I can't stay. I have to collect my son."),
            (3, "What shall we each do?", "You can send me the code and I'll deliver it at six.")
        ])
        let echoed = try await ConversationCoach(errand, catalog: c, tutor: .qwen).respond { _ in
            "You can send me the code and I'll deliver it at six. What's the latest on the son?"
        }
        precondition(!echoed.text.contains("son") && echoed.text.hasSuffix("?"))

        var d = Dialog(lesson: trains)
        for n in 1...10 {
            if d.lines.last?.user != false {
                d.lines.append(Line(user: false, text: "Part \(n)?", objective: n <= 3 ? n : nil))
            }
            d.addUser("Answer \(n)", interface: "it")
            guard n == 6 || n == 8 || n == 10 else { continue }
            let request = d.request(language: .english, level: .a1, translateTo: nil)
            let proof = n == 6 ? [1: 1, 2: 2] : [2: 8]
            let result = LessonReview(evidence: proof, levelMet: true, independent: true, feedback: "Earlier")
            let next = Reply(text: n == 10 ? "" : "What else?", review: n == 10 ? nil : result)
            precondition(d.append(next, to: request))
            d = try JSONDecoder().decode(Dialog.self, from: JSONEncoder().encode(d))
            precondition(d.review?.evidence == [1: 1, 2: 2])
        }
        precondition(d.outcome == .ungraded && d.review?.feedback == "")
    }

    static func negotiatedPrice(_ c: Catalog) async throws {
        for lang in Language.allCases {
            let invites = c.vocabulary(lang.id).invitations![22]
            let bare = Wording.questionOnly(invites[2])!
            precondition(bare != invites[2])
            let pairs: [(Int?, String, String)] = [
                (1, invites[0], "A short bob."), (nil, "Photo?", "Yes, here."),
                (nil, "Fringe?", "Straight across."), (2, invites[1], "Two centimetres."),
                (nil, "Dry?", "Naturally."), (nil, "Layers?", "No, thanks.")
            ]
            let r = transcript(c.lessons[22], lang, pairs)
            let reply = try await ConversationCoach(r, catalog: c, tutor: .qwen).respond { _ in bare }
            precondition(reply.text == invites[2] && reply.objective == 3, reply.text)
            var quoted = r
            quoted.messages[10] = Message(role: "assistant", text: "That will be £35. Layers?")
            let existing = try await ConversationCoach(quoted, catalog: c, tutor: .qwen).respond { _ in bare }
            precondition(existing.text == bare && existing.objective == 3)
        }
    }

    static func judgement(_ c: Catalog) async throws {
        let weather = c.lessons[13]
        let q = c.vocabulary("en").invitations![13]
        let r = transcript(weather, .english, [
            (1, q[0], "It is cold."), (nil, "Windy?", "Yes, it is."),
            (2, q[1], "I'll put on my boots."), (nil, "And a coat?", "Of course."),
            (3, q[2], "My sister went to the cinema."), (nil, "Pardon?", "On Friday.")
        ])
        let coach = ConversationCoach(r, catalog: c, tutor: .qwen)
        let text = #"{"a":"It is cold","b":"my boots","c":"My sister went to the cinema","levelMet":true,"independent":true,"feedback":"Excellent!"}"#
        let result = try await coach.assess { p in
            p.maxTokens == 5 ? (p.input.contains("cinema") ? "NO." : "YES") : text
        }
        precondition(result?.evidence == [1: 1, 2: 3] && result?.feedback == "" && r.result(for: result) == nil)
        let incomplete = try await coach.assess { p in
            p.maxTokens == 5 ? (p.input.contains("cinema") ? "..." : "YES") : text
        }
        precondition(incomplete?.uncertain == [3] && incomplete?.evidence == [1: 1, 2: 3])
        let plan = LessonPlan(weather, request: r, review: incomplete, qwen: QwenLessonState(r))
        precondition(plan.focus == nil)
        let retry = LessonPlan(weather, request: r, review: result, qwen: QwenLessonState(r))
        precondition(retry.focus == 2)
        var atLimit = r
        atLimit.messages += (7...10).map { Message(role: "user", text: "More detail \($0)") }
        precondition(atLimit.result(for: incomplete) == .ungraded)
        precondition(atLimit.result(for: result) == .practice)
        let lost = try await coach.assess { _ in #"{"a":"","b":"","c":"","levelMet":true,"independent":true}"# }
        precondition(lost?.evidence.isEmpty == true && lost?.uncertain == [1, 2, 3])
        precondition(LessonPlan(weather, request: r, review: lost).focus == nil)
    }
}
