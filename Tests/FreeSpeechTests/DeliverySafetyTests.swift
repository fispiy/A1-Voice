import XCTest
@testable import A1Voice
import A1Core

final class DeliverySafetyTests: XCTestCase {
    struct Draft: Identifiable {
        let id: Int
    }

    func testEarlierDraftSurvivesLaterFailureAndStaleAction() {
        var shelf = DraftShelf<Draft>(limit: 2)
        shelf.hold(Draft(id: 1))
        shelf.hold(Draft(id: 2))
        XCTAssertTrue(shelf.isFull)
        XCTAssertEqual(shelf.items.map(\.id), [2, 1])
        shelf.discard(2)
        shelf.discard(2)
        XCTAssertEqual(shelf.items.map(\.id), [1])
        XCTAssertFalse(shelf.isFull)
    }

    func testRemovingOlderItemDoesNotDismissNewest() {
        var shelf = DraftShelf<Draft>()
        shelf.hold(Draft(id: 1))
        shelf.hold(Draft(id: 2))
        shelf.discard(1)
        XCTAssertEqual(shelf.items.map(\.id), [2])
    }

    func testReleaseNeedsLiveOwner() {
        let owner = UUID()
        XCTAssertFalse(DeliverySafety.ownsRelease(hold: nil, active: nil))
        XCTAssertFalse(DeliverySafety.ownsRelease(hold: nil, active: owner))
        XCTAssertFalse(DeliverySafety.ownsRelease(hold: UUID(), active: owner))
        XCTAssertTrue(DeliverySafety.ownsRelease(hold: owner, active: owner))
    }

    func testRejectLostOrChangedContextEvenAtSameCaretOffset() {
        XCTAssertFalse(DeliverySafety.unchanged("Jane", "John"))
        XCTAssertFalse(DeliverySafety.unchanged("Jane", nil))
        XCTAssertFalse(DeliverySafety.unchanged(22, 23))
        XCTAssertTrue(DeliverySafety.unchanged("Jane", "Jane"))
        XCTAssertTrue(DeliverySafety.unchanged(nil, 22))
    }

    func testCancellationOnlyRestoresLazyEditorLoad() {
        XCTAssertTrue(DeliverySafety.canRetryEditor(cancelledDuringLoad: true, state: .installing))
        XCTAssertFalse(DeliverySafety.canRetryEditor(cancelledDuringLoad: false, state: .installing))
        XCTAssertFalse(DeliverySafety.canRetryEditor(cancelledDuringLoad: true, state: .ready))
    }

    func testSkipPathMatchesDeterministicCleanerWithoutLoadingModel() async {
        let engine = LocalCleanupEngine()
        let raw = "  Please call Mira comma tomorrow  "
        let output = await engine.deterministicOnly(raw)
        XCTAssertEqual(output, TranscriptCleaner.clean(raw))
        let ready = await engine.isReady
        XCTAssertFalse(ready)
    }
}
