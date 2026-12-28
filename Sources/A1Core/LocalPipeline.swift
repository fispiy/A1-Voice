import AVFoundation
import AudioToolbox
import CoreAudio
import Darwin
import FluidAudio
import HuggingFace
import MLXHuggingFace
import MLXLLM
import MLXLMCommon
import NaturalLanguage
import Tokenizers

public enum A1PipelineError: LocalizedError {
    case modelsMissing
    case noAudio
    case creatorMissing
    case audioWriteFailed
    case incompleteGeneration
    case promptTooLong
    case noSpeech
    case invalidTranscript

    public var errorDescription: String? {
        switch self {
        case .modelsMissing: return "Install the Core Voice Pack first"
        case .noAudio: return "No microphone audio was captured"
        case .creatorMissing: return "Install the Creator Pack for voice editing"
        case .audioWriteFailed: return "The recording could not be saved safely"
        case .incompleteGeneration: return "The local model stopped before the draft was complete"
        case .promptTooLong: return "This draft could not be split safely for local cleanup"
        case .noSpeech: return "No speech was recognized"
        case .invalidTranscript: return "Speech recognition returned an incomplete decoder token; try the manual language setting"
        }
    }
}

public enum SpeechLanguagePreference: String, CaseIterable, Codable, Identifiable, Sendable {
    case automatic = "auto"
    case bulgarian = "bg", croatian = "hr", czech = "cs", danish = "da"
    case dutch = "nl", english = "en", estonian = "et", finnish = "fi"
    case french = "fr", german = "de", greek = "el", hungarian = "hu"
    case italian = "it", latvian = "lv", lithuanian = "lt", maltese = "mt"
    case polish = "pl", portuguese = "pt", romanian = "ro", slovak = "sk"
    case slovenian = "sl", spanish = "es", swedish = "sv", russian = "ru"
    case ukrainian = "uk"

    public var id: String { rawValue }
    public var title: String {
        if self == .automatic { return "Automatic (25 languages)" }
        return Locale.current.localizedString(forLanguageCode: rawValue)?.capitalized ?? rawValue.uppercased()
    }

    var fluidLanguage: Language? {
        guard self != .automatic else { return nil }
        return Language(rawValue: rawValue)
    }
}

public struct ASRTranscription: Sendable {
    public let text: String
    public let requestedLanguage: SpeechLanguagePreference
    public let detectedLanguageCode: String?
    public let detectionConfidence: Double?

    public var allowsEnglishCleanup: Bool {
        if requestedLanguage == .english { return true }
        if requestedLanguage != .automatic { return false }
        return detectedLanguageCode == "en" && (detectionConfidence ?? 0) >= 0.80
    }
}

public actor LocalASREngine {
    private var manager: AsrManager?

    public init() {}
    public var isReady: Bool { manager != nil }

    public func prepare(
        allowDownload: Bool = true,
        onProgress: (@Sendable (SpeechInstallProgress) -> Void)? = nil
    ) async throws {
        guard manager == nil else { return }
        let previousOfflineMode = ModelHub.offlineMode
        ModelHub.offlineMode = !allowDownload
        defer { ModelHub.offlineMode = previousOfflineMode }
        let models = try await AsrModels.downloadAndLoad(version: .v3) { progress in
            switch progress.phase {
            case .listing: break
            case .downloading:
                onProgress?(.transfer(progress.fractionCompleted))
            case .compiling:
                onProgress?(.preparing)
            }
        }
        onProgress?(.preparing)
        let manager = AsrManager()
        try await manager.loadModels(models)
        self.manager = manager
    }

    public func transcribe(
        _ url: URL, language: SpeechLanguagePreference = .automatic
    ) async throws -> String {
        try await transcribeDetailed(url, language: language).text
    }

    public func transcribeDetailed(
        _ url: URL, language: SpeechLanguagePreference = .automatic
    ) async throws -> ASRTranscription {
        guard let manager else { throw A1PipelineError.modelsMissing }
        var state = try TdtDecoderState()
        var result = try await manager.transcribe(
            url, decoderState: &state, language: language.fluidLanguage)
        if language == .automatic, Self.containsDecoderControlToken(result.text) {
            let firstRecognition = Self.detectLanguage(in: result.text, requested: .automatic)
            if let code = firstRecognition.code,
               let retryLanguage = SpeechLanguagePreference(rawValue: code)?.fluidLanguage {
                var retryState = try TdtDecoderState()
                let retry = try await manager.transcribe(
                    url, decoderState: &retryState, language: retryLanguage)
                if !Self.containsDecoderControlToken(retry.text) { result = retry }
            }
        }
        guard !Self.containsDecoderControlToken(result.text) else {
            throw A1PipelineError.invalidTranscript
        }
        let text = result.text
        let recognition = Self.detectLanguage(in: text, requested: language)
        return ASRTranscription(
            text: text, requestedLanguage: language,
            detectedLanguageCode: recognition.code,
            detectionConfidence: recognition.confidence)
    }

    private static func detectLanguage(
        in text: String, requested: SpeechLanguagePreference
    ) -> (code: String?, confidence: Double?) {
        guard requested == .automatic else { return (requested.rawValue, 1) }
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        guard let best = recognizer.languageHypotheses(withMaximum: 1).first else { return (nil, nil) }
        return (best.key.rawValue, best.value)
    }

    static func containsDecoderControlToken(_ text: String) -> Bool {
        ["<unk>", "<blank>", "<pad>", "<s>", "</s>"]
            .contains(where: text.lowercased().contains)
    }
}

public actor LocalCleanupEngine {
    public static let modelID = "heyvedu/vedu-scribe-0.8b"
    public static let revision = "7dced5841c58d7d6e0118c4c123f222b35057871"
    private var container: ModelContainer?

    public init() {}

    public var isReady: Bool { container != nil }

    public static func hasInstalledFiles() async -> Bool {
        await A1HubDownloader.hasCachedModel(id: modelID, revision: revision)
    }

    public func prepare(allowDownload: Bool = true) async throws {
        guard container == nil else { return }
        // Keep Vedu's own tokenizer data, added tokens, and chat template. The pinned
        // artifact is BPE-compatible; only its Python class label is unknown to
        // Swift Transformers 1.3.0, so relax that single loader check locally.
        container = try await loadModelContainer(
            from: A1HubDownloader(localFilesOnly: !allowDownload),
            using: VeduTokenizerLoader(),
            configuration: ModelConfiguration(id: Self.modelID, revision: Self.revision))
    }

    public enum Decision: String, Codable, Sendable {
        case deterministicOnly = "deterministic_only"
        case acceptedModel = "accepted_model"
        case rejectedModel = "rejected_model"
    }

    public enum ModelPolicy: Sendable { case whenNeeded, always }

    public struct Result: Sendable {
        public let deterministic: String
        public let modelCandidate: String?
        public let final: String
        public let decision: Decision
    }

    public func clean(_ raw: String, profile: WritingProfile, vocabulary: [String]) async throws -> String {
        try await cleanDetailed(
            raw, profile: profile, vocabulary: vocabulary, modelPolicy: .whenNeeded).final
    }

    /// Keep this path independent of an optional model that may still be loading.
    public nonisolated func deterministicOnly(_ raw: String) async -> String {
        TranscriptCleaner.clean(raw)
    }

    public func cleanDetailed(
        _ raw: String, profile: WritingProfile, vocabulary: [String],
        modelPolicy: ModelPolicy = .whenNeeded
    ) async throws -> Result {
        guard !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw A1PipelineError.noSpeech
        }
        let deterministic = TranscriptCleaner.clean(raw)
        guard modelPolicy == .always || CleanupRouting.shouldRunModel(on: raw) else {
            return Result(
                deterministic: deterministic, modelCandidate: nil, final: deterministic,
                decision: .deterministicOnly)
        }
        guard let container else {
            return Result(
                deterministic: deterministic, modelCandidate: nil, final: deterministic,
                decision: .deterministicOnly)
        }
        let paragraphs = raw.components(separatedBy: "\n\n")
        var cleanedParagraphs: [String] = []
        var invalidOutput = false
        for paragraph in paragraphs {
            guard !paragraph.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                cleanedParagraphs.append("")
                continue
            }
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
                if let visible = VeduPrompt.validatedVisibleOutput(output) {
                    outputs.append(visible)
                } else {
                    invalidOutput = true
                }
            }
            cleanedParagraphs.append(outputs.joined(separator: " "))
        }
        guard !invalidOutput else {
            return Result(
                deterministic: deterministic, modelCandidate: nil, final: deterministic,
                decision: .rejectedModel)
        }
        let candidate = cleanedParagraphs.joined(separator: "\n\n")
        let final = TranscriptCleaner.safeguard(raw: raw, candidate: candidate)
        return Result(
            deterministic: deterministic, modelCandidate: candidate, final: final,
            decision: final == candidate ? .acceptedModel : .rejectedModel)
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

public enum CleanupRouting {
    /// Evidence-gated fast path derived from the public 151-clip diagnostic set.
    public static func shouldRunModel(on transcript: String) -> Bool {
        let value = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return false }
        let lower = value.lowercased()
        let correctionCues = [", sorry,", " sorry,", ", i mean,", " i mean ", ", no,"]
        if correctionCues.contains(where: lower.contains) { return true }
        guard let last = value.last else { return false }
        return !".!?…".contains(last)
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

    public static func visibleOutput(
        _ output: String, fallback: String, preserveWhitespace: Bool = false
    ) -> String {
        validatedVisibleOutput(output, preserveWhitespace: preserveWhitespace) ?? fallback
    }

    public static func validatedVisibleOutput(
        _ output: String, preserveWhitespace: Bool = false
    ) -> String? {
        var clean = preserveWhitespace ? output : output.trimmingCharacters(in: .whitespacesAndNewlines)
        let reasoningPattern = #"(?s)<think>.*?</think>"#
        if let regex = try? NSRegularExpression(pattern: reasoningPattern) {
            while true {
                let range = NSRange(clean.startIndex..<clean.endIndex, in: clean)
                guard let match = regex.firstMatch(in: clean, range: range),
                      let swiftRange = Range(match.range, in: clean) else { break }
                clean.removeSubrange(swiftRange)
            }
            if !preserveWhitespace { clean = clean.trimmingCharacters(in: .whitespacesAndNewlines) }
        }
        let forbidden = [
            "<think>", "</think>", "<|im_start|>", "<|im_end|>",
            "<|assistant|>", "<|channel>", "<|analysis|>", "<|final|>"
        ]
        return clean.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || forbidden.contains(where: clean.contains) ? nil : clean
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

    public static func hasInstalledFiles() async -> Bool {
        await A1HubDownloader.hasCachedModel(id: modelID, revision: revision)
    }

    public func prepare(allowDownload: Bool = true) async throws {
        guard container == nil else { return }
        container = try await loadModelContainer(
            from: A1HubDownloader(localFilesOnly: !allowDownload),
            using: #huggingFaceTokenizerLoader(),
            configuration: ModelConfiguration(id: Self.modelID, revision: Self.revision))
    }

    public func edit(selection: String, instruction: String, profile: WritingProfile) async throws -> String {
        guard !instruction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw A1PipelineError.noSpeech
        }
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
        var visible = VeduPrompt.visibleOutput(
            output, fallback: "", preserveWhitespace: profile == .code)
        guard !visible.isEmpty else { throw A1PipelineError.incompleteGeneration }
        if profile == .code {
            visible = Self.preserveCodeBoundaries(generated: visible, original: selection)
            return visible
        }
        return visible.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func preserveCodeBoundaries(generated: String, original: String) -> String {
        let prefix = String(original.prefix { $0 == " " || $0 == "\t" })
        var result = generated
        if !prefix.isEmpty && !result.hasPrefix(prefix) { result = prefix + result }
        let endedWithNewline = original.hasSuffix("\n")
        if endedWithNewline && !result.hasSuffix("\n") { result += "\n" }
        if !endedWithNewline {
            while result.hasSuffix("\n") { result.removeLast() }
        }
        return result
    }
}

private struct A1HubDownloader: Downloader {
    let localFilesOnly: Bool
    private let client = HubClient()

    func download(
        id: String, revision: String?, matching patterns: [String], useLatest: Bool,
        progressHandler: @Sendable @escaping (Progress) -> Void
    ) async throws -> URL {
        guard let repo = Repo.ID(rawValue: id) else { throw A1PipelineError.modelsMissing }
        return try await client.downloadSnapshot(
            of: repo, revision: revision ?? "main", matching: patterns,
            localFilesOnly: localFilesOnly,
            progressHandler: { @MainActor progress in progressHandler(progress) })
    }

    static func hasCachedModel(id: String, revision: String) async -> Bool {
        do {
            let root = try await A1HubDownloader(localFilesOnly: true).download(
                id: id, revision: revision,
                matching: ["config.json", "tokenizer.json", "*.safetensors"],
                useLatest: false, progressHandler: { _ in })
            let files = FileManager.default
            guard files.fileExists(atPath: root.appendingPathComponent("config.json").path),
                  files.fileExists(atPath: root.appendingPathComponent("tokenizer.json").path),
                  let enumerator = files.enumerator(at: root, includingPropertiesForKeys: nil) else {
                return false
            }
            return enumerator.compactMap { $0 as? URL }
                .contains { $0.pathExtension == "safetensors" }
        } catch {
            return false
        }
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

public struct AudioInputDevice: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let isBluetooth: Bool
    public let isBuiltIn: Bool
    fileprivate let deviceID: AudioDeviceID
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
    private var preferredInputUID: String?

    public init() { Self.removeAbandonedAudio() }

    public static func defaultInputDeviceName() -> String {
        resolvedInputDeviceName(preferredUID: nil)
    }

    public static func inputDevices() -> [AudioInputDevice] {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(
            AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size) == noErr else { return [] }
        var ids = [AudioDeviceID](
            repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &ids) == noErr else { return [] }

        let defaultID = defaultInputDeviceID()
        return ids.compactMap { deviceID in
            var streams = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyStreams,
                mScope: kAudioDevicePropertyScopeInput,
                mElement: kAudioObjectPropertyElementMain)
            var streamSize: UInt32 = 0
            guard AudioObjectGetPropertyDataSize(deviceID, &streams, 0, nil, &streamSize) == noErr,
                  streamSize > 0,
                  let uid = stringProperty(kAudioDevicePropertyDeviceUID, deviceID: deviceID),
                  let name = stringProperty(kAudioObjectPropertyName, deviceID: deviceID) else { return nil }
            var transport = UInt32(0)
            var transportSize = UInt32(MemoryLayout<UInt32>.size)
            var transportAddress = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyTransportType,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain)
            _ = AudioObjectGetPropertyData(
                deviceID, &transportAddress, 0, nil, &transportSize, &transport)
            return AudioInputDevice(
                id: uid, name: name,
                isBluetooth: transport == kAudioDeviceTransportTypeBluetooth
                    || transport == kAudioDeviceTransportTypeBluetoothLE,
                isBuiltIn: transport == kAudioDeviceTransportTypeBuiltIn,
                deviceID: deviceID)
        }.sorted { left, right in
            if (left.deviceID == defaultID) != (right.deviceID == defaultID) {
                return left.deviceID == defaultID
            }
            return left.name.localizedCaseInsensitiveCompare(right.name) == .orderedAscending
        }
    }

    /// Automatic deliberately keeps Bluetooth headphones as output while choosing the
    /// Mac's built-in microphone. This avoids the AirPods call-profile transition that
    /// clips first words and lowers recognition quality in other dictation products too.
    public static func resolvedInputDevice(preferredUID: String?) -> AudioInputDevice? {
        let devices = inputDevices()
        if let preferredUID, let preferred = devices.first(where: { $0.id == preferredUID }) {
            return preferred
        }
        let defaultID = defaultInputDeviceID()
        let systemDefault = devices.first(where: { $0.deviceID == defaultID })
        if systemDefault?.isBluetooth == true,
           let builtIn = devices.first(where: \.isBuiltIn) {
            return builtIn
        }
        return systemDefault ?? devices.first
    }

    public static func resolvedInputDeviceName(preferredUID: String?) -> String {
        resolvedInputDevice(preferredUID: preferredUID)?.name ?? "No input device"
    }

    public func setPreferredInputDevice(uid: String?) {
        lock.lock()
        preferredInputUID = uid
        lock.unlock()
    }

    public func start() throws {
        cancel()
        engine.reset()
        let input = engine.inputNode
        lock.lock()
        let preferredUID = preferredInputUID
        lock.unlock()
        if let device = Self.resolvedInputDevice(preferredUID: preferredUID),
           let audioUnit = input.audioUnit {
            var deviceID = device.deviceID
            let status = AudioUnitSetProperty(
                audioUnit, kAudioOutputUnitProperty_CurrentDevice,
                kAudioUnitScope_Global, 0, &deviceID,
                UInt32(MemoryLayout<AudioDeviceID>.size))
            guard status == noErr else {
                throw NSError(
                    domain: NSOSStatusErrorDomain, code: Int(status),
                    userInfo: [NSLocalizedDescriptionKey: "A1 could not use \(device.name)"])
            }
        }
        let directory = try Self.scratchDirectory()
        let url = directory.appendingPathComponent("a1-\(ProcessInfo.processInfo.processIdentifier)-\(UUID().uuidString).caf")
        lock.lock()
        self.file = nil
        writeFailed = false
        capturedFrames = 0
        lock.unlock()
        outputURL = url
        // Passing nil adopts the format Core Audio supplies after the active route settles.
        // This matters for AirPods, which can change Bluetooth profile and sample format when
        // microphone capture begins while music is already playing.
        input.installTap(onBus: 0, bufferSize: 1024, format: nil) { [weak self] buffer, _ in
            guard let self else { return }
            self.lock.lock()
            do {
                if self.file == nil {
                    self.file = try AVAudioFile(forWriting: url, settings: buffer.format.settings)
                }
                if let activeFile = self.file {
                    try activeFile.write(from: buffer)
                    self.capturedFrames += AVAudioFramePosition(buffer.frameLength)
                }
            } catch {
                self.writeFailed = true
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
        let now = Date()
        for url in files where url.lastPathComponent.hasPrefix("a1-") && url.pathExtension == "caf" {
            let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            if shouldRemoveScratchFile(name: url.lastPathComponent, modified: modified, now: now) {
                try? FileManager.default.removeItem(at: url)
            }
        }
    }

    static func shouldRemoveScratchFile(name: String, modified: Date, now: Date) -> Bool {
        guard name.hasPrefix("a1-"), name.hasSuffix(".caf") else { return false }
        let components = name.split(separator: "-", maxSplits: 2)
        guard components.count == 3, let pid = pid_t(components[1]) else {
            return modified < now.addingTimeInterval(-3_600)
        }
        if pid == ProcessInfo.processInfo.processIdentifier { return false }
        errno = 0
        let result = kill(pid, 0)
        let processIsGone = result == -1 && errno == ESRCH
        return processIsGone || modified < now.addingTimeInterval(-3_600)
    }

    private static func level(_ buffer: AVAudioPCMBuffer) -> Float {
        guard let channel = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return 0 }
        var sum: Float = 0
        for index in 0..<Int(buffer.frameLength) { sum += channel[index] * channel[index] }
        let rms = sqrt(sum / Float(buffer.frameLength))
        return min(max((20 * log10(max(rms, 0.000_001)) + 55) / 45, 0), 1)
    }

    private static func defaultInputDeviceID() -> AudioDeviceID {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var deviceID = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &deviceID) == noErr
        else { return 0 }
        return deviceID
    }

    private static func stringProperty(
        _ selector: AudioObjectPropertySelector, deviceID: AudioDeviceID
    ) -> String? {
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(
            deviceID, &address, 0, nil, &size, &value) == noErr else { return nil }
        return value?.takeUnretainedValue() as String?
    }
}

public enum WritingProfile: String, CaseIterable, Codable, Identifiable {
    case automatic, general, email, message, notes, code
    public var id: String { rawValue }
    public var modelFormat: String { self == .email ? "email" : self == .message ? "message" : self == .notes ? "notes" : "general" }
    public var tone: String { self == .email ? "formal" : "casual" }
    public var title: String {
        switch self {
        case .general: return "Plain text"
        default: return rawValue.capitalized
        }
    }

    public static func suggested(
        appName: String, bundle: String,
        windowTitle: String? = nil, documentIdentifier: String? = nil,
        fieldRole: String? = nil, fieldLabel: String = ""
    ) -> WritingProfile {
        if SourceLanguage.isEditor(bundle) { return .code }
        let app = appName.lowercased()
        let mail: WritingProfile = {
            let label = fieldLabel.lowercased()
            if ["AXTextField", "AXComboBox", "AXSearchField"].contains(fieldRole ?? "")
                || ["subject", "search", "recipient", "to", "cc", "bcc"].contains(label)
                || label.hasPrefix("search ") { return .general }
            return .email
        }()
        if ["mail", "outlook", "microsoft outlook", "fastmail", "proton mail", "gmail"].contains(app)
            || ["com.apple.mail", "com.microsoft.outlook"].contains(bundle.lowercased()) { return mail }
        if ["messages", "slack", "discord", "teams", "microsoft teams", "messenger"].contains(app) { return .message }
        if ["notes", "pages", "word", "microsoft word", "notion"].contains(app) { return .notes }
        guard let url = URL(string: documentIdentifier ?? ""),
              ["http", "https"].contains(url.scheme?.lowercased() ?? ""),
              let host = url.host?.lowercased() else { return .general }
        func matches(_ domains: [String]) -> Bool {
            domains.contains { host == $0 || host.hasSuffix("." + $0) }
        }
        if matches(["mail.google.com", "outlook.office.com", "outlook.office365.com",
                    "outlook.live.com", "app.fastmail.com", "mail.proton.me", "mail.protonmail.com"]) { return mail }
        if matches(["app.slack.com", "discord.com", "teams.microsoft.com", "messenger.com"]) { return .message }
        if matches(["docs.google.com", "notion.so"]) { return .notes }
        return isHostedEditor(documentIdentifier) ? .code : .general
    }

    public static func isHostedEditor(_ document: String?) -> Bool {
        guard let document, let url = URL(string: document),
              ["http", "https"].contains(url.scheme?.lowercased() ?? ""),
              let host = url.host?.lowercased() else { return false }
        return ["online-ide.com", "onlineide.pro", "replit.com", "stackblitz.com",
                "codesandbox.io", "github.dev", "vscode.dev", "codepen.io", "jsfiddle.net",
                "onecompiler.com", "programiz.com", "onlinegdb.com", "ideone.com"]
            .contains { host == $0 || host.hasSuffix("." + $0) }
    }
}

public enum SpeechInstallProgress: Equatable, Sendable {
    case transfer(Double)
    case preparing

    public func advancing(to next: Self) -> Self {
        if case .preparing = self { return self }
        guard case .transfer(let fraction) = next else { return .preparing }
        guard fraction.isFinite, case .transfer(let previous) = self else { return self }
        return .transfer(min(1, max(previous, fraction)))
    }
}
