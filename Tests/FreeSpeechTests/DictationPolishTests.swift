import XCTest
@testable import A1Core

final class DictationPolishTests: XCTestCase {
    func testDocsExamplePreservesUnfinishedWordsAndNeverGuessesTheObject() {
        let text = "Our team made an app called A one. It runs locally and you don't have to. "
        for candidate in [text, "It runs locally and you don't have to pay.", "It runs locally."] {
            let result = DictationPolish.polish(raw: text, cleaned: candidate, english: true, profile: .notes)
            XCTAssertEqual(result.text, "Our team made an app called A1. It runs locally and you don't have to.")
            XCTAssertTrue(result.checkEnding)
            XCTAssertTrue(result.needsReview)
        }
    }

    func testCompletedEndingAndTypography() {
        let complete = "It’s called A one. It runs locally, so you don’t have to sign in."
        let result = DictationPolish.polish(raw: complete, cleaned: complete, english: true, profile: .notes)
        XCTAssertFalse(result.needsReview)
        XCTAssertEqual(result.text, "It’s called A1. It runs locally, so you don’t have to sign in.")
        let partial = "I set it up so you don’t need to."
        XCTAssertTrue(DictationPolish.polish(raw: partial, cleaned: partial, english: true, profile: .message).checkEnding)
    }

    func testAvoidOrdinaryNumbersAndQuotedCode() {
        for text in ["I paid a one-time fee.", "A one bedroom apartment.", "It is called a one-off.",
                     "Give that a one.", "They called a one hour meeting.", "A one to five scale.",
                     "It was called \"A one.\"", "Check `called A one.`", "https://example.org called A one."] {
            XCTAssertEqual(DictationPolish.polish(raw: text, cleaned: text, english: true, profile: .general).text, text)
        }
    }

    func testNonEnglishAndCodeAreUntouchedByNewPass() {
        let text = "It is called A one. They was ready."
        for (english, profile) in [(false, WritingProfile.notes), (true, .code)] {
            let result = DictationPolish.polish(raw: text, cleaned: text, english: english, profile: profile)
            XCTAssertEqual(result.text, text)
            XCTAssertFalse(result.needsReview)
        }
    }

    func testAgreementCorrectionsRequireReview() {
        let text = "She don't want 15 tickets. They was sold out."
        let value = DictationPolish.polish(raw: text, cleaned: text, english: true, profile: .general)
        XCTAssertEqual(value.text, "She doesn’t want 15 tickets. They were sold out.")
        XCTAssertTrue(value.changedGrammar)
        XCTAssertTrue(value.needsReview)
    }

    func testGoogleDocsGrammarExampleUsesNaturalEnglish() {
        let source = "This is me typing on Google Docs. Pretty solid, but there still are some grammatic errors."
        let result = DictationPolish.polish(
            raw: source, cleaned: source, english: true, profile: .notes)
        XCTAssertEqual(
            result.text,
            "This is me typing in Google Docs. Pretty solid, but there still are some grammatical errors.")
        XCTAssertTrue(result.changedGrammar)
        XCTAssertTrue(result.needsReview)
    }

    func testExactCommandsOnly() {
        XCTAssertEqual(DictationPolish.selectionEdit("Mira 15", command: "All caps."), "MIRA 15")
        XCTAssertEqual(DictationPolish.selectionEdit("I has it.", command: "Fix grammar."), "I have it.")
        XCTAssertNil(DictationPolish.selectionEdit("Mira", command: "Rewrite and send it."))
        XCTAssertNil(DictationPolish.selectionEdit("I don't have to.", command: "Fix grammar"))
    }
}
