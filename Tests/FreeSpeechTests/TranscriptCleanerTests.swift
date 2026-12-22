import XCTest
@testable import A1Voice

final class TranscriptCleanerTests: XCTestCase {
    func testSpokenPunctuation() {
        XCTAssertEqual(TranscriptCleaner.clean("Hello comma world period"), "Hello, world.")
    }

    func testWhitespace() {
        XCTAssertEqual(TranscriptCleaner.clean("  A   short   note  "), "A short note")
    }

    func testCommonProductNamesUseCanonicalSpelling() {
        XCTAssertEqual(
            TranscriptCleaner.clean("Chat GPT, please open Git Hub in Mac OS."),
            "ChatGPT, please open GitHub in macOS.")
        XCTAssertEqual(
            TranscriptCleaner.clean("Use Open AI in X code on my i phone."),
            "Use OpenAI in Xcode on my iPhone.")
        XCTAssertEqual(
            TranscriptCleaner.clean("Today I'm using A One voice to show this."),
            "Today I'm using A1 Voice to show this.")
        XCTAssertEqual(TranscriptCleaner.clean("Open the A One app."), "Open the A1 app.")
        XCTAssertEqual(TranscriptCleaner.clean("I need a one-time fee."), "I need a one-time fee.")
        XCTAssertEqual(TranscriptCleaner.clean("I need a one."), "I need a one.")
    }

    func testNewParagraph() {
        XCTAssertEqual(TranscriptCleaner.clean("First new paragraph Second"), "First\n\nSecond")
    }

    func testSafeguardPreservesNumbers() {
        let raw = "Send 42 units to dock 7"
        let candidate = "Send forty-two units to dock seven."
        XCTAssertEqual(TranscriptCleaner.safeguard(raw: raw, candidate: candidate), TranscriptCleaner.clean(raw))
    }

    func testSafeguardAcceptsConservativeCleanup() {
        let raw = "hello comma world period"
        let candidate = "Hello, world."
        XCTAssertEqual(TranscriptCleaner.safeguard(raw: raw, candidate: candidate), candidate)
    }

    func testSafeguardRejectsWildExpansion() {
        let raw = "Short note"
        let candidate = String(repeating: "unrelated ", count: 30)
        XCTAssertEqual(TranscriptCleaner.safeguard(raw: raw, candidate: candidate), TranscriptCleaner.clean(raw))
    }

    func testApplicationProfiles() {
        XCTAssertEqual(WritingProfile.suggested(appName: "Mail", bundle: "com.apple.mail"), .email)
        XCTAssertEqual(WritingProfile.suggested(appName: "Xcode", bundle: "com.apple.dt.Xcode"), .code)
        XCTAssertEqual(WritingProfile.suggested(appName: "Slack", bundle: "com.tinyspeck.slackmacgap"), .message)
        XCTAssertEqual(
            WritingProfile.suggested(
                appName: "Google Chrome", bundle: "com.google.Chrome",
                windowTitle: "Inbox (3) - Gmail", documentIdentifier: "https://mail.google.com/mail/u/0/"),
            .email)
        XCTAssertEqual(
            WritingProfile.suggested(
                appName: "Safari", bundle: "com.apple.Safari",
                windowTitle: "General | Slack", documentIdentifier: "https://app.slack.com/client/team/channel"),
            .message)
        XCTAssertEqual(
            WritingProfile.suggested(
                appName: "Google Chrome", bundle: "com.google.Chrome",
                windowTitle: "New message - Outlook", documentIdentifier: "https://outlook.office.com/mail/deeplink/compose"),
            .email)
        XCTAssertEqual(
            WritingProfile.suggested(
                appName: "Safari", bundle: "com.apple.Safari",
                windowTitle: "Compose - Proton Mail", documentIdentifier: "https://mail.proton.me/u/0/inbox"),
            .email)
        XCTAssertEqual(WritingProfile.suggested(appName: "Preview", bundle: "com.apple.Preview"), .general)
        XCTAssertEqual(
            WritingProfile.suggested(
                appName: "Google Chrome", bundle: "com.google.Chrome",
                windowTitle: "Online IDE", documentIdentifier: "https://www.online-ide.com/"),
            .code)
        XCTAssertEqual(WritingProfile.automatic.title, "Automatic")
        XCTAssertEqual(WritingProfile.general.title, "Plain text")
    }
}
