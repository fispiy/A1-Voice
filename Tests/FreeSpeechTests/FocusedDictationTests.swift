import XCTest
import A1Core
@testable import A1Voice

final class FocusedDictationTests: XCTestCase {
    let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
    let size = CGSize(width: 394, height: 118)

    func testBottomChatComposerIsClear() {
        let field = CGRect(x: 250, y: 12, width: 1000, height: 200)
        let origin = OverlayTarget(field: field, caret: nil).origin(in: screen, size: size)
        XCTAssertFalse(field.intersects(CGRect(origin: origin, size: size)))
    }

    func testAvoidCaretInFullScreenEditor() {
        let caret = CGRect(x: 1200, y: 800, width: 1, height: 25)
        let origin = OverlayTarget(field: screen, caret: caret).origin(in: screen, size: size)
        XCTAssertFalse(caret.intersects(CGRect(origin: origin, size: size)))
    }

    func testSecondaryDisplayAndZeroWidthCaret() {
        let ax = CGRect(x: -1000, y: -60, width: 0, height: 20)
        let rect = OverlayTarget.convert(ax, primaryTop: 900)
        XCTAssertEqual(rect, CGRect(x: -1000, y: 940, width: 1, height: 20))
        let display = CGRect(x: -1500, y: 400, width: 1500, height: 900)
        let origin = OverlayTarget(field: nil, caret: rect).origin(in: display, size: size)
        XCTAssertTrue(display.contains(CGRect(origin: origin, size: size)))
    }

    func testUnknownPositionUsesUpperCorner() {
        let point = OverlayTarget(field: nil, caret: nil).origin(in: screen, size: size)
        XCTAssertEqual(point, CGPoint(x: 1028, y: 764))
    }

    func testEditorEvidence() {
        XCTAssertTrue(EditorEvidence.accepts("Editor content. Press Option+F1 for Accessibility Options."))
        XCTAssertTrue(EditorEvidence.accepts("Untitled-1, preview", knownEditorApplication: true))
        for label in ["", "Search editor content", "Terminal", "Chat input box", "Output",
                      "Debug Console", "Find in source editor"] {
            XCTAssertFalse(EditorEvidence.accepts(label), label)
            XCTAssertFalse(EditorEvidence.accepts(label, knownEditorApplication: true), label)
        }
    }

    func testVSCodeLanguageEvidenceUsesExplicitRunAction() {
        XCTAssertEqual(EditorLanguageEvidence.detect([
            "Untitled-1, preview", "Run Python File", "Python"
        ]), .python)
        XCTAssertEqual(EditorLanguageEvidence.detect(["Run TypeScript File"]), .typescript)
        XCTAssertNil(EditorLanguageEvidence.detect(["Python", "Untitled-1, preview"]))
        XCTAssertNil(EditorLanguageEvidence.detect([
            "Run Python File", "Run JavaScript File"
        ]))
    }

    func testBrowserIDELanguageEvidenceUsesExplicitSelector() {
        XCTAssertEqual(EditorLanguageEvidence.detect([
            "main.py", "Python 3 Change language"
        ]), .python)
        XCTAssertEqual(EditorLanguageEvidence.detect([
            "main.ts", "TypeScript Change language"
        ]), .typescript)
        XCTAssertNil(EditorLanguageEvidence.detect(["main.py", "Terminal input"]))
    }

    func testLiteralNewlineSurvives() {
        XCTAssertEqual(SourceLanguage.python.command("New line."), "\n")
        XCTAssertEqual(SourceLanguage.python.command("NEWLINE indent", preceding: "    if x:"), "\n        ")
        XCTAssertEqual(SourceLanguage.python.command("new line", preceding: "first\n  item"), "\n  ")
    }

    func testSpokenLoopBody() {
        XCTAssertEqual(SourceLanguage.python.command("For X in range of Y, new line, print X."),
                       "for x in range(y):\n    print(x)")
        XCTAssertEqual(SourceLanguage.python.command("for i in range of ten new line"),
                       "for i in range(10):\n    ")
        XCTAssertEqual(SourceLanguage.swift.command("For X in range of Y. New line print X."),
                       "for x in 0..<y {\n    print(x)\n}")
    }

    func testPrintForms() {
        XCTAssertEqual(SourceLanguage.python.command("Print X Hello World."), "print(x, \"Hello World\")")
        XCTAssertEqual(SourceLanguage.python.command("Print Hello World."), "print(\"Hello World\")")
        XCTAssertEqual(SourceLanguage.typescript.command("Print inputValue."), "console.log(inputValue);")
    }

    func testProseAndUnsafeSequencesStayLiteral() {
        for phrase in ["The new line of products.", "new line send", "print x and run",
                       "print x()", "print return", "for x in range of y new line run this",
                       "For X in range of x", "print x\nprint y"] {
            XCTAssertNil(SourceLanguage.python.command(phrase), phrase)
        }
    }

    func testHesitationsAndRestarts() {
        for (source, expected) in [("Uh, I, I think we should leave.", "I think we should leave."),
                                   ("I uh I have 12 tickets.", "I have 12 tickets."),
                                   ("I-I need this.", "I need this."),
                                   ("Um, we should, we should go.", "We should go."),
                                   ("A B C uh. ABC, yeah, maybe, maybe.", "A B C. ABC, yeah, maybe."),
                                   ("Uh but uh I can go.", "But I can go.")] {
            XCTAssertEqual(SpeechRestarts.clean(source, english: true, profile: .message), expected)
        }
    }

    func testProtectedContent() {
        for source in ["No, no, no.", "very very good", "UH medical center", "I had had enough.",
                       "The number is 5 5 5.", "I said “uh, I I can.”", "uh-huh", "https://example.org/uh",
                       "Maybe maybe", "They can’t, can’t do it.", "Uh, um.", "I am not not going."] {
            XCTAssertEqual(SpeechRestarts.clean(source, english: true, profile: .general), source)
        }
        let text = "Uh, I I can."
        XCTAssertEqual(SpeechRestarts.clean(text, english: false, profile: .message), text)
        XCTAssertEqual(SpeechRestarts.clean(text, english: true, profile: .code), text)
    }
}
