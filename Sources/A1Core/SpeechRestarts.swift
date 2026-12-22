import Foundation

/// A bounded English prose pass. Never collapse arbitrary repeated content words.
/// Call after the model's existing numeric and meaning checks, including the fast path.
public enum SpeechRestarts {
    private static let rules: [(String, String)] = [
        (#"(^|[.!?][ \t]+)(?:(?:[Uu]h+|[Uu]m+)[,.]?[ \t]+)+(?=\p{L})"#, "$1"),
        (#"(?<=\p{L}),?[ \t]+(?:(?:[Uu]h+|[Uu]m+),?[ \t]+)+(?=\p{L})"#, " "),
        (#"(?<=\p{L}),?[ \t]+(?:[Uu]h+|[Uu]m+)(?=[.!?]|$)"#, ""),
        (#"(?i)(?<![\p{L}\p{N}_-])(i|we|you|they|he|she|it|the|but|and)(?:(?:,?[ \t]+|[‐‑-])\1){1,6}(?=[ \t]+\p{L})"#, "$1"),
        (#"(?i)(?<![\p{L}\p{N}_-])(i think|i was|we should|i want to|can you)(?:,?[ \t]+\1){1,3}(?=[ \t]+\p{L})"#, "$1"),
        (#"(?i)(?<![\p{L}\p{N}_-])(maybe),[ \t]+\1(?=[.?!]|$)"#, "$1")
    ]

    public static func clean(_ text: String, english: Bool, profile: WritingProfile) -> String {
        guard english, profile != .code, text.utf8.count <= 16_384,
              !["\"", "“", "”", "‘", "`", "://", "@", "/", "\\", "_", "{", "}"].contains(where: text.contains),
              text.range(of: #"(?i)\b(?:quote|literal|verbatim|spell|word|say|said)\b|(?:^|\s)'[^']+'"#,
                         options: .regularExpression) == nil else { return text }
        guard text.range(of: #"^(?:(?:[Uu]h+|[Uu]m+)[, .!?\t]*)+$"#, options: .regularExpression) == nil else { return text }
        var result = text
        for (rule, replacement) in rules {
            result = result.replacingOccurrences(of: rule, with: replacement, options: .regularExpression)
        }
        guard result.contains(where: { $0.isLetter || $0.isNumber }) else { return text }
        if result != text,
           let original = text.first(where: \.isLetter), original.isUppercase,
           let index = result.firstIndex(where: \.isLetter), result[index].isLowercase {
            result.replaceSubrange(index...index, with: String(result[index]).uppercased())
        }
        return result
    }
}
