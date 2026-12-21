import FluidAudio
import Foundation
import HuggingFace
import MLXHuggingFace
import MLXLLM
import MLXLMCommon
import Tokenizers

private struct ManifestItem: Decodable {
    let id: String
    let audio: String
    let intendedText: String?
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
    let intendedText: String?
    let domain: String?
    let asrMilliseconds: Int
    let cleanupMilliseconds: Int

    enum CodingKeys: String, CodingKey {
        case id, prediction, domain
        case rawTranscript = "raw_transcript"
        case intendedText = "intended_text"
        case asrMilliseconds = "asr_ms"
        case cleanupMilliseconds = "cleanup_ms"
    }
}

@main
private struct A1Eval {
    static func main() async throws {
        let arguments = CommandLine.arguments
        guard arguments.count >= 3 else {
            FileHandle.standardError.write(Data("usage: a1-eval manifest.jsonl predictions.jsonl [--no-cleanup]\n".utf8))
            exit(2)
        }
        let useCleanup = !arguments.contains("--no-cleanup")
        let input = try String(contentsOfFile: arguments[1], encoding: .utf8)
            .split(whereSeparator: \.isNewline)
            .map { try JSONDecoder().decode(ManifestItem.self, from: Data($0.utf8)) }

        let models = try await AsrModels.downloadAndLoad(version: .v3)
        let asr = AsrManager()
        try await asr.loadModels(models)

        var cleanup: ModelContainer?
        if useCleanup {
            cleanup = try await loadModelContainer(
                from: #hubDownloader(),
                using: EvalVeduTokenizerLoader(),
                configuration: ModelConfiguration(id: "heyvedu/vedu-scribe-0.8b"))
        }

        FileManager.default.createFile(atPath: arguments[2], contents: nil)
        let output = try FileHandle(forWritingTo: URL(fileURLWithPath: arguments[2]))
        defer { try? output.close() }
        let encoder = JSONEncoder()

        for (index, item) in input.enumerated() {
            let asrStart = ContinuousClock.now
            var state = try TdtDecoderState()
            let result = try await asr.transcribe(
                URL(fileURLWithPath: item.audio), decoderState: &state, language: .english)
            let asrMS = milliseconds(since: asrStart)

            let cleanupStart = ContinuousClock.now
            let prediction: String
            if let cleanup {
                let header = controlHeader(for: item.domain)
                let session = ChatSession(
                    cleanup,
                    instructions: "Clean up this dictation.",
                    generateParameters: .init(
                        maxTokens: min(900, max(64, Int(Double(result.text.split(separator: " ").count) * 1.4) + 48)),
                        temperature: 0),
                    additionalContext: ["enable_thinking": false])
                let candidate = try await session.respond(to: header + "\n" + result.text)
                prediction = safeguard(raw: result.text, candidate: candidate)
            } else {
                prediction = result.text
            }
            let cleanupMS = useCleanup ? milliseconds(since: cleanupStart) : 0
            let record = Prediction(
                id: item.id,
                prediction: prediction,
                rawTranscript: result.text,
                intendedText: item.intendedText,
                domain: item.domain,
                asrMilliseconds: asrMS,
                cleanupMilliseconds: cleanupMS)
            output.write(try encoder.encode(record))
            output.write(Data("\n".utf8))
            print("[\(index + 1)/\(input.count)] \(item.id) \(asrMS + cleanupMS) ms")
        }
    }

    private static func milliseconds(since start: ContinuousClock.Instant) -> Int {
        let duration = start.duration(to: .now)
        return Int(duration.components.seconds * 1_000 + duration.components.attoseconds / 1_000_000_000_000_000)
    }

    private static func controlHeader(for domain: String?) -> String {
        switch domain {
        case "email": return "[format: email] [tone: formal]"
        case "personal_messaging", "work_chat": return "[format: message] [tone: casual]"
        case "docs_notes", "long_form": return "[format: notes] [tone: casual]"
        default: return "[format: general] [tone: casual]"
        }
    }

    private static func safeguard(raw: String, candidate: String) -> String {
        let clean = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return raw }
        let rawTokens = Set(raw.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }))
        let outputTokens = Set(clean.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }))
        let rawNumbers = rawTokens.filter { $0.contains(where: \.isNumber) }
        let outputNumbers = outputTokens.filter { $0.contains(where: \.isNumber) }
        guard rawNumbers == outputNumbers,
              outputTokens.subtracting(rawTokens).count <= max(8, rawTokens.count / 2),
              clean.count < max(240, raw.count * 2) else { return raw }
        return clean
    }
}

private struct EvalVeduTokenizerLoader: TokenizerLoader {
    func load(from directory: URL) async throws -> any MLXLMCommon.Tokenizer {
        let tokenizer = try await AutoTokenizer.from(modelFolder: directory, strict: false)
        return #adaptHuggingFaceTokenizer(tokenizer)
    }
}
