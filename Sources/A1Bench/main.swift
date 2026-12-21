import Foundation

struct Metrics: Codable {
    let exactMatches: Int
    let cases: Int
    let zeroEditRate: Double
    let characterErrorRate: Double
    let wordErrorRate: Double
    let characterEdits: Int
    let wordEdits: Int
}

func distance<T: Equatable>(_ lhs: [T], _ rhs: [T]) -> Int {
    var previous = Array(0...rhs.count)
    for (i, left) in lhs.enumerated() {
        var current = [i + 1] + Array(repeating: 0, count: rhs.count)
        for (j, right) in rhs.enumerated() {
            current[j + 1] = min(current[j] + 1, previous[j + 1] + 1, previous[j] + (left == right ? 0 : 1))
        }
        previous = current
    }
    return previous[rhs.count]
}

guard CommandLine.arguments.count == 3 else {
    print("Usage: a1-bench references.txt predictions.txt")
    exit(2)
}
let refs = try String(contentsOfFile: CommandLine.arguments[1], encoding: .utf8).split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
let predictions = try String(contentsOfFile: CommandLine.arguments[2], encoding: .utf8).split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
guard refs.count == predictions.count else { print("Line counts differ"); exit(2) }
let exact = zip(refs, predictions).filter { $0.0 == $0.1 }.count
let edits = zip(refs, predictions).reduce(0) { $0 + distance(Array($1.0), Array($1.1)) }
let chars = max(1, refs.reduce(0) { $0 + $1.count })
let wordPairs = zip(refs, predictions).map {
    ($0.0.split(whereSeparator: \.isWhitespace).map(String.init),
     $0.1.split(whereSeparator: \.isWhitespace).map(String.init))
}
let wordEdits = wordPairs.reduce(0) { $0 + distance($1.0, $1.1) }
let words = max(1, wordPairs.reduce(0) { $0 + $1.0.count })
let metrics = Metrics(
    exactMatches: exact,
    cases: refs.count,
    zeroEditRate: Double(exact) / Double(max(1, refs.count)),
    characterErrorRate: Double(edits) / Double(chars),
    wordErrorRate: Double(wordEdits) / Double(words),
    characterEdits: edits,
    wordEdits: wordEdits)
let encoder = JSONEncoder()
encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
let data = try encoder.encode(metrics)
print(String(data: data, encoding: .utf8)!)
