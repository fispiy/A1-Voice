import Foundation

// Phase 1. Parsing has no access to target language, the editor or the name renderer.
struct BindingIntent: Equatable {
    enum Verb: String { case assign, set, variable, constant, mutable, local }
    enum Atom: Equatable {
        case integer(Int), boolean(Bool), symbol(String)
    }
    struct Entry: Equatable {
        let key: String
        let value: Atom
    }
    enum Value: Equatable {
        case atom(Atom), sequence([Atom]), mapping([Entry])
        case quoted(String), binary(Atom, String, Atom)
    }
    let verb: Verb
    let words: [String]
    let value: Value
    let inferredPairs: Bool
    var deictic: Bool { words.count > 1 && words.first?.lowercased() == "this" }
}

enum BindingParser {
    typealias Atom = BindingIntent.Atom
    enum Result { case unrelated, ambiguous, binding(BindingIntent) }
    private static let numbers = "zero one two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen sixteen seventeen eighteen nineteen twenty"
        .split(separator: " ").map(String.init)
    static func validWord(_ word: String) -> Bool {
        guard let head = word.utf8.first, word.utf8.count <= 64 else { return false }
        func alpha(_ b: UInt8) -> Bool { b == 95 || (65...90).contains(b) || (97...122).contains(b) }
        return alpha(head) && word.utf8.allSatisfy { alpha($0) || (48...57).contains($0) }
    }
    private static func atom(_ word: String, symbols: Bool) -> Atom? {
        let lower = word.lowercased()
        if let n = numbers.firstIndex(of: lower) { return .integer(n) }
        if let n = Int(word), String(n) == word { return .integer(n) }
        if lower == "true" || lower == "false" { return .boolean(lower == "true") }
        guard symbols, validWord(word) else { return nil }
        return .symbol(word)
    }
    static func parse(_ speech: String) -> Result {
        guard speech.utf8.count <= 720, !speech.contains(where: { $0.isNewline }) else { return .ambiguous }
        var tokens = speech.replacingOccurrences(of: ",", with: " , ")
            .split(whereSeparator: { $0.isWhitespace }).map(String.init)
        guard !tokens.isEmpty, tokens.count <= 96 else { return .ambiguous }
        let lower = tokens.map { $0.lowercased() }
        // A leading dictionary cue followed by repeated key assignments names the result "dictionary".
        if lower.first == "dictionary" {
            let fields = lower.dropFirst().filter { $0 != "," && $0 != "and" }
            if fields.count >= 6, fields.count.isMultiple(of: 3) {
                let words = Array(fields)
                var pairs: [BindingIntent.Entry] = []
                var keys = Set<String>()
                for index in stride(from: 0, to: words.count, by: 3) {
                    let key = words[index]
                    guard words[index + 1] == "equals", validWord(key),
                          atom(key, symbols: false) == nil, keys.insert(key).inserted,
                          let value = atom(words[index + 2], symbols: false) else {
                        pairs.removeAll()
                        break
                    }
                    pairs.append(.init(key: key, value: value))
                }
                if !pairs.isEmpty {
                    return .binding(BindingIntent(verb: .assign, words: ["dictionary"],
                                                  value: .mapping(pairs), inferredPairs: false))
                }
            }
        }
        let starts: [String: BindingIntent.Verb] = ["set": .set, "let": .local, "var": .mutable,
                                                   "variable": .variable, "const": .constant]
        let verb = starts[lower[0]] ?? .assign
        let start = verb == .assign ? 0 : 1
        let separators = [["equals"], ["equal","to"], ["is","set","to"], ["="]]
            + (verb == .set ? [["to"]] : [])
        guard let sep = lower.indices.dropFirst(start).first(where: { i in
            separators.contains { lower[i...].starts(with: $0) }
        }), let marker = separators.first(where: { lower[sep...].starts(with: $0) }) else {
            return .unrelated
        }
        let name = Array(tokens[start..<sep])
        guard (1...12).contains(name.count), name.allSatisfy(validWord) else { return .ambiguous }
        tokens.removeFirst(sep + marker.count)
        guard !tokens.isEmpty else { return .ambiguous }
        func accept(_ value: BindingIntent.Value, inferred: Bool = false) -> Result {
            .binding(BindingIntent(verb: verb, words: name, value: value, inferredPairs: inferred))
        }
        let rhs = tokens.map { $0.lowercased() }
        for prefix in [["string"],["quote"],["quotes"],["double","quote"],["double","quotes"]] where rhs.starts(with: prefix) {
            let value = tokens.dropFirst(prefix.count).joined(separator: " ").replacingOccurrences(of: " ,", with: ",")
            guard !value.isEmpty, value.unicodeScalars.allSatisfy({ $0.value >= 32 }) else { return .ambiguous }
            return accept(.quoted(value))
        }
        let operators = [(["plus"], "+"), (["minus"], "-"), (["times"], "*"),
                         (["divided","by"], "/"), (["multiplied","by"], "*"), (["modulo"], "%")]
        for (op, symbol) in operators where rhs.count == op.count + 2 && rhs.dropFirst().starts(with: op) {
            guard let x = atom(tokens[0], symbols: true), let y = atom(tokens[tokens.count-1], symbols: true)
            else { return .ambiguous }
            return accept(.binary(x, symbol, y))
        }
        var cursor = 0
        if rhs.count >= 2 && ["a","an"].contains(rhs[0]) &&
            ["dictionary","map","list","array"].contains(rhs[1]) { cursor += 1 }
        let explicitMap = ["dictionary","map"].contains(rhs[cursor])
        let explicitList = ["list","array"].contains(rhs[cursor])
        if explicitMap || explicitList {
            cursor += 1
            if cursor < rhs.count && ["of","with"].contains(rhs[cursor]) { cursor += 1 }
        }
        guard cursor < rhs.count else { return .ambiguous }
        // Retain boundaries. A separator inside a pair cannot be silently moved.
        var words: [String] = []
        var boundaries: [Int] = []
        for i in cursor..<rhs.count {
            if rhs[i] == "," || rhs[i] == "and" {
                if rhs[i] == "and" && i > cursor && rhs[i-1] == "," { continue }
                guard !words.isEmpty, boundaries.last != words.count else { return .ambiguous }
                boundaries.append(words.count)
            } else { words.append(tokens[i]) }
        }
        guard !words.isEmpty, boundaries.last != words.count else { return .ambiguous }
        let literals = words.compactMap { atom($0, symbols: false) }
        if explicitList {
            let items = words.compactMap { atom($0, symbols: true) }
            guard items.count == words.count else { return .ambiguous }
            return accept(.sequence(items))
        }
        if !explicitMap {
            if words.count == 1, let item = atom(words[0], symbols: true) { return accept(.atom(item)) }
            // “dictionary A equals one two three” carries a map cue in the spoken
            // binding name but supplies no keys. Do not silently turn that conflict
            // into a list. An explicit “list” still overrides the cue.
            if name.count > 1, ["dictionary", "map"].contains(name[0].lowercased()),
               literals.count == words.count {
                return .ambiguous
            }
            if literals.count == words.count { return accept(.sequence(literals)) }
        }
        let keyed = words.count >= 4 && words[0].lowercased() == "key" && words[2].lowercased() == "value"
        let width = keyed ? 4 : 2
        guard words.count.isMultiple(of: width), boundaries.allSatisfy({ $0.isMultiple(of: width) }),
              explicitMap || keyed || words.count >= 4 else { return .ambiguous }
        var seen = Set<String>()
        var entries: [BindingIntent.Entry] = []
        for i in stride(from: 0, to: words.count, by: width) {
            if keyed && (words[i].lowercased() != "key" || words[i+2].lowercased() != "value") {
                return .ambiguous
            }
            let key = words[i + (keyed ? 1 : 0)].lowercased()
            guard validWord(key), atom(key, symbols: false) == nil, seen.insert(key).inserted,
                  let value = atom(words[i+width-1], symbols: false) else { return .ambiguous }
            entries.append(.init(key: key, value: value))
        }
        return accept(.mapping(entries), inferred: !explicitMap && !keyed)
    }
}
