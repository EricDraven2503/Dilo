import Foundation
#if canImport(NaturalLanguage)
import NaturalLanguage
#endif

enum Language: String, Codable, CaseIterable, Identifiable, Sendable {
    case english = "en", russian = "ru", mandarin = "zh-Hans", cantonese = "yue", japanese = "ja"
    var id: String { rawValue }
    var flag: String {
        switch self {
        case .english: "🇬🇧"
        case .russian: "🇷🇺"
        case .mandarin: "🇨🇳"
        case .cantonese: "🇭🇰"
        case .japanese: "🇯🇵"
        }
    }
    var speechTags: [String] {
        switch self {
        case .english: ["en-GB", "en-US"]
        case .russian: ["ru-RU"]
        case .mandarin: ["zh-CN", "cmn-Hans-CN", "zh-Hans-CN"]
        case .cantonese: ["zh-HK", "yue-Hant-HK", "yue-HK"]
        case .japanese: ["ja-JP"]
        }
    }

    static func speechTags(for code: String) -> [String] {
        if let study = Language(rawValue: code) { return study.speechTags }
        let regions = ["it":"IT", "es":"ES", "fr":"FR", "de":"DE", "pt":"PT", "nl":"NL",
                       "pl":"PL", "uk":"UA", "ro":"RO", "sv":"SE", "da":"DK", "nb":"NO",
                       "fi":"FI", "cs":"CZ", "hu":"HU", "el":"GR", "tr":"TR"]
        return regions[code].map { [code + "-" + $0] } ?? [code]
    }
}

enum Band: String, CaseIterable, Codable, Identifiable, Sendable {
    case a1 = "A1", a2 = "A2", b1 = "B1", b2 = "B2", c1 = "C1"
    var id: String { rawValue }
    var index: Int { Self.allCases.firstIndex(of: self) ?? 0 }
    var minimum: Int { [6, 8, 12, 16, 20][index] }
    var maximum: Int { [10, 14, 18, 24, 30][index] }
    // The voice synthesizer's rate is not a playback multiplier.
    var synthesisRate: Float { [0.42, 0.44, 0.46, 0.48, 0.50][index] }
    func reviews(at count: Int) -> Bool {
        count == minimum || count == (minimum + maximum) / 2 || count >= maximum
    }
    var numbers: ClosedRange<Int> { (index * 20 + 1)...(index * 20 + 20) }
}

struct Lesson: Codable, Identifiable, Sendable {
    let id: Int
    let band: Band
    let goal: String
    let scene: String
    let steps: [Step]
    let developments: [String]

    struct Step: Codable, Sendable {
        let skill: String
        // Optional in lesson snapshots saved before guided invitations.
        let cue: QuestionCue?
    }
}

struct Vocabulary: Decodable, Identifiable, Sendable {
    let id: String
    let name: String
    let modelName: String
    let words: [String: String]
    let titles: [String]
    let objectives: [[String]]?
    let invitations: [[String]]?
    func title(_ lesson: Lesson) -> String { titles[lesson.id - 1] }
    func name(of language: Language) -> String { words[language.rawValue] ?? language.rawValue }
    subscript(key: String) -> String { words[key] ?? key }
}

struct Catalog: Decodable, Sendable {
    let lessons: [Lesson]
    let locales: [Vocabulary]
    let standards: [String: String]
    func vocabulary(_ id: String) -> Vocabulary { locales.first { $0.id == id } ?? locales[0] }
    func lesson(_ id: Int?) -> Lesson? { lessons.first { $0.id == id } }
    static func load(_ url: URL) throws -> Catalog {
        let catalog = try JSONDecoder().decode(Catalog.self, from: Data(contentsOf: url))
        guard catalog.lessons.map(\.id) == Array(1...100),
              catalog.lessons.allSatisfy({ $0.band.numbers.contains($0.id) }),
              catalog.lessons.allSatisfy({ lesson in
                  lesson.steps.count == 3 && !lesson.scene.isEmpty && !lesson.goal.isEmpty &&
                  lesson.steps.allSatisfy { !$0.skill.isEmpty && $0.cue != nil } &&
                  lesson.developments.count == 2 && lesson.developments.allSatisfy { !$0.isEmpty }
              }),
              catalog.locales.first?.id == "it",
              Language.allCases.allSatisfy({ language in
                  guard let rows = catalog.locales.first(where: { $0.id == language.id })?.invitations else { return false }
                  return rows.count == 100 && rows.allSatisfy { row in
                      Set(row).count == 3 && row.count == 3 && row.allSatisfy { Wording.questionOnly($0) != nil }
                  }
              }),
              catalog.locales.allSatisfy({ locale in
                  guard locale.titles.count == 100 else { return false }
                  guard let rows = locale.objectives else { return true }
                  return rows.count == 100 && rows.allSatisfy { $0.count == 3 && !$0.contains("") }
              }) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return catalog
    }
}

enum PlaybackSpeed: Float, Sendable {
    case normal = 1
    case slow = 0.70
}

enum MicrophonePress: String, Codable, Sendable {
    case tap, hold
}

struct Preferences: Codable, Equatable {
    var language: Language = .english
    var voice = true
    var translating = false
    var interface = "it"
    var target = "it"
    // Keep the existing setting for ordinary turns. Long presses start at 1x.
    private var slowerSpeech: Bool?
    private var slowerTranslations: Bool?
    func playbackSpeed(for press: MicrophonePress) -> PlaybackSpeed {
        let slow = press == .hold ? slowerTranslations : slowerSpeech
        return slow == true ? .slow : .normal
    }
    mutating func toggleSpeed(for press: MicrophonePress) {
        let slow = playbackSpeed(for: press) == .normal
        switch press {
        case .tap: slowerSpeech = slow
        case .hold: slowerTranslations = slow
        }
    }
    // Optional for Library-v1 files created before on-device tutor selection.
    private var selection: TutorKind?
    var tutor: TutorKind {
        get { selection ?? .apple }
        set { selection = newValue }
    }
}

struct Phrase: Identifiable, Codable, Equatable {
    let id: UUID
    let text: String
    let created: Date
    var sourceCode: String?
}

enum PhraseSwipeAction {
    case unchanged, reveal, close, delete

    // A diagonal drag belongs to the scroll view, even when it starts on text.
    static func canBegin(_ delta: CGPoint, open: Bool) -> Bool {
        abs(delta.x) > abs(delta.y) * 1.4 && (open || delta.x < 0)
    }

    static func end(_ delta: CGPoint?, open: Bool, width: CGFloat, revealWidth: CGFloat) -> Self {
        guard let delta, width > 0, canBegin(delta, open: open) else { return .unchanged }
        if -delta.x > width * 0.72 { return .delete }
        if -delta.x > revealWidth * 0.30 { return .reveal }
        return delta.x > 0 ? .close : .unchanged
    }
}

struct Notebook: Codable, Equatable {
    var passed = Set<Int>()
    var phrases = [Phrase]()
    var level: Band {
        Band.allCases.first { band in !band.numbers.allSatisfy { passed.contains($0) } } ?? .c1
    }
    func warns(for lesson: Lesson) -> Bool { lesson.band.index > level.index }
    func count(_ band: Band) -> Int { band.numbers.filter(passed.contains).count }
}

struct Library: Codable, Equatable {
    var preferences = Preferences()
    private var books: [String: Notebook] = [:]
    subscript(language: Language) -> Notebook {
        get { books[language.id] ?? Notebook() }
        set { books[language.id] = newValue }
    }

    @discardableResult mutating func saveLast(_ dialog: Dialog, for language: Language) -> Bool {
        guard let line = dialog.lastUser, !self[language].phrases.contains(where: { $0.id == line.id }) else { return false }
        let text = Self.lastSentence(line.text, language: language)
        guard !text.isEmpty else { return false }
        let source = line.helpSource ?? line.helpLanguage ?? language.id
        self[language].phrases.insert(Phrase(id: line.id, text: text, created: Date(), sourceCode: source), at: 0)
        return true
    }

    mutating func deletePhrase(_ id: UUID, for language: Language) {
        self[language].phrases.removeAll { $0.id == id }
    }

    static func lastSentence(_ text: String, language: Language) -> String {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        #if canImport(NaturalLanguage)
        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.string = clean
        switch language {
        case .english: tokenizer.setLanguage(.english)
        case .russian: tokenizer.setLanguage(.russian)
        case .mandarin: tokenizer.setLanguage(.simplifiedChinese)
        case .cantonese: tokenizer.setLanguage(.traditionalChinese)
        case .japanese: tokenizer.setLanguage(.japanese)
        }
        if let range = tokenizer.tokens(for: clean.startIndex..<clean.endIndex).last {
            return String(clean[range]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        #endif
        // Also used by the portable Swift tests on platforms without NaturalLanguage.
        let punctuation = ".!?。！？…"
        guard let last = clean.lastIndex(where: { !punctuation.contains($0) && !$0.isWhitespace }),
              let end = clean[..<last].lastIndex(where: { punctuation.contains($0) || $0.isNewline }) else { return clean }
        return String(clean[clean.index(after: end)...]).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

struct Line: Identifiable, Sendable, Codable {
    private(set) var id = UUID()
    let user: Bool
    let text: String
    var translations: [String: String] = [:]
    var helpLanguage: String?
    // Keep the source separate from the language of the explanation, including
    // when an interrupted request is restored from an older chat.
    var helpSource: String?
    var example: String?
    // A short tap may also trigger language help. Remember the original gesture
    // on that exchange, including across retries and reopening a chat.
    var microphonePress: MicrophonePress?
    var playbackPress: MicrophonePress { microphonePress ?? (helpLanguage == nil ? .tap : .hold) }
    // One-based, like LessonReview.evidence. Older chats and free follow-ups have no tag.
    var objective: Int?

    struct Part: Identifiable {
        enum Kind { case example, body }
        let id: Kind
        let text: String
        let code: String
    }

    // All three presentations (bubble, voice screen and playback) use this order.
    // Keep the stored format so older conversations can also be replayed.
    func parts(in language: Language) -> [Part] {
        let body = Part(id: .body, text: text, code: helpSource ?? helpLanguage ?? language.id)
        guard let example, !example.isEmpty else { return [body] }
        let phrase = Part(id: .example, text: example, code: language.id)
        return Wording.key(example) == Wording.key(text) ? [phrase] : [phrase, body]
    }

    func playbackParts(in language: Language, speed: PlaybackSpeed) -> [Part] {
        let all = parts(in: language)
        return speed == .slow ? Array(all.prefix(1)) : all
    }

    func translated(into vocabulary: Vocabulary) -> String? {
        translations[vocabulary.id]
    }
}

enum LessonOutcome: String, Sendable, Codable {
    case passed = "done"
    case practice = "practice"
    case ungraded = "ungraded"
}

struct LessonReview: Sendable, Codable {
    // Each credited skill points to an actual, numbered learner turn.
    let evidence: [Int: Int]
    let levelMet: Bool
    let independent: Bool
    let feedback: String
    // These citations could not be read reliably. Missing in older attempts.
    // Never award a point or restart an already tried exercise on that basis.
    var uncertain: Set<Int>?
    var sufficient: Bool { Set(evidence.keys) == [1, 2, 3] && levelMet && independent }

    func retaining(_ prior: LessonReview?) -> LessonReview {
        guard let prior, !prior.evidence.isEmpty else { return self }
        let combined = prior.evidence.merging(evidence) { accepted, _ in accepted }
        return LessonReview(evidence: combined, levelMet: levelMet, independent: independent,
                            feedback: feedback, uncertain: uncertain?.subtracting(combined.keys))
    }
}

struct Dialog: Codable, Sendable {
    var lesson: Lesson?
    var lines: [Line] = []
    var draft = ""
    private(set) var review: LessonReview?
    private(set) var outcome: LessonOutcome?
    var finished: Bool { outcome != nil }
    private var lastOrdinary: Line? { lines.last { $0.helpLanguage == nil } }
    var needsReply: Bool {
        !finished && (lines.last?.user == true || lastOrdinary?.user == true || (lesson != nil && lastOrdinary == nil))
    }
    // Several messages sent while recovering from an interruption still answer
    // one question. A request for linguistic help is a separate, ungraded aside.
    private var transcript: [Message] {
        var messages = [Message]()
        for line in lines where line.helpLanguage == nil {
            if line.user, let last = messages.last, last.role == "user" {
                let joined = last.text + "\n" + line.text
                messages[messages.count - 1] = Message(role: "user", text: String(joined.suffix(1200)))
            } else {
                messages.append(Message(role: line.user ? "user" : "assistant", text: line.text, objective: line.objective))
            }
        }
        return messages
    }
    var turns: Int { transcript.filter { $0.role == "user" }.count }
    var canRephrase: Bool {
        !finished && !needsReply && lastOrdinary?.user == false
    }
    static func free() -> Dialog { Dialog(lesson: nil) }
    var activeObjective: Int? {
        guard let lesson, !finished,
              let number = lines.last(where: { !$0.user && $0.helpLanguage == nil })?.objective,
              (1...lesson.steps.count).contains(number) else { return nil }
        return number
    }
    func suggestion(in vocabulary: Vocabulary) -> String? {
        // Keep the last cue until its replacement arrives, including during
        // a retry, a language-help aside or a switch between voice and text.
        guard let lesson, !finished,
              let index = lines.lastIndex(where: { !$0.user && $0.helpLanguage == nil }) else { return nil }
        let line = lines[index]
        if let number = activeObjective {
            let index = number - 1
            return vocabulary.objectives?[lesson.id - 1][index] ?? vocabulary[(lesson.steps[index].cue ?? .detail).key]
        }
        let question = Wording.questionOnly(line.text) ?? line.text
        // "And you?" points back to what the learner asked, even with
        // language-help lines between the two ordinary messages.
        if Wording.reciprocal(question),
           let partner = lines[..<index].last(where: { $0.user && $0.helpLanguage == nil }),
           let earlier = Wording.questionOnly(partner.text) {
            return QuestionCue.classify(partner.text).caption(for: earlier, lesson: lesson, vocabulary: vocabulary)
        }
        return QuestionCue.classify(line.text).caption(for: question, lesson: lesson, vocabulary: vocabulary)
    }
    var lastUser: Line? { lines.last(where: \.user) }
    var lastTutor: Line? { lines.last { !$0.user } }

    @discardableResult mutating func addUser(_ text: String, interface: String, translateFrom: String? = nil,
                                             press: MicrophonePress? = nil) -> Bool {
        guard !finished, !Wording.key(text).isEmpty else { return false }
        let help = translateFrom != nil || Wording.asksHowToSay(text)
        lines.append(Line(user: true, text: text, helpLanguage: help ? interface : nil, helpSource: translateFrom,
                          microphonePress: help ? press : nil))
        return true
    }

    func request(language: Language, level: Band, translateTo: String?) -> TutorRequest {
        if let last = lines.last, last.user, let code = last.helpLanguage {
            return TutorRequest(language: language, band: lesson?.band ?? level, lesson: nil,
                                target: nil, messages: [Message(role: "user", text: last.text)],
                                translateOnly: nil, explainIn: code, translateFrom: last.helpSource)
        }
        return TutorRequest(language: language, band: lesson?.band ?? level, lesson: lesson?.id,
                            target: translateTo, messages: transcript, translateOnly: nil, previous: review)
    }

    func rephraseRequest(language: Language, level: Band, translateTo: String?) -> TutorRequest? {
        guard canRephrase, let previousLine = lastOrdinary else { return nil }
        var request = request(language: language, level: level, translateTo: translateTo)
        request.messages.removeLast()
        request.rephrase = previousLine
        return request
    }

    @discardableResult mutating func append(_ reply: Reply, to request: TutorRequest) -> Bool {
        guard !finished, request.translateOnly == nil else { return false }
        if let old = request.rephrase {
            guard canRephrase, !reply.text.isEmpty, lesson?.id == request.lesson,
                  let index = lines.lastIndex(where: { $0.helpLanguage == nil }),
                  lines[index].id == old.id else { return false }
            lines.remove(at: index)
            lines.append(Line(user: false, text: reply.text, objective: old.objective))
            return true
        }
        guard needsReply else { return false }
        if let code = request.explainIn {
            guard let last = lines.last, last.user, last.helpLanguage == code, last.helpSource == request.translateFrom,
                  last.text == request.messages.last?.text, !reply.text.isEmpty,
                  let example = reply.example, !example.isEmpty else { return false }
            lines.append(Line(user: false, text: reply.text, helpLanguage: code, example: example,
                              microphonePress: last.microphonePress))
        } else {
            guard lesson?.id == request.lesson, lines.last?.user != true || lines.last?.helpLanguage == nil,
                  request.messages == transcript else { return false }
            let assessment = reply.review?.retaining(review)
            let end = request.result(for: assessment)
            guard !reply.text.isEmpty || end != nil else { return false }
            if request.shouldReview, let assessment { review = assessment }
            if end == .ungraded, let earlier = review {
                // Keep earned skills on a failed final check, not an obsolete verdict.
                review = LessonReview(evidence: earlier.evidence, levelMet: false, independent: false, feedback: "")
            }
            outcome = end
            if !reply.text.isEmpty { lines.append(Line(user: false, text: reply.text, objective: reply.objective)) }
        }
        // A guided attempt fits in 61 ordinary lines. Never discard its opening
        // because someone asked for help. Free chat keeps the most recent 80.
        while lines.count > 80 {
            if let i = lines.firstIndex(where: { $0.helpLanguage != nil }), i + 1 < lines.count {
                lines.remove(at: i)
                if lines[i].helpLanguage != nil && !lines[i].user { lines.remove(at: i) }
            } else if lesson == nil { lines.removeFirst() }
            else { break }
        }
        return true
    }
}

struct Message: Codable, Sendable, Equatable {
    let role: String
    let text: String
    var objective: Int?
}

struct TutorRequest: Sendable {
    let language: Language
    let band: Band
    let lesson: Int?
    let target: String?
    var messages: [Message]
    let translateOnly: String?
    var explainIn: String? = nil
    var translateFrom: String? = nil
    var previous: LessonReview? = nil
    var rephrase: Line? = nil
    var retryIndex = 0

    var turns: Int { explainIn == nil ? messages.filter { $0.role == "user" }.count : 0 }
    var shouldReview: Bool { explainIn == nil && rephrase == nil && lesson != nil && band.reviews(at: turns) }
    func result(for review: LessonReview?) -> LessonOutcome? {
        guard shouldReview else { return nil }
        if let review, review.sufficient {
            let original = originalTurns
            if original.count >= band.minimum &&
                Set(review.evidence.values).isSubset(of: original) { return .passed }
        }
        guard turns >= band.maximum else { return nil }
        guard let review else { return .ungraded }
        let pending = Set([1, 2, 3]).subtracting(review.evidence.keys)
        if !pending.isEmpty && pending.isSubset(of: review.uncertain ?? []) { return .ungraded }
        return .practice
    }
    var originalTurns: Set<Int> {
        guard explainIn == nil else { return [] }
        var student = Set<String>(), partner = Set<String>(), valid = Set<Int>(), number = 0
        var prompt: Message?
        for message in messages {
            let key = Wording.key(message.text)
            if message.role == "assistant" {
                partner.insert(key)
                prompt = message
                continue
            }
            number += 1
            defer { prompt = nil }
            guard !key.isEmpty, student.insert(key).inserted else { continue }
            if partner.contains(key) {
                // Asking a classmate the same question back is the actual task
                // in some lessons. Never count a direct echo or repeated answer.
                guard let lesson, let prompt, let number = prompt.objective,
                      [1: 2, 2: 3, 3: 2, 9: 3, 16: 3, 53: 3][lesson] == number,
                      Wording.key(prompt.text) != key, Wording.directQuestion(message.text),
                      QuestionCue.classify(prompt.text) == .ask else { continue }
            }
            valid.insert(number)
        }
        return valid
    }
}

struct Reply: Sendable {
    let text: String
    var translation = ""
    var example: String?
    var review: LessonReview?
    var objective: Int?
}
