import Foundation

struct TranscriptRecord: Identifiable, Codable {
    let id: UUID
    let text: String
    let createdAt: Date
    let application: String
    let profile: String

    init(id: UUID = UUID(), text: String, createdAt: Date, application: String = "Unknown", profile: String = "general") {
        self.id = id
        self.text = text
        self.createdAt = createdAt
        self.application = application
        self.profile = profile
    }
}

enum TranscriptCleaner {
    static func clean(_ input: String) -> String {
        var text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return "" }

        let replacements: [(String, String)] = [
            (#"(?i)\s+comma\b"#, ","),
            (#"(?i)\s+period\b"#, "."),
            (#"(?i)\s+question mark\b"#, "?"),
            (#"(?i)\s+exclamation (?:mark|point)\b"#, "!"),
            (#"(?i)\s+new paragraph\s+"#, "\n\n"),
            (#"(?i)\s+new line\s+"#, "\n"),
            (#"[ \t]{2,}"#, " "),
            (#"\s+([,.!?])"#, "$1")
        ]
        for (pattern, replacement) in replacements {
            text = text.replacingOccurrences(of: pattern, with: replacement, options: .regularExpression)
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Reject obvious model drift while preserving a useful deterministic fallback.
    static func safeguard(raw: String, candidate: String) -> String {
        let cleaned = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return clean(raw) }
        let rawTokens = Set(raw.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }))
        let outTokens = Set(cleaned.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }))
        let introduced = outTokens.subtracting(rawTokens)
        guard NumericIntegrity.compatible(raw: raw, candidate: cleaned),
              MeaningIntegrity.compatible(raw: raw, candidate: cleaned),
              introduced.count <= max(8, rawTokens.count / 2),
              cleaned.count < max(240, raw.count * 2) else { return clean(raw) }
        return cleaned
    }
}

enum MeaningIntegrity {
    private static let protected: Set<String> = [
        "not", "never", "no", "cannot", "can't", "cant", "won't", "wont",
        "might", "maybe", "perhaps", "think", "believe", "until", "unless",
        "before", "after", "without", "except"
    ]
    private static let ignored: Set<String> = Set([
        "um", "uh", "like", "comma", "period", "question", "mark", "new",
        "paragraph", "line", "sorry", "wait", "actually", "scratch", "that"
    ]).union(Set(NumericIntegrity.numberWords))

    static func compatible(raw: String, candidate: String) -> Bool {
        let source = words(raw)
        let output = words(candidate)
        let required = source.intersection(protected)
        guard required.isSubset(of: output) else { return false }
        let meaningful = source.subtracting(ignored)
        guard !meaningful.isEmpty else { return true }
        let retained = meaningful.intersection(output).count
        return Double(retained) / Double(meaningful.count) >= 0.4
    }

    private static func words(_ text: String) -> Set<String> {
        Set(text.lowercased().split(whereSeparator: { !$0.isLetter && $0 != "'" }).map(String.init))
    }
}

enum NumericIntegrity {
    private static let values: [String: String] = [
        "zero": "0", "oh": "0", "one": "1", "two": "2", "three": "3",
        "four": "4", "five": "5", "six": "6", "seven": "7", "eight": "8",
        "nine": "9", "ten": "10", "eleven": "11", "twelve": "12",
        "thirteen": "13", "fourteen": "14", "fifteen": "15", "sixteen": "16",
        "seventeen": "17", "eighteen": "18", "nineteen": "19", "twenty": "20",
        "thirty": "30", "forty": "40", "fifty": "50", "sixty": "60",
        "seventy": "70", "eighty": "80", "ninety": "90"
    ]
    static var numberWords: [String] { Array(values.keys) + ["point"] }

    static func compatible(raw: String, candidate: String) -> Bool {
        let source = numericPieces(raw)
        let output = numericPieces(candidate)
        guard !source.isEmpty || !output.isEmpty else { return true }
        guard !source.isEmpty, !output.isEmpty else { return false }
        let lower = raw.lowercased()
        let correction = ["sorry", "wait", "scratch that", "no,", "actually"]
            .contains(where: lower.contains)
        let sourceUnits = units(raw)
        let outputUnits = units(candidate)
        guard signs(raw) == signs(candidate),
              sourceUnits == outputUnits || (correction && outputUnits.count <= sourceUnits.count
                  && outputUnits.allSatisfy(sourceUnits.contains)) else { return false }
        let sourceDigits = source.joined()
        let outputDigits = output.joined()
        if sourceDigits == outputDigits { return true }

        guard correction, outputDigits.last == sourceDigits.last else { return false }
        var searchStart = sourceDigits.startIndex
        for value in outputDigits {
            guard let match = sourceDigits[searchStart...].firstIndex(of: value) else { return false }
            searchStart = sourceDigits.index(after: match)
        }
        return true
    }

    static func numericPieces(_ text: String) -> [String] {
        text.lowercased()
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .compactMap { token in
                let value = String(token)
                if value.contains(where: \.isNumber) {
                    return String(value.filter(\.isNumber))
                }
                return values[value]
            }
    }

    private static func signs(_ text: String) -> [String] {
        let lower = text.lowercased()
        let pattern = #"(?i)\b(minus|negative|plus|positive)\s+(?=\w)|([+-])\s*(?=\d)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let range = NSRange(lower.startIndex..<lower.endIndex, in: lower)
        return regex.matches(in: lower, range: range).compactMap { match in
            guard let swiftRange = Range(match.range, in: lower) else { return nil }
            let token = String(lower[swiftRange])
            return token.contains("minus") || token.contains("negative") || token.contains("-") ? "-" : "+"
        }
    }

    private static func units(_ text: String) -> [String] {
        let normalized = text.lowercased()
            .replacingOccurrences(of: "$", with: " dollars ")
            .replacingOccurrences(of: "%", with: " percent ")
            .replacingOccurrences(of: "°", with: " degrees ")
        return normalized
            .split(whereSeparator: { !$0.isLetter })
            .map { $0 == "dollar" ? "dollars" : String($0) }
            .filter { ["dollars", "percent", "degrees", "am", "pm", "central", "eastern", "pacific", "mountain"].contains($0) }
    }
}
