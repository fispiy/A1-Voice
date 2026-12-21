import XCTest
@testable import A1Core

final class ProductReliabilityTests: XCTestCase {
    func testParakeetPreferenceExposesExactlyOfficialLanguagesPlusAutomatic() {
        XCTAssertEqual(SpeechLanguagePreference.allCases.count, 26)
        XCTAssertEqual(
            Set(SpeechLanguagePreference.allCases.dropFirst().map(\.rawValue)),
            Set(["bg", "hr", "cs", "da", "nl", "en", "et", "fi", "fr", "de", "el", "hu",
                 "it", "lv", "lt", "mt", "pl", "pt", "ro", "sk", "sl", "es", "sv", "ru", "uk"]))
    }

    func testAutomaticCleanupRequiresConfidentEnglishDetection() {
        XCTAssertTrue(ASRTranscription(
            text: "Hello", requestedLanguage: .automatic,
            detectedLanguageCode: "en", detectionConfidence: 0.80).allowsEnglishCleanup)
        XCTAssertFalse(ASRTranscription(
            text: "Hello", requestedLanguage: .automatic,
            detectedLanguageCode: "en", detectionConfidence: 0.79).allowsEnglishCleanup)
        XCTAssertFalse(ASRTranscription(
            text: "Bonjour", requestedLanguage: .automatic,
            detectedLanguageCode: "fr", detectionConfidence: 0.99).allowsEnglishCleanup)
    }

    func testManualNonEnglishNeverRunsEnglishCleanup() {
        XCTAssertFalse(ASRTranscription(
            text: "Guten Tag", requestedLanguage: .german,
            detectedLanguageCode: "de", detectionConfidence: 1).allowsEnglishCleanup)
    }

    func testCodeEditPreservesOuterIndentAndFinalNewline() {
        XCTAssertEqual(
            LocalWritingEngine.preserveCodeBoundaries(
                generated: "return total", original: "    return subtotal\n"),
            "    return total\n")
    }

    func testCodeEditDoesNotInventFinalNewline() {
        XCTAssertEqual(
            LocalWritingEngine.preserveCodeBoundaries(
                generated: "\tvalue += 1\n\n", original: "\tvalue += 2"),
            "\tvalue += 1")
    }

    func testCleanupRoutingSkipsAlreadyFinishedSpeech() {
        XCTAssertFalse(CleanupRouting.shouldRunModel(on: "Please send the report by Friday."))
    }

    func testCleanupRoutingRunsForCorrectionOrMissingSentenceBoundary() {
        XCTAssertTrue(CleanupRouting.shouldRunModel(on: "Use Node 20, sorry, Node 22."))
        XCTAssertTrue(CleanupRouting.shouldRunModel(on: "Can you send the report"))
    }

    func testScratchFileFromDeadProcessIsImmediatelyRemovable() {
        XCTAssertTrue(AudioCapture.shouldRemoveScratchFile(
            name: "a1-999999-dead.caf", modified: Date(), now: Date()))
    }

    func testAutomaticMicrophoneAvoidsBluetoothWhenBuiltInIsAvailable() throws {
        let devices = AudioCapture.inputDevices()
        guard devices.contains(where: \.isBluetooth),
              devices.contains(where: \.isBuiltIn) else { throw XCTSkip("No Bluetooth/built-in pair") }
        XCTAssertTrue(AudioCapture.resolvedInputDevice(preferredUID: nil)?.isBuiltIn == true)
    }

    func testExplicitMicrophonePreferenceIsPreserved() throws {
        guard let device = AudioCapture.inputDevices().first else { throw XCTSkip("No input device") }
        XCTAssertEqual(AudioCapture.resolvedInputDevice(preferredUID: device.id)?.id, device.id)
    }

    func testDecoderControlTokensNeverReachInsertion() {
        XCTAssertTrue(LocalASREngine.containsDecoderControlToken("Παρακαλώ<unk> στείλτε"))
        XCTAssertTrue(LocalASREngine.containsDecoderControlToken("hello <PAD> world"))
        XCTAssertFalse(LocalASREngine.containsDecoderControlToken("Use <T> as the generic type."))
    }
}
