import XCTest
@testable import A1Voice

final class SetupPolicyTests: XCTestCase {
    @MainActor func testOneActionStartsWithSpeech() async {
        XCTAssertEqual(AppModel.missingComponents([.notInstalled, .notInstalled, .notInstalled]),
                       [.speech, .polish, .editor])
    }

    @MainActor func testResumeOnlyNeedsMissingModels() async {
        XCTAssertEqual(AppModel.missingComponents([.ready, .failed("offline"), .notInstalled]),
                       [.polish, .editor])
        XCTAssertTrue(AppModel.missingComponents([.ready, .installed, .installed]).isEmpty)
        XCTAssertEqual(AppModel.missingComponents([.failed("missing"), .installed, .installed]), [.speech])
    }

    func testEditingOldDraftPreservesNewestAndIgnoresDiscardedID() {
        struct Sample: Identifiable { let id: Int; var text: String }
        var drafts = DraftShelf<Sample>()
        drafts.hold(Sample(id: 1, text: "old"))
        drafts.hold(Sample(id: 2, text: "new"))
        drafts.update(1) { $0.text = "completed" }
        XCTAssertEqual(drafts.items.map(\.text), ["new", "completed"])
        drafts.discard(1)
        drafts.update(1) { $0.text = "stale" }
        XCTAssertEqual(drafts.items.map(\.text), ["new"])
    }

    func testPasteRequiresAnEligibleFocusedControl() {
        for role in ["AXButton", "AXMenuItem", "AXSecureTextField", ""] {
            XCTAssertFalse(PasteDeliveryGate.permits(role: role, subrole: "",
                hasElement: true, hasWindow: true, hasRange: true))
        }
        XCTAssertFalse(PasteDeliveryGate.permits(role: "AXTextArea", subrole: "",
            hasElement: false, hasWindow: true, hasRange: true))
        XCTAssertFalse(PasteDeliveryGate.permits(role: "AXTextArea", subrole: "AXTerminal",
            hasElement: true, hasWindow: true, hasRange: true))
        XCTAssertTrue(PasteDeliveryGate.permits(role: "AXTextArea", subrole: "",
            hasElement: true, hasWindow: true, hasRange: true))
        XCTAssertFalse(PasteDeliveryGate.permits(role: "AXGroup", subrole: "",
            hasElement: true, hasWindow: true, hasRange: false))
        XCTAssertTrue(PasteDeliveryGate.permits(role: "AXGroup", subrole: "",
            hasElement: true, hasWindow: true, hasRange: false, allowsGroupWithoutRange: true))
        XCTAssertFalse(PasteDeliveryGate.permits(role: "AXGroup", subrole: "AXTerminal",
            hasElement: true, hasWindow: true, hasRange: false, allowsGroupWithoutRange: true))
    }

    @MainActor func testPasteConfirmationDelayDoesNotBlockTheMainActor() async {
        var heartbeat = false
        let pulse = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(10))
            heartbeat = true
        }
        let completed = await PasteConfirmationDelay.wait(milliseconds: 40)
        XCTAssertTrue(completed)
        await pulse.value
        XCTAssertTrue(heartbeat)
    }
}
