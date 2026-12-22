import XCTest
@testable import A1Voice

final class AppContextSafetyTests: XCTestCase {
    func testWebEditorEvidenceRecognizesEditorsWithoutClassifyingOrdinaryPages() {
        XCTAssertTrue(WebEditorEvidence.isEditor(
            documentIdentifier: "https://www.online-ide.com/", windowTitle: "Online IDE",
            role: "AXTextArea", labels: "text entry area"))
        XCTAssertFalse(WebEditorEvidence.isEditor(
            documentIdentifier: "https://www.online-ide.com/", windowTitle: "Online IDE",
            role: "AXTextField", labels: "Terminal input"))
        XCTAssertFalse(WebEditorEvidence.isEditor(
            documentIdentifier: "https://docs.google.com/document/d/1", windowTitle: "Notes",
            role: "AXTextArea", labels: "text entry area"))
        XCTAssertTrue(WebEditorEvidence.isEditor(
            documentIdentifier: "https://example.dev/", windowTitle: "Project",
            role: "AXTextArea", labels: "monaco-editor"))
    }

    func testDoubleTapEntersHandsFreeAndSingleTapFinishesAfterWindow() {
        var recognizer = HandsFreeTapRecognizer()
        XCTAssertEqual(recognizer.pressed(), .begin)
        XCTAssertEqual(recognizer.released(after: 0.10), .awaitSecondTap)
        XCTAssertEqual(recognizer.pressed(), .enterHandsFree)
        XCTAssertEqual(recognizer.timeout(), .none)

        recognizer.reset()
        XCTAssertEqual(recognizer.pressed(), .begin)
        XCTAssertEqual(recognizer.released(after: 0.10), .awaitSecondTap)
        XCTAssertEqual(recognizer.timeout(), .finish)
        XCTAssertEqual(recognizer.pressed(), .begin)
        XCTAssertEqual(recognizer.released(after: 0.60), .finish)
    }

    func testUnlistedBrowsersAndElectronAppsRequireReview() {
        XCTAssertTrue(DestinationRiskClassifier.requiresExplicitReview(
            appName: "Orion", bundleIdentifier: "com.kagi.kagimacOS",
            role: "AXTextArea", subrole: "", hasElectronFramework: false))
        XCTAssertTrue(DestinationRiskClassifier.requiresExplicitReview(
            appName: "A New Desktop Client", bundleIdentifier: "org.example.client",
            role: "AXTextArea", subrole: "", hasElectronFramework: true))
        XCTAssertTrue(DestinationRiskClassifier.requiresExplicitReview(
            appName: "Unknown", bundleIdentifier: "org.example.unknown",
            role: "AXWebArea", subrole: "", hasElectronFramework: false))
        XCTAssertFalse(DestinationRiskClassifier.requiresExplicitReview(
            appName: "TextEdit", bundleIdentifier: "com.apple.TextEdit",
            role: "AXTextArea", subrole: "", hasElectronFramework: false))
    }

    func testGuardedPasteAllowsEditableControlsButNotSecureOrNonEditableControls() {
        XCTAssertTrue(DestinationCapabilityClassifier.allowsGuardedPaste(
            appName: "ChatGPT", bundleIdentifier: "com.openai.codex",
            role: "AXGroup", subrole: ""))
        XCTAssertFalse(DestinationCapabilityClassifier.allowsGuardedPaste(
            appName: "ChatGPT", bundleIdentifier: "com.openai.codex",
            role: "AXSecureTextField", subrole: "AXSecureTextField"))
        XCTAssertTrue(DestinationCapabilityClassifier.allowsGuardedPaste(
            appName: "Notes", bundleIdentifier: "com.apple.Notes",
            role: "AXTextArea", subrole: ""))
        XCTAssertTrue(DestinationCapabilityClassifier.allowsGuardedPaste(
            appName: "Preview", bundleIdentifier: "com.apple.Preview",
            role: "AXButton", subrole: ""))
        XCTAssertTrue(DestinationCapabilityClassifier.allowsGuardedPaste(
            appName: "Google Chrome", bundleIdentifier: "com.google.Chrome",
            role: "AXWebArea", subrole: ""))
        XCTAssertTrue(DestinationCapabilityClassifier.allowsGuardedPaste(
            appName: "Safari", bundleIdentifier: "com.apple.Safari",
            role: "AXStaticText", subrole: ""))
        XCTAssertTrue(DestinationCapabilityClassifier.allowsGuardedPaste(
            appName: "Codex", bundleIdentifier: "com.openai.codex",
            role: "AXUnknownEditor", subrole: ""))
    }

    func testMissingRangeDoesNotForceChatGPTIntoCopyOnlyReview() {
        XCTAssertFalse(ReviewDeliveryPolicy.isCopyOnly(
            hasSelectionRange: false, allowsGuardedPaste: true))
        XCTAssertFalse(ReviewDeliveryPolicy.isCopyOnly(
            hasSelectionRange: true, allowsGuardedPaste: false))
        XCTAssertTrue(ReviewDeliveryPolicy.isCopyOnly(
            hasSelectionRange: false, allowsGuardedPaste: false))
        XCTAssertFalse(ReviewDeliveryPolicy.requiresReview(
            contentNeedsReview: false,
            hasSelectionRange: false,
            allowsGuardedPaste: true,
            destinationRequiresReview: true,
            confirmRiskyDestinations: false))
        XCTAssertTrue(ReviewDeliveryPolicy.requiresReview(
            contentNeedsReview: false,
            hasSelectionRange: false,
            allowsGuardedPaste: true,
            destinationRequiresReview: true,
            confirmRiskyDestinations: true))
        XCTAssertTrue(ReviewDeliveryPolicy.requiresReview(
            contentNeedsReview: true,
            hasSelectionRange: false,
            allowsGuardedPaste: true,
            destinationRequiresReview: false,
            confirmRiskyDestinations: false))
    }

    func testVerifiedClosedGrammarCodeInsertsWithoutPreview() {
        XCTAssertTrue(CodeDeliveryPolicy.insertsDirectly(
            grammarMatched: true, canPreviewCode: true, editorControl: true))
        XCTAssertFalse(CodeDeliveryPolicy.insertsDirectly(
            grammarMatched: false, canPreviewCode: true, editorControl: true))
        XCTAssertFalse(CodeDeliveryPolicy.insertsDirectly(
            grammarMatched: true, canPreviewCode: false, editorControl: true))
        XCTAssertFalse(CodeDeliveryPolicy.insertsDirectly(
            grammarMatched: true, canPreviewCode: true, editorControl: false))
    }

    func testEverydayApplicationMatrixDoesNotBecomeCopyOnly() {
        let destinations: [(String, String, String, Bool)] = [
            ("ChatGPT", "com.openai.codex", "AXGroup", false),
            ("Google Docs", "com.google.Chrome", "AXWebArea", false),
            ("Claude", "com.google.Chrome", "AXTextArea", false),
            ("Visual Studio Code", "com.microsoft.VSCode", "AXTextArea", false),
            ("Messages", "com.apple.MobileSMS", "AXTextArea", true),
            ("Mail", "com.apple.mail", "AXTextArea", true),
            ("Notes", "com.apple.Notes", "AXTextArea", true),
            ("Slack", "com.tinyspeck.slackmacgap", "AXTextArea", false),
            ("Discord", "com.hnc.Discord", "AXTextArea", false),
            ("TextEdit", "com.apple.TextEdit", "AXTextArea", true)
        ]
        for (name, bundle, role, hasRange) in destinations {
            let guarded = DestinationCapabilityClassifier.allowsGuardedPaste(
                appName: name, bundleIdentifier: bundle, role: role, subrole: "")
            XCTAssertFalse(ReviewDeliveryPolicy.isCopyOnly(
                hasSelectionRange: hasRange, allowsGuardedPaste: guarded), name)
            XCTAssertFalse(ReviewDeliveryPolicy.requiresReview(
                contentNeedsReview: false,
                hasSelectionRange: hasRange,
                allowsGuardedPaste: guarded,
                destinationRequiresReview: true,
                confirmRiskyDestinations: false), name)
        }

        XCTAssertTrue(ReviewDeliveryPolicy.isCopyOnly(
            hasSelectionRange: false, allowsGuardedPaste: false))
    }

    func testApplicationOnlyPasteSupportsAppsButBlocksSensitiveDestinations() {
        XCTAssertTrue(DestinationCapabilityClassifier.allowsApplicationOnlyPaste(
            appName: "ChatGPT", bundleIdentifier: "com.openai.codex",
            isSecure: false, isTerminal: false))
        XCTAssertTrue(DestinationCapabilityClassifier.allowsApplicationOnlyPaste(
            appName: "Google Chrome", bundleIdentifier: "com.google.Chrome",
            isSecure: false, isTerminal: false))
        XCTAssertFalse(DestinationCapabilityClassifier.allowsApplicationOnlyPaste(
            appName: "Bitwarden", bundleIdentifier: "com.bitwarden.desktop",
            isSecure: true, isTerminal: false))
        XCTAssertFalse(DestinationCapabilityClassifier.allowsApplicationOnlyPaste(
            appName: "Terminal", bundleIdentifier: "com.apple.Terminal",
            isSecure: false, isTerminal: true))
        XCTAssertFalse(DestinationCapabilityClassifier.allowsApplicationOnlyPaste(
            appName: "Unknown app", bundleIdentifier: "",
            isSecure: false, isTerminal: false))
    }

    func testRendererOwnershipRequiresSameApplicationIdentity() {
        XCTAssertTrue(ProcessOwnershipClassifier.isSameApplication(
            frontProcessIdentifier: 100, frontBundleIdentifier: "com.openai.codex",
            frontBundlePath: "/Applications/Codex.app",
            focusedProcessIdentifier: 101,
            focusedBundleIdentifier: "com.openai.codex.helper.renderer",
            focusedBundlePath: "/Applications/Codex.app/Contents/Frameworks/Codex Helper.app"))
        XCTAssertTrue(ProcessOwnershipClassifier.isSameApplication(
            frontProcessIdentifier: 100, frontBundleIdentifier: "com.example.app",
            frontBundlePath: "/Applications/Example.app",
            focusedProcessIdentifier: 102, focusedBundleIdentifier: nil,
            focusedBundlePath: "/Applications/Example.app/Contents/Frameworks/Helper.app"))
        XCTAssertFalse(ProcessOwnershipClassifier.isSameApplication(
            frontProcessIdentifier: 100, frontBundleIdentifier: "com.openai.codex",
            frontBundlePath: "/Applications/Codex.app",
            focusedProcessIdentifier: 200,
            focusedBundleIdentifier: "com.attacker.codex",
            focusedBundlePath: "/Applications/Other.app"))
        XCTAssertFalse(ProcessOwnershipClassifier.isSameApplication(
            frontProcessIdentifier: 100, frontBundleIdentifier: "",
            frontBundlePath: nil, focusedProcessIdentifier: 200,
            focusedBundleIdentifier: nil, focusedBundlePath: nil))
    }

    func testWindowlessRendererRequiresGuardedPasteAndMatchingAbsence() {
        XCTAssertTrue(DestinationCapabilityClassifier.allowsWindowlessRevalidation(
            allowsGuardedPaste: true, currentWindowIsMissing: true))
        XCTAssertFalse(DestinationCapabilityClassifier.allowsWindowlessRevalidation(
            allowsGuardedPaste: false, currentWindowIsMissing: true))
        XCTAssertFalse(DestinationCapabilityClassifier.allowsWindowlessRevalidation(
            allowsGuardedPaste: true, currentWindowIsMissing: false))
    }

    func testBrowserRichTextPrefersGuardedPaste() {
        XCTAssertTrue(DestinationCapabilityClassifier.prefersGuardedPaste(
            appName: "Google Chrome", bundleIdentifier: "com.google.Chrome", role: "AXTextArea"))
        XCTAssertTrue(DestinationCapabilityClassifier.prefersGuardedPaste(
            appName: "Unknown", bundleIdentifier: "org.example.web", role: "AXWebArea"))
        XCTAssertFalse(DestinationCapabilityClassifier.prefersGuardedPaste(
            appName: "TextEdit", bundleIdentifier: "com.apple.TextEdit", role: "AXTextArea"))
        XCTAssertFalse(DestinationCapabilityClassifier.prefersGuardedPaste(
            appName: "Safari", bundleIdentifier: "com.apple.Safari", role: "AXSecureTextField"))
    }

    func testCompatibilityGroupPasteIsLimitedToKnownEverydayEditors() {
        XCTAssertTrue(DestinationCapabilityClassifier.allowsCompatibilityGroupPaste(
            appName: "ChatGPT", bundleIdentifier: "com.openai.codex"))
        XCTAssertTrue(DestinationCapabilityClassifier.allowsCompatibilityGroupPaste(
            appName: "Visual Studio Code", bundleIdentifier: "com.microsoft.VSCode"))
        XCTAssertTrue(DestinationCapabilityClassifier.allowsCompatibilityGroupPaste(
            appName: "Google Chrome", bundleIdentifier: "com.google.Chrome"))
        XCTAssertFalse(DestinationCapabilityClassifier.allowsCompatibilityGroupPaste(
            appName: "Unknown Utility", bundleIdentifier: "org.example.utility"))
    }

    func testCustomShortcutPersistsAndLegacyDefaultMigrates() {
        XCTAssertEqual(HotKeyChoice(rawValue: "optionSpace"), .optionSpace)
        let custom = HotKeyChoice(keyCode: 0, modifiers: 2304, keyName: "A")
        XCTAssertEqual(HotKeyChoice(rawValue: custom.rawValue), custom)
        XCTAssertEqual(custom.label, "⌥⌘ A")
        let optionOnly = HotKeyChoice(keyCode: 58, modifiers: 2048, keyName: "", modifierOnly: true)
        XCTAssertEqual(HotKeyChoice(rawValue: optionOnly.rawValue), optionOnly)
        XCTAssertEqual(optionOnly.label, "⌥")
    }

    func testMountedInstallerCopyIsDistinguishedFromApplicationsCopy() {
        XCTAssertTrue(LaunchLocation.isMountedDiskImage("/Volumes/A1 Voice/A1 Voice.app"))
        XCTAssertFalse(LaunchLocation.isMountedDiskImage("/Applications/A1 Voice.app"))
        XCTAssertFalse(LaunchLocation.isMountedDiskImage("/Users/test/Applications/A1 Voice.app"))
    }
}
