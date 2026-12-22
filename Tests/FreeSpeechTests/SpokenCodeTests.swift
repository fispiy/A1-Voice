import XCTest
@testable import A1Core

final class SpokenCodeTests: XCTestCase {
    let editor = "com.microsoft.VSCode"

    func testVSCodeTitlesAndDocuments() {
        XCTAssertEqual(SourceLanguage.detect(bundle: editor, document: nil,
            title: "● script.py — demo — Visual Studio Code"), .python)
        XCTAssertEqual(SourceLanguage.detect(bundle: editor, document: "file:///tmp/a%20file.ts",
            title: "demo"), .typescript)
        XCTAssertEqual(SourceLanguage.detect(bundle: "com.apple.dt.Xcode", document: "/tmp/App.swift",
            title: nil), .swift)
    }

    func testNoBlindGuessOrConflictingOverrides() {
        XCTAssertNil(SourceLanguage.detect(bundle: editor, document: nil, title: "Untitled-1"))
        XCTAssertNil(SourceLanguage.detect(bundle: editor, document: "/x.ts", title: "app.py — Code"))
        XCTAssertNil(SourceLanguage.detect(bundle: editor, document: nil, title: "Terminal — demo.py"))
        XCTAssertNil(SourceLanguage.detect(bundle: "com.google.Chrome", document: nil, title: "demo.py"))
        XCTAssertNil(SourceLanguage.detect(bundle: editor, document: "/x.py", title: nil, preference: .swift))
        XCTAssertEqual(SourceLanguage.detect(bundle: editor, document: nil, title: "Untitled-1",
                                             preference: .python), .python)
    }

    func testNaturalLoopSpeechAcrossLanguages() {
        let phrase = "For x in range of y."
        XCTAssertEqual(SourceLanguage.python.loop(phrase), "for x in range(y):")
        XCTAssertEqual(SourceLanguage.swift.loop(phrase), "for x in 0..<y {")
        XCTAssertEqual(SourceLanguage.rust.loop(phrase), "for x in 0..y {")
        XCTAssertEqual(SourceLanguage.go.loop(phrase), "for x := 0; x < y; x++ {")
        for lang in [SourceLanguage.javascript, .typescript] {
            XCTAssertEqual(lang.loop(phrase), "for (let x = 0; x < y; x++) {")
        }
        XCTAssertEqual(SourceLanguage.python.loop("For idx in range of ten."), "for idx in range(10):")
        XCTAssertEqual(SourceLanguage.python.loop("for i in range(totalCount):"), "for i in range(totalCount):")
    }

    func testOnlyWholeUtterancesCanProduceHeaders() {
        for line in ["I said for x in range of y.", "for x in range of y and then",
                     "for x in range of y\n", "for if in range of 5", "for i in range of i",
                     "for x in range of 09", "for x in range of y()", "for x in range of y;"] {
            XCTAssertNil(SourceLanguage.python.loop(line), line)
        }
    }
}
