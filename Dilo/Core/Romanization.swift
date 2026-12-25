import Foundation
#if canImport(Darwin)
import CoreFoundation
#endif

/// Readings are a presentation layer. Never pass a reading back to recognition,
/// evaluation, speech synthesis or the saved phrase instead of the original text.
enum Romanization {
    private static let cache: NSCache<NSString, NSString> = {
        let value = NSCache<NSString, NSString>()
        value.countLimit = 240
        value.totalCostLimit = 512 * 1024
        return value
    }()

    static func reset() { cache.removeAllObjects() }

    static func reading(_ text: String, code: String) -> String? {
        guard !text.isEmpty, ["ru", "uk", "el", "zh-Hans", "yue", "ja"].contains(code) else { return nil }
        let key = (code + "\n" + text) as NSString
        if let hit = cache.object(forKey: key) { return hit as String }
        let result: String
        switch code {
        case "ru": result = russian(text)
        case "uk", "el": result = text.applyingTransform(.toLatin, reverse: false) ?? text
        case "zh-Hans":
            // Mandarin tones are part of the reading, so keep the diacritics.
            result = text.applyingTransform(.mandarinToLatin, reverse: false) ?? text
        case "yue": result = cantonese(text, dictionary: jyutping)
        case "ja": result = japanese(text)
        default: return nil
        }
        let value = punctuation(result).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, value != text, value != punctuation(text) else { return nil }
        cache.setObject(value as NSString, forKey: key, cost: key.length * 2 + value.utf16.count * 2)
        return value
    }

    private static let cyrillic: [Character: String] = Dictionary(uniqueKeysWithValues: zip(
        Array("абвгдеёжзийклмнопрстуфхцчшщъыьэюя"),
        ["a","b","v","g","d","e","yo","zh","z","i","y","k","l","m","n","o",
         "p","r","s","t","u","f","kh","ts","ch","sh","shch","ʺ","y","ʹ","e","yu","ya"]
    ))

    private static func russian(_ text: String) -> String {
        var result = ""
        for ch in text {
            guard let lower = ch.lowercased().first, let syllable = cyrillic[lower] else {
                result.append(ch)
                continue
            }
            result += ch.isUppercase ? syllable.prefix(1).uppercased() + syllable.dropFirst() : syllable
        }
        return result
    }

    private static let jyutping: [String: String] = {
        guard let url = Bundle.main.url(forResource: "Jyutping", withExtension: "json"),
              let bytes = try? Data(contentsOf: url, options: .mappedIfSafe),
              let readings = try? JSONDecoder().decode([String: String].self, from: bytes) else { return [:] }
        return readings
    }()

    /// Prefer compounds such as 銀行 over the default reading of 行 in isolation.
    static func cantonese(_ text: String, dictionary: [String: String]) -> String {
        let letters = Array(text)
        var i = 0, output = ""
        var previousWasReading = false
        while i < letters.count {
            var found = false
            if isHan(letters[i]) {
                for length in stride(from: min(8, letters.count - i), through: 1, by: -1) {
                    if let value = dictionary[String(letters[i..<(i + length)])] {
                        appendWord(value, to: &output)
                        i += length
                        previousWasReading = true
                        found = true
                        break
                    }
                }
            }
            if !found {
                if previousWasReading && (letters[i].isNumber || letters[i].isLetter) { output += " " }
                output.append(letters[i])
                previousWasReading = false
                i += 1
            }
        }
        return punctuation(output)
    }

    private static func isHan(_ ch: Character) -> Bool {
        guard let value = ch.unicodeScalars.first?.value else { return false }
        return (0x3400...0x9fff).contains(value) || (0xf900...0xfaff).contains(value) ||
               (0x20000...0x323af).contains(value) || value == 0x3007
    }

    private static func appendWord(_ word: String, to result: inout String) {
        if let last = result.last, !last.isWhitespace, !"「『（([“".contains(last) { result += " " }
        result += word
    }

    private static func punctuation(_ text: String) -> String {
        let symbols: [Character: Character] = ["。":".", "，":",", "、":",", "！":"!", "？":"?", "：":":", "；":";"]
        var result = ""
        var after = false
        for c in text {
            if after && (c.isLetter || c.isNumber) { result.append(" ") }
            after = symbols[c] != nil
            result.append(symbols[c] ?? c)
        }
        return result
    }

    private static let japanesePhrases: [String: String] = [
        "こんにちは！今日はどんな一日でしたか？": "Konnichiwa! Kyō wa donna ichinichi deshita ka?",
        "こんにちは": "Konnichiwa", "こんばんは": "Konbanwa", "今日は": "kyō wa",
        "今日": "kyō", "明日": "ashita", "昨日": "kinō", "日本語": "nihongo",
        "日本": "Nihon", "東京": "Tōkyō", "私": "watashi", "一日": "ichinichi"
    ]

    private static func japanese(_ text: String) -> String {
        if let known = japanesePhrases[text] { return known }
        #if canImport(Darwin)
        let input = text as NSString
        let options = CFOptionFlags(kCFStringTokenizerUnitWord) | CFOptionFlags(kCFStringTokenizerAttributeLatinTranscription)
        guard let identifier = CFLocaleCreateCanonicalLocaleIdentifierFromString(kCFAllocatorDefault, "ja_JP" as CFString),
              let locale = CFLocaleCreate(kCFAllocatorDefault, identifier),
              let tokenizer = CFStringTokenizerCreate(kCFAllocatorDefault, text as CFString,
                                                      CFRangeMake(0, input.length), options, locale) else {
            return kana(text)
        }
        var result = ""
        var offset = 0
        while CFStringTokenizerAdvanceToNextToken(tokenizer).rawValue != 0 {
            let span = CFStringTokenizerGetCurrentTokenRange(tokenizer)
            guard span.location >= offset, span.length > 0, span.location + span.length <= input.length else { break }
            if span.location > offset {
                result += input.substring(with: NSRange(location: offset, length: span.location - offset))
            }
            let token = input.substring(with: NSRange(location: span.location, length: span.length))
            let latin = CFStringTokenizerCopyCurrentTokenAttribute(
                tokenizer, CFOptionFlags(kCFStringTokenizerAttributeLatinTranscription)) as? String
            let spoken: String
            if let known = japanesePhrases[token] { spoken = known }
            else if token == "は" && !result.isEmpty { spoken = "wa" }
            else if token == "へ" && !result.isEmpty { spoken = "e" }
            else if token == "を" { spoken = "o" }
            else if let latin, !latin.isEmpty && !latin.contains(where: isHan) { spoken = latin }
            else { spoken = kana(token) }
            if token.first?.isLetter == true || token.first?.isNumber == true {
                appendWord(spoken, to: &result)
            } else { result += spoken }
            offset = span.location + span.length
        }
        if offset < input.length { result += kana(input.substring(from: offset)) }
        return result
        #else
        return kana(text)
        #endif
    }

    private static func kana(_ value: String) -> String {
        // Transliterate kana only. A generic Han-to-Latin conversion would read kanji as Mandarin.
        let katakana = value.applyingTransform(.hiraganaToKatakana, reverse: false) ?? value
        return katakana.applyingTransform(StringTransform("Katakana-Latin"), reverse: false) ?? value
    }
}
