import Foundation

/// Closed grammar for an editable source file. No evaluation, subprocess, or file reads.
public enum SourceLanguage: String, CaseIterable, Identifiable, Sendable {
    case automatic = "Automatic", python = "Python", javascript = "JavaScript"
    case typescript = "TypeScript", swift = "Swift", rust = "Rust", go = "Go"
    public var id: String { rawValue }

    public static func isEditor(_ bundle: String) -> Bool {
        let editors: Set<String> = ["com.microsoft.vscode", "com.microsoft.vscodeinsiders",
            "com.todesktop.230313mzl4w4u92", "com.apple.dt.xcode", "com.sublimetext.4",
            "com.jetbrains.pycharm", "com.jetbrains.pycharm.ce", "dev.zed.zed"]
        return editors.contains(bundle.lowercased())
    }

    private static func fromFilename(_ name: String) -> SourceLanguage? {
        let ext = (name as NSString).pathExtension.lowercased()
        switch ext {
        case "py", "pyw": return .python
        case "js", "mjs", "cjs", "jsx": return .javascript
        case "ts", "tsx", "mts", "cts": return .typescript
        case "swift": return .swift
        case "rs": return .rust
        case "go": return .go
        default: return nil
        }
    }

    /// Prefer the document, accepting a conventional editor title only as a fallback.
    /// An unsupported document or contradictory filename is not evidence for a language.
    public static func detect(bundle: String, document: String?, title: String?,
                              preference: SourceLanguage = .automatic) -> SourceLanguage? {
        guard isEditor(bundle) else { return nil }
        let caption = title ?? ""
        let lower = caption.lowercased()
        guard !["terminal", "debug console", "output panel", "chat panel"].contains(where: lower.contains)
        else { return nil }
        let label = caption.components(separatedBy: " — ").first?
            .components(separatedBy: " - ").first?
            .trimmingCharacters(in: CharacterSet(charactersIn: "●•* \t")) ?? ""
        let fromTitle = fromFilename(label)
        let resolved: SourceLanguage?
        if let document, !document.isEmpty {
            if let scheme = URL(string: document)?.scheme, scheme != "file" { return nil }
            let path = document.hasPrefix("file:") ? URL(string: document)?.path ?? "" : document
            guard let language = fromFilename(path), fromTitle == nil || language == fromTitle else { return nil }
            resolved = language
        } else {
            if label.contains(".") && fromTitle == nil { return nil }
            resolved = fromTitle
        }
        if preference == .automatic { return resolved }
        return resolved == nil || resolved == preference ? preference : nil
    }

    public func loop(_ speech: String) -> String? {
        guard speech.count < 160 else { return nil }
        let pattern = #"(?i)^[ \t]*for[ \t]+([a-z_][a-z0-9_]*)[ \t]+in[ \t]+range(?:[ \t]+(?:of[ \t]+)?([a-z_][a-z0-9_]*|[0-9]{1,6})|\(([a-z_][a-z0-9_]*|[0-9]{1,6})\))[.:]?[ \t]*$"#
        let source = speech as NSString
        guard let re = try? NSRegularExpression(pattern: pattern),
              let match = re.firstMatch(in: speech, range: NSRange(location: 0, length: source.length)),
              match.range.length == source.length else { return nil }
        let variable = source.substring(with: match.range(at: 1))
        let value = source.substring(with: match.range(at: match.range(at: 2).location == NSNotFound ? 3 : 2))
        let digits = ["zero":"0", "one":"1", "two":"2", "three":"3", "four":"4", "five":"5",
                      "six":"6", "seven":"7", "eight":"8", "nine":"9", "ten":"10"]
        let end = digits[value.lowercased()] ?? value
        let reserved = Set("as and async await break case class const continue def do else enum false fn for from func function if import in interface is let loop match mut nil none not null of or pass range return self static struct switch this throw true try type var while with yield _".split(separator: " ").map(String.init))
        guard !reserved.contains(variable.lowercased()), !reserved.contains(end.lowercased()),
              variable != end, !end.hasPrefix("0") || end == "0" else { return nil }
        switch self {
        case .automatic: return nil
        case .python: return "for \(variable) in range(\(end)):"
        case .javascript, .typescript: return "for (let \(variable) = 0; \(variable) < \(end); \(variable)++) {"
        case .swift: return "for \(variable) in 0..<\(end) {"
        case .rust: return "for \(variable) in 0..\(end) {"
        case .go: return "for \(variable) := 0; \(variable) < \(end); \(variable)++ {"
        }
    }
}
