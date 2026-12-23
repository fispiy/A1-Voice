import AppKit
import XCTest
@testable import A1Voice

final class PasteEvidenceTests: XCTestCase {
    func testExactSpliceOnly() {
        let caret = TextRange(location: 2, length: 0)
        for after in ["🙂abc!", "🙂abcabc!", "🙂!abc", "🙂xyz!", "🙂!", nil] {
            XCTAssertEqual(PasteEvidence.matches(before: "🙂!", after: after, range: caret, text: "abc"),
                           after == "🙂abc!")
        }
        XCTAssertFalse(PasteEvidence.matches(before: "a", after: "b", range: .init(location: 0, length: 1), text: "b"))
        XCTAssertTrue(PasteEvidence.matches(before: "", after: "x", range: nil, text: "x"))
        XCTAssertFalse(PasteEvidence.matches(before: nil, after: "x", range: nil, text: "x"))
        XCTAssertFalse(PasteEvidence.matches(before: "x", after: "xx", range: nil, text: "x"))
    }

    @MainActor func testControlHoldEdges() throws {
        var events: [Bool] = []
        let binding = try XCTUnwrap(HotKeyChoice(rawValue: "59|4096||modifier"))
        let key = try XCTUnwrap(GlobalHotKey(id: 934, binding: binding,
            onPress: { events.append(true) }, onRelease: { events.append(false) }))
        for _ in 0..<25 {
            key.handleModifier(.control)
            key.handleModifier([.control, .shift])
            key.handleModifier(.shift)
            key.handleModifier([])
        }
        XCTAssertEqual(events, Array(repeating: [true, false], count: 25).flatMap { $0 })
    }
}
