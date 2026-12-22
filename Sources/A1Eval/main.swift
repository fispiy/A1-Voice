import A1Core
import Foundation

private struct ManifestItem: Decodable {
    let id: String
    let audio: String
    let intendedText: String
    let domain: String?
    let language: String?
    enum CodingKeys: String, CodingKey {
        case id, audio, domain, language
        case intendedText = "intended_text"
    }
}

private struct Prediction: Encodable {
    let id: String
    let intendedText: String
    let domain: String?
    let rawTranscript: String
    let deterministicPrediction: String
    let modelCandidate: String?
    let prediction: String
    let cleanupDecision: String
    let requestedLanguage: String
    let detectedLanguage: String?
    let languageConfidence: Double?
    let asrMilliseconds: Int
    let deterministicMilliseconds: Int
    let veduMilliseconds: Int
    let status: String
    let error: String?

    enum CodingKeys: String, CodingKey {
        case id, prediction, domain, status, error
        case intendedText = "intended_text"
        case rawTranscript = "raw_transcript"
        case deterministicPrediction = "deterministic_prediction"
        case modelCandidate = "model_candidate"
        case cleanupDecision = "cleanup_decision"
        case requestedLanguage = "requested_language"
        case detectedLanguage = "detected_language"
        case languageConfidence = "language_confidence"
        case asrMilliseconds = "asr_ms"
        case deterministicMilliseconds = "deterministic_ms"
        case veduMilliseconds = "vedu_ms"
    }
}

@main
private struct A1Eval {
    static func main() async throws {
        let arguments = CommandLine.arguments
        guard arguments.count >= 3 else {
            FileHandle.standardError.write(Data(
                "usage: a1-eval manifest.jsonl predictions.jsonl [--no-vedu] [--profile general|email|message|notes|code] [--language auto|en|es|...]\n".utf8))
            exit(2)
        }
        let useVedu = !arguments.contains("--no-vedu") && !arguments.contains("--no-cleanup")
        let profile: WritingProfile = option("--profile", in: arguments)
            .flatMap(WritingProfile.init(rawValue:)).flatMap { $0 == .automatic ? nil : $0 } ?? .general
        let language = option("--language", in: arguments)
            .flatMap(SpeechLanguagePreference.init(rawValue:)) ?? .automatic
        let input = try String(contentsOfFile: arguments[1], encoding: .utf8)
            .split(whereSeparator: \.isNewline)
            .map { try JSONDecoder().decode(ManifestItem.self, from: Data($0.utf8)) }
        let ids = input.map(\.id)
        guard !input.isEmpty, ids.allSatisfy({ !$0.isEmpty }), Set(ids).count == ids.count else {
            throw EvaluationError.invalidManifest
        }
        guard input.allSatisfy({ item in
            item.language == nil || SpeechLanguagePreference(rawValue: item.language!) != nil
        }) else { throw EvaluationError.invalidManifest }
        let outputURL = URL(fileURLWithPath: arguments[2])
        guard !FileManager.default.fileExists(atPath: outputURL.path) else {
            throw EvaluationError.outputAlreadyExists(outputURL.path)
        }

        let asr = LocalASREngine()
        try await asr.prepare()
        var cleanup: LocalCleanupEngine?
        if useVedu {
            let engine = LocalCleanupEngine()
            try await engine.prepare()
            cleanup = engine
        }
        guard FileManager.default.createFile(atPath: outputURL.path, contents: nil) else {
            throw EvaluationError.cannotCreateOutput(outputURL.path)
        }
        let output = try FileHandle(forWritingTo: outputURL)
        defer { try? output.close() }
        let encoder = JSONEncoder()

        for (index, item) in input.enumerated() {
            let itemLanguage = item.language.flatMap(SpeechLanguagePreference.init(rawValue:)) ?? language
            let record = await evaluate(
                item, asr: asr, cleanup: cleanup, profile: profile, language: itemLanguage)
            output.write(try encoder.encode(record))
            output.write(Data("\n".utf8))
            try output.synchronize()
            print("[\(index + 1)/\(input.count)] \(item.id) \(record.status) \(record.cleanupDecision)")
        }
    }

    private static func evaluate(
        _ item: ManifestItem, asr: LocalASREngine, cleanup: LocalCleanupEngine?,
        profile: WritingProfile, language: SpeechLanguagePreference
    ) async -> Prediction {
        let asrStart = ContinuousClock.now
        let transcription: ASRTranscription
        do {
            transcription = try await asr.transcribeDetailed(
                URL(fileURLWithPath: item.audio), language: language)
        } catch {
            return Prediction(
                id: item.id, intendedText: item.intendedText, domain: item.domain,
                rawTranscript: "", deterministicPrediction: "", modelCandidate: nil,
                prediction: "", cleanupDecision: "not_run", requestedLanguage: language.rawValue,
                detectedLanguage: nil, languageConfidence: nil,
                asrMilliseconds: milliseconds(since: asrStart), deterministicMilliseconds: 0,
                veduMilliseconds: 0, status: "asr_error", error: error.localizedDescription)
        }
        let asrMS = milliseconds(since: asrStart)
        let raw = transcription.text
        let basicStart = ContinuousClock.now
        let deterministic = TranscriptCleaner.clean(raw)
        let basicMS = milliseconds(since: basicStart)

        guard !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return Prediction(
                id: item.id, intendedText: item.intendedText, domain: item.domain,
                rawTranscript: raw, deterministicPrediction: deterministic, modelCandidate: nil,
                prediction: "", cleanupDecision: "blank_asr", requestedLanguage: language.rawValue,
                detectedLanguage: transcription.detectedLanguageCode,
                languageConfidence: transcription.detectionConfidence,
                asrMilliseconds: asrMS, deterministicMilliseconds: basicMS,
                veduMilliseconds: 0, status: "blank_asr", error: A1PipelineError.noSpeech.localizedDescription)
        }

        guard transcription.allowsEnglishCleanup else {
            return Prediction(
                id: item.id, intendedText: item.intendedText, domain: item.domain,
                rawTranscript: raw, deterministicPrediction: deterministic, modelCandidate: nil,
                prediction: raw, cleanupDecision: "language_bypass", requestedLanguage: language.rawValue,
                detectedLanguage: transcription.detectedLanguageCode,
                languageConfidence: transcription.detectionConfidence,
                asrMilliseconds: asrMS, deterministicMilliseconds: basicMS,
                veduMilliseconds: 0, status: "ok", error: nil)
        }
        guard let cleanup else {
            let polished = DictationPolish.polish(
                raw: raw, cleaned: deterministic, english: true, profile: profile)
            return Prediction(
                id: item.id, intendedText: item.intendedText, domain: item.domain,
                rawTranscript: raw, deterministicPrediction: deterministic, modelCandidate: nil,
                prediction: polished.text, cleanupDecision: "deterministic_only",
                requestedLanguage: language.rawValue,
                detectedLanguage: transcription.detectedLanguageCode,
                languageConfidence: transcription.detectionConfidence,
                asrMilliseconds: asrMS, deterministicMilliseconds: basicMS,
                veduMilliseconds: 0, status: "ok", error: nil)
        }
        let veduStart = ContinuousClock.now
        do {
            let result = try await cleanup.cleanDetailed(
                raw, profile: profile, vocabulary: [], modelPolicy: .always)
            let polished = DictationPolish.polish(
                raw: raw, cleaned: result.final, english: true, profile: profile)
            return Prediction(
                id: item.id, intendedText: item.intendedText, domain: item.domain,
                rawTranscript: raw, deterministicPrediction: deterministic,
                modelCandidate: result.modelCandidate, prediction: polished.text,
                cleanupDecision: result.decision.rawValue,
                requestedLanguage: language.rawValue,
                detectedLanguage: transcription.detectedLanguageCode,
                languageConfidence: transcription.detectionConfidence,
                asrMilliseconds: asrMS, deterministicMilliseconds: basicMS,
                veduMilliseconds: milliseconds(since: veduStart), status: "ok", error: nil)
        } catch {
            return Prediction(
                id: item.id, intendedText: item.intendedText, domain: item.domain,
                rawTranscript: raw, deterministicPrediction: deterministic, modelCandidate: nil,
                prediction: raw, cleanupDecision: "vedu_error", requestedLanguage: language.rawValue,
                detectedLanguage: transcription.detectedLanguageCode,
                languageConfidence: transcription.detectionConfidence,
                asrMilliseconds: asrMS, deterministicMilliseconds: basicMS,
                veduMilliseconds: milliseconds(since: veduStart), status: "cleanup_error",
                error: error.localizedDescription)
        }
    }

    private static func option(_ name: String, in arguments: [String]) -> String? {
        guard let index = arguments.firstIndex(of: name), arguments.indices.contains(index + 1) else { return nil }
        return arguments[index + 1]
    }

    private static func milliseconds(since start: ContinuousClock.Instant) -> Int {
        let duration = start.duration(to: .now)
        return Int(duration.components.seconds * 1_000
            + duration.components.attoseconds / 1_000_000_000_000_000)
    }
}

private enum EvaluationError: LocalizedError {
    case invalidManifest
    case outputAlreadyExists(String)
    case cannotCreateOutput(String)
    var errorDescription: String? {
        switch self {
        case .invalidManifest: return "Manifest IDs must be nonempty and unique"
        case .outputAlreadyExists(let path): return "Refusing to overwrite benchmark output: \(path)"
        case .cannotCreateOutput(let path): return "Could not create benchmark output: \(path)"
        }
    }
}
