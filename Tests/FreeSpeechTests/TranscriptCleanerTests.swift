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

    func testDestinationIdentityBeatsIncidentalWords() {
        for (url, title, expected) in [
            ("https://mail.google.com/mail/", "Cursor and Xcode", WritingProfile.email),
            ("https://docs.google.com/document/d/a", "Email templates", .notes),
            ("https://app.slack.com/client/", "Terminal", .message),
            ("https://example.org/?next=replit.com", "Demo", .general),
            ("https://mail.google.com.example.org/", "Gmail", .general),
            ("https://www.online-ide.com/", "Mail", .code)
        ] {
            XCTAssertEqual(WritingProfile.suggested(appName: "Chrome", bundle: "com.google.Chrome",
                windowTitle: title, documentIdentifier: url), expected, url)
        }
        XCTAssertEqual(WritingProfile.suggested(appName: "ChatGPT", bundle: "com.openai.codex",
            windowTitle: "Email from Cursor"), .general)
        XCTAssertEqual(WritingProfile.suggested(appName: "Code", bundle: "com.microsoft.VSCode",
            windowTitle: "email.py"), .code)
    }

    func testMailFields() {
        for (role, label, expected) in [("AXTextArea", "Message body", WritingProfile.email),
            ("AXTextField", "To", .general), ("AXTextArea", "Subject", .general),
            ("AXTextArea", "Search mail", .general)] {
            XCTAssertEqual(WritingProfile.suggested(appName: "Mail", bundle: "com.apple.mail",
                fieldRole: role, fieldLabel: label), expected)
        }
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
