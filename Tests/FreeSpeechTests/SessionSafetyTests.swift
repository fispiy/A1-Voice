import XCTest
@testable import A1Voice

final class SessionSafetyTests: XCTestCase {
    private enum State: Equatable { case idle, listening, success, error }

    func testPreviousSuccessCannotResetNewRecording() {
        var owner = DeferredStateOwner<State>()
        let first = UUID()
        let oldDismiss = owner.token(sessionID: first, expectedState: .success)

        owner.invalidate() // immediate start of session B cancels all A-owned timers
        let second = UUID()
        XCTAssertFalse(owner.owns(oldDismiss, sessionID: second, state: .listening))
    }

    func testPreviousErrorCannotHideLaterSuccess() {
        var owner = DeferredStateOwner<State>()
        let failed = UUID()
        let oldDismiss = owner.token(sessionID: failed, expectedState: .error)

        owner.invalidate()
        let successful = UUID()
        XCTAssertFalse(owner.owns(oldDismiss, sessionID: successful, state: .success))
    }

    func testOnlyExactSessionAndStateOwnDelayedTransition() {
        let owner = DeferredStateOwner<State>()
        let session = UUID()
        let token = owner.token(sessionID: session, expectedState: .success)
        XCTAssertTrue(owner.owns(token, sessionID: session, state: .success))
        XCTAssertFalse(owner.owns(token, sessionID: session, state: .listening))
        XCTAssertFalse(owner.owns(token, sessionID: UUID(), state: .success))
    }

    func testTwoImmediateSuccessesDoNotShareOwnership() {
        var owner = DeferredStateOwner<State>()
        let first = UUID()
        let firstDismiss = owner.token(sessionID: first, expectedState: .success)
        owner.invalidate()
        let second = UUID()
        let secondDismiss = owner.token(sessionID: second, expectedState: .success)

        XCTAssertFalse(owner.owns(firstDismiss, sessionID: second, state: .success))
        XCTAssertTrue(owner.owns(secondDismiss, sessionID: second, state: .success))
    }
}
