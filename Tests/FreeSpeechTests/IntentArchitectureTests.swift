import XCTest
@testable import A1Core
@testable import A1Voice

final class IntentArchitectureTests: XCTestCase {
    func testExplicitSpokenEqualsPairsInsertWithoutReview() {
        let result = SourceLanguage.python.proposal("Dictionary A equals one B equals two.")
        XCTAssertEqual(result?.text, #"dictionary = {"a": 1, "b": 2}"#)
        XCTAssertEqual(result?.needsReview, false)
        XCTAssertNil(SourceLanguage.python.proposal("dictionary a equals one a equals two"))
    }

    func testRenamingCannotChangeCollectionKind() {
        for name in ["inventory", "player scores", "settings_by_user", "dictionary", "list", "astral flux", "z9"] {
            for pairs in ["a one b two", "A one, B two.", "A 1 and B 2"] {
                let result = SourceLanguage.python.proposal("\(name) equals \(pairs)")
                XCTAssertEqual(result?.kind, .inferredMap)
                XCTAssertEqual(result?.needsReview, true)
                XCTAssertEqual(result?.text, name.replacingOccurrences(of: " ", with: "_") + " = {\"a\": 1, \"b\": 2}")
            }
            let sequence = SourceLanguage.python.proposal("\(name) equals 1 2 3")
            XCTAssertEqual(sequence?.text, name.replacingOccurrences(of: " ", with: "_") + " = [1, 2, 3]")
            XCTAssertEqual(sequence?.needsReview, false)
        }
    }

    func testNaturalAssignmentAndExplicitList() {
        let input = "set player scores to a dictionary with Alice ten and Bob twelve"
        guard case .binding(let binding) = BindingParser.parse(input) else {
            return XCTFail("Expected a typed assignment")
        }
        XCTAssertEqual(binding.words, ["player", "scores"])
        XCTAssertFalse(binding.inferredPairs)
        XCTAssertEqual(binding.value, .mapping([.init(key: "alice", value: .integer(10)),
                                                 .init(key: "bob", value: .integer(12))]))
        XCTAssertEqual(SourceLanguage.python.proposal(input)?.text, "player_scores = {\"alice\": 10, \"bob\": 12}")
        XCTAssertEqual(SourceLanguage.python.proposal(input)?.needsReview, false)
        XCTAssertEqual(SourceLanguage.python.command("dictionary equals list A one B two"), "dictionary = [a, 1, b, 2]")
    }

    func testConflictingDictionaryCueDoesNotBecomeAList() {
        XCTAssertNil(SourceLanguage.python.proposal(
            "dictionary A equals one two three"))
        XCTAssertEqual(SourceLanguage.python.proposal(
            "dictionary A equals list one two three")?.text,
            "dictionary_a = [1, 2, 3]")
        XCTAssertEqual(SourceLanguage.python.proposal(
            "dictionary A equals A one B two C three")?.text,
            "dictionary_a = {\"a\": 1, \"b\": 2, \"c\": 3}")
    }

    func testDemonstrativesRequireReview() {
        let value = SourceLanguage.python.proposal("This dictionary equals A one, B two, C three.")
        XCTAssertEqual(value?.text, "this_dictionary = {\"a\": 1, \"b\": 2, \"c\": 3}")
        XCTAssertEqual(value?.needsReview, true)
        XCTAssertNil(SourceLanguage.python.command("This list equals one two three"))
        XCTAssertEqual(SourceLanguage.python.command("print this dictionary"), "print(this_dictionary)")
    }

    func testPairsAbstainOnBadBoundariesDuplicatesAndHomophones() {
        for rhs in ["A one B", "a one, A two", "A, one B two", "a one", "a won b two",
                    "one, two and", "a one, b two then run", "x 1, y to", "a one b 09", "dictionary with"] {
            XCTAssertNil(SourceLanguage.python.proposal("inventory equals " + rhs), rhs)
        }
        XCTAssertNil(SourceLanguage.go.proposal("bag equals a true b false"))
        XCTAssertNil(SourceLanguage.automatic.proposal("a equals one"))
    }

    func testNamedSourceMustMatchWindowAndLanguage() {
        let bundle = "com.microsoft.VSCode"
        XCTAssertTrue(EditorEvidence.namedSource(bundle: bundle, title: "test.py", description: "test.py", languages: []))
        for label in ["other.py", "Terminal", "Search", ""] {
            XCTAssertFalse(EditorEvidence.namedSource(bundle: bundle, title: "test.py", description: label, languages: []))
        }
        XCTAssertFalse(EditorEvidence.namedSource(bundle: bundle, title: "test.py", description: "test.py", languages: [.swift]))
    }

    func testVSCodeObservedLabels() {
        for label in ["Untitled-2", "Untitled-1, preview", "Terminal", "Chat", "Untitled-2, search"] {
            XCTAssertEqual(EditorEvidence.untitledSource(bundle: "com.microsoft.VSCode",
                description: label, languages: [.python]), ["Untitled-2", "Untitled-1, preview"].contains(label))
            XCTAssertFalse(EditorEvidence.untitledSource(bundle: "com.microsoft.VSCode", description: label, languages: []))
            XCTAssertFalse(EditorEvidence.untitledSource(bundle: "com.google.Chrome", description: label, languages: [.python]))
        }
    }

    func testBrowserBoundaries() {
        XCTAssertTrue(WebEditorEvidence.knownHost("https://work.replit.com/example"))
        XCTAssertFalse(WebEditorEvidence.knownHost("https://example.org/?tab=replit.com"))
        XCTAssertFalse(WebEditorEvidence.knownHost("https://replit.com.example.org/"))
        XCTAssertFalse(WebEditorEvidence.isEditor(documentIdentifier: nil, windowTitle: "vscode.dev", role: "AXTextArea", labels: "text input"))
        XCTAssertEqual(EditorLanguageEvidence.matches(["Run Python File", "TypeScript Change language"]), Set([.python, .typescript]))
        XCTAssertNil(EditorLanguageEvidence.detect(["Run Python", "File"]))
    }

    func testReviewedAceEditorCanPasteButTerminalCannot() {
        XCTAssertTrue(HostedEditorReviewEvidence.accepts(
            documentIdentifier: "https://www.online-ide.com/", role: "AXTextArea",
            editorControl: true, languageCount: 1, hasSelectionRange: true))
        XCTAssertFalse(HostedEditorReviewEvidence.accepts(
            documentIdentifier: "https://www.online-ide.com/", role: "AXTextField",
            editorControl: true, languageCount: 1, hasSelectionRange: true))
        XCTAssertFalse(HostedEditorReviewEvidence.accepts(
            documentIdentifier: "https://replit.com/", role: "AXTextArea",
            editorControl: true, languageCount: 1, hasSelectionRange: true))
        XCTAssertFalse(HostedEditorReviewEvidence.accepts(
            documentIdentifier: "https://www.online-ide.com/", role: "AXTextArea",
            editorControl: true, languageCount: 2, hasSelectionRange: true))
        XCTAssertFalse(HostedEditorReviewEvidence.accepts(
            documentIdentifier: "https://www.online-ide.com/", role: "AXTextArea",
            editorControl: true, languageCount: 1, hasSelectionRange: false))
    }

    func testGenerativeResultsAreReviewed() {
        for language in SourceLanguage.allCases where language != .automatic {
            XCTAssertTrue(language.proposal("inventory equals apple one pear two")?.needsReview == true)
            XCTAssertEqual(language.proposal("new line")?.text, "\n")
            XCTAssertEqual(language.proposal("define class knight")?.needsReview, false)
        }
        XCTAssertEqual(SourceLanguage.python.proposal("Define self init.", preceding: "    class Knight:")?.text,
                       "\n        def __init__(self):")
        XCTAssertNil(SourceLanguage.python.proposal("Can you tell me about this loop?"))
    }
}

extension IntentArchitectureTests {
    func testScopeAndGrammarAreIndependent() throws {
        let command = try XCTUnwrap(SourceLanguage.python.proposal("define self init", preceding: "class Knight:"))
        XCTAssertTrue(command.safeForEditor(language: .python, preceding: "class Knight:"))
        XCTAssertFalse(command.safeForEditor(language: .python, preceding: "if always:"))
        XCTAssertNil(SourceLanguage.go.proposal("constructor", preceding: ""))
        let go = try XCTUnwrap(SourceLanguage.go.proposal("constructor", preceding: "type Knight struct {"))
        XCTAssertFalse(go.safeForEditor(language: .go, preceding: "type Knight struct {"))
    }
}

extension IntentArchitectureTests {
    func testLiteralOutput() {
        XCTAssertEqual(LiteralOutput.render("Print hello world.", title: "main.c", document: nil), #"puts("Hello World");"#)
        XCTAssertEqual(LiteralOutput.render("print quote Good morning end quote", title: "Demo.java", document: "/tmp/Demo.java"), #"System.out.println("Good morning");"#)
        XCTAssertNil(LiteralOutput.render("print hello world", title: "main.c", document: "/tmp/Demo.java"))
        XCTAssertNil(LiteralOutput.render("print variable", title: "main.c", document: nil))
    }
}

extension IntentArchitectureTests {
    func testVSCodeCPrintWithElectronRisk() throws {
        let bundle = "com.microsoft.VSCode"
        XCTAssertTrue(DestinationRiskClassifier.requiresExplicitReview(appName: "Code", bundleIdentifier: bundle, role: "AXTextArea", subrole: "", hasElectronFramework: true))
        XCTAssertTrue(EditorEvidence.namedSource(bundle: bundle, title: "main.c — example", description: "main.c", languages: []))
        XCTAssertEqual(LiteralOutput.render("Print hello, world.", title: "main.c — example", document: "file:///tmp/main.c"), #"puts("Hello World");"#)
        XCTAssertTrue(CodeDeliveryPolicy.insertsDirectly(grammarMatched: true, canPreviewCode: true, editorControl: true))
        XCTAssertFalse(CodeDeliveryPolicy.insertsDirectly(grammarMatched: true, canPreviewCode: false, editorControl: true))
    }
}
