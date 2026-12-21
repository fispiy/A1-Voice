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
    let isSecure: Bool
    let isTerminal: Bool
    let suggestedProfile: WritingProfile
    fileprivate let focusedElement: AXUIElement?
    fileprivate let windowElement: AXUIElement?
}

enum InsertionResult: Equatable {
    case inserted
    case held(String)
}

@MainActor
final class AppContextService {
    func capture() -> AppContextSnapshot {
        let application = NSWorkspace.shared.frontmostApplication
        let element = Self.focusedElement()
        let role = Self.stringAttribute(kAXRoleAttribute, from: element) ?? ""
        let subrole = Self.stringAttribute(kAXSubroleAttribute, from: element) ?? ""
        let secure = Self.isSecure(role: role, subrole: subrole)
        let selected = secure ? "" : (Self.stringAttribute(kAXSelectedTextAttribute, from: element) ?? "")
        let appName = application?.localizedName ?? "Unknown app"
        let bundle = application?.bundleIdentifier ?? ""
        let window = Self.elementAttribute(kAXWindowAttribute, from: element)
        let terminalKey = (appName + " " + bundle).lowercased()
        let isTerminal = ["terminal", "iterm", "warp", "alacritty", "kitty", "wezterm"]
            .contains(where: terminalKey.contains)

        return AppContextSnapshot(
            applicationName: appName,
            bundleIdentifier: bundle,
            processIdentifier: application?.processIdentifier ?? 0,
            role: role,
            selectedText: selected,
            selectedRange: secure ? nil : Self.rangeAttribute(kAXSelectedTextRangeAttribute, from: element),
            elementIdentifier: secure ? nil : Self.stringAttribute(kAXIdentifierAttribute, from: element),
            windowTitle: secure ? nil : Self.stringAttribute(kAXTitleAttribute, from: window),
            isSecure: secure,
            isTerminal: isTerminal,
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

        let role = Self.stringAttribute(kAXRoleAttribute, from: currentElement) ?? ""
        let subrole = Self.stringAttribute(kAXSubroleAttribute, from: currentElement) ?? ""
        guard !Self.isSecure(role: role, subrole: subrole) else {
            return .held("The destination became protected")
        }
        if let originalWindow = original.windowElement,
           let currentWindow = Self.elementAttribute(kAXWindowAttribute, from: currentElement),
           !CFEqual(originalWindow, currentWindow) {
            return .held("The destination window changed")
        }
        if original.windowTitle != Self.stringAttribute(kAXTitleAttribute, from: original.windowElement) {
            return .held("The destination view changed")
        }
        if let identifier = original.elementIdentifier,
           identifier != Self.stringAttribute(kAXIdentifierAttribute, from: currentElement) {
            return .held("The destination control changed")
        }
        guard original.selectedRange == Self.rangeAttribute(kAXSelectedTextRangeAttribute, from: currentElement) else {
            return .held("The caret or selection moved")
        }
        if editing {
            guard original.selectedText == Self.stringAttribute(kAXSelectedTextAttribute, from: currentElement) else {
                return .held("The selected text changed")
            }
        }

        var settable = DarwinBoolean(false)
        guard AXUIElementIsAttributeSettable(
            currentElement, kAXSelectedTextAttribute as CFString, &settable) == .success,
            settable.boolValue else {
            return .held("Direct insertion is unsupported in this field")
        }
        guard AXUIElementSetAttributeValue(
            currentElement, kAXSelectedTextAttribute as CFString, text as CFString) == .success else {
            return .held("The destination rejected the insertion")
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
}
