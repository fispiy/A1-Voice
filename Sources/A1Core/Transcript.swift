import Foundation

public struct TranscriptRecord: Identifiable, Codable {
    public let id: UUID
    public let text: String
    public let createdAt: Date
    public let application: String
    public let profile: String

    public init(id: UUID = UUID(), text: String, createdAt: Date, application: String = "Unknown", profile: String = "general") {
        self.id = id
        self.text = text
        self.createdAt = createdAt
        self.application = application
        self.profile = profile
    }
}

public enum TranscriptCleaner {
    public static func clean(_ input: String) -> String {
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
    public static func safeguard(raw: String, candidate: String) -> String {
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
    private static let ignored: Set<String> = Set([
        "um", "uh", "like", "comma", "period", "question", "mark", "exclamation",
        "new", "paragraph", "line", "sorry", "wait", "actually", "scratch", "that",
        "dot", "plus", "at"
    ]).union(Set(NumericIntegrity.numberWords))

    static func compatible(raw: String, candidate: String) -> Bool {
        let source = meaningfulWords(raw)
        let output = meaningfulWords(candidate)
        guard polarity(raw) == polarity(candidate) else { return false }

        if raw.trimmingCharacters(in: .whitespacesAndNewlines).hasSuffix("?") {
            guard candidate.trimmingCharacters(in: .whitespacesAndNewlines).hasSuffix("?") else { return false }
        }

        // Every distinct content span must survive, in its original order. This catches
        // dropped clauses, changed names, flags, and role reversals without penalizing
        // filler removal or number formatting.
        var required: [String] = []
        for word in source where !required.contains(word) { required.append(word) }
        var cursor = output.startIndex
        for word in required {
            guard let match = output[cursor...].firstIndex(of: word) else { return false }
            cursor = output.index(after: match)
        }
        return true
    }

    private static func meaningfulWords(_ text: String) -> [String] {
        let normalized = text.lowercased()
            .replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: "can't", with: "can not")
            .replacingOccurrences(of: "cannot", with: "can not")
            .replacingOccurrences(of: "won't", with: "will not")
            .replacingOccurrences(of: "$", with: " dollars ")
            .replacingOccurrences(of: "%", with: " percent ")
        let pattern = #"--[a-z0-9-]+|[\p{L}]+"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let range = NSRange(normalized.startIndex..<normalized.endIndex, in: normalized)
        return regex.matches(in: normalized, range: range).compactMap { match in
            guard let range = Range(match.range, in: normalized) else { return nil }
            let word = String(normalized[range])
            return ignored.contains(word) ? nil : word
        }
    }

    private static func polarity(_ text: String) -> [String] {
        let normalized = text.lowercased()
            .replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: "can't", with: "can not")
            .replacingOccurrences(of: "cannot", with: "can not")
            .replacingOccurrences(of: "won't", with: "will not")
        return normalized.split(whereSeparator: { !$0.isLetter }).map(String.init)
            .filter { ["not", "never", "no", "without", "unless", "except"].contains($0) }
    }
}

enum NumericIntegrity {
    private static let small: [String: Int] = [
        "zero": 0, "oh": 0, "one": 1, "two": 2, "three": 3, "four": 4,
        "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9,
        "ten": 10, "eleven": 11, "twelve": 12, "thirteen": 13,
        "fourteen": 14, "fifteen": 15, "sixteen": 16, "seventeen": 17,
        "eighteen": 18, "nineteen": 19, "twenty": 20, "thirty": 30,
        "forty": 40, "fifty": 50, "sixty": 60, "seventy": 70,
        "eighty": 80, "ninety": 90
    ]
    private static let digits: [String: String] = [
        "zero": "0", "oh": "0", "one": "1", "two": "2", "three": "3",
        "four": "4", "five": "5", "six": "6", "seven": "7", "eight": "8", "nine": "9"
    ]
    static var numberWords: [String] { Array(small.keys) + ["hundred", "thousand", "point", "minus", "negative", "plus", "positive"] }

    static func compatible(raw: String, candidate: String) -> Bool {
        let source = values(raw)
        let output = values(candidate)
        guard !source.isEmpty || !output.isEmpty else { return units(raw) == units(candidate) }
        guard !source.isEmpty, !output.isEmpty else { return false }

        let expected = correctedValues(raw) ?? source
        let phoneLike = spokenDigitRunLength(raw) >= 7
        let valuesMatch = expected == output || (phoneLike && expected.joined() == output.joined())
        guard valuesMatch else { return false }

        let sourceUnits = units(raw)
        let outputUnits = units(candidate)
        if correctedValues(raw) != nil {
            return outputUnits.count <= sourceUnits.count && outputUnits.allSatisfy(sourceUnits.contains)
        }
        return sourceUnits == outputUnits
    }

    static func values(_ text: String) -> [String] {
        let normalized = text.lowercased()
            .replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: #"(?<=\d)-(?=\d)"#, with: "", options: .regularExpression)
        let pattern = #"\d+(?:\.\d+)*|[\p{L}]+|[+-]"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let range = NSRange(normalized.startIndex..<normalized.endIndex, in: normalized)
        let tokens = regex.matches(in: normalized, range: range).compactMap { match -> String? in
            guard let range = Range(match.range, in: normalized) else { return nil }
            return String(normalized[range])
        }

        var result: [String] = []
        var index = 0
        var pendingSign = ""
        while index < tokens.count {
            let token = tokens[index]
            if token == "+" || token == "-" {
                pendingSign = token
                index += 1
                continue
            }
            if token.first?.isNumber == true {
                result.append(pendingSign + token)
                pendingSign = ""
                index += 1
                continue
            }
            if token == "minus" || token == "negative" || token == "plus" || token == "positive" {
                pendingSign = token == "positive" || token == "plus" ? "+" : "-"
                index += 1
                continue
            }
            guard numberWords.contains(token), token != "minus", token != "negative", token != "plus", token != "positive" else {
                pendingSign = ""
                index += 1
                continue
            }
            var words: [String] = []
            while index < tokens.count, numberWords.contains(tokens[index]),
                  !["minus", "negative", "plus", "positive"].contains(tokens[index]) {
                words.append(tokens[index])
                index += 1
            }
            if let parsed = parse(words) {
                result.append(pendingSign + parsed)
            }
            pendingSign = ""
        }
        return result
    }

    private static func parse(_ words: [String]) -> String? {
        guard !words.isEmpty else { return nil }
        if let point = words.firstIndex(of: "point") {
            let whole = parseCardinal(Array(words[..<point])) ?? "0"
            let fraction = words[words.index(after: point)...].compactMap { digits[$0] }.joined()
            return fraction.isEmpty ? nil : whole + "." + fraction
        }
        if words.count > 1, words.allSatisfy({ digits[$0] != nil }) {
            return words.compactMap { digits[$0] }.joined()
        }
        return parseCardinal(words)
    }

    private static func parseCardinal(_ words: [String]) -> String? {
        var total = 0
        var current = 0
        for word in words {
            if let value = small[word] {
                current += value
            } else if word == "hundred" {
                current = max(1, current) * 100
            } else if word == "thousand" {
                total += max(1, current) * 1_000
                current = 0
            } else {
                return nil
            }
        }
        return String(total + current)
    }

    private static func correctedValues(_ text: String) -> [String]? {
        let lower = text.lowercased()
        let cues = [" sorry ", ". wait,", ", wait,", " actually ", " scratch that "]
        guard let cue = cues.compactMap({ marker -> Range<String.Index>? in lower.range(of: marker) })
            .max(by: { $0.lowerBound < $1.lowerBound }) else { return nil }
        let before = values(String(lower[..<cue.lowerBound]))
        let after = values(String(lower[cue.upperBound...]))
        guard !before.isEmpty, !after.isEmpty else { return nil }
        return Array(before.dropLast()) + after
    }

    private static func spokenDigitRunLength(_ text: String) -> Int {
        text.lowercased().split(whereSeparator: { !$0.isLetter }).reduce(into: 0) { count, word in
            if digits[String(word)] != nil { count += 1 }
        }
    }

    private static func units(_ text: String) -> [String] {
        let normalized = text.lowercased()
            .replacingOccurrences(of: "$", with: " dollars ")
            .replacingOccurrences(of: "%", with: " percent ")
            .replacingOccurrences(of: "°", with: " degrees ")
        let recognized: Set<String> = [
            "dollars", "percent", "degrees", "am", "pm", "central", "eastern",
            "pacific", "mountain", "mb", "gb", "tb", "kb", "milliseconds", "seconds",
            "minutes", "hours", "days"
        ]
        return normalized.split(whereSeparator: { !$0.isLetter }).map {
            let value = String($0)
            return value == "dollar" ? "dollars" : value
        }.filter(recognized.contains)
    }
}
