import XCTest
@testable import A1Voice

final class AppContextSafetyTests: XCTestCase {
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

    func testGuardedPasteIsLimitedToNonSecureCodexControls() {
        XCTAssertTrue(DestinationCapabilityClassifier.allowsGuardedPaste(
            appName: "ChatGPT", bundleIdentifier: "com.openai.codex",
            role: "AXGroup", subrole: ""))
        XCTAssertFalse(DestinationCapabilityClassifier.allowsGuardedPaste(
            appName: "ChatGPT", bundleIdentifier: "com.openai.codex",
            role: "AXSecureTextField", subrole: "AXSecureTextField"))
        XCTAssertFalse(DestinationCapabilityClassifier.allowsGuardedPaste(
            appName: "Notes", bundleIdentifier: "com.apple.Notes",
            role: "AXTextArea", subrole: ""))
    }
}
