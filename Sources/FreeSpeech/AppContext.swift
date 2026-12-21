import AppKit
import ApplicationServices

struct TextRange: Equatable {
    let location: Int
    let length: Int
}

struct AppContextSnapshot {
    let applicationName: String
    let bundleIdentifier: String
    let processIdentifier: pid_t
    let role: String
    let selectedText: String
    let selectedRange: TextRange?
    let elementIdentifier: String?
    let windowTitle: String?
    let documentIdentifier: String?
    let characterCount: Int?
    let contextBefore: String?
    let contextAfter: String?
    let isSecure: Bool
    let isTerminal: Bool
    let requiresExplicitInsertionReview: Bool
    let isReadableTarget: Bool
    let suggestedProfile: WritingProfile
    fileprivate let focusedElement: AXUIElement?
    fileprivate let windowElement: AXUIElement?
}

enum InsertionResult: Equatable {
    case inserted
    case held(String)
    case unsupported(String)
    case rejected(String)
    case uncertain(String)
}

@MainActor
final class AppContextService {
    func capture() -> AppContextSnapshot {
        let application = NSWorkspace.shared.frontmostApplication
        let element = Self.focusedElement()
        let appName = application?.localizedName ?? "Unknown app"
        let bundle = application?.bundleIdentifier ?? ""
        let terminalKey = (appName + " " + bundle).lowercased()
        let isTerminal = ["terminal", "iterm", "warp", "alacritty", "kitty", "wezterm"]
            .contains(where: terminalKey.contains)
        let protectedApp = ["1password", "bitwarden", "lastpass", "dashlane", "keepass", "passwords"]
            .contains(where: terminalKey.contains)
        let roleValue = Self.stringAttribute(kAXRoleAttribute, from: element)
        let subroleValue = Self.stringAttribute(kAXSubroleAttribute, from: element)
        let role = roleValue ?? ""
        let subrole = subroleValue ?? ""
        let electronFramework = application?.bundleURL?
            .appendingPathComponent("Contents/Frameworks/Electron Framework.framework").path
        let requiresReview = DestinationRiskClassifier.requiresExplicitReview(
            appName: appName,
            bundleIdentifier: bundle,
            role: role,
            subrole: subrole,
            hasElectronFramework: electronFramework.map(FileManager.default.fileExists) ?? false)
        let classificationSucceeded = element != nil && roleValue != nil
        var initialPID: pid_t = 0
        let pidMatches = element != nil
            && AXUIElementGetPid(element!, &initialPID) == .success
            && initialPID == application?.processIdentifier
        let secure = protectedApp || Self.isSecure(role: role, subrole: subrole)
        // Classification and app exclusion happen before any selection content is read.
        let readable = classificationSucceeded && pidMatches && !secure && !isTerminal
        let range = readable ? Self.rangeAttribute(kAXSelectedTextRangeAttribute, from: element) : nil
        let selected = readable && (range?.length ?? 0) > 0
            ? (Self.stringAttribute(kAXSelectedTextAttribute, from: element) ?? "") : ""
        let window = readable ? Self.elementAttribute(kAXWindowAttribute, from: element) : nil
        let count = readable ? Self.intAttribute(kAXNumberOfCharactersAttribute, from: element) : nil
        let context = Self.context(around: range, characterCount: count, element: element)

        return AppContextSnapshot(
            applicationName: appName,
            bundleIdentifier: bundle,
            processIdentifier: application?.processIdentifier ?? 0,
            role: role,
            selectedText: selected,
            selectedRange: range,
            elementIdentifier: readable ? Self.stringAttribute(kAXIdentifierAttribute, from: element) : nil,
            windowTitle: readable ? Self.stringAttribute(kAXTitleAttribute, from: window) : nil,
            documentIdentifier: readable ? Self.stringAttribute(kAXDocumentAttribute, from: window) : nil,
            characterCount: count,
            contextBefore: context.before,
            contextAfter: context.after,
            isSecure: secure,
            isTerminal: isTerminal,
            requiresExplicitInsertionReview: requiresReview,
            isReadableTarget: readable,
            suggestedProfile: WritingProfile.suggested(appName: appName, bundle: bundle),
            focusedElement: element,
            windowElement: window)
    }

    /// Commits once through Accessibility, but only if the original destination is still provably focused.
    /// Clipboard fallback is deliberately excluded until an app-specific integration can prove its outcome.
    func insert(_ text: String, into original: AppContextSnapshot, editing: Bool) -> InsertionResult {
        guard !text.isEmpty else { return .held("The draft was empty") }
        guard !original.isSecure else { return .held("The original destination was protected") }
        guard !original.isTerminal else { return .held("Terminal drafts require review") }
        guard original.isReadableTarget else { return .held("The destination could not be classified safely") }
        guard let app = NSWorkspace.shared.frontmostApplication,
              app.processIdentifier == original.processIdentifier,
              app.bundleIdentifier == original.bundleIdentifier else {
            return .held("The destination application changed")
        }
        guard let originalElement = original.focusedElement,
              let currentElement = Self.focusedElement(),
              CFEqual(originalElement, currentElement) else {
            return .held("The focused text field changed")
        }
        var elementPID: pid_t = 0
        guard AXUIElementGetPid(currentElement, &elementPID) == .success,
              elementPID == original.processIdentifier else {
            return .held("The focused control belongs to a different process")
        }

        let role = Self.stringAttribute(kAXRoleAttribute, from: currentElement) ?? ""
        let subrole = Self.stringAttribute(kAXSubroleAttribute, from: currentElement) ?? ""
        guard !Self.isSecure(role: role, subrole: subrole) else {
            return .held("The destination became protected")
        }
        guard role == original.role else {
            return .held("The destination control type changed")
        }
        guard let originalWindow = original.windowElement,
              let currentWindow = Self.elementAttribute(kAXWindowAttribute, from: currentElement),
              CFEqual(originalWindow, currentWindow) else {
            return .held("The destination window is unavailable or changed")
        }
        if original.windowTitle != Self.stringAttribute(kAXTitleAttribute, from: currentWindow) {
            return .held("The destination view changed")
        }
        if original.documentIdentifier != Self.stringAttribute(kAXDocumentAttribute, from: currentWindow) {
            return .held("The destination document changed")
        }
        if let identifier = original.elementIdentifier,
           identifier != Self.stringAttribute(kAXIdentifierAttribute, from: currentElement) {
            return .held("The destination control changed")
        }
        guard let originalRange = original.selectedRange,
              let currentRange = Self.rangeAttribute(kAXSelectedTextRangeAttribute, from: currentElement),
              originalRange == currentRange else {
            return .held("The caret or selection moved")
        }
        if editing || originalRange.length > 0 {
            guard original.selectedText == Self.stringAttribute(kAXSelectedTextAttribute, from: currentElement) else {
                return .held("The selected text changed")
            }
        }

        var settable = DarwinBoolean(false)
        guard AXUIElementIsAttributeSettable(
            currentElement, kAXSelectedTextAttribute as CFString, &settable) == .success,
            settable.boolValue else {
            return .unsupported("Direct insertion is unsupported in this field")
        }
        let writeError = AXUIElementSetAttributeValue(
            currentElement, kAXSelectedTextAttribute as CFString, text as CFString)
        guard writeError == .success else {
            if writeError == .cannotComplete || writeError == .failure {
                return .uncertain("Accessibility returned \(writeError.rawValue); the write may have completed. Check the field before copying")
            }
            return .rejected("The destination rejected the insertion (AX error \(writeError.rawValue))")
        }
        let insertedLength = (text as NSString).length
        guard let originalCount = original.characterCount,
              let currentCount = Self.intAttribute(kAXNumberOfCharactersAttribute, from: currentElement),
              currentCount == originalCount - originalRange.length + insertedLength,
              Self.stringForRange(
                TextRange(location: originalRange.location, length: insertedLength),
                from: currentElement) == text else {
            return .uncertain("The write returned success, but the destination value did not verify; check the field before copying")
        }
        let currentContext = Self.context(
            around: TextRange(location: originalRange.location, length: insertedLength),
            characterCount: currentCount, element: currentElement)
        guard currentContext.before == original.contextBefore,
              currentContext.after == original.contextAfter else {
            return .uncertain("The destination changed around the insertion; check the field before copying")
        }
        return .inserted
    }

    private static func focusedElement() -> AXUIElement? {
        let system = AXUIElementCreateSystemWide()
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            system, kAXFocusedUIElementAttribute as CFString, &value) == .success,
              let value else { return nil }
        return unsafeBitCast(value, to: AXUIElement.self)
    }

    private static func isSecure(role: String, subrole: String) -> Bool {
        role == "AXSecureTextField" || subrole == "AXSecureTextField"
    }

    private static func stringAttribute(_ key: String, from element: AXUIElement?) -> String? {
        guard let element else { return nil }
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, key as CFString, &value) == .success else { return nil }
        return value as? String
    }

    private static func elementAttribute(_ key: String, from element: AXUIElement?) -> AXUIElement? {
        guard let element else { return nil }
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, key as CFString, &value) == .success,
              let value else { return nil }
        return unsafeBitCast(value, to: AXUIElement.self)
    }

    private static func rangeAttribute(_ key: String, from element: AXUIElement?) -> TextRange? {
        guard let element else { return nil }
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, key as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        let axValue = unsafeBitCast(value, to: AXValue.self)
        guard AXValueGetType(axValue) == .cfRange else { return nil }
        var range = CFRange()
        guard AXValueGetValue(axValue, .cfRange, &range) else { return nil }
        return TextRange(location: range.location, length: range.length)
    }

    private static func intAttribute(_ key: String, from element: AXUIElement?) -> Int? {
        guard let element else { return nil }
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, key as CFString, &value) == .success else { return nil }
        return (value as? NSNumber)?.intValue
    }

    private static func stringForRange(_ range: TextRange, from element: AXUIElement?) -> String? {
        guard let element else { return nil }
        var cfRange = CFRange(location: range.location, length: range.length)
        guard let parameter = AXValueCreate(.cfRange, &cfRange) else { return nil }
        var value: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(
            element, kAXStringForRangeParameterizedAttribute as CFString, parameter, &value) == .success else { return nil }
        return value as? String
    }

    private static func context(
        around range: TextRange?, characterCount: Int?, element: AXUIElement?
    ) -> (before: String?, after: String?) {
        guard let range, let characterCount else { return (nil, nil) }
        let beforeStart = max(0, range.location - 16)
        let afterStart = range.location + range.length
        return (
            stringForRange(
                TextRange(location: beforeStart, length: range.location - beforeStart), from: element),
            stringForRange(
                TextRange(location: afterStart, length: min(16, max(0, characterCount - afterStart))),
                from: element))
    }
}

enum DestinationRiskClassifier {
    /// Browser and Electron controls can keep the same Accessibility identity while the
    /// page, conversation, or workspace behind them changes. Unknown apps are classified
    /// by structure and naming as well as by known bundle identifiers.
    static func requiresExplicitReview(
        appName: String,
        bundleIdentifier: String,
        role: String,
        subrole: String,
        hasElectronFramework: Bool
    ) -> Bool {
        if hasElectronFramework { return true }
        let identity = "\(appName) \(bundleIdentifier)".lowercased()
        let webIdentityTokens = [
            "browser", "safari", "chrome", "chromium", "firefox", "edge", "brave",
            "opera", "vivaldi", "orion", "arc", "dia", "slack", "discord", "notion",
            "vscode", "visual studio code", "codex"
        ]
        if webIdentityTokens.contains(where: identity.contains) { return true }
        let accessibilityRole = "\(role) \(subrole)".lowercased()
        return accessibilityRole.contains("webarea") || accessibilityRole.contains("browser")
    }
}
