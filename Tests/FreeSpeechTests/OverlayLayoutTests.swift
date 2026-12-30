import XCTest
@testable import A1Voice

final class OverlayLayoutTests: XCTestCase {
    func testRecordingCapsuleStaysCompact() {
        XCTAssertEqual(OverlayLayout.recordingSize, OverlayLayout.successSize)
        XCTAssertLessThanOrEqual(OverlayLayout.recordingSize.width, 220)
        XCTAssertLessThanOrEqual(OverlayLayout.recordingSize.height, 44)
    }

    func testHeldDraftUsesQuietRecoveryMessage() {
        XCTAssertEqual(
            OverlayLayout.errorText(
                "Draft held: The destination window is unavailable or changed",
                draftIsSafe: true),
            "Draft saved in A1")
    }

    func testOrdinaryErrorMessageIsNotHidden() {
        XCTAssertEqual(
            OverlayLayout.errorText("Microphone unavailable", draftIsSafe: false),
            "Microphone unavailable")
    }
}
