import Foundation

struct DeferredStateToken<State: Equatable>: Equatable {
    let generation: UInt64
    let sessionID: UUID?
    let expectedState: State
}

struct DeferredStateOwner<State: Equatable> {
    private(set) var generation: UInt64 = 0

    mutating func invalidate() { generation &+= 1 }

    func token(sessionID: UUID?, expectedState: State) -> DeferredStateToken<State> {
        DeferredStateToken(
            generation: generation, sessionID: sessionID, expectedState: expectedState)
    }

    func owns(_ token: DeferredStateToken<State>, sessionID: UUID?, state: State) -> Bool {
        token.generation == generation
            && token.sessionID == sessionID
            && token.expectedState == state
    }
}
