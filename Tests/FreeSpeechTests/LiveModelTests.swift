import XCTest
import Tokenizers
@testable import A1Voice

final class LiveModelTests: XCTestCase {
    func testCoreModelsLoad() async throws {
        guard ProcessInfo.processInfo.environment["A1_LIVE_MODEL_TESTS"] == "1" else {
            throw XCTSkip("Set A1_LIVE_MODEL_TESTS=1 to download and load the local model packs.")
        }
        let asr = LocalASREngine()
        let cleanup = LocalCleanupEngine()
        async let speech: Void = asr.prepare()
        async let polish: Void = cleanup.prepare()
        _ = try await (speech, polish)
        let speechReady = await asr.isReady
        let cleanupReady = await cleanup.isReady
        XCTAssertTrue(speechReady)
        XCTAssertTrue(cleanupReady)
        let cleanupStart = ContinuousClock.now
        let generated = try await cleanup.clean(
            "um hello comma world period", profile: .general, vocabulary: [])
        print("A1_LIVE_VEDU output=\(generated.debugDescription) elapsed_ms=\(milliseconds(since: cleanupStart))")
        XCTAssertFalse(generated.isEmpty)
        XCTAssertFalse(generated.contains("<think>"))
        XCTAssertFalse(generated.contains("<|"))
        XCTAssertNotEqual(generated, TranscriptCleaner.clean("um hello comma world period"),
                          "Expected an actual model generation, not deterministic fallback")
        XCTAssertTrue(generated.lowercased().contains("hello"))
        XCTAssertTrue(generated.lowercased().contains("world"))
    }

    func testCreatorModelLoads() async throws {
        guard ProcessInfo.processInfo.environment["A1_LIVE_MODEL_TESTS"] == "1" else {
            throw XCTSkip("Set A1_LIVE_MODEL_TESTS=1 to download and load the local model packs.")
        }
        let writer = LocalWritingEngine()
        try await writer.prepare()
        let ready = await writer.isReady
        XCTAssertTrue(ready)
        let editStart = ContinuousClock.now
        let generated = try await writer.edit(
            selection: "send twelve copies",
            instruction: "Change twelve to twenty",
            profile: .general)
        print("A1_LIVE_QWEN output=\(generated.debugDescription) elapsed_ms=\(milliseconds(since: editStart))")
        XCTAssertFalse(generated.isEmpty)
        let normalized = generated.lowercased()
        XCTAssertTrue(normalized.contains("twenty"), "The requested edit was not applied")
        XCTAssertTrue(normalized.contains("send") && normalized.contains("copies"),
                      "Unedited selection context was not preserved")
    }

    func testVeduTokenizerMatchesReferencePython() async throws {
        guard ProcessInfo.processInfo.environment["A1_LIVE_MODEL_TESTS"] == "1" else {
            throw XCTSkip("Set A1_LIVE_MODEL_TESTS=1 to compare the pinned Vedu tokenizer.")
        }
        let root = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".cache/huggingface/hub/models--heyvedu--vedu-scribe-0.8b")
        let revision = try String(
            contentsOf: root.appendingPathComponent("refs/main"), encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        XCTAssertEqual(revision, LocalCleanupEngine.revision)
        let folder = root.appendingPathComponent("snapshots/\(revision)")
        let tokenizer = try await AutoTokenizer.from(modelFolder: folder, strict: false)

        let cases: [(String, [Int])] = [
            ("um hello comma world period", [248045,8678,198,26637,685,411,6249,362,13,248046,198,248045,846,198,367,23066,30644,1814,4031,248046,198,248045,74455,198,248068,271,248069,271]),
            ("Please thank Zoë, José, 李明, and 👩🏽‍💻.", [248045,8678,198,26637,685,411,6249,362,13,248046,198,248045,846,198,5328,9414,43313,11831,11,41839,11,220,125273,11,321,59720,102,9008,237,121,373,235,88995,119,13,248046,198,248045,74455,198,248068,271,248069,271]),
            ("[format: email] [tone: formal]\n[vocab: Priya Raman; Kubernetes]\nhi priya send the logs", [248045,8678,198,26637,685,411,6249,362,13,248046,198,248045,846,198,58,2171,25,2469,60,498,55985,25,15440,60,198,16042,19872,25,26882,7509,423,12350,26,64135,60,198,5834,12135,7509,3502,279,17872,248046,198,248045,74455,198,248068,271,248069,271]),
            ("First item.\n\nSecond item is delayed.", [248045,8678,198,26637,685,411,6249,362,13,248046,198,248045,846,198,5170,1455,13,271,15207,1455,369,22000,13,248046,198,248045,74455,198,248068,271,248069,271]),
            ("The ID is zero zero four two and the fee is 0.25%.", [248045,8678,198,26637,685,411,6249,362,13,248046,198,248045,846,198,760,2937,369,6942,6942,2943,1330,321,279,10737,369,220,15,13,17,20,13948,248046,198,248045,74455,198,248068,271,248069,271])
        ]

        for (user, expected) in cases {
            let messages: [[String: any Sendable]] = [
                ["role": "system", "content": "Clean up this dictation."],
                ["role": "user", "content": user]
            ]
            let actual = try tokenizer.applyChatTemplate(
                messages: messages, tools: nil,
                additionalContext: ["enable_thinking": false])
            XCTAssertEqual(actual, expected, "Tokenizer mismatch for: \(user)")
        }
    }

    func testInstalledPacksReloadWithoutNetworkFallback() async throws {
        guard ProcessInfo.processInfo.environment["A1_LIVE_OFFLINE_TESTS"] == "1" else {
            throw XCTSkip("Set A1_LIVE_OFFLINE_TESTS=1 after installing all model packs.")
        }
        let asr = LocalASREngine()
        let cleanup = LocalCleanupEngine()
        let writer = LocalWritingEngine()
        try await asr.prepare(allowDownload: false)
        try await cleanup.prepare(allowDownload: false)
        try await writer.prepare(allowDownload: false)
        let speechReady = await asr.isReady
        let cleanupReady = await cleanup.isReady
        let writerReady = await writer.isReady
        XCTAssertTrue(speechReady)
        XCTAssertTrue(cleanupReady)
        XCTAssertTrue(writerReady)
    }

    func testOfflineEmailPreservesDetails() async throws {
        guard ProcessInfo.processInfo.environment["A1_LIVE_OFFLINE_TESTS"] == "1" else {
            throw XCTSkip("Requires installed cleanup pack")
        }
        let engine = LocalCleanupEngine()
        try await engine.prepare(allowDownload: false)
        let profile = WritingProfile.suggested(appName: "Chrome", bundle: "com.google.Chrome",
            windowTitle: "Cursor", documentIdentifier: "https://mail.google.com/mail/",
            fieldRole: "AXTextArea", fieldLabel: "Message Body")
        XCTAssertEqual(profile, .email)
        let start = ContinuousClock.now
        let output = try await engine.cleanDetailed(
            "hi Maya um I cannot approve the 42 invoices yet please check on Friday thanks Alex",
            profile: profile, vocabulary: [])
        print("Email cleanup", milliseconds(since: start), output.decision, output.final)
        XCTAssertNotNil(output.modelCandidate)
        for word in ["Maya", "42", "invoices", "yet", "Friday", "Alex"] {
            XCTAssertTrue(output.final.localizedCaseInsensitiveContains(word))
        }
        XCTAssertTrue(output.final.lowercased().contains("cannot approve") ||
                      output.final.lowercased().contains("can't approve"))
    }

    private func milliseconds(since start: ContinuousClock.Instant) -> Int {
        let duration = start.duration(to: .now)
        return Int(duration.components.seconds * 1_000
            + duration.components.attoseconds / 1_000_000_000_000_000)
    }
}
