import XCTest
@testable import A1Voice

// Proposed behavior at the public A1Core boundary. Synthetic examples only.
// Run on a development branch after copying into Tests/FreeSpeechTests.
// Each assertion is independent. Do not use these prompts as model training data.
final class A1FollowupTests: XCTestCase {
    private func reject(_ raw: String, _ candidate: String,
                        file: StaticString = #filePath, line: UInt = #line) {
        let result = TranscriptCleaner.safeguard(raw: raw, candidate: candidate)
        XCTAssertNotEqual(result, candidate, "Unexpected meaning change accepted", file: file, line: line)
    }

    private func accept(_ raw: String, _ candidate: String,
                        file: StaticString = #filePath, line: UInt = #line) {
        let result = TranscriptCleaner.safeguard(raw: raw, candidate: candidate)
        XCTAssertEqual(result, candidate, "Valid cleanup lost", file: file, line: line)
    }

    func testRejectSilenceToText() {
        reject("",
               "Thanks for watching.")
    }

    func testRejectWhitespaceToText() {
        reject("   ",
               "Thank you.")
    }

    func testRejectAddedCommitment() {
        reject("I will review the plan.",
               "I will review and approve the plan.")
    }

    func testRejectAddedRecipient() {
        reject("Send the draft to Mira.",
               "Send the draft to Mira and Sam.")
    }

    func testRejectAddedQuestionAnswer() {
        reject("What is the capital of France?",
               "What is the capital of France? Paris, right?")
    }

    func testRejectLostVerbLike() {
        reject("I like the first design.",
               "I the first design.")
    }

    func testRejectLostNew() {
        reject("We need a new phone.",
               "We need a phone.")
    }

    func testRejectLostSecondName() {
        reject("Mira asked Sam to call Mira.",
               "Mira asked Sam to call.")
    }

    func testRejectChangedRange() {
        reject("Allow 3-5 days.",
               "Allow 35 days.")
    }

    func testRejectChangedClock() {
        reject("Meet at 3:15 PM.",
               "Meet at 3:15 AM.")
    }

    func testRejectDigitsDistributedAcrossItems() {
        reject("Pack one red, two blue, three green, four white, five black, six gray and seven gold.",
               "Pack 12 red, blue, 3 green, 4 white, 5 black, 6 gray and 7 gold.")
    }

    func testRejectChangedLiteralCase() {
        reject("Use the file ProjectMap.swift today.",
               "Use the file projectmap.swift today.")
    }

    func testRejectRemovedPlusAlias() {
        reject("Send this to hello+team@example.org.",
               "Send this to hello.team@example.org.")
    }

    func testAcceptSpokenAmountWithThousands() {
        accept("The grant is twelve thousand dollars.",
               "The grant is $12,000.")
    }

    func testAcceptSpokenLeadingZero() {
        accept("My ticket is zero zero four two.",
               "My ticket is 0042.")
    }

    func testAcceptSpokenSelfCorrection() {
        accept("Move the meeting to Tuesday, no, Wednesday.",
               "Move the meeting to Wednesday.")
    }

    func testAcceptNaturalCorrectionComma() {
        accept("Send fifteen copies, sorry, fifty copies.",
               "Send 50 copies.")
    }

    func testAcceptRemoveFillerKeepVerb() {
        accept("I like the first one, like, a lot.",
               "I like the first one a lot.")
    }

    func testAcceptExplicitRange() {
        accept("Allow three to five days.",
               "Allow 3 to 5 days.")
    }

    func testAcceptKeepPolarity() {
        accept("I can’t approve the plan.",
               "I cannot approve the plan.")
    }

    func testPreserveLiteralPeriod() {
        let sentence = "The trial period ends on Friday."
        XCTAssertEqual(TranscriptCleaner.clean(sentence), sentence)
    }

    func testPreserveLiteralNewLine() {
        let sentence = "The new line of products is ready."
        XCTAssertEqual(TranscriptCleaner.clean(sentence), sentence)
    }

    func testSpokenPunctuationStillWorks() {
        XCTAssertEqual(TranscriptCleaner.clean("Hello comma Mira period"), "Hello, Mira.")
    }

    func testEmptyASRIsSilentWithoutModel() {
        XCTAssertTrue(TranscriptCleaner.clean("   ").isEmpty)
    }
}
