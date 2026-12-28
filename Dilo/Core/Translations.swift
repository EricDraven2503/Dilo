import Foundation
#if canImport(NaturalLanguage)
import NaturalLanguage
#endif

/// Full lines, in reverse display order so the latest answer appears first.
/// The translation for a review has no line ID and never enters the dialogue.
struct TranslationBatch: Identifiable, Sendable {
    struct Item: Sendable {
        let lineID: UUID?
        let source: String
        let context: [Message]
    }

    let id = UUID()
    let language: Language
    let target: String
    let tutor: TutorKind
    let items: [Item]
    let savedPhrases: Bool
    var canBridge: Bool { language != .english && target != "en" }

    init(_ dialog: Dialog, preferences: Preferences, includeReview: Bool) {
        savedPhrases = false
        language = preferences.language
        target = preferences.target
        tutor = preferences.tutor
        let history = dialog.lines.filter { $0.helpLanguage == nil }
        var missing = [Item]()
        for i in history.indices.reversed() where !history[i].user {
            let line = history[i]
            if line.translations[preferences.target] == nil {
                let context = history[..<i].suffix(2).map {
                    Message(role: $0.user ? "user" : "assistant", text: String($0.text.suffix(260)))
                }
                missing.append(Item(lineID: line.id, source: line.text, context: context))
            }
            if preferences.voice { break }
        }
        if includeReview, dialog.finished, let note = dialog.review?.feedback, !note.isEmpty {
            missing.insert(Item(lineID: nil, source: note, context: []), at: min(1, missing.count))
        }
        items = missing
    }

    init(phrases: [Phrase], preferences: Preferences) {
        savedPhrases = true
        language = preferences.language
        target = preferences.target
        tutor = preferences.tutor
        items = phrases.map { Item(lineID: $0.id, source: $0.text, context: []) }
    }

    func request(for item: Item, into destination: String? = nil) -> TutorRequest {
        TutorRequest(language: language, band: .a1, lesson: nil, target: destination ?? target,
                     messages: item.context, translateOnly: item.source)
    }
}

enum TranslationQuality {
    // Only in the offline tutor fallback, for complete conversational formulas
    // whose literal Italian rendering by a small model can change their meaning.
    static func italianIdiom(_ source: String, language: Language, context: [Message]) -> String? {
        guard language == .english else { return nil }
        switch Wording.key(source) {
        case "imfull", "iamfull", "nothanksimfull", "nothankyouimfull":
            let prior = context.suffix(2).map { Wording.key($0.text) }.joined()
            let food = ["eat", "food", "dinner", "breakfast", "lunch", "pasta", "pizza", "dessert", "hungry", "cake", "anotherhelping"]
            guard food.contains(where: prior.contains) else { return nil }
            return source.lowercased().hasPrefix("no") ? "No, grazie. Ho mangiato abbastanza." : "Ho mangiato abbastanza."
        case "takecare": return "Abbi cura di te!"
        case "itsuptoyou", "thatsuptoyou": return "Decidi tu."
        case "soundsgood", "thatsoundsgood": return "Mi sembra una buona idea."
        case "imrunninglate": return "Sono in ritardo."
        case "illgiveyoualift", "illgiveyouaride": return "Ti do un passaggio."
        case "illberightback": return "Torno subito."
        case "dontmentionit", "yourewelcome": return "Figurati!"
        case "helpyourself": return "Serviti pure."
        case "nicetomeetyou": return "Piacere di conoscerti!"
        case "nicetomeetyoutoo": return "Piacere mio!"
        case "seeyouaround": return "Ci vediamo!"
        case "hangonasecond", "holdonasecond": return "Aspetta un attimo."
        case "icantmakeit": return "Non riesco a venire."
        case "howmuchdoesthatcometo": return "Quanto viene in tutto?"
        case "thatworksforme": return "Per me va bene."
        case "willyoupickmeup", "canyoupickmeup": return "Puoi venirmi a prendere?"
        case "areyoukidding": return "Stai scherzando?"
        case "whatisup": return "Che succede?"
        default: return nil
        }
    }

    static func prompt(source: String, target: String, text: String, context: [Message]) -> TutorPrompt {
        let rules = target == "Italian" ? """
        Traduci dall'originale in italiano naturale e colloquiale. Restituisci soltanto la traduzione, senza rispondere. Mantieni nomi, orari, prezzi e negazioni. Rispetta il senso dei modi di dire.
        """ : """
        You are a professional subtitle translator from \(source) to \(target).
        Translate only the final utterance into natural spoken \(target). Keep the same meaning, tone, people, negatives, names, numbers and times. Translate idioms by meaning.
        Output just the translation. Do not answer questions, add information, label the language or give alternatives.
        """
        let prior = context.suffix(2).map { $0.text.replacingOccurrences(of: "\n", with: " ") }
        let hints = prior.isEmpty ? "" : (target == "Italian" ? "\nContesto da non tradurre: " : "\nContext only: ") + prior.joined(separator: " / ")
        let examples: [Message] = target == "Italian" && source.hasSuffix("English") ? [
            Message(role: "user", text: "I can't make it before eight."),
            Message(role: "assistant", text: "Non riesco ad arrivare prima delle otto."),
            Message(role: "user", text: "That'll be £12.40 altogether."),
            Message(role: "assistant", text: "In tutto sono 12,40 sterline."),
            Message(role: "user", text: "Good to see you again!"),
            Message(role: "assistant", text: "Che bello rivederti!")
        ] : []
        return TutorPrompt(kind: .translation, instructions: rules + hints, input: text,
                           history: examples, maxTokens: 384, temperature: 0.1)
    }

    static func cleaned(_ raw: String, source: String, target: String) -> String? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        text = text.replacingOccurrences(of: #"(?i)^(?:translation|traduzione|translated text|italian|italiano|english|перевод|翻译|翻譯|翻訳)\s*[:：]\s*"#,
                                         with: "", options: .regularExpression)
        if text.count > 2, let start = text.first, let end = text.last,
           ["\"\"", "“”", "«»"].contains(String([start,end])), start != source.first {
            text = String(text.dropFirst().dropLast())
        }
        guard ConversationCoach.readable(text, in: target),
              text.count <= max(100, source.count * 7),
              !text.contains("\n\n"), !text.contains("Context only:"), !text.contains("Translate:"),
              !text.contains("<think"), !text.contains("```"),
              text.range(of: #"(?im)^(?:user|assistant|partner|student|tutor)\s*:"#,
                         options: .regularExpression) == nil else { return nil }
        // Short names, interjections and numbers may be identical in both languages.
        if text.filter(\.isLetter).count >= 10, Wording.key(source) == Wording.key(text) { return nil }
        if !["zh-Hans", "yue", "ja"].contains(target),
           text.range(of: #"[\p{Han}\p{Hiragana}\p{Katakana}]{2,}"#, options: .regularExpression) != nil {
            return nil
        }
        let digits = text.compactMap(\.wholeNumberValue)
        // Never silently change a booking number or a phone number.
        for number in source.split(whereSeparator: { !$0.isNumber }) where number.count >= 4 {
            if !digits.contains(number.compactMap(\.wholeNumberValue)) { return nil }
        }
        guard languageMatches(text, target: target) else { return nil }
        return text
    }

    static func languageMatches(_ text: String, target: String, minimumLetters: Int = 24) -> Bool {
        #if canImport(NaturalLanguage)
        // Reject confident wrong-language generations. Short fragments, names and
        // the two Chinese varieties are hard to classify reliably by language ID.
        if text.filter(\.isLetter).count >= minimumLetters, !["zh-Hans", "yue", "ja"].contains(target) {
            let detector = NLLanguageRecognizer()
            detector.processString(text)
            if let guess = detector.languageHypotheses(withMaximum: 2).max(by: { $0.value < $1.value }),
               guess.value > 0.88 {
                let code = guess.key.rawValue.components(separatedBy: "-")[0]
                if code != target && !(target == "nb" && code == "no") { return false }
            }
        }
        #endif
        return true
    }
}
