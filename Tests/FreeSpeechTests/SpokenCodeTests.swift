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

    func testBrowserEditorContextRequiresExplicitEvidenceAndLanguageHint() {
        XCTAssertEqual(SourceLanguage.detect(
            bundle: "com.google.Chrome", document: "https://www.online-ide.com/",
            title: "Online IDE", preference: .python, editorContext: true), .python)
        XCTAssertNil(SourceLanguage.detect(
            bundle: "com.google.Chrome", document: "https://www.online-ide.com/",
            title: "Online IDE", preference: .python))
        XCTAssertNil(SourceLanguage.detect(
            bundle: "com.google.Chrome", document: "https://docs.google.com/",
            title: "Notes", editorContext: true))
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

    func testPythonAssignmentsAndCollectionsFromNaturalSpeech() {
        XCTAssertEqual(SourceLanguage.python.command("list equals one two three four five."),
                       "list = [1, 2, 3, 4, 5]")
        XCTAssertEqual(SourceLanguage.python.command("count equals five"), "count = 5")
        XCTAssertEqual(SourceLanguage.python.command("user names equals list Alice Bob"),
                       "user_names = [Alice, Bob]")
        XCTAssertEqual(SourceLanguage.python.command("message equals quote hello world"),
                       "message = \"hello world\"")
        XCTAssertEqual(SourceLanguage.python.command("enabled equals true"), "enabled = True")
    }

    func testCommonStructuralCommands() {
        XCTAssertEqual(SourceLanguage.python.command("return result"), "return result")
        XCTAssertEqual(SourceLanguage.python.command("import math"), "import math")
        XCTAssertEqual(SourceLanguage.python.command("from math import sqrt"), "from math import sqrt")
        XCTAssertEqual(SourceLanguage.python.command("function greet with name and age"),
                       "def greet(name, age):")
        XCTAssertEqual(SourceLanguage.python.command("call greet with name five"), "greet(name, 5)")
    }

    func testPrintUsesTheSameSpokenIdentifierAsAssignment() {
        XCTAssertEqual(SourceLanguage.python.command("List equals one two three four"),
                       "list = [1, 2, 3, 4]")
        XCTAssertEqual(SourceLanguage.python.command("my list equals one two three four five"),
                       "my_list = [1, 2, 3, 4, 5]")
        XCTAssertEqual(SourceLanguage.python.command("Print my list."), "print(my_list)")
        XCTAssertEqual(SourceLanguage.javascript.command("print my list"),
                       "console.log(myList);")
    }

    func testTypedDictionariesUseLanguageSpecificSyntax() {
        let speech = "dictionary a equals a one b two c three"
        XCTAssertEqual(SourceLanguage.python.command(
            "dictionary equals a one b two c three"),
            "dictionary = {\"a\": 1, \"b\": 2, \"c\": 3}")
        XCTAssertEqual(SourceLanguage.python.command(speech),
                       "dictionary_a = {\"a\": 1, \"b\": 2, \"c\": 3}")
        XCTAssertEqual(SourceLanguage.javascript.command(speech),
                       "dictionaryA = {\"a\": 1, \"b\": 2, \"c\": 3};")
        XCTAssertEqual(SourceLanguage.typescript.command(speech),
                       "dictionaryA = {\"a\": 1, \"b\": 2, \"c\": 3};")
        XCTAssertEqual(SourceLanguage.swift.command(speech),
                       "dictionaryA = [\"a\": 1, \"b\": 2, \"c\": 3]")
        XCTAssertEqual(SourceLanguage.rust.command(speech),
                       "dictionary_a = std::collections::HashMap::from([(\"a\", 1), (\"b\", 2), (\"c\", 3)]);")
        XCTAssertEqual(SourceLanguage.go.command(speech),
                       "dictionaryA = map[string]int{\"a\": 1, \"b\": 2, \"c\": 3}")
        XCTAssertNil(SourceLanguage.python.command("dictionary a equals a one b"))
    }

    func testClassesAndConstructorsUseLanguageAndNearbyContext() {
        XCTAssertEqual(SourceLanguage.python.command("Define class knight."), "class Knight:")
        XCTAssertEqual(SourceLanguage.python.command(
            "Define self init.", preceding: "class Knight:"),
            "\n    def __init__(self):")
        XCTAssertEqual(SourceLanguage.javascript.command("define class dark knight"),
                       "class DarkKnight {")
        XCTAssertEqual(SourceLanguage.typescript.command(
            "constructor", preceding: "class Knight {"), "\n    constructor() {")
        XCTAssertEqual(SourceLanguage.swift.command("define init"), "init() {")
        XCTAssertEqual(SourceLanguage.rust.command("define class knight"), "struct Knight {")
        XCTAssertEqual(SourceLanguage.rust.command("constructor"), "fn new() -> Self {")
        XCTAssertEqual(SourceLanguage.go.command("define class knight"), "type Knight struct {")
        XCTAssertEqual(SourceLanguage.go.command(
            "constructor", preceding: "type Knight struct {"),
            "\n\tfunc NewKnight() *Knight {")
    }

    func testLanguageSpecificCollectionSyntax() {
        XCTAssertEqual(SourceLanguage.javascript.command("const values equals one two three"),
                       "const values = [1, 2, 3];")
        XCTAssertEqual(SourceLanguage.rust.command("let values equals one two three"),
                       "let values = vec![1, 2, 3];")
        XCTAssertEqual(SourceLanguage.go.command("var values equals one two three"),
                       "values := []int{1, 2, 3}")
    }

    func testOperatorsConditionsAndComments() {
        XCTAssertEqual(SourceLanguage.python.command("total equals subtotal plus tax"),
                       "total = subtotal + tax")
        XCTAssertEqual(SourceLanguage.python.command("if count greater than five"),
                       "if count > 5:")
        XCTAssertEqual(SourceLanguage.javascript.command("while count less than ten"),
                       "while count < 10 {")
        XCTAssertEqual(SourceLanguage.python.command("comment validate the response"),
                       "# validate the response")
        XCTAssertEqual(SourceLanguage.typescript.command("todo handle empty input"),
                       "// TODO: handle empty input")
    }

    func testSpokenCodeGrammarRejectsAmbiguousProse() {
        for phrase in ["This list equals one two three", "list is useful", "return home tomorrow",
                       "call me with an update", "function of the system"] {
            XCTAssertNil(SourceLanguage.python.command(phrase), phrase)
        }
    }
}
