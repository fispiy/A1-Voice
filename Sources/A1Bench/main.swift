import Foundation

struct BenchmarkRecord: Decodable {
    let id: String
    let intendedText: String
    let prediction: String
    let status: String?
    let rawTranscript: String?
    let deterministicPrediction: String?

    enum CodingKeys: String, CodingKey {
        case id, prediction, status
        case intendedText = "intended_text"
        case rawTranscript = "raw_transcript"
        case deterministicPrediction = "deterministic_prediction"
    }
}

struct Metrics: Codable {
    let stage: String
    let exactMatches: Int
    let cases: Int
    let failedCases: Int
    let exactMatchRate: Double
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
            current[j + 1] = min(
                current[j] + 1,
                previous[j + 1] + 1,
                previous[j] + (left == right ? 0 : 1))
        }
        previous = current
    }
    return previous[rhs.count]
}

let arguments = CommandLine.arguments
guard arguments.count >= 2 else {
    FileHandle.standardError.write(Data("usage: a1-bench predictions.jsonl [--stage raw|basic|vedu] [--manifest manifest.jsonl]\n".utf8))
    exit(2)
}

let lines = try String(contentsOfFile: CommandLine.arguments[1], encoding: .utf8)
    .split(whereSeparator: \.isNewline)
let records = try lines.map {
    try JSONDecoder().decode(BenchmarkRecord.self, from: Data($0.utf8))
}
guard !records.isEmpty else {
    FileHandle.standardError.write(Data("benchmark contains no records\n".utf8))
    exit(2)
}
let ids = records.map(\.id)
guard Set(ids).count == ids.count, ids.allSatisfy({ !$0.isEmpty }) else {
    FileHandle.standardError.write(Data("benchmark IDs must be unique and non-empty\n".utf8))
    exit(2)
}

let stage: String = {
    guard let index = arguments.firstIndex(of: "--stage"), arguments.indices.contains(index + 1) else { return "vedu" }
    return arguments[index + 1]
}()
guard ["raw", "basic", "vedu"].contains(stage) else {
    FileHandle.standardError.write(Data("stage must be raw, basic, or vedu\n".utf8))
    exit(2)
}
if let index = arguments.firstIndex(of: "--manifest"), arguments.indices.contains(index + 1) {
    struct ManifestID: Decodable { let id: String }
    let expected = try String(contentsOfFile: arguments[index + 1], encoding: .utf8)
        .split(whereSeparator: \.isNewline)
        .map { try JSONDecoder().decode(ManifestID.self, from: Data($0.utf8)).id }
    guard expected.count == records.count, Set(expected) == Set(ids) else {
        FileHandle.standardError.write(Data("prediction IDs do not exactly match the manifest\n".utf8))
        exit(2)
    }
}

func selectedPrediction(_ record: BenchmarkRecord) -> String {
    switch stage {
    case "raw": return record.rawTranscript ?? ""
    case "basic": return record.deterministicPrediction ?? ""
    default: return record.prediction
    }
}
func stageSucceeded(_ record: BenchmarkRecord) -> Bool {
    switch stage {
    case "raw", "basic": return record.status != "asr_error"
    default: return (record.status ?? "ok") == "ok"
    }
}

let failed = records.filter { !stageSucceeded($0) }
let exact = records.filter { stageSucceeded($0) && $0.intendedText == selectedPrediction($0) }.count
let effectivePredictions = records.map {
    stageSucceeded($0) ? selectedPrediction($0) : ""
}
let edits = zip(records, effectivePredictions).reduce(0) {
    $0 + distance(Array($1.0.intendedText), Array($1.1))
}
let chars = max(1, records.reduce(0) { $0 + $1.intendedText.count })
let wordPairs = zip(records, effectivePredictions).map {
    ($0.0.intendedText.split(whereSeparator: \.isWhitespace).map(String.init),
     $0.1.split(whereSeparator: \.isWhitespace).map(String.init))
}
let wordEdits = wordPairs.reduce(0) { $0 + distance($1.0, $1.1) }
let words = max(1, wordPairs.reduce(0) { $0 + $1.0.count })
let metrics = Metrics(
    stage: stage,
    exactMatches: exact,
    cases: records.count,
    failedCases: failed.count,
    exactMatchRate: Double(exact) / Double(records.count),
    characterErrorRate: Double(edits) / Double(chars),
    wordErrorRate: Double(wordEdits) / Double(words),
    characterEdits: edits,
    wordEdits: wordEdits)
let encoder = JSONEncoder()
encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
print(String(data: try encoder.encode(metrics), encoding: .utf8)!)
