import XCTest
@testable import A1Voice

// Standalone regression cases supplied with the second independent source review.
// These are requirements for the guard, not measurements of model behavior.
final class A1ReviewRegressionTests: XCTestCase {
    private func reject(_ raw: String, _ candidate: String,
                        file: StaticString = #filePath, line: UInt = #line) {
        let result = TranscriptCleaner.safeguard(raw: raw, candidate: candidate)
        XCTAssertNotEqual(result, candidate, "Unsafe change accepted", file: file, line: line)
        XCTAssertEqual(result, TranscriptCleaner.clean(raw), "Expected complete fallback", file: file, line: line)
    }

    private func accept(_ raw: String, _ candidate: String,
                        file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(TranscriptCleaner.safeguard(raw: raw, candidate: candidate),
                       candidate, "Valid cleanup rejected", file: file, line: line)
    }

    func testRejectDecimalShift() { reject("The fee is 2.5%.", "The fee is 25%.") }
    func testRejectPriceShift() { reject("The invoice is $12.50.", "The invoice is $1250.") }
    func testRejectRegroupedQuantities() { reject("Send 12 crates to dock 3.", "Send 1 crate to dock 23.") }
    func testRejectSplicedCorrection() { reject("Make it fifteen dollars. Wait, fifty dollars.", "Make it $10.") }
    func testRejectInventedCorrection() { reject("Wait for 12 days before shipping.", "Wait for 2 days before shipping.") }
    func testRejectChangedVersion() { reject("Use version 1.10.0 today.", "Use version 11.0.0 today.") }
    func testRejectUnitSubstitution() { reject("The file is 25 MB.", "The file is 25 GB.") }
    func testRejectCurlyNegationLoss() { reject("I can’t approve it until Friday.", "I can approve it until Friday.") }
    func testRejectInsertedNegation() { reject("I can approve it today.", "I cannot approve it today.") }
    func testRejectHiddenAnswer() { reject("What is the capital of France?", "The capital of France is Paris.") }
    func testRejectTruncatedTail() { reject("Please send the agenda and include the parking instructions.", "Please send the agenda.") }
    func testRejectChangingRecipient() { reject("Please email the final copy to Mira.", "Please email the final copy to Nina.") }
    func testRejectChangedFlag() { reject("Run the export with --dry-run enabled.", "Run the export with --force enabled.") }
    func testRejectReversal() { reject("Send the update from Mia to Karim.", "Send the update from Karim to Mia.") }

    func testAcceptSpokenCompound() { accept("Send twenty five copies to Sam.", "Send 25 copies to Sam.") }
    func testAcceptSpokenHundreds() { accept("The total is one hundred dollars.", "The total is $100.") }
    func testAcceptPhoneHyphens() { accept("Call two one two five five five zero one eight six.", "Call 212-555-0186.") }
    func testAcceptEmailPlusTag() { accept("Send the notes to sam dot lee plus beta at example dot org.", "Send the notes to sam.lee+beta@example.org.") }
    func testAcceptExplicitCorrection() { accept("Make it fifteen dollars. Wait, fifty dollars.", "Make it $50.") }
    func testAcceptContrast() { accept("I said fifteen dollars, not fifty dollars.", "I said $15, not $50.") }
    func testAcceptPreservedDecimal() { accept("The fee is two point five percent.", "The fee is 2.5%.") }
    func testAcceptTicketID() { accept("The ticket ID is zero zero four two.", "The ticket ID is 0042.") }

    func testUnclosedReasoningFallsBack() {
        XCTAssertEqual(VeduPrompt.visibleOutput("<think>private reasoning", fallback: "Test"), "Test")
    }

    func testOrphanedClosingMarkerFallsBack() {
        XCTAssertEqual(VeduPrompt.visibleOutput("private</think>Test", fallback: "Test"), "Test")
    }

    func testMultipleReasoningBlocksNeverReachTheUser() {
        let output = VeduPrompt.visibleOutput(
            "<think>first</think><think>second</think>Test", fallback: "Original")
        XCTAssertTrue(["Original", "Test"].contains(output))
    }

    func testSingleCompleteReasoningBlock() {
        XCTAssertEqual(VeduPrompt.visibleOutput("<think>first</think>Test", fallback: "Original"), "Test")
    }
}
