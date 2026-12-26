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
    var minimum: Int { [1, 2, 3, 4, 5][index] }
    var numbers: ClosedRange<Int> { (index * 20 + 1)...(index * 20 + 20) }
}

struct Lesson: Codable, Identifiable, Sendable {
    let id: Int
    let band: Band
    let goal: String
    let scene: String
    let steps: [Step]

    struct Step: Codable, Sendable {
        let skill: String
        let cue: String
    }
}

struct Vocabulary: Decodable, Identifiable, Sendable {
    let id: String
    let name: String
    let modelName: String
    let words: [String: String]
    let titles: [String]
    func title(_ lesson: Lesson) -> String { titles[lesson.id - 1] }
    func name(of language: Language) -> String { words[language.rawValue] ?? language.rawValue }
    subscript(key: String) -> String { words[key] ?? key }
}

struct Catalog: Decodable, Sendable {
    let lessons: [Lesson]
    let locales: [Vocabulary]
    let standards: [String: String]
    let dialogueRules: [String]
    let lessonRules: [String]
    let cues: [String: [String: String]]
    func vocabulary(_ id: String) -> Vocabulary { locales.first { $0.id == id } ?? locales[0] }
    func lesson(_ id: Int?) -> Lesson? { lessons.first { $0.id == id } }
    static func load(_ url: URL) throws -> Catalog {
        let catalog = try JSONDecoder().decode(Catalog.self, from: Data(contentsOf: url))
        guard catalog.lessons.map(\.id) == Array(1...100),
              catalog.lessons.allSatisfy({ $0.band.numbers.contains($0.id) }),
              catalog.lessons.allSatisfy({ lesson in
                  lesson.steps.count == 3 && !lesson.scene.isEmpty &&
                  lesson.steps.allSatisfy { !($0.skill.isEmpty) && catalog.cues[$0.cue] != nil }
              }),
              catalog.cues.values.allSatisfy({ line in
                  Language.allCases.allSatisfy { line[$0.id]?.isEmpty == false }
              }),
              catalog.locales.first?.id == "it",
              catalog.locales.allSatisfy({ $0.titles.count == 100 }) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return catalog
    }
}

struct Preferences: Codable, Equatable {
    var language: Language = .english
    var voice = true
    var translating = false
    var interface = "it"
    var target = "it"
    var server = ""

    static func isPairingCode(_ value: String) -> Bool {
        value.utf8.count == 48 && value.range(of: #"^Dilo-[A-Za-z0-9_-]{43}$"#, options: .regularExpression) != nil
    }
}

struct Phrase: Identifiable, Codable, Equatable {
    let id: UUID
    let text: String
    let created: Date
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
        self[language].phrases.insert(Phrase(id: line.id, text: text, created: Date()), at: 0)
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

struct Line: Identifiable, Sendable {
    let id = UUID()
    let user: Bool
    let text: String
    var translations: [String: String] = [:]
    var greeting = false
    var helpLanguage: String?
    var example: String?
    func translated(into vocabulary: Vocabulary) -> String? {
        greeting ? vocabulary["hello"] : translations[vocabulary.id]
    }
}

struct Dialog {
    let lesson: Lesson?
    var lines: [Line] = []
    var finished = false
    var draft = ""
    // Skills belong to this attempt only. No learner text beyond the normal chat window is sent.
    private(set) var covered: [Int] = []
    private(set) var stalls = 0
    private(set) var lastFocus = 0

    static func free(_ language: Language, catalog: Catalog) -> Dialog {
        Dialog(lesson: nil, lines: [Line(user: false, text: catalog.vocabulary(language.id)["hello"], greeting: true)])
    }
    var lastUser: Line? { lines.last(where: \.user) }
    var lastTutor: Line? { lines.last { !$0.user } }

    mutating func addUser(_ text: String, interface: String) -> Bool {
        let help = Wording.asksHowToSay(text)
        guard help || !needsNewAnswer(text) else { return false }
        lines.append(Line(user: true, text: text, helpLanguage: help ? interface : nil))
        return true
    }

    func request(language: Language, level: Band, translateTo: String?) -> TutorRequest {
        if let last = lines.last, last.user, let code = last.helpLanguage {
            return TutorRequest(language: language, band: lesson?.band ?? level, lesson: nil,
                                target: nil, messages: [Message(role: "user", text: last.text)],
                                translateOnly: nil, explainIn: code)
        }
        let recent = lines.filter { $0.helpLanguage == nil }.suffix(16).map {
            Message(role: $0.user ? "user" : "assistant", text: $0.text)
        }
        return TutorRequest(language: language, band: lesson?.band ?? level, lesson: lesson?.id,
                            target: translateTo, messages: recent, translateOnly: nil,
                            covered: covered, stalls: stalls, lastFocus: lastFocus)
    }
    @discardableResult
    mutating func append(_ candidate: Reply?, to request: TutorRequest, catalog: Catalog) -> Bool {
        if let code = request.explainIn {
            guard !finished, lines.last?.user == true, lines.last?.helpLanguage == code,
                  let candidate, !candidate.text.isEmpty, let example = candidate.example, !example.isEmpty
            else { return false }
            lines.append(Line(user: false, text: candidate.text, helpLanguage: code, example: example))
            trimHistory()
            return true
        }
        guard !finished, lesson?.id == request.lesson, request.translateOnly == nil,
              let response = request.resolve(candidate, catalog: catalog) else { return false }
        if lesson != nil, !request.messages.isEmpty {
            let updated = response.evidence ?? []
            stalls = updated.count > covered.count ? 0 : min(stalls + 1, 8)
            covered = updated
        }
        lastFocus = lesson == nil ? 0 : response.focus ?? 0
        var line = Line(user: false, text: response.text)
        if let target = request.target, !response.translation.isEmpty { line.translations[target] = response.translation }
        lines.append(line)
        trimHistory()
        finished = lesson != nil && response.passes(request)
        return true
    }
    private mutating func trimHistory() {
        // Preserve the last exchange of the lesson even after many requests for help.
        while lines.count > 80 {
            if let index = lines.firstIndex(where: { $0.helpLanguage != nil }), index < lines.count - 2 {
                lines.removeSubrange(index...index+1)
            } else { lines.removeFirst() }
        }
    }
}

struct Message: Codable, Sendable {
    let role: String
    let text: String
}
struct TutorRequest: Codable, Sendable {
    let language: Language
    let band: Band
    let lesson: Int?
    let target: String?
    let messages: [Message]
    let translateOnly: String?
    var covered: [Int] = []
    var stalls: Int = 0
    var lastFocus: Int = 0
    var explainIn: String? = nil
}

struct Reply: Codable, Sendable {
    let text: String
    let translation: String
    let goalMet: Bool
    let levelMet: Bool
    let independent: Bool
    // Optional for deployed versions of the private service predating the checklist.
    var evidence: [Int]? = nil
    var focus: Int? = nil
    var example: String? = nil
    func passes(_ request: TutorRequest) -> Bool {
        request.eligible && goalMet && levelMet && independent &&
            (evidence == nil || Set(evidence ?? []).isSuperset(of: [1, 2, 3]))
    }
}
