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
}
