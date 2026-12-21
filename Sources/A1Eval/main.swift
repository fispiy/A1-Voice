import FluidAudio
import Foundation
import A1Core

private struct ManifestItem: Decodable {
    let id: String
    let audio: String
    let intendedText: String
    let domain: String?

    enum CodingKeys: String, CodingKey {
        case id, audio, domain
        case intendedText = "intended_text"
    }
}

private struct Prediction: Encodable {
    let id: String
    let prediction: String
    let rawTranscript: String
    let intendedText: String
    let domain: String?
    let asrMilliseconds: Int
    let cleanupMilliseconds: Int
    let status: String
    let error: String?

    enum CodingKeys: String, CodingKey {
        case id, prediction, domain
        case rawTranscript = "raw_transcript"
        case intendedText = "intended_text"
        case asrMilliseconds = "asr_ms"
        case cleanupMilliseconds = "cleanup_ms"
        case status, error
    }
}

@main
private struct A1Eval {
    static func main() async throws {
        let arguments = CommandLine.arguments
        guard arguments.count >= 3 else {
            FileHandle.standardError.write(Data("usage: a1-eval manifest.jsonl predictions.jsonl [--no-cleanup] [--profile general|email|message|notes|code]\n".utf8))
            exit(2)
        }
        let useCleanup = !arguments.contains("--no-cleanup")
        let profile: WritingProfile = {
            guard let index = arguments.firstIndex(of: "--profile"), arguments.indices.contains(index + 1),
                  let value = WritingProfile(rawValue: arguments[index + 1]), value != .automatic else { return .general }
            return value
        }()
        let input = try String(contentsOfFile: arguments[1], encoding: .utf8)
            .split(whereSeparator: \.isNewline)
            .map { try JSONDecoder().decode(ManifestItem.self, from: Data($0.utf8)) }

        let models = try await AsrModels.downloadAndLoad(version: .v3)
        let asr = AsrManager()
        try await asr.loadModels(models)

        var cleanup: LocalCleanupEngine?
        if useCleanup {
            let engine = LocalCleanupEngine()
            try await engine.prepare()
            cleanup = engine
        }

        FileManager.default.createFile(atPath: arguments[2], contents: nil)
        let output = try FileHandle(forWritingTo: URL(fileURLWithPath: arguments[2]))
        defer { try? output.close() }
        let encoder = JSONEncoder()

        for (index, item) in input.enumerated() {
            let record: Prediction
            do {
                let asrStart = ContinuousClock.now
                var state = try TdtDecoderState()
                let result = try await asr.transcribe(
                    URL(fileURLWithPath: item.audio), decoderState: &state, language: .english)
                let asrMS = milliseconds(since: asrStart)
                let cleanupStart = ContinuousClock.now
                let prediction: String
                if let cleanup {
                    prediction = try await cleanup.clean(
                        result.text, profile: profile, vocabulary: [])
                } else {
                    prediction = result.text
                }
                record = Prediction(
                    id: item.id, prediction: prediction, rawTranscript: result.text,
                    intendedText: item.intendedText, domain: item.domain,
                    asrMilliseconds: asrMS,
                    cleanupMilliseconds: useCleanup ? milliseconds(since: cleanupStart) : 0,
                    status: "ok", error: nil)
            } catch {
                record = Prediction(
                    id: item.id, prediction: "", rawTranscript: "",
                    intendedText: item.intendedText, domain: item.domain,
                    asrMilliseconds: 0, cleanupMilliseconds: 0,
                    status: "error", error: error.localizedDescription)
            }
            output.write(try encoder.encode(record))
            output.write(Data("\n".utf8))
            print("[\(index + 1)/\(input.count)] \(item.id) \(record.status)")
        }
    }

    private static func milliseconds(since start: ContinuousClock.Instant) -> Int {
        let duration = start.duration(to: .now)
        return Int(duration.components.seconds * 1_000 + duration.components.attoseconds / 1_000_000_000_000_000)
    }

}
