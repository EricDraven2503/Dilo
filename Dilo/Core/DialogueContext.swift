import Foundation

/// Retain the participants' own words, with the original speaker and ordering.
/// This selection only affects the next conversational turn. Assessment still
/// uses the full transcript, and language help has its own isolated prompt.
enum DialogueContext {
    // For questions about the learner, Qwen tends to take the tutor's name or
    // city as evidence. Attribute facts to the learner explicitly. Short answers
    // may only be meaningful alongside the question that prompted them.
    static func partnerFacts(_ history: [Message], question: String) -> String {
        var statements = [String]()
        for (i, line) in history.enumerated() where line.role == "user" {
            let text = line.text.replacingOccurrences(of: "\n", with: " ")
            if i > 0 && text.split(separator: " ").count <= 2 && text.count <= 16,
               history[i-1].role == "assistant", Wording.directQuestion(history[i-1].text) {
                statements.append("Previous question: " + history[i-1].text)
            }
            statements.append("They said: " + text)
        }
        return (statements + ["They ask: " + question]).joined(separator: "\n")
    }

    static func history(_ messages: [Message], tutor: TutorKind) -> [Message] {
        guard let latest = messages.last, messages.count > 1 else { return [] }
        let prior = Array(messages.dropLast())
        // Byte bounds are conservative estimates, not token counts. Allow more
        // text for MLX while limiting prefill time and the on-device KV cache.
        var budget = max(1600, (tutor == .qwen ? 10_240 : 6400) - latest.text.utf8.count)
        func cost(_ message: Message) -> Int { message.text.utf8.count + 24 }
        if prior.reduce(0, { $0 + cost($1) }) <= budget { return prior }

        // Keep the question being answered and its response together. A free
        // conversation can also start with an unprompted learner message.
        var groups = [[Int]]()
        for i in prior.indices {
            if i > 0, prior[i].role == "user", prior[i-1].role == "assistant" {
                groups[groups.count - 1].append(i)
            } else {
                groups.append([i])
            }
        }
        var kept = [Int: Message]()
        func include(_ group: [Int], limit: Int) {
            guard let first = group.first, kept[first] == nil else { return }
            let space = min(budget, limit)
            let size = group.reduce(0) { $0 + cost(prior[$1]) }
            guard size <= space || space >= 128 * group.count else { return }
            // Only shorten unusually long exchanges. Keep both ends, especially
            // corrections and questions at the end of a long message.
            for i in group {
                let message = prior[i]
                let allowance = space / group.count - 24
                var selected = message
                if size > space && message.text.utf8.count > allowance {
                    let half = (allowance - 3) / 2
                    let start = edge(message.text, bytes: half)
                    let end = edge(message.text.reversed(), bytes: half)
                    selected = Message(role: message.role, text: start + "…" + String(end.reversed()))
                }
                kept[i] = selected
                budget -= cost(selected)
            }
        }
        include(groups[groups.count - 1], limit: budget / 3)
        include(groups[0], limit: min(900, budget / 4))
        let query = keywords(latest.text)
        let candidates = groups.filter { kept[$0[0]] == nil }.map { group -> ([Int], Int) in
            var score = 0
            for index in group {
                let line = prior[index]
                let overlap = query.intersection(keywords(line.text)).count
                score += overlap * (line.role == "user" ? 5 : 2)
                if line.role == "user", important(line.text) { score += 3 }
            }
            return (group, score)
        }
        let reserve = budget / 2
        for (group, score) in candidates.sorted(by: {
            $0.1 == $1.1 ? $0.0[0] > $1.0[0] : $0.1 > $1.1
        }) where score > 0 && budget > reserve {
            include(group, limit: min(1050, budget - reserve))
        }
        for group in groups.reversed() {
            include(group, limit: 1500)
        }
        return kept.keys.sorted().compactMap { kept[$0] }
    }

    private static func edge<S: Sequence>(_ characters: S, bytes: Int) -> String where S.Element == Character {
        var result = ""
        for character in characters {
            guard result.utf8.count + character.utf8.count <= bytes else { break }
            result.append(character)
        }
        return result
    }

    private static func important(_ text: String) -> Bool {
        text.range(of: #"(?i)\b(my name|call me|i live|i'm from|actually|instead|mistake|i meant|allergic|can't|budget|prefer|меня зовут|я живу|вместо|точнее|аллергия)\b|我叫|我住|我個名|更正|其實|其实|過敏|过敏|私の名前|と申します|住んで|訂正|アレルギー"#,
                   options: .regularExpression) != nil || !Wording.times(in: text).isEmpty
    }

    private static func keywords(_ text: String) -> Set<String> {
        let ignored: Set<String> = ["what","where","how","when","and","did","have","you","the","was","are","that","for","remember","как","что","мне","это"]
        var terms = Set<String>()
        for word in text.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }) {
            if word.range(of: #"[\p{Han}\p{Hiragana}\p{Katakana}]"#, options: .regularExpression) != nil {
                for (a, b) in zip(word, word.dropFirst()) { terms.insert(String([a,b])) }
            } else if word.count >= 3 && !ignored.contains(String(word)) {
                terms.insert(String(word))
            }
        }
        return terms
    }
}
