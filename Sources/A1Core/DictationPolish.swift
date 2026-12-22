import Foundation

/// A small, inspectable pass shared by the fast path and optional model path.
/// Run after existing meaning checks. A possible fragment must remain recoverable.
public enum DictationPolish {
    public struct Result: Equatable {
        public let text: String
        public let checkEnding: Bool
        public let changedGrammar: Bool
        public var needsReview: Bool { checkEnding || changedGrammar }
    }

    // Product naming contexts only. "a one-time fee" and "a one bedroom" are ordinary prose.
    private static let brand = #"(?i)\b(called|named|branded)([ \t]+)a[ \t]+(?:one|1)(?=[ \t]*(?:[.,!?:;…]|$))"#
    private static let fullBrand = #"(?i)\b(called|named|branded)([ \t]+)a[ \t]+one[ \t]+voice\b(?![\-\w])"#
    private static let fragment = #"(?i)\b(?:and|so|because|but)\s+(?:you|we|they|I)\s+(?:don['’]t|do not|won['’]t|will not)\s+(?:have|need)\s+to[. …]*$"#
    private static let agreement = [
        (#"(?m)(^|[.!?][ \t]+)([Ii]) has\b"#, "$1$2 have"),
        (#"(?m)(^|[.!?][ \t]+)([Hh]e|[Ss]he|[Ii]t) (?:don't|don’t)\b"#, "$1$2 doesn’t"),
        (#"(?m)(^|[.!?][ \t]+)([Tt]hey|[Ww]e|[Yy]ou) was\b"#, "$1$2 were"),
        (#"(?i)\bgrammatic(?=[ \t]+(?:errors?|mistakes?)\b)"#, "grammatical"),
        (#"(?i)\btyping on (Google Docs?)\b"#, "typing in $1")
    ]

    public static func polish(raw: String, cleaned: String, english: Bool,
                              profile: WritingProfile) -> Result {
        guard english, profile != .code else {
            return Result(text: cleaned, checkEnding: false, changedGrammar: false)
        }
        let ending = raw.range(of: fragment, options: .regularExpression) != nil
        // Don't let optional cleanup infer missing words or drop the spoken tail.
        var text = ending ? raw.trimmingCharacters(in: .whitespacesAndNewlines) : cleaned
        if text.contains("://") || text.contains("`") || text.contains("@") ||
            text.contains("\"") || text.contains("“") || text.contains("”") {
            return Result(text: text, checkEnding: ending, changedGrammar: false)
        }
        text = text.replacingOccurrences(of: fullBrand, with: "$1$2A1 Voice", options: .regularExpression)
        text = text.replacingOccurrences(of: brand, with: "$1$2A1", options: .regularExpression)
        let before = text
        for (pattern, replacement) in agreement {
            text = text.replacingOccurrences(of: pattern, with: replacement, options: .regularExpression)
        }
        return Result(text: text, checkEnding: ending, changedGrammar: text != before)
    }

    /// Exact selection commands use the speech model alone. Never interpret an unknown
    /// command as a replacement. Selection edits always go through the existing review.
    public static func selectionEdit(_ selection: String, command: String) -> String? {
        guard !selection.isEmpty else { return nil }
        let key = command.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: ".!?")).lowercased()
        switch key {
        case "uppercase", "make it uppercase", "all caps":
            return selection.uppercased()
        case "lowercase", "make it lowercase":
            return selection.lowercased()
        case "fix grammar", "fix the grammar":
            let result = polish(raw: selection, cleaned: selection, english: true, profile: .general)
            return result.text == selection || result.checkEnding ? nil : result.text
        default: return nil
        }
    }
}
