import Foundation
#if canImport(Combine)
import Combine
#else
import FoundationNetworking
#endif

enum Panel: String, Identifiable {
    case library, course, settings, language
    var id: String { rawValue }
}

// One small protected file per open chat. Never archive audio, translations,
// or completed exercises. Keep progress and bookmarks in the separate Library.
private struct OpenChats {
    let root: URL

    func file(_ language: Language, _ lesson: Int?) -> URL {
        root.appendingPathComponent("\(language.id)-\(lesson ?? 0).json")
    }

    private func current(_ language: Language) -> URL {
        root.appendingPathComponent("\(language.id).active")
    }

    func save(_ input: Dialog, for language: Language) throws {
        var folder = root
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        #if os(iOS)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
        #endif
        let url = file(language, input.lesson?.id)
        let options: Data.WritingOptions = [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
        if input.finished || (input.lesson == nil && input.lines.isEmpty && input.draft.isEmpty) {
            if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
        } else {
            var copy = input
            for i in copy.lines.indices { copy.lines[i].translations = [:] }
            try JSONEncoder().encode(copy).write(to: url, options: options)
        }
        let id = input.finished ? 0 : (input.lesson?.id ?? 0)
        try Data(String(id).utf8).write(to: current(language), options: options)
    }

    func load(_ language: Language, lesson: Lesson?) -> Dialog {
        guard let data = try? Data(contentsOf: file(language, lesson?.id)),
              var chat = try? JSONDecoder().decode(Dialog.self, from: data),
              !chat.finished, chat.lesson?.id == lesson?.id, chat.lesson?.band == lesson?.band else {
            return Dialog(lesson: lesson)
        }
        // Keep the transcript and assessments, refresh the bundled lesson cues.
        chat.lesson = lesson
        return chat
    }

    func recent(_ language: Language, catalog: Catalog) -> Dialog {
        let id = (try? String(contentsOf: current(language), encoding: .utf8)).flatMap(Int.init)
        return load(language, lesson: catalog.lesson(id))
    }
}

@MainActor
final class StudyModel: ObservableObject {
    let catalog: Catalog
    let voice = Voice()
    private let file: URL
    private let tutor: Tutor
    @Published var library: Library { didSet { persist() } }
    @Published var dialog: Dialog
    @Published var panel: Panel? { didSet { if panel != nil { voice.cancel() } } }
    var lastLibraryTabWasCourse = true
    @Published var busy = false
    @Published var issue: TutorIssue?
    @Published var feedback: String?
    @Published var foreground = true
    let qwen: QwenDownload
    private var interrupted = false
    private var rephrasing = false
    private var retryIndex = 0
    private var deadline: Task<Void, Never>?
    private let chats: OpenChats
    typealias Respond = @Sendable (TutorRequest, TutorKind) async throws -> Reply
    private let answer: Respond
    private let timeout: Duration
    @Published private(set) var tutorRevision = 0
    private var pending: Task<Void, Never>?
    private var translationTask: Task<Void, Never>?
    @Published private(set) var translationBatch: TranslationBatch?
    @Published private(set) var phraseTranslations: [UUID: String] = [:]
    @Published private(set) var phraseFailures = Set<UUID>()
    @Published private(set) var phraseAudioFailed: UUID?
    private var visiblePhrases: [UUID: Phrase] = [:]
    private var scrollingPhrases = false
    private var deferredPhraseTranslations: [UUID: String] = [:]
    private var showingPhrases = false
    private var phraseTarget: String?
    @Published private(set) var reviewTranslation: String?
    private var reviewTarget: String?
    private var declinedPairs = Set<String>()
    private var suspended = false
    private let useSystemTranslation: Bool
    private var toastTask: Task<Void, Never>?
    private var requestID = UUID()

    var language: Language { library.preferences.language }
    var settings: Preferences { library.preferences }
    var book: Notebook { library[language] }
    var words: Vocabulary { catalog.vocabulary(settings.interface) }
    var destination: Vocabulary { catalog.vocabulary(settings.target) }
    var currentBand: Band { dialog.lesson?.band ?? book.level }
    var lastSaved: Bool {
        guard let id = dialog.lastUser?.id else { return false }
        return book.phrases.contains { $0.id == id }
    }
    var needsReply: Bool { dialog.needsReply }
    var wantsTarget: String? { settings.translating ? settings.target : nil }
    var canSend: Bool { !busy && !dialog.finished }
    var localStatus: String { Tutor.localStatus(language, target: nil) }
    var activeTutor: TutorKind {
        settings.tutor == .automatic ? settings.tutor.resolved(appleReady: localStatus == "ready") : settings.tutor
    }
    var isConfigured: Bool { activeTutor == .qwen ? qwen.installed : localStatus == "ready" }
    var tutorLabel: String {
        switch settings.tutor {
        case .automatic: return words["autoTutor"]
        case .apple: return isConfigured ? "Apple Intelligence" : words["configureShort"]
        case .qwen: return "Qwen 3"
        }
    }

    init(catalog: Catalog, directory: URL = URL.applicationSupportDirectory,
         timeout: Duration = .seconds(100), useSystemTranslation: Bool = true, answer: Respond? = nil) {
        self.useSystemTranslation = useSystemTranslation
        self.catalog = catalog
        let package = QwenPackage(root: directory)
        let provider = Tutor(catalog: catalog, engine: QwenEngine(package: package))
        self.tutor = provider
        self.answer = answer ?? { request, kind in try await provider.reply(to: request, using: kind) }
        self.timeout = timeout
        let store = OpenChats(root: directory.appendingPathComponent("OpenChats-v1", isDirectory: true))
        chats = store
        self.qwen = QwenDownload(package: package)
        file = directory.appendingPathComponent("Library-v1.json")
        let stored = try? Data(contentsOf: file)
        let decoded = stored.flatMap { try? JSONDecoder().decode(Library.self, from: $0) }
        var data = decoded ?? Library()
        let missingModel = data.preferences.tutor == .qwen && !package.installed
        if missingModel { data.preferences.tutor = .apple }
        library = data
        dialog = store.recent(data.preferences.language, catalog: catalog)
        if let stored, decoded != nil {
            let old = (try? JSONSerialization.jsonObject(with: stored)) as? [String: Any]
            if (old?["preferences"] as? [String: Any])?["server"] != nil {
                Tutor.retirePairing()
                persist()
            } else if missingModel { persist() }
        }
        if stored != nil && decoded == nil {
            try? stored?.write(to: directory.appendingPathComponent("Library-backup-\(UUID()).json"), options: .atomic)
            issue = .storage
        }
    }

    private func persist() {
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(library)
            try data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } catch { issue = .storage }
    }

    private func keepCurrent() {
        do { try chats.save(dialog, for: language) }
        catch { issue = .storage }
    }

    func canResume(_ lesson: Lesson) -> Bool {
        if dialog.lesson?.id == lesson.id { return !dialog.finished }
        return FileManager.default.fileExists(atPath: chats.file(language, lesson.id).path)
    }

    func clearChats() {
        interrupt()
        do {
            if FileManager.default.fileExists(atPath: chats.root.path) {
                try FileManager.default.removeItem(at: chats.root)
            }
            dialog = .free()
            show("cleared")
        } catch { issue = .storage }
    }

    private func interrupt() {
        requestID = UUID()
        pending?.cancel()
        deadline?.cancel()
        cancelTranslations()
        toastTask?.cancel()
        reviewTranslation = nil
        busy = false
        voice.cancel()
        issue = nil
        feedback = nil
        retryIndex = 0
        rephrasing = false
    }

    func switchLanguage(_ to: Language) {
        panel = nil
        guard language != to else { return }
        interrupt()
        resetPhraseCache()
        showingPhrases = false
        scrollingPhrases = false
        visiblePhrases.removeAll()
        keepCurrent()
        library.preferences.language = to
        dialog = chats.recent(to, catalog: catalog)
        resume()
    }

    func free() {
        guard dialog.lesson != nil else { return }
        interrupt()
        keepCurrent()
        dialog = chats.load(language, lesson: nil)
        keepCurrent()
        resume()
    }

    func start(_ lesson: Lesson, restart: Bool = false) {
        panel = nil
        if !restart && dialog.lesson?.id == lesson.id && !dialog.finished {
            if !busy { resume() }
            return
        }
        interrupt()
        keepCurrent()
        dialog = restart ? Dialog(lesson: lesson) : chats.load(language, lesson: lesson)
        keepCurrent()
        resume()
    }

    func resume() {
        guard !busy else { return }
        if needsReply { respond(retrying: dialog.lastUser != nil) }
        else {
            refreshTranslations()
            if settings.voice { replay() }
        }
    }

    func switchMode() {
        voice.cancel()
        library.preferences.voice.toggle()
        if issue == .permissions || issue == .silence || issue == .speech { issue = nil }
        refreshTranslations()
        if settings.voice && !busy && !needsReply { replay() }
    }
    func microphone(forTranslation: Bool = false) {
        guard settings.voice, canSend else { return }
        if voice.phase == .listening { voice.stopListening(); return }
        if voice.recording { voice.cancel(); return }
        issue = nil
        let code = forTranslation ? settings.interface : language.id
        voice.listen(in: code, forTranslation: forTranslation) { [weak self] result in
            switch result {
            // Voice clears its recording state before delivering the result.
            // Capture the original gesture, even if a tap ends the recording.
            case .success(let text): self?.send(text, press: forTranslation ? .hold : .tap)
            case .failure(let error): self?.issue = error
            }
        }
    }
    var replaySpeed: PlaybackSpeed {
        settings.playbackSpeed(for: dialog.lastTutor?.playbackPress ?? .tap)
    }
    func replay() {
        guard foreground, panel == nil, settings.voice, !voice.recording, !busy,
              let line = dialog.lines.last, !line.user else { return }
        if voice.phase == .speaking { voice.cancel(); return }
        let started = voice.speak(line, in: language, band: currentBand, speed: replaySpeed) { [weak self] in
            self?.issue = .speech
        }
        if !started { issue = .speech }
    }
    func toggleSlowPlayback() {
        guard let line = dialog.lastTutor else { return }
        library.preferences.toggleSpeed(for: line.playbackPress)
        if voice.speakingExplanation && replaySpeed == .slow {
            voice.cancel()
            replay()
        } else {
            voice.playbackSpeed = replaySpeed
        }
    }
    func playPhrase(_ phrase: Phrase) {
        guard foreground, showingPhrases, book.phrases.contains(phrase) else { return }
        if voice.speakingPhraseID == phrase.id { voice.cancel(); return }
        phraseAudioFailed = nil
        // Older bookmarks lack a language tag. Detect it on playback only,
        // never while laying out the scrolling list.
        let source = phrase.sourceCode ?? StudyInput.translationSource(for: phrase.text, studying: language,
                                                                       interface: settings.interface, explicit: false)
        let code = source == "und" ? settings.interface : source ?? language.id
        let line = Line(user: true, text: phrase.text, helpSource: code)
        let speed = code == language.id ? settings.playbackSpeed(for: .tap) : .normal
        let started = voice.speak(line, in: language, band: book.level, speed: speed,
                                  phraseID: phrase.id) { [weak self] in
            self?.phraseAudioFailed = phrase.id
        }
        if !started { phraseAudioFailed = phrase.id }
    }
    func deletePhrase(_ phrase: Phrase) {
        if voice.speakingPhraseID == phrase.id { voice.cancel() }
        if phraseAudioFailed == phrase.id { phraseAudioFailed = nil }
        phraseTranslations[phrase.id] = nil
        phraseFailures.remove(phrase.id)
        visiblePhrases.removeValue(forKey: phrase.id)
        deferredPhraseTranslations.removeValue(forKey: phrase.id)
        library.deletePhrase(phrase.id, for: language)
    }
    func send(_ text: String, press: MicrophonePress? = nil) {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard canSend, !clean.isEmpty else { return }
        guard clean.unicodeScalars.count <= 1200 else { issue = .limit; return }
        voice.cancel()
        let interface = settings.interface
        let expression = Wording.expression(in: clean)
        guard !Wording.key(expression).isEmpty else { show("rephrase"); return }
        let source = StudyInput.translationSource(for: expression, studying: language, interface: interface,
                                                 explicit: press == .hold || Wording.asksHowToSay(clean))
        guard dialog.addUser(clean, interface: interface, translateFrom: source, press: press) else { show("rephrase"); return }
        if feedback == "rephrase" { feedback = nil }
        dialog.draft = ""
        respond()
    }
    func askAgain() {
        guard !busy, !voice.recording else { return }
        if needsReply { respond(retrying: true) }
        else if dialog.canRephrase { respond(rephrase: true) }
    }

    private func respond(rephrase: Bool = false, retrying: Bool = false) {
        guard !busy, !dialog.finished else { return }
        var request: TutorRequest
        if rephrase {
            guard let replacement = dialog.rephraseRequest(language: language, level: book.level,
                                                          translateTo: wantsTarget) else { return }
            request = replacement
        } else {
            guard needsReply else { return }
            request = dialog.request(language: language, level: book.level, translateTo: wantsTarget)
        }
        retryIndex = retrying ? retryIndex + 1 : 0
        request.retryIndex = retryIndex
        rephrasing = rephrase
        voice.cancel()
        issue = nil
        busy = true
        keepCurrent()
        cancelTranslations()
        let ticket = UUID()
        requestID = ticket
        let kind = settings.tutor
        deadline = Task { [weak self, timeout, request] in
            do { try await Task.sleep(for: timeout) } catch { return }
            guard let self, self.requestID == ticket, self.busy else { return }
            self.pending?.cancel()
            self.fail(.replyInterrupted, request: request)
        }
        pending = Task { [weak self, answer, request] in
            do {
                let reply = try await answer(request, kind)
                guard !Task.isCancelled, let self, self.requestID == ticket else { return }
                guard self.dialog.append(reply, to: request) else {
                    self.fail(.replyInterrupted, request: request)
                    return
                }
                self.finishRequest()
                self.rephrasing = false
                self.retryIndex = 0
                if self.dialog.outcome == .passed, let lesson = self.dialog.lesson {
                    self.library[self.language].passed.insert(lesson.id)
                }
                self.keepCurrent()
                if self.settings.voice && !reply.text.isEmpty { self.replay() }
                self.refreshTranslations()
            } catch {
                guard !Task.isCancelled, let self, self.requestID == ticket else { return }
                let cause = TutorIssue.issue(for: error)
                self.fail(cause == .unavailable ? .replyInterrupted : cause, request: request)
            }
        }
    }

    private func finishRequest() {
        deadline?.cancel()
        requestID = UUID()
        busy = false
    }

    private func fail(_ cause: TutorIssue, request: TutorRequest) {
        finishRequest()
        if request.result(for: nil) == .ungraded, dialog.append(Reply(text: ""), to: request) {
            keepCurrent()
        } else { issue = cause }
    }

    func stopReply() {
        guard busy else { return }
        pending?.cancel()
        finishRequest()
        issue = .replyInterrupted
    }

    func dismissIssue() { issue = nil }

    func retry() {
        guard !busy, !voice.recording else { return }
        let translating = issue == .translationFailed
        issue = nil
        if translating && !needsReply {
            declinedPairs.remove(language.id + "/" + settings.target)
            refreshTranslations()
        }
        else if needsReply || (rephrasing && dialog.canRephrase) {
            respond(rephrase: !needsReply, retrying: true)
        } else { refreshTranslations() }
    }

    func toggleTranslation() {
        library.preferences.translating.toggle()
        if settings.translating { declinedPairs.remove(language.id + "/" + settings.target) }
        if issue == .translationFailed { issue = nil }
        refreshTranslations()
    }
    func translation(for line: Line) -> String? {
        guard settings.translating, !line.user, line.helpLanguage == nil else { return nil }
        return settings.target == language.id ? line.text : line.translated(into: destination)
    }

    func translation(for phrase: Phrase) -> String? {
        guard settings.translating, phraseTarget == settings.target, settings.target != language.id else { return nil }
        return phraseTranslations[phrase.id]
    }

    func displayPhrases(_ visible: Bool) {
        guard showingPhrases != visible else { return }
        showingPhrases = visible
        setPhrasesScrolling(false)
        if !visible && voice.speakingPhraseID != nil { voice.cancel() }
        phraseAudioFailed = nil
        phraseFailures.removeAll()
        refreshTranslations()
    }

    func phraseVisibility(_ phrase: Phrase, visible: Bool) {
        if visible {
            visiblePhrases[phrase.id] = phrase
            requestPhraseTranslations()
        } else { visiblePhrases.removeValue(forKey: phrase.id) }
    }

    func setPhrasesScrolling(_ scrolling: Bool) {
        guard scrollingPhrases != scrolling else { return }
        scrollingPhrases = scrolling
        guard !scrolling else { return }
        // An in-flight translation can finish during deceleration. Publish it
        // once the list stops so its row doesn't resize under the finger.
        if !deferredPhraseTranslations.isEmpty {
            phraseTranslations.merge(deferredPhraseTranslations) { _, latest in latest }
            deferredPhraseTranslations.removeAll()
        }
        requestPhraseTranslations()
    }

    func retryPhrase(_ id: UUID) {
        phraseFailures.remove(id)
        declinedPairs.remove(language.id + "/" + settings.target)
        requestPhraseTranslations()
    }

    private func resetPhraseCache() {
        phraseTarget = settings.target
        phraseTranslations.removeAll()
        deferredPhraseTranslations.removeAll()
        phraseFailures.removeAll()
    }

    // Only translate rows requested by the visible library. Keep one session
    // at a time, picking up newly visible rows when the current batch ends.
    private func requestPhraseTranslations() {
        guard showingPhrases, !scrollingPhrases, settings.translating, !busy, !suspended,
              translationBatch == nil, settings.target != language.id else { return }
        if settings.target != phraseTarget { resetPhraseCache() }
        let rows = visiblePhrases.values.filter {
            phraseTranslations[$0.id] == nil && !phraseFailures.contains($0.id)
        }.sorted { $0.created > $1.created }
        guard !rows.isEmpty else { return }
        let batch = TranslationBatch(phrases: rows, preferences: settings)
        translationBatch = batch
        if !useSystemTranslation { finishSystemTranslation(batch) }
    }

    private func cancelTranslations() {
        translationTask?.cancel()
        translationTask = nil
        translationBatch = nil
    }

    func refreshTranslations() {
        cancelTranslations()
        if phraseTarget != settings.target { resetPhraseCache() }
        if reviewTarget != settings.target || !settings.translating {
            reviewTranslation = nil
            reviewTarget = settings.target
        }
        if showingPhrases { requestPhraseTranslations(); return }
        guard settings.translating, !busy, !needsReply, !suspended, settings.target != language.id else { return }
        let batch = TranslationBatch(dialog, preferences: settings, includeReview: reviewTranslation == nil)
        guard !batch.items.isEmpty else { return }
        translationBatch = batch
        if !useSystemTranslation { finishSystemTranslation(batch) }
    }

    func current(_ batch: TranslationBatch) -> Bool {
        translationBatch?.id == batch.id && settings.translating && settings.target == batch.target &&
            language == batch.language && settings.tutor == batch.tutor && showingPhrases == batch.savedPhrases
    }

    func canRequestDownload(_ batch: TranslationBatch) -> Bool {
        !declinedPairs.contains(batch.language.id + "/" + batch.target)
    }

    func englishBridge(_ item: TranslationBatch.Item, batch: TranslationBatch) async throws -> String? {
        guard current(batch), batch.canBridge else { return nil }
        let reply = try await answer(batch.request(for: item, into: "en"), batch.tutor)
        guard !Task.isCancelled, current(batch) else { return nil }
        return TranslationQuality.cleaned(reply.translation, source: item.source, target: "en")
    }

    func missing(_ item: TranslationBatch.Item, in batch: TranslationBatch) -> Bool {
        guard let id = item.lineID else { return reviewTranslation == nil }
        if batch.savedPhrases {
            return !scrollingPhrases && visiblePhrases[id]?.text == item.source && phraseTranslations[id] == nil
        }
        guard let line = dialog.lines.first(where: { $0.id == id && $0.text == item.source }) else { return false }
        return line.translations[batch.target] == nil
    }

    @discardableResult
    func receiveTranslation(_ text: String, for item: TranslationBatch.Item, batch: TranslationBatch) -> Bool {
        guard current(batch), let translated = TranslationQuality.cleaned(text, source: item.source,
                                                                         target: batch.target) else { return false }
        if batch.savedPhrases {
            guard let id = item.lineID, visiblePhrases[id]?.text == item.source else { return false }
            if scrollingPhrases { deferredPhraseTranslations[id] = translated }
            else { phraseTranslations[id] = translated }
        } else if let id = item.lineID {
            guard let index = dialog.lines.firstIndex(where: { $0.id == id && $0.text == item.source }) else { return false }
            dialog.lines[index].translations[batch.target] = translated
        } else if dialog.review?.feedback == item.source {
            reviewTarget = batch.target
            reviewTranslation = translated
        }
        return true
    }

    // Called once by the view that owns the platform session. Anything missing
    // is handled by the selected tutor independently of the conversation task.
    func finishSystemTranslation(_ batch: TranslationBatch, downloadUnavailable: Bool = false) {
        guard current(batch) else { return }
        if downloadUnavailable { declinedPairs.insert(batch.language.id + "/" + batch.target) }
        let pending = batch.items.filter { missing($0, in: batch) }
        guard !pending.isEmpty else { endTranslation(batch); return }
        translationTask = Task { [weak self, answer] in
            for item in pending {
                guard !Task.isCancelled, self?.current(batch) == true else { return }
                guard self?.missing(item, in: batch) == true else { continue }
                do {
                    let result = try await answer(batch.request(for: item), batch.tutor)
                    guard !Task.isCancelled, let self, self.current(batch) else { return }
                    self.receiveTranslation(result.translation, for: item, batch: batch)
                } catch {
                    guard !Task.isCancelled else { return }
                }
            }
            guard let self, self.current(batch) else { return }
            self.endTranslation(batch)
        }
    }

    private func endTranslation(_ batch: TranslationBatch) {
        let missingItems = batch.items.filter { missing($0, in: batch) }
        translationBatch = nil
        translationTask = nil
        if batch.savedPhrases {
            if !missingItems.isEmpty { phraseFailures.formUnion(missingItems.compactMap(\.lineID)) }
            requestPhraseTranslations()
        } else if !missingItems.isEmpty && issue == nil {
            issue = .translationFailed
        }
    }

    func save() {
        if library.saveLast(dialog, for: language) { show("saved") }
    }
    func show(_ key: String) {
        feedback = key
        toastTask?.cancel()
        toastTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { self?.feedback = nil }
        }
    }
    func clearCache() {
        cancelTranslations()
        resetPhraseCache()
        reviewTranslation = nil
        URLCache.shared.removeAllCachedResponses()
        Romanization.reset()
        func clear(_ original: Dialog) -> Dialog {
            var copy = original
            for i in copy.lines.indices { copy.lines[i].translations.removeAll() }
            return copy
        }
        dialog = clear(dialog)
        show("cleared")
    }
    func selectTutor(_ kind: TutorKind) {
        if kind == .qwen && !qwen.installed { return }
        if kind == .apple { qwen.pause() }
        guard settings.tutor != kind else { return }
        interrupt()
        library.preferences.tutor = kind
        tutorRevision += 1
        if activeTutor == .apple { releaseQwen() }
        if panel == nil && foreground { retry() }
    }

    func installQwen(selecting choice: TutorKind) {
        let revision = tutorRevision
        qwen.start { [weak self] in
            guard let self else { return }
            // A new choice made during the download takes precedence.
            if self.tutorRevision == revision && self.settings.tutor != choice {
                self.selectTutor(choice)
            } else if self.settings.tutor == .automatic {
                // The selection didn't change, but a previously missing tutor
                // can now answer the pending message.
                self.tutorRevision += 1
                if self.panel == nil && self.foreground && self.issue == .qMissing { self.retry() }
            }
        }
    }

    func removeQwen() {
        if settings.tutor != .apple { selectTutor(.apple) }
        qwen.remove()
    }

    func releaseQwen() {
        Task { [engine = tutor.engine] in await engine.unload() }
    }

    func suspend() {
        suspended = true
        voice.cancel()
        qwen.pause()
        interrupted = busy
        if busy {
            pending?.cancel()
            finishRequest()
        }
        cancelTranslations()
        keepCurrent()
        if settings.tutor != .apple { releaseQwen() }
    }

    func becameActive() {
        guard suspended else { return }
        suspended = false
        if interrupted {
            interrupted = false
            retry()
        } else if issue == nil { refreshTranslations() }
    }
}
