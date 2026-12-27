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
        precondition(Band.allCases.map(\.minimum) == [6, 8, 12, 16, 20])
        precondition(Band.allCases.map(\.maximum) == [10, 14, 18, 24, 30])
        precondition(Set(catalog.lessons.map(\.scene)).count == 100)
        try await guidance(catalog)
        try await recordedIntroduction(catalog)
        try await recovery(catalog)
        try await expressions(catalog)
        try await rememberedDetails(catalog)
        try await review(catalog)
        try longContext(catalog)
        print("OK · real conversation state, retries, rephrasing, malformed output, evidence and context")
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
