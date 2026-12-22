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

/// The newest held draft is presented first. Never evict another draft silently.
/// Only one active dictation or edit can reserve the remaining slot.
struct DraftShelf<Item: Identifiable> {
    private(set) var items: [Item] = []
    let limit: Int

    init(limit: Int = 5) {
        precondition(limit > 0)
        self.limit = limit
    }

    var isFull: Bool { items.count >= limit }

    mutating func hold(_ item: Item) {
        items.insert(item, at: 0)
    }

    mutating func update(_ id: Item.ID, _ edit: (inout Item) -> Void) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        edit(&items[index])
    }

    mutating func discard(_ id: Item.ID) {
        items.removeAll { $0.id == id }
    }
}

enum DeliverySafety {
    /// A key-up without an owning key-down must never end another session.
    static func ownsRelease(hold: UUID?, active: UUID?) -> Bool {
        guard let hold else { return false }
        return hold == active
    }

    static func unchanged<T: Equatable>(_ previous: T?, _ current: T?) -> Bool {
        guard let previous else { return true }
        return previous == current
    }

    static func canRetryEditor(cancelledDuringLoad: Bool, state: AppModel.PackState) -> Bool {
        cancelledDuringLoad && state == .installing
    }
}
