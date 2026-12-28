import Foundation
#if !canImport(Combine)
protocol ObservableObject {}
@propertyWrapper struct Published<Value> { var wrappedValue: Value }
extension URL {
    static var applicationSupportDirectory: URL { FileManager.default.temporaryDirectory }
}
#endif

// Compile the production StudyModel and its actual persistence and retry paths.
// Substitute only the two iPhone-only services that are not used by these tests.
@MainActor final class Voice {
    enum Phase { case ready, listening, speaking }
    var phase = Phase.ready
    var recording: Bool { phase == .listening }
    var listeningCode = ""
    var listeningForTranslation = false
    var transcript = ""
    private var recognition: ((Result<String, TutorIssue>) -> Void)?
    var speakingPhraseID: UUID?
    var speakingExplanation = false
    var playbackSpeed: PlaybackSpeed = .normal
    var played: [(String, Language, PlaybackSpeed)] = []
    var parts: [Line.Part] = []
    func cancel() {
        recognition = nil
        listeningForTranslation = false
        speakingPhraseID = nil
        speakingExplanation = false
        phase = .ready
    }
    func stopListening() {
        let callback = recognition
        cancel()
        callback?(.success(transcript))
    }
    func listen(in language: String, forTranslation: Bool, completion: @escaping (Result<String, TutorIssue>) -> Void) {
        cancel()
        listeningForTranslation = forTranslation
        listeningCode = language
        recognition = completion
        phase = .listening
    }
    func speak(_ text: Line, in language: Language, band: Band, speed: PlaybackSpeed,
               phraseID: UUID? = nil, onFailure: @escaping () -> Void) -> Bool {
        cancel()
        playbackSpeed = speed
        parts = text.playbackParts(in: language, speed: speed)
        played.append((text.text, language, speed))
        speakingPhraseID = phraseID
        phase = .speaking
        return true
    }
}
@MainActor final class QwenDownload {
    let package: QwenPackage
    private var simulatedInstall = false
    private(set) var completion: (@MainActor () -> Void)?
    var installed: Bool { simulatedInstall || package.installed }
    init(package: QwenPackage) { self.package = package }
    func pause() { completion = nil }
    func start(whenReady: @escaping @MainActor () -> Void) { completion = whenReady }
    func finish() {
        guard let completion else { preconditionFailure("Download not requested") }
        self.completion = nil
        simulatedInstall = true
        completion()
    }
    func remove() { simulatedInstall = false }
}

private actor FakeProvider {
    var requests: [TutorRequest] = []
    var attempts: [String: Int] = [:]
    func answer(_ request: TutorRequest) async throws -> Reply {
        requests.append(request)
        let key = request.translateOnly ?? request.rephrase?.text ?? request.messages.last?.text ?? "opening"
        attempts[key, default: 0] += 1
        if key == "wait" || key == "stale" {
            try? await Task.sleep(for: .seconds(1))
            return Reply(text: "Too late")
        }
        if key == "fail" || (attempts[key] == 1 && ["retry", "Ready?", "Translate this"].contains(key)) {
            throw ConversationFailure.invalidResponse
        }
        if request.translateOnly != nil { return Reply(text: key, translation: "Traduzione") }
        if request.rephrase != nil { return Reply(text: "Would you like to start?") }
        if key == "translate" { return Reply(text: "Translate this") }
        return Reply(text: request.turns == 0 ? "Welcome!" : "Ready?")
    }
}

@MainActor enum StudyModelTests {
    static func settle(_ model: StudyModel) async throws {
        for _ in 0..<250 {
            if !model.busy { return }
            try await Task.sleep(for: .milliseconds(5))
        }
        preconditionFailure("Request never returned")
    }

    static func run(_ catalog: Catalog) async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("Dilo-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        try await automaticTutor(catalog, directory: root.appendingPathComponent("Automatic"))
        try bilingualPlayback(catalog, directory: root.appendingPathComponent("Playback"))
        phraseScrolling(catalog, directory: root.appendingPathComponent("Scrolling"))
        try await savedPhrases(catalog, directory: root.appendingPathComponent("Phrases"))
        try await StudyInputTests.run(catalog, directory: root.appendingPathComponent("Input"))
        let service = FakeProvider()
        let answer: StudyModel.Respond = { request, _ in try await service.answer(request) }
        let m = StudyModel(catalog: catalog, directory: root, timeout: .milliseconds(250), useSystemTranslation: false, answer: answer)
        m.switchMode()
        let lesson = catalog.lessons[0]
        m.start(lesson)
        try await settle(m)
        m.send("retry")
        try await settle(m)
        precondition(m.issue == .replyInterrupted && m.needsReply && m.canSend)
        let user = m.dialog.lastUser?.id
        m.retry()
        m.retry()
        try await settle(m)
        let attempts = await service.requests
        precondition(attempts.count == 3 && attempts.last?.retryIndex == 1)
        precondition(m.dialog.lastUser?.id == user && m.dialog.turns == 1 && !m.needsReply && m.issue == nil)
        m.askAgain()
        try await settle(m)
        precondition(m.dialog.lastTutor?.text == "Ready?" && m.canSend && m.issue == .replyInterrupted)
        m.retry()
        try await settle(m)
        precondition(m.dialog.lastTutor?.text == "Would you like to start?" && m.dialog.turns == 1)
        m.send("fail")
        try await settle(m)
        m.dismissIssue()
        precondition(m.issue == nil && m.dialog.lastUser?.text == "fail" && m.canSend)
        m.send("a clarification")
        try await settle(m)
        precondition(m.dialog.turns == 2 && !m.needsReply)
        m.dialog.draft = "My draft"
        m.free()
        precondition(m.canResume(lesson) && m.dialog.lines.isEmpty)
        m.start(catalog.lessons[1])
        try await settle(m)
        m.start(lesson)
        precondition(m.dialog.draft == "My draft" && m.dialog.turns == 2)
        m.switchLanguage(.russian)
        precondition(!m.canResume(lesson) && m.dialog.lines.isEmpty)
        m.switchLanguage(.english)
        precondition(m.dialog.draft == "My draft" && m.dialog.turns == 2)
        m.send("stale")
        m.free()
        try await Task.sleep(for: .milliseconds(25))
        precondition(!m.busy && m.dialog.lines.isEmpty)
        m.send("wait")
        try await settle(m)
        precondition(m.canSend && m.needsReply && m.issue == .replyInterrupted)
        m.retry()
        m.stopReply()
        precondition(!m.busy && m.dialog.lastUser?.text == "wait")
        m.send("continue")
        try await settle(m)
        precondition(m.dialog.turns == 1 && m.dialog.lastTutor?.text == "Ready?")
        m.send("translate")
        try await settle(m)
        m.toggleTranslation()
        for _ in 0..<100 where m.issue == nil { try await Task.sleep(for: .milliseconds(5)) }
        precondition(m.issue == .translationFailed && !m.needsReply && m.canSend)
        let count = m.dialog.lines.count
        m.retry()
        for _ in 0..<100 where m.dialog.lastTutor?.translations["it"] == nil {
            try await Task.sleep(for: .milliseconds(5))
        }
        precondition(m.dialog.lines.count == count && m.dialog.lastTutor?.translations["it"] == "Traduzione")
        m.toggleTranslation()
        m.start(lesson, restart: true)
        try await settle(m)
        precondition(m.dialog.turns == 0 && m.dialog.draft.isEmpty)
        m.send("fail")
        try await settle(m)
        m.save()
        m.suspend()
        let restored = StudyModel(catalog: catalog, directory: root, answer: { _, _ in Reply(text: "Recovered") })
        precondition(restored.dialog.lesson?.id == 1 && restored.dialog.lastUser?.text == "fail")
        restored.resume()
        try await settle(restored)
        precondition(restored.dialog.turns == 1 && restored.dialog.lastTutor?.text == "Recovered")
        restored.clearChats()
        precondition(restored.book.phrases.count == 1 && !restored.canResume(lesson) && restored.dialog.lines.isEmpty)
        let system = StudyModel(catalog: catalog, directory: root, answer: answer)
        system.dialog.lines = [
            Line(user: true, text: "Are you hungry?"),
            Line(user: false, text: "No, thanks. I'm full."),
            Line(user: true, text: "May I pay by card?"),
            Line(user: false, text: "Yes, of course.")
        ]
        system.toggleTranslation()
        let batch = system.translationBatch!
        precondition(batch.items.count == 2 && batch.items.first?.context.last?.text == "May I pay by card?")
        precondition(system.receiveTranslation("Sì, certo.", for: batch.items[0], batch: batch))
        precondition(system.receiveTranslation("No, grazie. Sono sazio.", for: batch.items[1], batch: batch))
        system.finishSystemTranslation(batch)
        precondition(system.translationBatch == nil && system.translation(for: system.dialog.lines[1]) == "No, grazie. Sono sazio.")
        system.library.preferences.target = "fr"
        system.refreshTranslations()
        let another = system.translationBatch!
        precondition(another.target == "fr" && !system.receiveTranslation("Troppo tardi.", for: batch.items[0], batch: batch))
        system.toggleTranslation()
        precondition(!system.current(another) && system.translation(for: system.dialog.lines[1]) == nil)
        precondition(TranslationQuality.cleaned("Italian: Il treno 4821.", source: "Train 4821.", target: "it") == "Il treno 4821.")
        precondition(TranslationQuality.cleaned("Il treno 8421.", source: "Train 4821.", target: "it") == nil)
        precondition(TranslationQuality.cleaned("How are you today?", source: "How are you today?", target: "it") == nil)
        precondition(TranslationQuality.cleaned("失礼します。", source: "你好", target: "it") == nil)
        precondition(TranslationQuality.cleaned("Je serai là dans十五分钟.", source: "I'll be there in 15 minutes.", target: "fr") == nil)
        let bridge = StudyModel(catalog: catalog, directory: root, answer: { r, _ in
            precondition(r.target == "en" && r.language == .cantonese && r.translateOnly == "行到路口轉左。")
            return Reply(text: "行到路口轉左。", translation: "Turn left at the junction.")
        })
        bridge.library.preferences.target = "it"
        bridge.switchLanguage(.cantonese)
        bridge.dialog.lines = [Line(user: false, text: "行到路口轉左。")]
        if !bridge.settings.translating { bridge.toggleTranslation() } else { bridge.refreshTranslations() }
        let pair = bridge.translationBatch!
        let english = try await bridge.englishBridge(pair.items[0], batch: pair)
        precondition(english == "Turn left at the junction." && bridge.reviewTranslation == nil)
        precondition(bridge.dialog.lines[0].translations.isEmpty)
        precondition(bridge.receiveTranslation("Gira a sinistra all’incrocio.", for: pair.items[0], batch: pair))
        bridge.finishSystemTranslation(pair)
        precondition(bridge.dialog.lines[0].translations == ["it": "Gira a sinistra all’incrocio."])
        bridge.switchLanguage(.english)
        if bridge.settings.translating { bridge.toggleTranslation() }
        let grade = StudyModel(catalog: catalog, directory: root, answer: { request, _ in
            let mark = LessonReview(evidence: [1:1, 2:2, 3:3], levelMet: true, independent: true, feedback: "")
            if request.turns >= 10 { throw ConversationFailure.invalidResponse }
            return Reply(text: "Question \(request.turns)?", review: mark)
        })
        for attempt in 1...2 {
            grade.start(lesson)
            try await settle(grade)
            for i in 1...(attempt == 1 ? 6 : 10) {
                grade.send(attempt == 1 ? "My answer \(i)" : "Same")
                try await settle(grade)
                if i < 6 { precondition(!grade.dialog.finished) }
            }
            precondition(grade.dialog.outcome == (attempt == 1 ? .passed : .ungraded))
            precondition(grade.book.passed == [1] && !grade.canResume(lesson))
        }
        print("OK · StudyModel retry, cancellation, timeout, stale responses, resume, restart and progress")
    }

    private static func bilingualPlayback(_ catalog: Catalog, directory: URL) throws {
        let old = #"{"language":"en","voice":true,"translating":false,"interface":"it","target":"it","slowerSpeech":true}"#
        let settings = try JSONDecoder().decode(Preferences.self, from: Data(old.utf8))
        precondition(settings.playbackSpeed(for: .tap) == .slow && settings.playbackSpeed(for: .hold) == .normal)
        let m = StudyModel(catalog: catalog, directory: directory)
        let help = Line(user: false, text: "Usala quando hai fame.", helpLanguage: "it",
                        example: "I’m hungry.", microphonePress: .hold)
        m.dialog.lines = [help]
        m.replay()
        precondition(m.voice.parts.map(\.code) == ["en", "it"])
        m.toggleSlowPlayback()
        precondition(m.voice.played.count == 1 && m.voice.playbackSpeed == .slow)
        precondition(m.settings.playbackSpeed(for: .tap) == .normal)
        m.voice.cancel()
        m.replay()
        precondition(m.voice.parts.map(\.text) == ["I’m hungry."] && m.voice.playbackSpeed == .slow)
        m.toggleSlowPlayback()
        precondition(m.voice.played.count == 2 && m.replaySpeed == .normal)
        m.voice.speakingExplanation = true
        m.toggleSlowPlayback() // Interrupt the explanation and go back to the example.
        precondition(m.voice.played.count == 3 && m.voice.parts.map(\.code) == ["en"])
        precondition(!m.voice.speakingExplanation && m.voice.playbackSpeed == .slow)
        m.suspend()
        let restored = StudyModel(catalog: catalog, directory: directory)
        precondition(restored.replaySpeed == .slow && restored.dialog.lastTutor?.microphonePress == .hold)
        precondition(restored.settings.playbackSpeed(for: .tap) == .normal)
        restored.toggleSlowPlayback()
        restored.replay()
        precondition(restored.voice.parts.map(\.text) == ["I’m hungry.", "Usala quando hai fame."])
        restored.voice.cancel()
        restored.dialog.lines.append(Line(user: false, text: "What would you like to eat?"))
        restored.toggleSlowPlayback()
        precondition(restored.replaySpeed == .slow && restored.settings.playbackSpeed(for: .hold) == .normal)
        restored.dialog.addUser("Ho fame.", interface: "it", translateFrom: "it", press: .hold)
        restored.save()
        restored.panel = .library
        restored.displayPhrases(true)
        restored.playPhrase(restored.book.phrases[0])
        precondition(restored.voice.parts.map(\.code) == ["it"] && restored.voice.playbackSpeed == .normal)
        print("OK · separate tap/hold playback, live speed, explanation, saved original and relaunch")
    }

    private static func phraseScrolling(_ catalog: Catalog, directory: URL) {
        for open in [false, true] {
            for y in [-300, -40, 40, 300] {
                for x in [-35, 0, 35] {
                    precondition(!PhraseSwipeAction.canBegin(CGPoint(x: x, y: y), open: open))
                }
            }
        }
        func end(_ delta: CGPoint?, open: Bool = false) -> PhraseSwipeAction {
            PhraseSwipeAction.end(delta, open: open, width: 350, revealWidth: 106)
        }
        precondition(end(nil) == .unchanged && end(CGPoint(x: -12, y: 0)) == .unchanged)
        precondition(end(CGPoint(x: -70, y: 4)) == .reveal && end(CGPoint(x: -310, y: 12)) == .delete)
        precondition(end(CGPoint(x: -310, y: 300)) == .unchanged)
        precondition(end(CGPoint(x: 65, y: 1)) == .unchanged && end(CGPoint(x: 65, y: 1), open: true) == .close)

        let m = StudyModel(catalog: catalog, directory: directory)
        let rows = (0..<1000).map { Phrase(id: UUID(), text: "Sentence \($0).", created: Date()) }
        m.library[.english].phrases = rows
        m.toggleTranslation()
        m.displayPhrases(true)
        m.phraseVisibility(rows[0], visible: true)
        let batch = m.translationBatch!
        m.setPhrasesScrolling(true)
        precondition(!m.missing(batch.items[0], in: batch))
        precondition(m.receiveTranslation("Frase zero.", for: batch.items[0], batch: batch))
        m.finishSystemTranslation(batch)
        precondition(m.translation(for: rows[0]) == nil && m.phraseFailures.isEmpty)
        for i in 1..<rows.count {
            m.phraseVisibility(rows[i-1], visible: false)
            m.phraseVisibility(rows[i], visible: true)
            precondition(m.translationBatch == nil)
        }
        m.setPhrasesScrolling(false)
        precondition(m.translation(for: rows[0]) == "Frase zero.")
        let final = m.translationBatch!
        precondition(final.items.compactMap(\.lineID) == [rows.last!.id])
        m.setPhrasesScrolling(true)
        m.finishSystemTranslation(final)
        precondition(m.phraseFailures.isEmpty && m.translationBatch == nil)
        m.displayPhrases(false)
        m.displayPhrases(true)
        precondition(m.translationBatch?.items.first?.lineID == rows.last!.id)
        print("OK · vertical and diagonal pans, swipe actions, deferred translations across 1000 saved phrases")
    }

    private static func savedPhrases(_ catalog: Catalog, directory: URL) async throws {
        let m = StudyModel(catalog: catalog, directory: directory)
        precondition(m.settings.playbackSpeed(for: .tap) == .normal)
        precondition(PlaybackSpeed.slow.rawValue == 0.7 && PlaybackSpeed.normal.rawValue == 1)
        precondition(Band.allCases.map(\.synthesisRate) == [0.42, 0.44, 0.46, 0.48, 0.50])
        m.dialog.lines = [Line(user: false, text: "A longer sentence to listen to.")]
        m.replay()
        m.toggleSlowPlayback()
        precondition(m.voice.phase == .speaking && m.voice.playbackSpeed == .slow)
        precondition(m.voice.played.map { $0.2 } == [.normal], "Changing speed must not replay the sentence")
        let restored = StudyModel(catalog: catalog, directory: directory)
        precondition(restored.settings.playbackSpeed(for: .tap) == .slow)
        restored.dialog.lines = m.dialog.lines
        restored.replay()
        precondition(restored.voice.played.last?.2 == .slow)
        m.toggleSlowPlayback()
        precondition(m.voice.playbackSpeed == .normal && m.voice.played.count == 1 && m.voice.phase == .speaking)
        m.replay() // stop
        m.toggleSlowPlayback()
        precondition(m.voice.phase == .ready && m.voice.played.count == 1)
        m.replay()
        precondition(m.voice.played.map { $0.2 } == [.normal, .slow])
        m.switchMode()
        m.dialog.addUser("Hey! I live in Florence.", interface: "it")
        m.save()
        m.dialog.lines.append(Line(user: false, text: "Which country is that in?"))
        m.dialog.addUser("It is in Italy.", interface: "it")
        m.save()
        let first = m.book.phrases[0], second = m.book.phrases[1]
        precondition(second.text == "I live in Florence.")
        m.toggleTranslation()
        m.panel = .library
        m.phraseVisibility(first, visible: true)
        m.displayPhrases(true)
        let batch = m.translationBatch!
        precondition(batch.savedPhrases && batch.items.count == 1 && batch.target == "it")
        m.phraseVisibility(second, visible: true)
        m.playPhrase(first)
        precondition(m.voice.played.last?.0 == first.text && m.voice.speakingPhraseID == first.id)
        precondition(m.voice.played.last?.2 == .slow)
        m.playPhrase(second)
        precondition(m.voice.played.last?.0 == second.text && m.voice.speakingPhraseID == second.id)
        m.playPhrase(second)
        precondition(m.voice.phase == .ready && !m.settings.voice)
        precondition(m.receiveTranslation("È in Italia.", for: batch.items[0], batch: batch))
        m.finishSystemTranslation(batch)
        let next = m.translationBatch!
        precondition(next.items.first?.lineID == second.id && m.translation(for: first) == "È in Italia.")
        precondition(m.dialog.lines.allSatisfy { $0.translations.isEmpty })
        m.library.preferences.target = "fr"
        m.refreshTranslations()
        precondition(m.translation(for: first) == nil)
        precondition(!m.receiveTranslation("Vivo a Firenze.", for: next.items[0], batch: next))
        let french = m.translationBatch!
        m.playPhrase(first)
        m.deletePhrase(first)
        precondition(m.voice.phase == .ready && m.book.phrases == [second])
        precondition(!m.receiveTranslation("C'est en Italie.", for: french.items[0], batch: french))
        precondition(m.receiveTranslation("J'habite à Florence.", for: french.items[1], batch: french))
        m.finishSystemTranslation(french)
        precondition(m.translation(for: second) == "J'habite à Florence." && m.translationBatch == nil)
        m.playPhrase(second)
        m.displayPhrases(false)
        precondition(m.voice.phase == .ready && m.translationBatch == nil)
        m.displayPhrases(true)
        m.toggleTranslation()
        precondition(m.translation(for: second) == nil)
        m.clearCache()
        precondition(m.phraseTranslations.isEmpty && m.book.phrases == [second])

        let fallback = StudyModel(catalog: catalog, directory: directory, useSystemTranslation: false, answer: { r, _ in
            guard let source = r.translateOnly else { throw ConversationFailure.invalidResponse }
            return Reply(text: source, translation: "J'habite à Florence.")
        })
        fallback.phraseVisibility(second, visible: true)
        fallback.displayPhrases(true)
        fallback.toggleTranslation()
        for _ in 0..<80 where fallback.translationBatch != nil { try await Task.sleep(for: .milliseconds(5)) }
        precondition(fallback.translation(for: second) == "J'habite à Florence." && fallback.reviewTranslation == nil)
        print("OK · saved playback, slow mode, cached and fallback phrase translations, stale responses and deletion")
    }

    private static func automaticTutor(_ catalog: Catalog, directory: URL) async throws {
        let initial = StudyModel(catalog: catalog, directory: directory)
        initial.selectTutor(.qwen)
        precondition(initial.settings.tutor == .apple)
        initial.selectTutor(.automatic)
        precondition(initial.settings.tutor == .automatic && initial.tutorLabel == "Automatico")
        precondition(!initial.qwen.installed && initial.qwen.completion == nil)

        let restored = StudyModel(catalog: catalog, directory: directory)
        precondition(restored.settings.tutor == .automatic && restored.tutorLabel == "Automatico")
        let revision = restored.tutorRevision
        restored.installQwen(selecting: .automatic)
        restored.qwen.finish()
        precondition(restored.tutorRevision > revision && restored.settings.tutor == .automatic)
        precondition(restored.isConfigured && restored.tutorLabel == "Automatico")
        restored.selectTutor(.qwen)
        precondition(restored.tutorLabel == "Qwen 3")
        restored.removeQwen()
        precondition(restored.settings.tutor == .apple && !restored.qwen.installed)

        restored.installQwen(selecting: .qwen)
        restored.selectTutor(.automatic)
        restored.qwen.finish()
        precondition(restored.settings.tutor == .automatic)
        restored.removeQwen()
        restored.installQwen(selecting: .qwen)
        restored.qwen.finish()
        precondition(restored.settings.tutor == .qwen)
        print("OK · Automatic visible choice, persistence without Qwen, optional installation and manual selection")
    }
}
