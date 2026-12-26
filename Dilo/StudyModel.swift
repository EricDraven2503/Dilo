import Foundation
import Combine

enum Panel: String, Identifiable {
    case library, course, settings, language
    var id: String { rawValue }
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
    @Published private(set) var serverRevision = 0
    private var freeChats = [Language: Dialog]()
    private var exercises = [Language: Dialog]()
    private var pending: Task<Void, Never>?
    private var translationTask: Task<Void, Never>?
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
    var needsReply: Bool { !dialog.finished && (dialog.lines.isEmpty || dialog.lines.last?.user == true) }
    var wantsTarget: String? { settings.translating ? settings.target : nil }
    var canSend: Bool { !busy && !dialog.finished && !needsReply }
    var localStatus: String { Tutor.localStatus(language, target: wantsTarget) }
    var isConfigured: Bool { !settings.server.isEmpty || localStatus == "ready" }

    init(catalog: Catalog, directory: URL = URL.applicationSupportDirectory) {
        self.catalog = catalog
        self.tutor = Tutor(catalog: catalog)
        file = directory.appendingPathComponent("Library-v1.json")
        let stored = try? Data(contentsOf: file)
        let decoded = stored.flatMap { try? JSONDecoder().decode(Library.self, from: $0) }
        let data = decoded ?? Library()
        library = data
        dialog = .free(data.preferences.language, catalog: catalog)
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
        if dialog.lesson == nil { freeChats[language] = dialog }
        else { exercises[language] = dialog }
    }
    private func interrupt() {
        requestID = UUID()
        pending?.cancel()
        translationTask?.cancel()
        busy = false
        voice.cancel()
        issue = nil
        feedback = nil
    }
    func switchLanguage(_ to: Language) {
        panel = nil
        guard language != to else { return }
        interrupt()
        keepCurrent()
        library.preferences.language = to
        dialog = exercises[to] ?? freeChats[to] ?? .free(to, catalog: catalog)
        resume()
    }
    func free() {
        guard dialog.lesson != nil else { return }
        interrupt()
        exercises[language] = nil
        dialog = freeChats[language] ?? .free(language, catalog: catalog)
        resume()
    }
    func start(_ lesson: Lesson) {
        interrupt()
        if dialog.lesson == nil { freeChats[language] = dialog }
        panel = nil
        dialog = Dialog(lesson: lesson)
        respond()
    }
    func resume() {
        if needsReply { respond() }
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
    func microphone(inInterface: Bool = false) {
        guard settings.voice, canSend else { return }
        if voice.phase == .listening { voice.stopListening(); return }
        if voice.recording { voice.cancel(); return }
        issue = nil
        voice.listen(in: inInterface ? settings.interface : language.id) { [weak self] result in
            switch result {
            case .success(let text): self?.send(text)
            case .failure(let error): self?.issue = error
            }
        }
    }
    func replay() {
        guard foreground, panel == nil, settings.voice, !voice.recording,
              let line = dialog.lastTutor else { return }
        if voice.phase == .speaking { voice.cancel(); return }
        let started = voice.speak(line, in: language, band: currentBand) { [weak self] in
            self?.issue = .speech
        }
        if !started { issue = .speech }
    }
    func send(_ text: String) {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard canSend, !clean.isEmpty else { return }
        guard clean.unicodeScalars.count <= 1200 else { issue = .limit; return }
        voice.cancel()
        let interface = settings.interface
        guard dialog.addUser(clean, interface: interface) else { show("rephrase"); return }
        if feedback == "rephrase" { feedback = nil }
        dialog.draft = ""
        respond()
    }
    func respond() {
        guard needsReply, !busy else { return }
        issue = nil
        busy = true
        translationTask?.cancel()
        let ticket = UUID()
        requestID = ticket
        let request = dialog.request(language: language, level: book.level, translateTo: wantsTarget)
        let server = settings.server
        pending = Task { [weak self, tutor] in
            do {
                let reply = request.needsGeneration ? try await tutor.reply(to: request, server: server) : nil
                guard !Task.isCancelled, let self, self.requestID == ticket else { return }
                self.busy = false
                guard self.dialog.append(reply, to: request, catalog: self.catalog) else {
                    self.issue = .unavailable
                    return
                }
                if self.dialog.finished, let lesson = self.dialog.lesson {
                    self.library[self.language].passed.insert(lesson.id)
                }
                if self.settings.voice { self.replay() }
                self.refreshTranslations()
            } catch {
                guard !Task.isCancelled, let self, self.requestID == ticket else { return }
                self.busy = false
                self.issue = error as? TutorIssue ?? .connection
            }
        }
    }
    func dismissIssue() {
        if needsReply && !busy {
            if dialog.lines.last?.user == true {
                dialog.draft = dialog.lines.removeLast().text
            } else if dialog.lines.isEmpty { free() }
        }
        issue = nil
    }
    func retry() {
        issue = nil
        if needsReply { respond() }
        else { refreshTranslations() }
    }

    func toggleTranslation() {
        library.preferences.translating.toggle()
        if !settings.translating && issue == .configure { issue = nil }
        if needsReply && !busy { respond() } else { refreshTranslations() }
    }
    func translation(for line: Line) -> String? {
        guard settings.translating, !line.user, line.helpLanguage == nil else { return nil }
        return settings.target == language.id ? line.text : line.translated(into: destination)
    }
    func refreshTranslations() {
        translationTask?.cancel()
        guard settings.translating, !busy, settings.target != language.id else { return }
        let lines = dialog.lines.reversed().filter { !$0.user }.prefix(settings.voice ? 1 : dialog.lines.count)
        let missing = lines.filter { $0.helpLanguage == nil && translation(for: $0) == nil }
        guard !missing.isEmpty else { return }
        let target = settings.target, server = settings.server, language = self.language
        translationTask = Task { [weak self, tutor] in
            for line in missing {
                guard !Task.isCancelled else { return }
                let request = TutorRequest(language: language, band: .a1, lesson: nil,
                                           target: target, messages: [], translateOnly: line.text)
                do {
                    let result = try await tutor.reply(to: request, server: server)
                    guard !Task.isCancelled, let self, self.language == language,
                          let index = self.dialog.lines.firstIndex(where: { $0.id == line.id }) else { return }
                    self.dialog.lines[index].translations[target] = result.translation
                } catch {
                    guard !Task.isCancelled else { return }
                    self?.issue = error as? TutorIssue ?? .connection
                    return
                }
            }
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
        translationTask?.cancel()
        URLCache.shared.removeAllCachedResponses()
        Romanization.reset()
        func clear(_ original: Dialog) -> Dialog {
            var copy = original
            for i in copy.lines.indices { copy.lines[i].translations.removeAll() }
            return copy
        }
        dialog = clear(dialog)
        freeChats = freeChats.mapValues(clear)
        exercises = exercises.mapValues(clear)
        show("cleared")
    }
    func configure(_ address: String, code: String) throws {
        let url = address.trimmingCharacters(in: .whitespacesAndNewlines)
        let secret = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (url.isEmpty && secret.isEmpty) ||
              (Tutor.endpoint(url) != nil && Preferences.isPairingCode(secret)) else {
            throw TutorIssue.invalid
        }
        let changed = url != settings.server || secret != (AccessCode.read() ?? "")
        try AccessCode.set(secret)
        library.preferences.server = url
        if changed { serverRevision += 1 }
    }
}
