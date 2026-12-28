import Foundation

@MainActor
enum StudyInputTests {
    static func run(_ catalog: Catalog, directory: URL) async throws {
        try classification(catalog)
        for kind in [TutorKind.apple, .qwen] {
            try await dictation(catalog, kind: kind, directory: directory.appendingPathComponent(kind.rawValue))
            try await question(catalog, kind: kind)
        }
        try await recovery(catalog, directory: directory.appendingPathComponent("Recovery"))
        print("OK · explicit dictation, foreign text, punctuation, isolated help, retries and progress")
    }

    private static func classification(_ catalog: Catalog) throws {
        func source(_ text: String, _ language: Language = .english, explicit: Bool = false) -> String? {
            StudyInput.translationSource(for: text, studying: language, interface: "it", explicit: explicit)
        }
        for locale in catalog.locales {
            precondition(locale.words["dictateTranslation"]?.isEmpty == false)
        }
        let samples: [(Language, String)] = [
            (.english, "I live in Florence."), (.russian, "Я живу в Москве."),
            (.mandarin, "请问，你住在哪里？"), (.cantonese, "你住喺邊度呀？"), (.japanese, "東京に住んでいます。")
        ]
        for lang in Language.allCases {
            for (spoken, phrase) in samples {
                precondition((source(phrase, lang) == nil) == (lang == spoken), "\(lang) · \(phrase)")
            }
            for phrase in ["Ho fame", "Quanto costa", "Mi chiamo Paolo", "Vorrei un caffè, per favore.",
                           "Vorrei prenotare un tavolo per due.", "Dov’è la stazione?", "Grazie", "Sì"] {
                precondition(source(phrase, lang) == "it", phrase)
            }
            precondition(source("12:30", lang) == nil && source("12:30", lang, explicit: true) != nil)
        }
        for phrase in ["My name is Luca.", "I am from Italy.", "I like pizza", "Yes", "No", "OK"] {
            precondition(source(phrase) == nil && source(phrase, explicit: true) != nil, phrase)
        }
        precondition(source("I live in Rome. Vorrei un caffè.") != nil)
        precondition(source("Je voudrais un café.") == "fr")
        precondition(source("Quisiera una mesa para dos.") == "es")
        precondition(source("Ich wohne in Berlin.") == "de")
        for text in ["你呢？", "你幾耐做一次呀？", "點解你會揀呢份禮物呀？"] {
            precondition(source(text, .cantonese) == nil, text)
        }
        for text in ["你多久做一次？", "要剪短多少？", "您好，您想找哪位？"] {
            precondition(source(text, .mandarin) == nil && source(text, .cantonese) == "zh-Hans", text)
        }
        precondition(Wording.expression(in: "Vorrei comprare «Il nome della rosa»") == "Vorrei comprare «Il nome della rosa»")
        precondition(Wording.expression(in: "Come si dice, in inglese?").isEmpty)
    }

    private static func dictation(_ catalog: Catalog, kind: TutorKind, directory: URL) async throws {
        let model = StudyModel(catalog: catalog, directory: directory, answer: { request, _ in
            guard request.explainIn != nil else { return Reply(text: "Where do you live?", objective: 2) }
            precondition(request.lesson == nil && request.previous == nil && request.target == nil)
            precondition(request.turns == 0 && request.originalTurns.isEmpty && !request.shouldReview)
            precondition(request.messages.count == 1 && request.explainIn == "it")
            let coach = ConversationCoach(request, catalog: catalog, tutor: kind)
            if coach.help?.source == "Yes" {
                return Reply(text: "Caso di prova.", example: "Yes.")
            }
            return try await coach.respond { _ in preconditionFailure("Unexpected dialogue or grading") }
        })
        model.start(catalog.lessons[1])
        try await StudyModelTests.settle(model)
        let hint = model.dialog.suggestion(in: model.words)
        let phrase = "Vorrei prenotare un tavolo per due."
        for utterance in [phrase, "Come si dice, " + phrase, "Dimmi come si dice? " + phrase] {
            model.microphone(forTranslation: true)
            precondition(model.voice.listeningCode == "it" && model.voice.listeningForTranslation)
            model.voice.transcript = utterance
            model.microphone() // A short tap to end must not reset the original intent.
            try await StudyModelTests.settle(model)
            let parts = model.dialog.lastTutor!.parts(in: .english)
            precondition(model.dialog.lastTutor?.microphonePress == .hold)
            precondition(parts.map(\.code) == ["en","it"] && parts[0].text == "I’d like to book a table for two.")
            precondition(model.dialog.turns == 0 && model.dialog.activeObjective == 2)
            precondition(model.dialog.suggestion(in: model.words) == hint && model.dialog.canRephrase)
            precondition(!model.settings.translating && !model.dialog.finished && model.issue == nil)
        }
        model.microphone(forTranslation: true)
        model.voice.transcript = "Yes" // indistinguishable by language alone
        model.voice.stopListening()
        try await StudyModelTests.settle(model)
        precondition(model.dialog.turns == 0 && model.dialog.lastTutor?.example == "Yes.")
        model.microphone()
        precondition(model.voice.listeningCode == "en" && !model.voice.listeningForTranslation)
        model.voice.transcript = "Ho fame."
        model.voice.stopListening()
        try await StudyModelTests.settle(model)
        precondition(model.dialog.lastTutor?.example == "I’m hungry." && model.dialog.turns == 0)
        precondition(model.dialog.lastTutor?.playbackPress == .tap)
        model.switchMode()
        model.send("Quanto costa")
        try await StudyModelTests.settle(model)
        precondition(model.dialog.lastTutor?.example == "How much is this?" && model.dialog.turns == 0)
        precondition(model.dialog.lastTutor?.playbackPress == .hold)
        model.send("Come si dice, ho fame?")
        try await StudyModelTests.settle(model)
        precondition(model.dialog.lastTutor?.example == "I’m hungry." && model.dialog.turns == 0)
        let count = model.dialog.lines.count
        model.send("Come si dice?")
        precondition(model.dialog.lines.count == count && !model.busy)
        model.send("I live in Florence.")
        try await StudyModelTests.settle(model)
        let normal = model.dialog.request(language: .english, level: .a1, translateTo: nil)
        precondition(normal.turns == 1 && normal.messages.map(\.text) == ["Where do you live?", "I live in Florence.", "Where do you live?"])
    }

    private static func question(_ catalog: Catalog, kind: TutorKind) async throws {
        var dialog = Dialog.free()
        dialog.addUser("Come si dice, dov’è il bagno", interface: "it", translateFrom: "it")
        let request = dialog.request(language: .english, level: .a1, translateTo: "fr")
        let coach = ConversationCoach(request, catalog: catalog, tutor: kind)
        precondition(coach.help?.source == "dov’è il bagno")
        let reply = try await coach.respond { prompt in
            precondition(prompt.history.isEmpty)
            if prompt.kind == .help { return #"{"example":"It is upstairs.","explanation":"È al piano di sopra."}"# }
            precondition(prompt.kind == .translation && prompt.input == "dov’è il bagno")
            return prompt.temperature < 0.2 ? "It is upstairs." : "Where is the bathroom?"
        }
        precondition(reply.example == "Where is the bathroom?" && dialog.append(reply, to: request))
        precondition(dialog.turns == 0 && !dialog.needsReply)
    }

    private static func recovery(_ catalog: Catalog, directory: URL) async throws {
        let lesson = catalog.lessons[0]
        let first = StudyModel(catalog: catalog, directory: directory, answer: { request, _ in
            precondition(request.explainIn == "it" && request.translateFrom == "fr")
            if request.retryIndex == 0 { throw TutorIssue.translationFailed }
            // A tutor that answers instead of translating must not advance the lesson.
            return Reply(text: "Which coffee would you like?", objective: 3)
        })
        first.dialog = Dialog(lesson: lesson)
        first.dialog.lines.append(Line(user: false, text: "Your name?", objective: 1))
        for n in 1..<lesson.band.minimum {
            first.dialog.addUser("My answer \(n)", interface: "it")
            first.dialog.lines.append(Line(user: false, text: "Next question \(n)?", objective: 2))
        }
        first.send("Je voudrais un café.", press: .tap)
        try await StudyModelTests.settle(first)
        precondition(first.issue == .translationFailed && first.dialog.turns == lesson.band.minimum - 1)
        first.retry()
        try await StudyModelTests.settle(first)
        precondition(first.issue == .replyInterrupted && first.needsReply)
        precondition(first.dialog.turns == lesson.band.minimum - 1 && first.dialog.activeObjective == 2)
        precondition(first.dialog.review == nil && first.dialog.lines.last?.user == true)
        let restored = StudyModel(catalog: catalog, directory: directory, answer: { request, _ in
            precondition(request.retryIndex == 1 && request.explainIn == "it" && request.translateFrom == "fr")
            precondition(request.lesson == nil && !request.shouldReview && request.messages.count == 1)
            let wrong = LessonReview(evidence: [1:1,2:2,3:3], levelMet: true, independent: true, feedback: "")
            return Reply(text: "È una richiesta cortese.", example: "I’d like a coffee.", review: wrong, objective: 3)
        })
        restored.resume()
        try await StudyModelTests.settle(restored)
        precondition(restored.dialog.turns == lesson.band.minimum - 1 && restored.dialog.activeObjective == 2)
        precondition(restored.dialog.review == nil && restored.dialog.outcome == nil && restored.book.passed.isEmpty)
        precondition(restored.dialog.lastTutor?.example == "I’d like a coffee." && !restored.needsReply)
        precondition(restored.dialog.lastTutor?.microphonePress == .tap)
        let next = restored.dialog.request(language: .english, level: .a1, translateTo: nil)
        precondition(next.messages.count == 2 * lesson.band.minimum - 1 && !next.shouldReview)
        restored.dialog.addUser("I am from Rome.", interface: "it")
        let review = restored.dialog.request(language: .english, level: .a1, translateTo: nil)
        precondition(review.shouldReview && review.turns == lesson.band.minimum)
        precondition(review.messages.allSatisfy { !$0.text.contains("café") && !$0.text.contains("coffee") })
    }
}
