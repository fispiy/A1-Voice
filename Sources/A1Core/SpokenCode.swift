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
                              preference: SourceLanguage = .automatic,
                              editorContext: Bool = false) -> SourceLanguage? {
        guard isEditor(bundle) || editorContext else { return nil }
        let caption = title ?? ""
        let lower = caption.lowercased()
        guard !["terminal", "debug console", "output panel", "chat panel", "quick input"].contains(where: lower.contains)
        else { return nil }
        let label = caption.components(separatedBy: " — ").first?
            .components(separatedBy: " - ").first?
            .trimmingCharacters(in: CharacterSet(charactersIn: "●•* \t")) ?? ""
        let fromTitle = fromFilename(label)
        let resolved: SourceLanguage?
        if let document, !document.isEmpty {
            let scheme = URL(string: document)?.scheme
            if let scheme, scheme != "file" {
                guard editorContext else { return nil }
                resolved = fromTitle
            } else {
                let path = document.hasPrefix("file:") ? URL(string: document)?.path ?? "" : document
                guard let language = fromFilename(path), fromTitle == nil || language == fromTitle else { return nil }
                resolved = language
            }
        } else {
            if label.contains(".") && fromTitle == nil { return nil }
            resolved = fromTitle
        }
        if preference == .automatic { return resolved }
        return resolved == nil || resolved == preference ? preference : nil
    }

    private static let reservedNames = Set("as and async await break case class const continue def do else enum false fn for from func function if import in interface is let loop match mut nil none not null of or pass range return self static struct switch this throw true try type var while with yield _".split(separator: " ").map(String.init))

    public func loop(_ speech: String) -> String? {
        guard speech.count < 160 else { return nil }
        let pattern = #"(?i)^[ \t]*for[ \t]+([a-z_][a-z0-9_]*)[ \t]+in[ \t]+range(?:[ \t]+(?:of[ \t]+)?([a-z_][a-z0-9_]*|[0-9]{1,6})|\(([a-z_][a-z0-9_]*|[0-9]{1,6})\))[.:]?[ \t]*$"#
        let source = speech as NSString
        guard let re = try? NSRegularExpression(pattern: pattern),
              let match = re.firstMatch(in: speech, range: NSRange(location: 0, length: source.length)),
              match.range.length == source.length else { return nil }
        let variable = Self.spokenName(source.substring(with: match.range(at: 1)))
        let value = source.substring(with: match.range(at: match.range(at: 2).location == NSNotFound ? 3 : 2))
        let digits = ["zero":"0", "one":"1", "two":"2", "three":"3", "four":"4", "five":"5",
                      "six":"6", "seven":"7", "eight":"8", "nine":"9", "ten":"10"]
        let end = digits[value.lowercased()] ?? Self.spokenName(value)
        let reserved = Self.reservedNames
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

public struct CodeProposal: Equatable {
    public enum Kind: Equatable { case binding, inferredMap, layout, constructor, condition, legacy }
    public let text: String
    public let kind: Kind
    public let needsReview: Bool

    public func safeForEditor(language: SourceLanguage, preceding: String?) -> Bool {
        guard kind == .constructor else { return true }
        let line = (preceding ?? "").components(separatedBy: "\n").last ?? ""
        let header = line.trimmingCharacters(in: .whitespaces)
        switch language {
        case .python: return header.hasPrefix("class ") && header.hasSuffix(":")
        case .javascript, .typescript: return header.hasPrefix("class ") && header.hasSuffix("{")
        case .swift:
            return (header.hasPrefix("class ") || header.hasPrefix("struct ")) && header.hasSuffix("{")
        case .go, .rust, .automatic: return false
        }
    }
}

public extension SourceLanguage {
    /// The editor uses this API. Legacy command callers can still abstain on
    /// demonstratives, where "this ..." may be prose rather than the binding.
    func proposal(_ raw: String, preceding: String? = nil) -> CodeProposal? {
        guard self != .automatic, !raw.isEmpty, raw.count <= 180,
              !raw.contains(where: { $0.isNewline }) else { return nil }
        let speech = Self.trimSpeech(raw)
        guard !speech.isEmpty else { return nil }
        switch BindingParser.parse(speech) {
        case .binding(let intent) where !Self.structureFirst(speech):
            guard let code = render(intent) else { return nil }
            return CodeProposal(text: code, kind: intent.inferredPairs ? .inferredMap : .binding,
                                needsReview: intent.inferredPairs || intent.deictic)
        case .ambiguous where !Self.structureFirst(speech): return nil
        default:
            if let code = constructorStatement(speech, preceding: preceding) {
                return CodeProposal(text: code, kind: .constructor, needsReview: true)
            }
            if let code = conditionStatement(speech, editorSyntax: true) {
                return CodeProposal(text: code, kind: .condition, needsReview: true)
            }
            guard let code = legacyCommand(raw, preceding: preceding) else { return nil }
            let layout = code.allSatisfy { $0.isWhitespace }
            return CodeProposal(text: code, kind: layout ? .layout : .legacy,
                                needsReview: false)
        }
    }

    private static func trimSpeech(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespaces)
        if let last = s.last, ".!?".contains(last) { s.removeLast() }
        return s
    }

    private static func structureFirst(_ speech: String) -> Bool {
        let word = speech.prefix { !$0.isWhitespace }.lowercased()
        return ["if", "while", "comment", "todo"].contains(word)
    }

    func command(_ raw: String, preceding: String? = nil) -> String? {
        guard self != .automatic, raw.count <= 180 else { return nil }
        if case .binding(let intent) = BindingParser.parse(Self.trimSpeech(raw)), intent.deictic { return nil }
        // Preserve the public alpha command API for its existing clients.
        if !raw.contains(where: { $0.isNewline }),
           let old = conditionStatement(Self.trimSpeech(raw)) { return old }
        return proposal(raw, preceding: preceding)?.text
    }

    /// Parse a complete utterance only. No key events, file access or evaluator.
    private func legacyCommand(_ raw: String, preceding: String? = nil) -> String? {
        guard self != .automatic, !raw.isEmpty, raw.count <= 180,
              !raw.contains(where: { $0.isNewline }) else { return nil }
        let unit = self == .go ? "\t" : (self == .javascript || self == .typescript ? "  " : "    ")
        let context = preceding ?? ""
        let last = context.components(separatedBy: "\n").last ?? ""
        let indent = context.contains("\n") || context.count < 16
            ? String(last.prefix(while: { $0 == " " || $0 == "\t" })) : ""
        let speech = raw.trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: #"[.!?]$"#, with: "", options: .regularExpression)
        let lower = speech.lowercased()
        if ["new line", "newline", "next line"].contains(lower) { return "\n" + indent }
        if ["new line indent", "new line and indent", "newline indent"].contains(lower) {
            return "\n" + indent + unit
        }
        let split = #"(?i)[,.:]?[ \t]+new[ \t]*line(?:[ \t]+(?:and[ \t]+)?indent)?(?:[,.:]?[ \t]+|$)"#
        if let separator = speech.range(of: split, options: .regularExpression) {
            let prefix = String(speech[..<separator.lowerBound])
            let rest = String(speech[separator.upperBound...])
            guard let header = loop(prefix) else { return nil }
            let start = header + "\n" + indent + unit
            if rest.isEmpty { return start }
            guard let body = printStatement(rest) else { return nil }
            return start + body + (self == .python ? "" : "\n" + indent + "}")
        }
        if let value = loop(speech) { return value }
        if let value = printStatement(speech) { return value }
        if let value = returnStatement(speech) { return value }
        if let value = importStatement(speech) { return value }
        if let value = classStatement(speech) { return value }
        if let value = functionStatement(speech) { return value }
        if let value = callStatement(speech) { return value }
        return commentStatement(speech)
    }

    private func printStatement(_ speech: String) -> String? {
        let words = speech.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        guard words.first?.lowercased() == "print", words.count >= 2 else { return nil }
        let args = words.dropFirst().joined(separator: " ")
        let value: String
        if args.lowercased() == "hello world" {
            value = "\"Hello World\""
        } else if self == .python, words.count > 3,
                  words.suffix(2).map({ $0.lowercased() }) == ["hello", "world"],
                  let argument = bindingName(Array(words.dropFirst().dropLast(2))) {
            value = argument + ", \"Hello World\""
        } else if !words.dropFirst().contains(where: { $0.lowercased() == "and" }),
                  let spokenIdentifier = bindingName(Array(words.dropFirst())) {
            value = spokenIdentifier
        } else { return nil }
        switch self {
        case .python, .swift: return "print(\(value))"
        case .javascript, .typescript: return "console.log(\(value));"
        case .rust: return "println!(\"{}\", \(value));"
        case .go: return "fmt.Println(\(value))"
        case .automatic: return nil
        }
    }

    private func bindingName(_ words: [String]) -> String? {
        guard (1...12).contains(words.count), words.allSatisfy(BindingParser.validWord) else { return nil }
        if words.count == 1 {
            let name = Self.normalizedBindingName(Self.spokenName(words[0]))
            guard !Self.reservedNames.contains(name.lowercased()) else { return nil }
            return name
        }
        if self == .python || self == .rust { return words.map { $0.lowercased() }.joined(separator: "_") }
        return words[0].lowercased() + words.dropFirst().map {
            $0.prefix(1).uppercased() + $0.dropFirst().lowercased()
        }.joined()
    }

    private func render(_ binding: BindingIntent) -> String? {
        guard let name = bindingName(binding.words) else { return nil }
        let declaration = binding.verb
        let declares = declaration != .assign && declaration != .set
        func literal(_ text: String) -> String {
            "\"" + text.replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "\"", with: "\\\"") + "\""
        }
        func item(_ value: BindingIntent.Atom) -> String? {
            switch value {
            case .integer(let n): return String(n)
            case .boolean(let b): return self == .python ? (b ? "True" : "False") : (b ? "true" : "false")
            case .symbol(let s): return scalar(s)
            }
        }
        func integer(_ value: BindingIntent.Atom) -> Bool {
            if case .integer = value { return true }
            return false
        }
        let value: String
        switch binding.value {
        case .atom(let a):
            guard let rendered = item(a) else { return nil }
            value = rendered
        case .quoted(let s): value = literal(s)
        case .binary(let a, let op, let b):
            guard let x = item(a), let y = item(b) else { return nil }
            value = "\(x) \(op) \(y)"
        case .sequence(let items):
            let rendered = items.compactMap(item)
            guard items.count == rendered.count else { return nil }
            let elements = rendered.joined(separator: ", ")
            switch self {
            case .rust: value = "vec![\(elements)]"
            case .go:
                guard items.allSatisfy(integer) else { return nil }
                value = "[]int{\(elements)}"
            default: value = "[\(elements)]"
            }
        case .mapping(let pairs):
            var fields: [String] = []
            for pair in pairs {
                guard let rendered = item(pair.value) else { return nil }
                let key = literal(pair.key)
                if self == .rust { fields.append("(\(key), \(rendered))") }
                else if self == .javascript || self == .typescript {
                    // Computed property syntax avoids object-literal prototype setters.
                    fields.append(pair.key == "__proto__" ? "[\(key)]: \(rendered)" : "\(key): \(rendered)")
                } else { fields.append("\(key): \(rendered)") }
            }
            let body = fields.joined(separator: ", ")
            switch self {
            case .swift: value = "[\(body)]"
            case .rust: value = "std::collections::HashMap::from([\(body)])"
            case .go:
                guard pairs.allSatisfy({ integer($0.value) }) else { return nil }
                value = "map[string]int{\(body)}"
            default: value = "{\(body)}"
            }
        }
        switch self {
        case .python: return "\(name) = \(value)"
        case .javascript, .typescript:
            let prefix = declaration == .constant ? "const " : declaration == .mutable ? "var " : declares ? "let " : ""
            return "\(prefix)\(name) = \(value);"
        case .swift:
            let prefix = declaration == .mutable ? "var " : declares ? "let " : ""
            return "\(prefix)\(name) = \(value)"
        case .rust: return (declares ? "let " : "") + "\(name) = \(value);"
        case .go: return name + (declares ? " := " : " = ") + value
        case .automatic: return nil
        }
    }

    private func returnStatement(_ speech: String) -> String? {
        let lower = speech.lowercased()
        guard lower.hasPrefix("return "), let value = expression(String(speech.dropFirst(7))),
              !value.hasPrefix("[") else { return nil }
        return self == .python || self == .swift ? "return \(value)" : "return \(value);"
    }

    private func importStatement(_ speech: String) -> String? {
        guard self == .python else { return nil }
        let words = speech.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        if words.count == 2, words[0].lowercased() == "import", let module = identifier(words[1]) {
            return "import \(module)"
        }
        if words.count == 4, words[0].lowercased() == "from", words[2].lowercased() == "import",
           let module = identifier(words[1]), let symbol = identifier(words[3]) {
            return "from \(module) import \(symbol)"
        }
        return nil
    }

    private func classStatement(_ speech: String) -> String? {
        let lower = speech.lowercased()
        let prefix: String
        if lower.hasPrefix("define class ") { prefix = "define class " }
        else if lower.hasPrefix("class ") { prefix = "class " }
        else { return nil }
        guard let name = typeName(String(speech.dropFirst(prefix.count))) else { return nil }
        switch self {
        case .python: return "class \(name):"
        case .javascript, .typescript, .swift: return "class \(name) {"
        case .rust: return "struct \(name) {"
        case .go: return "type \(name) struct {"
        case .automatic: return nil
        }
    }

    private func constructorStatement(_ speech: String, preceding: String?) -> String? {
        let lower = speech.lowercased()
        guard ["define self init", "define init", "self init", "constructor",
               "define constructor"].contains(lower) else { return nil }
        let prefix = structuralBodyPrefix(preceding)
        switch self {
        case .python: return prefix + "def __init__(self):"
        case .javascript, .typescript: return prefix + "constructor() {"
        case .swift: return prefix + "init() {"
        case .rust: return prefix + "fn new() -> Self {"
        case .go:
            guard let name = enclosingTypeName(preceding) else { return nil }
            return prefix + "func New\(name)() *\(name) {"
        case .automatic: return nil
        }
    }

    private func functionStatement(_ speech: String) -> String? {
        let lower = speech.lowercased()
        guard lower.hasPrefix("function ") || lower.hasPrefix("define function ") else { return nil }
        let prefix = lower.hasPrefix("define function ") ? 16 : 9
        let body = String(speech.dropFirst(prefix))
        let parts = body.components(separatedBy: " with ")
        guard parts.count <= 2, let name = identifier(parts[0]) else { return nil }
        let arguments: [String]
        if parts.count == 2 {
            arguments = parts[1]
                .replacingOccurrences(of: " and ", with: " ", options: .caseInsensitive)
                .split(whereSeparator: { $0.isWhitespace || $0 == "," })
                .compactMap { identifier(String($0)) }
            guard !arguments.isEmpty else { return nil }
        } else { arguments = [] }
        let joined = arguments.joined(separator: ", ")
        switch self {
        case .python: return "def \(name)(\(joined)):"
        case .javascript, .typescript: return "function \(name)(\(joined)) {"
        default: return nil
        }
    }

    private func callStatement(_ speech: String) -> String? {
        let lower = speech.lowercased()
        guard lower.hasPrefix("call ") else { return nil }
        let body = String(speech.dropFirst(5))
        let parts = body.components(separatedBy: " with ")
        guard parts.count <= 2, let name = identifier(parts[0]), name.lowercased() != "me" else { return nil }
        let arguments: [String]
        if parts.count == 2 {
            let raw = parts[1].replacingOccurrences(of: " and ", with: " ", options: .caseInsensitive)
            arguments = raw.split(whereSeparator: { $0.isWhitespace || $0 == "," })
                .compactMap { scalar(String($0)) }
            guard !arguments.isEmpty else { return nil }
        } else { arguments = [] }
        let call = "\(name)(\(arguments.joined(separator: ", ")))"
        return self == .javascript || self == .typescript || self == .rust || self == .go
            ? call + ";" : call
    }

    private func expression(_ source: String) -> String? {
        var text = source.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return nil }
        let lower = text.lowercased()
        for prefix in ["string ", "quote ", "quotes ", "double quote ", "double quotes "] {
            if lower.hasPrefix(prefix) {
                let content = String(text.dropFirst(prefix.count))
                    .replacingOccurrences(of: "\\", with: "\\\\")
                    .replacingOccurrences(of: "\"", with: "\\\"")
                return content.isEmpty ? nil : "\"\(content)\""
            }
        }
        let binaryOperators = [
            (" divided by ", "/"), (" multiplied by ", "*"),
            (" times ", "*"), (" plus ", "+"), (" minus ", "-"),
            (" modulo ", "%")
        ]
        for (spoken, symbol) in binaryOperators {
            if let range = text.lowercased().range(of: spoken) {
                let leftText = String(text[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
                let rightText = String(text[range.upperBound...]).trimmingCharacters(in: .whitespaces)
                guard let left = scalar(leftText), let right = scalar(rightText) else { return nil }
                return "\(left) \(symbol) \(right)"
            }
        }
        var explicitList = false
        for prefix in ["list of ", "array of ", "list ", "array "] {
            if lower.hasPrefix(prefix) {
                explicitList = true
                text = String(text.dropFirst(prefix.count))
                break
            }
        }
        text = text.replacingOccurrences(of: " and ", with: " ", options: .caseInsensitive)
        let pieces = text.split(whereSeparator: { $0.isWhitespace || $0 == "," }).map(String.init)
        let values = pieces.compactMap { scalar($0) }
        if values.count == pieces.count, values.count > 1 || explicitList {
            guard !values.isEmpty else { return nil }
            switch self {
            case .rust: return "vec![\(values.joined(separator: ", "))]"
            case .go:
                guard values.allSatisfy({ Int($0) != nil }) else { return nil }
                return "[]int{\(values.joined(separator: ", "))}"
            default: return "[\(values.joined(separator: ", "))]"
            }
        }
        if pieces.count == 1 { return scalar(pieces[0]) }
        return nil
    }

    private func conditionStatement(_ speech: String, editorSyntax: Bool = false) -> String? {
        let lower = speech.lowercased()
        let keyword: String
        if lower.hasPrefix("if ") { keyword = "if" }
        else if lower.hasPrefix("while ") { keyword = "while" }
        else { return nil }
        let body = String(speech.dropFirst(keyword.count + 1))
        let operators = [
            (" not equals ", "!="), (" does not equal ", "!="),
            (" greater than or equal to ", ">="), (" at least ", ">="),
            (" less than or equal to ", "<="), (" at most ", "<="),
            (" greater than ", ">"), (" less than ", "<"),
            (" equals ", "=="), (" equal to ", "==")
        ]
        for (spoken, symbol) in operators {
            if let range = body.lowercased().range(of: spoken) {
                let leftText = String(body[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
                let rightText = String(body[range.upperBound...]).trimmingCharacters(in: .whitespaces)
                guard let left = identifier(leftText), let right = expression(rightText),
                      !right.hasPrefix("[") else { return nil }
                let condition = "\(left) \(symbol) \(right)"
                if editorSyntax {
                    if self == .javascript || self == .typescript { return "\(keyword) (\(condition)) {" }
                    if self == .go && keyword == "while" { return "for \(condition) {" }
                }
                switch self {
                case .python: return "\(keyword) \(condition):"
                case .javascript, .typescript, .swift, .rust, .go:
                    return "\(keyword) \(condition) {"
                case .automatic: return nil
                }
            }
        }
        return nil
    }

    private func commentStatement(_ speech: String) -> String? {
        let lower = speech.lowercased()
        let prefix: String
        if lower.hasPrefix("comment ") { prefix = "comment " }
        else if lower.hasPrefix("todo ") { prefix = "todo " }
        else { return nil }
        let content = String(speech.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
        guard !content.isEmpty, content.count <= 140 else { return nil }
        let marker = self == .python ? "#" : "//"
        return marker + (prefix == "todo " ? " TODO: " : " ") + content
    }

    private func scalar(_ source: String) -> String? {
        let lower = source.lowercased()
        let numbers = [
            "zero": "0", "one": "1", "two": "2", "three": "3", "four": "4",
            "five": "5", "six": "6", "seven": "7", "eight": "8", "nine": "9",
            "ten": "10", "eleven": "11", "twelve": "12", "thirteen": "13",
            "fourteen": "14", "fifteen": "15", "sixteen": "16", "seventeen": "17",
            "eighteen": "18", "nineteen": "19", "twenty": "20"
        ]
        if let number = numbers[lower] { return number }
        if lower.range(of: #"^-?[0-9]+(?:\.[0-9]+)?$"#, options: .regularExpression) != nil {
            return lower
        }
        switch lower {
        case "true": return self == .python ? "True" : "true"
        case "false": return self == .python ? "False" : "false"
        case "none", "null", "nil":
            switch self {
            case .python: return "None"
            case .swift, .go: return "nil"
            case .javascript, .typescript: return "null"
            default: return nil
            }
        default: return identifier(source)
        }
    }

    private func identifier(_ source: String) -> String? {
        let words = source.trimmingCharacters(in: .whitespaces)
            .split(whereSeparator: { $0.isWhitespace }).map(String.init)
        guard !words.isEmpty, words.count <= 4,
              words.allSatisfy({ $0.range(of: #"^[A-Za-z_][A-Za-z0-9_]*$"#, options: .regularExpression) != nil }),
              !words.contains(where: { Self.reservedNames.contains($0.lowercased()) }) else { return nil }
        if words.count == 1 { return Self.spokenName(words[0]) }
        if self == .python || self == .rust {
            return words.map { $0.lowercased() }.joined(separator: "_")
        }
        return words[0].lowercased() + words.dropFirst().map {
            $0.prefix(1).uppercased() + $0.dropFirst().lowercased()
        }.joined()
    }

    private func typeName(_ source: String) -> String? {
        let words = source.trimmingCharacters(in: .whitespaces)
            .split(whereSeparator: { $0.isWhitespace }).map(String.init)
        guard !words.isEmpty, words.count <= 4,
              words.allSatisfy({ $0.range(of: #"^[A-Za-z_][A-Za-z0-9_]*$"#,
                                          options: .regularExpression) != nil }),
              !words.contains(where: { Self.reservedNames.contains($0.lowercased()) }) else {
            return nil
        }
        return words.flatMap { $0.split(separator: "_") }.map {
            $0.prefix(1).uppercased() + $0.dropFirst().lowercased()
        }.joined()
    }

    private func structuralBodyPrefix(_ preceding: String?) -> String {
        guard let preceding, !preceding.hasSuffix("\n") else { return "" }
        let line = preceding.components(separatedBy: "\n").last ?? ""
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.hasSuffix(":") || trimmed.hasSuffix("{") else { return "" }
        let indentation = String(line.prefix(while: { $0 == " " || $0 == "\t" }))
        let unit = self == .go ? "\t" : "    "
        return "\n" + indentation + unit
    }

    private func enclosingTypeName(_ preceding: String?) -> String? {
        guard let preceding,
              let expression = try? NSRegularExpression(
                pattern: #"(?im)^\s*type\s+([A-Za-z_][A-Za-z0-9_]*)\s+struct\s*\{"#),
              let match = expression.matches(
                in: preceding, range: NSRange(preceding.startIndex..., in: preceding)).last,
              let range = Range(match.range(at: 1), in: preceding) else { return nil }
        return String(preceding[range])
    }

    private static func normalizedBindingName(_ name: String) -> String {
        guard name.range(of: #"^[A-Z][a-z0-9_]*$"#, options: .regularExpression) != nil else {
            return name
        }
        return name.lowercased()
    }

    private static func spokenName(_ value: String) -> String {
        value.count == 1 ? value.lowercased() : value
    }
}
