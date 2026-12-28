import Foundation
#if canImport(NaturalLanguage)
import NaturalLanguage
#endif

/// Decide before appending a learner turn. The tutor must never decide whether
/// a request for help belongs to the assessment.
enum StudyInput {
    /// nil means an ordinary study turn. A source code always means isolated help.
    static func translationSource(for text: String, studying study: Language, interface: String,
                                  explicit: Bool) -> String? {
        let fallback = interface == study.id ? "und" : interface
        let entire = identify(text, study: study)
        if explicit {
            // A short phrase can be identical in both languages. A deliberate
            // request is still help, irrespective of the recognizer's guess.
            guard let entire, entire != study.id, entire != "und" else { return interface }
            return entire
        }
        if let entire, entire != study.id { return entire == "und" ? fallback : entire }

        // Dictation can join an answer and a foreign sentence. Keep the whole
        // recording out of the lesson, including the part in the study language.
        let parts = text.split { ".!?;。！？；\n".contains($0) }
        if parts.count > 1 {
            for part in parts where part.contains(where: \.isLetter) {
                if let other = identify(String(part), study: study), other != study.id {
                    return other == "und" ? fallback : other
                }
            }
        }
        return nil
    }

    private static func identify(_ text: String, study: Language) -> String? {
        let words = text.lowercased().split(whereSeparator: { !$0.isLetter }).map(String.init)
        guard let first = words.first else { return nil } // numbers and times
        func has(_ pattern: String) -> Bool { text.range(of: pattern, options: .regularExpression) != nil }
        if has(#"[\p{Hiragana}\p{Katakana}]"#) { return "ja" }
        if has(#"\p{Han}"#) {
            // 呢 occurs in both varieties. Look for characteristic constructions
            // before considering the writing system used by the course.
            if has(#"[唔冇喺咗佢哋嘅啲嚟嗰咩乜嘢畀睇攞俾喎嘞㗎]|幾多|點樣|多謝|我係|你係|點解|邊個|鍾意|返工|幾耐|呢[個份點]"#) { return "yue" }
            if has(#"怎么|怎麼|什么|我們|你們|多久|多少|我住在|请问|[吗们这]|谢谢|謝謝|哪[里儿個一座边位]|幾歲了"#) { return "zh-Hans" }
            if text.filter(\.isLetter).count >= 3 {
                let transform = StringTransform("Traditional-Simplified")
                if study != .mandarin, let traditional = text.applyingTransform(transform, reverse: true),
                   traditional != text { return "zh-Hans" }
                if study != .cantonese, let simplified = text.applyingTransform(transform, reverse: false),
                   simplified != text { return "yue" }
            }
            // Place names and many short written answers are shared.
            if study == .mandarin || study == .cantonese { return study.id }
            if study == .japanese, text.filter(\.isLetter).count <= 4 { return "ja" }
            return "zh-Hans"
        }
        if has(#"\p{Cyrillic}"#) {
            if has(#"[іІїЇєЄґҐ]"#) { return "uk" }
            return detected(text, minimum: 0.8) ?? "ru"
        }
        if has(#"\p{Greek}"#) { return "el" }
        guard has(#"\p{Latin}"#) else { return detected(text, minimum: 0.45) ?? "und" }

        // Language identification is weakest on A1 fragments. Check whole
        // words, so names like "Simone" don't match a shorter Italian word.
        let tokens = Set(words)
        let italian: Set<String> = [
            "vorrei","prenotare","tavolo","buongiorno","buonasera","arrivederci","ciao","grazie","prego",
            "scusi","scusa","stasera","domani","oggi","ieri","bene","benissimo","certo","sì","forse",
            "chiamo","abito","vivo","sono","siamo","piace","piacciono","voglio","posso","potrei",
            "puoi","potresti","devo","dovrei","capisco","capito","parlo","cerco","costa","quanto",
            "quando","dove","perché","perchè","cosa","quale","stai","faccio","hai","andare","andiamo",
            "prendo","chiama","piacere","stazione","biglietto","favore","acqua","bagno","caffè","fame",
            "treno","conto","buona","italiano","inglese","ragione","spiace","molto","anche","preferisco",
            "cerchiamo","avrei","bisogno","aiutarmi","giorno","tempo","anni","città","stanco","stanca"
        ]
        let english: Set<String> = [
            "i","my","we","you","your","he","she","they","the","this","that","there","it","what","why",
            "where","which","when","who","how","can","could","would","should","do","is","are","was",
            "have","like","want","from","with","please","thanks","thank","hello","hi","yes","okay"
        ]
        let it = tokens.intersection(italian).count
        let en = tokens.intersection(english).count
        if it > 0 && (en == 0 || it >= en) { return "it" }
        if first == "i" && ["miei","tuoi","suoi","nostri","vostri"].contains(words.dropFirst().first ?? "") { return "it" }
        if en > 0 && (english.contains(first) || en >= 2) { return "en" }
        if ["il","gli","una","uno","sono","io","non","ho","mio","mia","mi","per","vado","alla","nel","nella","quanti","dov","cosa"].contains(first),
           words.count > 1 { return "it" }
        if ["bonjour","merci","bonsoir","salut","je"].contains(first) || has(#"(?i)^j['’]aimerais\b"#) { return "fr" }
        if ["hola","gracias","quiero","quisiera","dónde"].contains(first) { return "es" }
        if ["danke","hallo","ich","guten"].contains(first) { return "de" }

        if words.count == 1 && ["ok","no"].contains(first) { return nil }
        if let guess = detected(text, minimum: words.count == 1 ? 0.9 : 0.45) { return guess }
        if study != .english { return "und" }
        #if canImport(NaturalLanguage)
        // If an entire sentence cannot be identified, err on the side of
        // help. Keep short names, places and quantities usable on their own.
        if words.count >= 3 && en == 0 { return "und" }
        #endif
        return nil
    }

    private static func detected(_ text: String, minimum: Double) -> String? {
        #if canImport(NaturalLanguage)
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        if let best = recognizer.languageHypotheses(withMaximum: 3).max(by: { $0.value < $1.value }),
           best.value >= minimum, best.key.rawValue != "und" {
            let code = best.key.rawValue.components(separatedBy: "-")[0]
            return code == "no" ? "nb" : code
        }
        #endif
        return nil
    }
}
