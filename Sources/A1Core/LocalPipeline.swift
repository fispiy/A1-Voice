import AVFoundation
import FluidAudio
import HuggingFace
import MLXHuggingFace
import MLXLLM
import MLXLMCommon
import Tokenizers

public enum A1PipelineError: LocalizedError {
    case modelsMissing
    case noAudio
    case creatorMissing
    case audioWriteFailed
    case incompleteGeneration
    case promptTooLong

    public var errorDescription: String? {
        switch self {
        case .modelsMissing: return "Install the Core Voice Pack first"
        case .noAudio: return "No microphone audio was captured"
        case .creatorMissing: return "Install the Creator Pack for voice editing"
        case .audioWriteFailed: return "The recording could not be saved safely"
        case .incompleteGeneration: return "The local model stopped before the draft was complete"
        case .promptTooLong: return "This draft could not be split safely for local cleanup"
        }
    }
}

public actor LocalASREngine {
    private var manager: AsrManager?

    public init() {}
    public var isReady: Bool { manager != nil }

    public func prepare() async throws {
        guard manager == nil else { return }
        let models = try await AsrModels.downloadAndLoad(version: .v3)
        let manager = AsrManager()
        try await manager.loadModels(models)
        self.manager = manager
    }

    public func transcribe(_ url: URL) async throws -> String {
        guard let manager else { throw A1PipelineError.modelsMissing }
        var state = try TdtDecoderState()
        let result = try await manager.transcribe(url, decoderState: &state, language: .english)
        return result.text
    }
}

public actor LocalCleanupEngine {
    public static let modelID = "heyvedu/vedu-scribe-0.8b"
    public static let revision = "7dced5841c58d7d6e0118c4c123f222b35057871"
    private var container: ModelContainer?

    public init() {}

    public var isReady: Bool { container != nil }

    public func prepare() async throws {
        guard container == nil else { return }
        // Keep Vedu's own tokenizer data, added tokens, and chat template. The pinned
        // artifact is BPE-compatible; only its Python class label is unknown to
        // Swift Transformers 1.3.0, so relax that single loader check locally.
        container = try await loadModelContainer(
            from: #hubDownloader(),
            using: VeduTokenizerLoader(),
            configuration: ModelConfiguration(id: Self.modelID, revision: Self.revision))
    }

    public func clean(_ raw: String, profile: WritingProfile, vocabulary: [String]) async throws -> String {
        guard let container else { return TranscriptCleaner.clean(raw) }
        let paragraphs = raw.components(separatedBy: "\n\n")
        var cleanedParagraphs: [String] = []
        for paragraph in paragraphs {
            let chunks = try await fittedChunks(
                paragraph, profile: profile, vocabulary: vocabulary, container: container)
            var outputs: [String] = []
            for chunk in chunks {
                let input = VeduPrompt.userMessage(
                    transcript: chunk, profile: profile, vocabulary: vocabulary)
                let promptTokens = try await promptTokenCount(input, container: container)
                let maxTokens = min(900, max(16, min(
                    Int(Double(promptTokens) * 1.4) + 48,
                    1_024 - promptTokens)))
                let session = ChatSession(
                    container,
                    instructions: "Clean up this dictation.",
                    generateParameters: .init(maxTokens: maxTokens, temperature: 0),
                    additionalContext: ["enable_thinking": false])
                let output = try await completeResponse(session, input: input)
                outputs.append(VeduPrompt.visibleOutput(output, fallback: chunk))
            }
            cleanedParagraphs.append(outputs.joined(separator: " "))
        }
        return TranscriptCleaner.safeguard(raw: raw, candidate: cleanedParagraphs.joined(separator: "\n\n"))
    }

    private func promptTokenCount(_ input: String, container: ModelContainer) async throws -> Int {
        let tokenizer = await container.tokenizer
        return try tokenizer.applyChatTemplate(
            messages: [
                ["role": "system", "content": "Clean up this dictation."],
                ["role": "user", "content": input]
            ],
            tools: nil,
            additionalContext: ["enable_thinking": false]).count
    }

    private func fittedChunks(
        _ text: String, profile: WritingProfile, vocabulary: [String],
        container: ModelContainer
    ) async throws -> [String] {
        let input = VeduPrompt.userMessage(
            transcript: text, profile: profile, vocabulary: vocabulary)
        if try await promptTokenCount(input, container: container) <= 400 { return [text] }
        guard text.count > 1 else { throw A1PipelineError.promptTooLong }
        let split = VeduPrompt.splitNearMiddle(text)
        guard !split.0.isEmpty, !split.1.isEmpty else { throw A1PipelineError.promptTooLong }
        let left = try await fittedChunks(
            split.0, profile: profile, vocabulary: vocabulary, container: container)
        let right = try await fittedChunks(
            split.1, profile: profile, vocabulary: vocabulary, container: container)
        return left + right
    }
}

private struct VeduTokenizerLoader: TokenizerLoader {
    func load(from directory: URL) async throws -> any MLXLMCommon.Tokenizer {
        let tokenizer = try await AutoTokenizer.from(modelFolder: directory, strict: false)
        return #adaptHuggingFaceTokenizer(tokenizer)
    }
}

public enum VeduPrompt {
    public static func userMessage(
        transcript: String, profile: WritingProfile, vocabulary: [String]
    ) -> String {
        let terms = vocabulary.compactMap(safeVocabularyTerm).prefix(12)
        var header = "[format: \(profile.modelFormat)] [tone: \(profile.tone)]"
        if !terms.isEmpty { header += "\n[vocab: \(terms.joined(separator: "; "))]" }
        return header + "\n" + transcript
    }

    public static func outputLimit(for input: String) -> Int {
        // Conservative estimate until the rendered template token count is exposed by ChatSession.
        let inputTokens = max(1, input.split(whereSeparator: \.isWhitespace).count)
        return min(900, max(64, Int(Double(inputTokens) * 1.4) + 48))
    }

    public static func chunks(_ transcript: String, maximumWords: Int = 350) -> [String] {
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

    public static func splitNearMiddle(_ text: String) -> (String, String) {
        let middle = text.index(text.startIndex, offsetBy: text.count / 2)
        var split = middle
        for distance in 0...(text.count / 2) {
            if let left = text.index(middle, offsetBy: -distance, limitedBy: text.startIndex),
               left < text.endIndex, text[left].isWhitespace { split = left; break }
            if let right = text.index(middle, offsetBy: distance, limitedBy: text.endIndex),
               right < text.endIndex, text[right].isWhitespace { split = right; break }
        }
        let rightStart = text[split].isWhitespace ? text.index(after: split) : split
        return (
            String(text[..<split]).trimmingCharacters(in: .whitespacesAndNewlines),
            String(text[rightStart...]).trimmingCharacters(in: .whitespacesAndNewlines))
    }

    public static func visibleOutput(_ output: String, fallback: String) -> String {
        var clean = output.trimmingCharacters(in: .whitespacesAndNewlines)
        let reasoningPattern = #"(?s)<think>.*?</think>"#
        if let regex = try? NSRegularExpression(pattern: reasoningPattern) {
            while true {
                let range = NSRange(clean.startIndex..<clean.endIndex, in: clean)
                guard let match = regex.firstMatch(in: clean, range: range),
                      let swiftRange = Range(match.range, in: clean) else { break }
                clean.removeSubrange(swiftRange)
            }
            clean = clean.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let forbidden = [
            "<think>", "</think>", "<|im_start|>", "<|im_end|>",
            "<|assistant|>", "<|channel>", "<|analysis|>", "<|final|>"
        ]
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

public actor LocalWritingEngine {
    static let modelID = "mlx-community/Qwen3.5-2B-4bit"
    static let revision = "674aaa7240b91e8012fcad5d791b7dfe5ba90207"
    private var container: ModelContainer?

    public init() {}
    public var isReady: Bool { container != nil }

    public func prepare() async throws {
        guard container == nil else { return }
        container = try await #huggingFaceLoadModelContainer(
            configuration: ModelConfiguration(id: Self.modelID, revision: Self.revision))
    }

    public func edit(selection: String, instruction: String, profile: WritingProfile) async throws -> String {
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
        let output = try await completeResponse(session, input: prompt)
        let visible = VeduPrompt.visibleOutput(output, fallback: "")
        guard !visible.isEmpty else { throw A1PipelineError.incompleteGeneration }
        return profile == .code ? visible : visible.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

private func completeResponse(_ session: ChatSession, input: String) async throws -> String {
    var output = ""
    var completion: GenerateCompletionInfo?
    for try await event in session.streamDetails(to: input) {
        try Task.checkCancellation()
        switch event {
        case .chunk(let chunk): output += chunk
        case .info(let info): completion = info
        case .toolCall: throw A1PipelineError.incompleteGeneration
        }
    }
    guard let completion else { throw A1PipelineError.incompleteGeneration }
    switch completion.stopReason {
    case .stop: return output
    case .length, .cancelled: throw A1PipelineError.incompleteGeneration
    }
}

public final class AudioCapture: @unchecked Sendable {
    public var onLevel: (@Sendable (Float) -> Void)?
    private let engine = AVAudioEngine()
    private let lock = NSLock()
    private var file: AVAudioFile?
    private var outputURL: URL?
    private var writeFailed = false
    private var tapInstalled = false
    private var capturedFrames: AVAudioFramePosition = 0

    public init() { Self.removeAbandonedAudio() }

    public func start() throws {
        cancel()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw A1PipelineError.noAudio }
        let directory = try Self.scratchDirectory()
        let url = directory.appendingPathComponent("a1-\(ProcessInfo.processInfo.processIdentifier)-\(UUID().uuidString).caf")
        let file = try AVAudioFile(forWriting: url, settings: format.settings)
        lock.lock()
        self.file = file
        writeFailed = false
        capturedFrames = 0
        lock.unlock()
        outputURL = url
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            guard let self else { return }
            self.lock.lock()
            if let activeFile = self.file {
                do {
                    try activeFile.write(from: buffer)
                    self.capturedFrames += AVAudioFramePosition(buffer.frameLength)
                }
                catch { self.writeFailed = true }
            }
            self.lock.unlock()
            self.onLevel?(Self.level(buffer))
        }
        tapInstalled = true
        do {
            engine.prepare()
            try engine.start()
        } catch {
            cleanup(deleteFile: true)
            throw error
        }
    }

    public func stop() throws -> URL {
        if engine.isRunning { engine.stop() }
        if tapInstalled {
            engine.inputNode.removeTap(onBus: 0)
            tapInstalled = false
        }
        lock.lock()
        file = nil
        let failed = writeFailed
        let frames = capturedFrames
        writeFailed = false
        capturedFrames = 0
        lock.unlock()
        guard let url = outputURL else { throw A1PipelineError.noAudio }
        outputURL = nil
        if failed {
            try? FileManager.default.removeItem(at: url)
            throw A1PipelineError.audioWriteFailed
        }
        if frames == 0 {
            try? FileManager.default.removeItem(at: url)
            throw A1PipelineError.noAudio
        }
        return url
    }

    public func cancel() { cleanup(deleteFile: true) }

    private func cleanup(deleteFile: Bool) {
        if engine.isRunning { engine.stop() }
        if tapInstalled {
            engine.inputNode.removeTap(onBus: 0)
            tapInstalled = false
        }
        lock.lock()
        file = nil
        writeFailed = false
        capturedFrames = 0
        lock.unlock()
        if deleteFile, let outputURL { try? FileManager.default.removeItem(at: outputURL) }
        outputURL = nil
    }

    private static func scratchDirectory() throws -> URL {
        let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("A1Voice/Scratch", isDirectory: true)
        try FileManager.default.createDirectory(
            at: root, withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700])
        return root
    }

    private static func removeAbandonedAudio() {
        guard let directory = try? scratchDirectory(),
              let files = try? FileManager.default.contentsOfDirectory(
                at: directory, includingPropertiesForKeys: [.contentModificationDateKey]) else { return }
        let cutoff = Date().addingTimeInterval(-3_600)
        for url in files where url.lastPathComponent.hasPrefix("a1-") && url.pathExtension == "caf" {
            let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            if modified < cutoff { try? FileManager.default.removeItem(at: url) }
        }
    }

    private static func level(_ buffer: AVAudioPCMBuffer) -> Float {
        guard let channel = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return 0 }
        var sum: Float = 0
        for index in 0..<Int(buffer.frameLength) { sum += channel[index] * channel[index] }
        let rms = sqrt(sum / Float(buffer.frameLength))
        return min(max((20 * log10(max(rms, 0.000_001)) + 55) / 45, 0), 1)
    }
}

public enum WritingProfile: String, CaseIterable, Codable, Identifiable {
    case automatic, general, email, message, notes, code
    public var id: String { rawValue }
    public var modelFormat: String { self == .email ? "email" : self == .message ? "message" : self == .notes ? "notes" : "general" }
    public var tone: String { self == .email ? "formal" : "casual" }
    public var title: String { rawValue.capitalized }

    public static func suggested(appName: String, bundle: String) -> WritingProfile {
        let key = (appName + " " + bundle).lowercased()
        if ["xcode", "visual studio code", "terminal", "warp", "cursor"].contains(where: key.contains) { return .code }
        if ["mail", "outlook", "gmail"].contains(where: key.contains) { return .email }
        if ["messages", "slack", "discord", "teams"].contains(where: key.contains) { return .message }
        if ["notes", "pages", "word", "notion", "docs"].contains(where: key.contains) { return .notes }
        return .general
    }
}
