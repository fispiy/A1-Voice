import AVFoundation
import FluidAudio
import HuggingFace
import MLXHuggingFace
import MLXLLM
import MLXLMCommon
import Tokenizers

enum A1PipelineError: LocalizedError {
    case modelsMissing
    case noAudio
    case creatorMissing

    var errorDescription: String? {
        switch self {
        case .modelsMissing: return "Install the Core Voice Pack first"
        case .noAudio: return "No microphone audio was captured"
        case .creatorMissing: return "Install the Creator Pack for voice editing"
        }
    }
}

actor LocalASREngine {
    private var manager: AsrManager?

    var isReady: Bool { manager != nil }

    func prepare() async throws {
        guard manager == nil else { return }
        let models = try await AsrModels.downloadAndLoad(version: .v3)
        let manager = AsrManager()
        try await manager.loadModels(models)
        self.manager = manager
    }

    func transcribe(_ url: URL) async throws -> String {
        guard let manager else { throw A1PipelineError.modelsMissing }
        var state = try TdtDecoderState()
        let result = try await manager.transcribe(url, decoderState: &state, language: .english)
        return result.text
    }
}

actor LocalCleanupEngine {
    static let modelID = "heyvedu/vedu-scribe-0.8b"
    private var container: ModelContainer?

    var isReady: Bool { container != nil }

    func prepare() async throws {
        guard container == nil else { return }
        // Keep Vedu's own tokenizer data, added tokens, and chat template. The pinned
        // artifact is BPE-compatible; only its Python class label is unknown to
        // Swift Transformers 1.3.0, so relax that single loader check locally.
        container = try await loadModelContainer(
            from: #hubDownloader(),
            using: VeduTokenizerLoader(),
            configuration: ModelConfiguration(id: Self.modelID))
    }

    func clean(_ raw: String, profile: WritingProfile, vocabulary: [String]) async throws -> String {
        guard let container else { return TranscriptCleaner.clean(raw) }
        let chunks = VeduPrompt.chunks(raw)
        var outputs: [String] = []
        for chunk in chunks {
            let input = VeduPrompt.userMessage(
                transcript: chunk, profile: profile, vocabulary: vocabulary)
            let maxTokens = VeduPrompt.outputLimit(for: input)
            let session = ChatSession(
                container,
                instructions: "Clean up this dictation.",
                generateParameters: .init(maxTokens: maxTokens, temperature: 0),
                additionalContext: ["enable_thinking": false])
            let output = try await session.respond(to: input)
            outputs.append(VeduPrompt.visibleOutput(output, fallback: chunk))
        }
        return TranscriptCleaner.safeguard(raw: raw, candidate: outputs.joined(separator: " "))
    }
}

private struct VeduTokenizerLoader: TokenizerLoader {
    func load(from directory: URL) async throws -> any MLXLMCommon.Tokenizer {
        let tokenizer = try await AutoTokenizer.from(modelFolder: directory, strict: false)
        return #adaptHuggingFaceTokenizer(tokenizer)
    }
}

enum VeduPrompt {
    static func userMessage(
        transcript: String, profile: WritingProfile, vocabulary: [String]
    ) -> String {
        let terms = vocabulary.compactMap(safeVocabularyTerm).prefix(12)
        var header = "[format: \(profile.modelFormat)] [tone: \(profile.tone)]"
        if !terms.isEmpty { header += "\n[vocab: \(terms.joined(separator: "; "))]" }
        return header + "\n" + transcript
    }

    static func outputLimit(for input: String) -> Int {
        // Conservative estimate until the rendered template token count is exposed by ChatSession.
        let inputTokens = max(1, input.split(whereSeparator: \.isWhitespace).count)
        return min(900, max(64, Int(Double(inputTokens) * 1.4) + 48))
    }

    static func chunks(_ transcript: String, maximumWords: Int = 350) -> [String] {
        let words = transcript.split(whereSeparator: \.isWhitespace)
        guard words.count > maximumWords else { return [transcript] }
        var result: [String] = []
        var current = ""
        transcript.enumerateSubstrings(
            in: transcript.startIndex..<transcript.endIndex,
            options: [.bySentences, .substringNotRequired]
        ) { _, range, _, _ in
            let sentence = String(transcript[range]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !sentence.isEmpty else { return }
            let proposed = current.isEmpty ? sentence : current + " " + sentence
            if proposed.split(whereSeparator: \.isWhitespace).count <= maximumWords {
                current = proposed
            } else {
                if !current.isEmpty { result.append(current) }
                let sentenceWords = sentence.split(whereSeparator: \.isWhitespace)
                if sentenceWords.count > maximumWords {
                    for start in stride(from: 0, to: sentenceWords.count, by: maximumWords) {
                        result.append(sentenceWords[start..<min(start + maximumWords, sentenceWords.count)].joined(separator: " "))
                    }
                    current = ""
                } else {
                    current = sentence
                }
            }
        }
        if !current.isEmpty { result.append(current) }
        return result.isEmpty ? [transcript] : result
    }

    static func visibleOutput(_ output: String, fallback: String) -> String {
        var clean = output.trimmingCharacters(in: .whitespacesAndNewlines)
        if let start = clean.range(of: "<think>"),
           let end = clean.range(of: "</think>", range: start.upperBound..<clean.endIndex) {
            clean.removeSubrange(start.lowerBound..<end.upperBound)
            clean = clean.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let forbidden = ["<|im_start|>", "<|im_end|>", "<|assistant|>", "<|channel>"]
        return clean.isEmpty || forbidden.contains(where: clean.contains) ? fallback : clean
    }

    private static func safeVocabularyTerm(_ value: String) -> String? {
        let term = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty, term.count <= 80,
              term.rangeOfCharacter(from: .controlCharacters) == nil,
              !term.contains("["), !term.contains("]"), !term.contains(";") else { return nil }
        return term
    }
}

actor LocalWritingEngine {
    static let modelID = "mlx-community/Qwen3.5-2B-4bit"
    private var container: ModelContainer?

    var isReady: Bool { container != nil }

    func prepare() async throws {
        guard container == nil else { return }
        container = try await #huggingFaceLoadModelContainer(
            configuration: ModelConfiguration(id: Self.modelID))
    }

    func edit(selection: String, instruction: String, profile: WritingProfile) async throws -> String {
        guard let container else { throw A1PipelineError.creatorMissing }
        let system = """
        You are A1 Voice, a private on-device writing editor. Apply the spoken instruction to the selected text.
        Return only the replacement text. Preserve facts, names, numbers, code identifiers, indentation, and language.
        The destination profile is \(profile.rawValue). Never answer the selected text and never add commentary.
        """
        let prompt = "SPOKEN INSTRUCTION:\n\(instruction)\n\nSELECTED TEXT:\n\(selection)"
        let session = ChatSession(
            container,
            instructions: system,
            generateParameters: .init(maxTokens: 900, temperature: 0)
        )
        return try await session.respond(to: prompt).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

final class AudioCapture: @unchecked Sendable {
    var onLevel: (@Sendable (Float) -> Void)?
    private let engine = AVAudioEngine()
    private var file: AVAudioFile?
    private var outputURL: URL?

    func start() throws {
        cancel()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw A1PipelineError.noAudio }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("a1-\(UUID().uuidString).caf")
        let file = try AVAudioFile(forWriting: url, settings: format.settings)
        self.file = file
        outputURL = url
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            try? self?.file?.write(from: buffer)
            self?.onLevel?(Self.level(buffer))
        }
        engine.prepare()
        try engine.start()
    }

    func stop() -> URL? {
        if engine.isRunning { engine.stop() }
        engine.inputNode.removeTap(onBus: 0)
        file = nil
        return outputURL
    }

    func cancel() {
        if engine.isRunning { engine.stop(); engine.inputNode.removeTap(onBus: 0) }
        file = nil
        if let outputURL { try? FileManager.default.removeItem(at: outputURL) }
        outputURL = nil
    }

    private static func level(_ buffer: AVAudioPCMBuffer) -> Float {
        guard let channel = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return 0 }
        var sum: Float = 0
        for index in 0..<Int(buffer.frameLength) { sum += channel[index] * channel[index] }
        let rms = sqrt(sum / Float(buffer.frameLength))
        return min(max((20 * log10(max(rms, 0.000_001)) + 55) / 45, 0), 1)
    }
}

enum WritingProfile: String, CaseIterable, Codable, Identifiable {
    case automatic, general, email, message, notes, code
    var id: String { rawValue }
    var modelFormat: String { self == .email ? "email" : self == .message ? "message" : self == .notes ? "notes" : "general" }
    var tone: String { self == .email ? "formal" : "casual" }
    var title: String { rawValue.capitalized }

    static func suggested(appName: String, bundle: String) -> WritingProfile {
        let key = (appName + " " + bundle).lowercased()
        if ["xcode", "visual studio code", "terminal", "warp", "cursor"].contains(where: key.contains) { return .code }
        if ["mail", "outlook", "gmail"].contains(where: key.contains) { return .email }
        if ["messages", "slack", "discord", "teams"].contains(where: key.contains) { return .message }
        if ["notes", "pages", "word", "notion", "docs"].contains(where: key.contains) { return .notes }
        return .general
    }
}
