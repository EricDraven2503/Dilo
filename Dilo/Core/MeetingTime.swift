import Foundation

/// Guard an explicit, unambiguous availability constraint. Leave dates,
/// ranges, relative times and ambiguous requests to the conversation itself.
struct MeetingTime {
    let original: String
    private let minute: Int
    private let inclusive: Bool

    init?(_ line: String) {
        let values = Wording.times(in: line)
        guard values.count == 1, let value = values.first, let range = line.range(of: value),
              let minute = Self.minutes(value, relativeTo: nil) else { return nil }
        let before = line[..<range.lowerBound].lowercased().trimmingCharacters(in: .whitespaces)
        let after = line[range.upperBound...].trimmingCharacters(in: .whitespaces)
        let earliest = before.range(of: #"(?:\b(?:not before|no earlier than|at the earliest|from|не раньше|с)|(?:can['’]t|cannot|won['’]t|busy|working|work|not free|stuck|не могу).{0,26}(?:before|until|до)|最早|最早係)$"#, options: .regularExpression) != nil ||
            after.hasPrefix("以降") || after.hasPrefix("から")
        let later = before.range(of: #"\b(?:after|после)$"#, options: .regularExpression) != nil ||
            after.hasPrefix("以后") || after.hasPrefix("之后") || after.hasPrefix("之後") || after.hasPrefix("過ぎ")
        guard (earliest || later),
              before.range(of: #"(?:until|to|and|between|can't|cannot|not|не могу|не)\s+(?:meet |go |stay |come )?(?:after|from|после|с)$"#,
                           options: .regularExpression) == nil else { return nil }
        self.original = value
        self.minute = minute
        self.inclusive = earliest
    }

    var instruction: String {
        inclusive ? "They are unavailable before \(original). Suggest a later time or ask about another detail."
                  : "Any new time must be later than \(original). Move on to another missing detail."
    }

    func conflicts(with reply: String) -> Bool {
        let values = Wording.times(in: reply)
        guard values.count == 1, let text = values.first,
              let value = Self.minutes(text, relativeTo: minute) else { return false }
        if value == minute, let echoed = MeetingTime(reply), echoed.minute == minute { return false }
        return inclusive ? value < minute : value <= minute
    }

    private static func minutes(_ text: String, relativeTo anchor: Int?) -> Int? {
        let parts = text.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
        guard var hour = parts.first else { return nil }
        let value = Wording.key(text)
        if value.hasSuffix("pm") || value.hasSuffix("am") {
            guard (1...12).contains(hour) else { return nil }
            hour = hour % 12 + (value.hasSuffix("pm") ? 12 : 0)
        } else if let anchor, anchor >= 12 * 60, (1...11).contains(hour), text.first != "0" {
            // "How about 6:30?" after a 7 pm constraint uses the same half-day.
            hour += 12
        }
        return hour * 60 + (parts.count > 1 ? parts[1] : 0)
    }
}
