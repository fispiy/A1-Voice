import AppKit
import ApplicationServices
import Carbon.HIToolbox

struct TextRange: Equatable {
    let location: Int
    let length: Int
}

struct AppContextSnapshot {
    let editorControl: Bool
    let explicitEditorLabel: Bool
    let editorLanguages: Set<SourceLanguage>
    var editorLanguageHint: SourceLanguage? { editorLanguages.count == 1 ? editorLanguages.first : nil }
    var potentialCodeTarget: Bool {
        editorControl || SourceLanguage.isEditor(bundleIdentifier)
            || WebEditorEvidence.knownHost(documentIdentifier)
    }
    let overlayTarget: OverlayTarget
    let applicationName: String
    let applicationIcon: NSImage?
    let bundleIdentifier: String
    let processIdentifier: pid_t
    let focusedProcessIdentifier: pid_t
    let role: String
    let subrole: String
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
    let allowsApplicationPaste: Bool
    let allowsGuardedPaste: Bool
    let suggestedProfile: WritingProfile
    fileprivate let focusedElement: AXUIElement?
    fileprivate let windowElement: AXUIElement?

    var canPreviewCode: Bool {
        explicitEditorLabel && isReadableTarget && !isTerminal && !isSecure && focusedElement != nil
            && windowElement != nil && selectedRange?.length == 0
            && ["AXTextArea", "AXTextField"].contains(role)
    }
}

enum InsertionResult: Equatable {
    case inserted
    case insertedUnverified
    case held(String)
    case unsupported(String)
    case rejected(String)
    case uncertain(String)
}

@MainActor
final class AppContextService {
    func capture() -> AppContextSnapshot {
        let application = NSWorkspace.shared.frontmostApplication
        if let app = application, ["com.microsoft.vscode", "com.openai.codex", "com.openai.chat"].contains(app.bundleIdentifier?.lowercased() ?? ""),
           Self.focusedElement() == nil {
            let ax = AXUIElementCreateApplication(app.processIdentifier)
            AXUIElementSetAttributeValue(ax, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
        }
        let element = Self.focusedElement()
        let appName = application?.localizedName ?? "Unknown app"
        let bundle = application?.bundleIdentifier ?? ""
        let terminalKey = (appName + " " + bundle).lowercased()
        let terminalApp = ["terminal", "iterm", "warp", "alacritty", "kitty", "wezterm"]
            .contains(where: terminalKey.contains)
        let protectedApp = ["1password", "bitwarden", "lastpass", "dashlane", "keepass", "passwords"]
            .contains(where: terminalKey.contains)
        let roleValue = Self.stringAttribute(kAXRoleAttribute, from: element)
        let subroleValue = Self.stringAttribute(kAXSubroleAttribute, from: element)
        let role = roleValue ?? ""
        let subrole = subroleValue ?? ""
        let isTerminal = terminalApp || (role + " " + subrole).lowercased().contains("terminal")
        let electronFramework = application?.bundleURL?
            .appendingPathComponent("Contents/Frameworks/Electron Framework.framework").path
        let requiresReview = DestinationRiskClassifier.requiresExplicitReview(
            appName: appName,
            bundleIdentifier: bundle,
            role: role,
            subrole: subrole,
            hasElectronFramework: electronFramework.map(FileManager.default.fileExists) ?? false)
        var initialPID: pid_t = 0
        let resolvedElementProcess = element != nil
            && AXUIElementGetPid(element!, &initialPID) == .success
        let elementApplication = resolvedElementProcess
            ? NSRunningApplication(processIdentifier: initialPID) : nil
        let pidMatches = resolvedElementProcess && ProcessOwnershipClassifier.isSameApplication(
            frontProcessIdentifier: application?.processIdentifier ?? 0,
            frontBundleIdentifier: bundle,
            frontBundlePath: application?.bundleURL?.path,
            focusedProcessIdentifier: initialPID,
            focusedBundleIdentifier: elementApplication?.bundleIdentifier,
            focusedBundlePath: elementApplication?.bundleURL?.path)
        let secure = protectedApp || Self.isSecure(role: role, subrole: subrole)
            || IsSecureEventInputEnabled()
        let allowsApplicationPaste = DestinationCapabilityClassifier.allowsApplicationOnlyPaste(
            appName: appName, bundleIdentifier: bundle,
            isSecure: secure, isTerminal: isTerminal)
        // An app-only target may capture a recoverable draft. Delivery still requires
        // a specific focused control at capture and again at insertion.
        let classificationSucceeded = (element != nil && roleValue != nil)
            || allowsApplicationPaste
        let applicationOnlyFocus = allowsApplicationPaste
            && (!resolvedElementProcess || !pidMatches)
        let targetElement = applicationOnlyFocus ? nil : element
        let ownedDestination = pidMatches || applicationOnlyFocus
        // Classification and app exclusion happen before any selection content is read.
        let readable = classificationSucceeded && ownedDestination && !secure && !isTerminal
        let allowsGuardedPaste = readable && DestinationCapabilityClassifier.allowsGuardedPaste(
            appName: appName, bundleIdentifier: bundle, role: role, subrole: subrole)
        let range = readable ? Self.rangeAttribute(kAXSelectedTextRangeAttribute, from: targetElement) : nil
        let selected = readable && (range?.length ?? 0) > 0
            ? (Self.stringAttribute(kAXSelectedTextAttribute, from: targetElement) ?? "") : ""
        let applicationElement = application.map { AXUIElementCreateApplication($0.processIdentifier) }
        let window = readable
            ? (Self.elementAttribute(kAXWindowAttribute, from: targetElement)
                ?? Self.elementAttribute(kAXFocusedWindowAttribute, from: applicationElement))
            : nil
        let count = readable ? Self.intAttribute(kAXNumberOfCharactersAttribute, from: targetElement) : nil
        let context = Self.context(around: range, characterCount: count, element: targetElement)
        let windowTitle = readable ? Self.stringAttribute(kAXTitleAttribute, from: window) : nil
        let documentIdentifier = readable
            ? Self.documentIdentifier(window: window, element: targetElement) : nil

        let editorControl = readable && Self.isEditorControl(
            application: bundle, documentIdentifier: documentIdentifier,
            windowTitle: windowTitle, role: role, element: targetElement)
        let editorLanguages: Set<SourceLanguage> = editorControl ? Self.editorLanguages(window: window) : []
        let explicitEditorLabel = editorControl && (
            Self.explicitEditor(targetElement, title: windowTitle, bundle: bundle, languages: editorLanguages)
                || HostedEditorReviewEvidence.accepts(
                    documentIdentifier: documentIdentifier, role: role,
                    editorControl: editorControl, languageCount: editorLanguages.count,
                    hasSelectionRange: range != nil)
        )
        return AppContextSnapshot(
            editorControl: editorControl,
            explicitEditorLabel: explicitEditorLabel,
            editorLanguages: editorLanguages,
            overlayTarget: Self.overlayTarget(element: readable ? targetElement : nil, range: range),
            applicationName: appName,
            applicationIcon: application?.icon,
            bundleIdentifier: bundle,
            processIdentifier: application?.processIdentifier ?? 0,
            focusedProcessIdentifier: applicationOnlyFocus
                ? (application?.processIdentifier ?? 0) : initialPID,
            role: role,
            subrole: subrole,
            selectedText: selected,
            selectedRange: range,
            elementIdentifier: readable ? Self.stringAttribute(kAXIdentifierAttribute, from: targetElement) : nil,
            windowTitle: windowTitle,
            documentIdentifier: documentIdentifier,
            characterCount: count,
            contextBefore: context.before,
            contextAfter: context.after,
            isSecure: secure,
            isTerminal: isTerminal,
            requiresExplicitInsertionReview: requiresReview,
            isReadableTarget: readable,
            allowsApplicationPaste: allowsApplicationPaste,
            allowsGuardedPaste: allowsGuardedPaste,
            suggestedProfile: WritingProfile.suggested(
                appName: appName, bundle: bundle,
                windowTitle: windowTitle, documentIdentifier: documentIdentifier,
                fieldRole: role, fieldLabel: Self.stringAttribute(kAXDescriptionAttribute, from: targetElement) ?? ""),
            focusedElement: targetElement,
            windowElement: window)
    }

    /// Perform at most one delivery. Only a verified direct write reports .inserted.
    func insert(_ text: String, into original: AppContextSnapshot, editing: Bool,
                trace: PipelineTrace? = nil) async -> InsertionResult {
        guard AXIsProcessTrusted(), !IsSecureEventInputEnabled() else { return .held("Access to the field changed") }
        guard !text.isEmpty else { return .held("The draft was empty") }
        guard !original.isSecure else { return .held("The original destination was protected") }
        guard !original.isTerminal else { return .held("Terminal drafts require review") }
        guard original.isReadableTarget else { return .held("The destination could not be classified safely") }
        guard let app = NSWorkspace.shared.frontmostApplication,
              app.processIdentifier == original.processIdentifier,
              app.bundleIdentifier == original.bundleIdentifier else {
            return .held("The destination application changed")
        }
        guard let originalElement = original.focusedElement else {
            return .held("No specific field could be confirmed. Copy your draft from A1.")
        }
        guard let currentElement = Self.focusedElement(),
              CFEqual(originalElement, currentElement) else {
            return .held("The focused text field changed")
        }
        var elementPID: pid_t = 0
        guard AXUIElementGetPid(currentElement, &elementPID) == .success,
              elementPID == original.focusedProcessIdentifier else {
            return .held("The focused control belongs to a different process")
        }

        let role = Self.stringAttribute(kAXRoleAttribute, from: currentElement) ?? ""
        let subrole = Self.stringAttribute(kAXSubroleAttribute, from: currentElement) ?? ""
        guard !Self.isSecure(role: role, subrole: subrole) else {
            return .held("The destination became protected")
        }
        guard role == original.role, subrole == original.subrole else {
            return .held("The destination control type changed")
        }
        let currentWindow = Self.elementAttribute(kAXWindowAttribute, from: currentElement)
            ?? Self.elementAttribute(kAXFocusedWindowAttribute,
                                     from: AXUIElementCreateApplication(app.processIdentifier))
        let currentDocumentIdentifier = Self.documentIdentifier(
            window: currentWindow, element: currentElement)
        let currentWindowTitle = Self.stringAttribute(kAXTitleAttribute, from: currentWindow)
        let currentEditorControl = Self.isEditorControl(
            application: original.bundleIdentifier,
            documentIdentifier: currentDocumentIdentifier,
            windowTitle: currentWindowTitle,
            role: role, element: currentElement)
        if original.editorControl && !currentEditorControl {
            return .held("Editor focus changed")
        }
        let currentEditorLanguages = currentEditorControl ? Self.editorLanguages(window: currentWindow) : []
        let currentExplicitEditor = currentEditorControl && (
            Self.explicitEditor(currentElement, title: currentWindowTitle, bundle: original.bundleIdentifier, languages: currentEditorLanguages)
                || HostedEditorReviewEvidence.accepts(
                    documentIdentifier: currentDocumentIdentifier, role: role,
                    editorControl: currentEditorControl,
                    languageCount: currentEditorLanguages.count,
                    hasSelectionRange: Self.rangeAttribute(
                        kAXSelectedTextRangeAttribute, from: currentElement) != nil)
        )
        if original.explicitEditorLabel && !currentExplicitEditor {
            return .held("Source editor evidence changed")
        }
        if let originalWindow = original.windowElement {
            guard let currentWindow, CFEqual(originalWindow, currentWindow) else {
                return .held("The destination window is unavailable or changed")
            }
            if original.editorControl && currentEditorLanguages != original.editorLanguages {
                return .held("Editor language evidence changed")
            }
            if original.windowTitle != currentWindowTitle {
                return .held("The destination view changed")
            }
            if original.documentIdentifier != currentDocumentIdentifier {
                return .held("The destination document changed")
            }
        } else if !DestinationCapabilityClassifier.allowsWindowlessRevalidation(
            allowsGuardedPaste: original.allowsGuardedPaste,
            currentWindowIsMissing: currentWindow == nil) {
            return .held("The destination window is unavailable or changed")
        }
        if let identifier = original.elementIdentifier,
           identifier != Self.stringAttribute(kAXIdentifierAttribute, from: currentElement) {
            return .held("The destination control changed")
        }
        guard let originalRange = original.selectedRange else {
            guard !editing, original.allowsGuardedPaste else {
                return .unsupported("This field does not expose a verifiable selection range")
            }
            return await Self.guardedPaste(
                text, into: original, focusedElement: currentElement, trace: trace)
        }
        guard let currentRange = Self.rangeAttribute(kAXSelectedTextRangeAttribute, from: currentElement),
              originalRange == currentRange else { return .held("The caret or selection moved") }
        let count = Self.intAttribute(kAXNumberOfCharactersAttribute, from: currentElement)
        let nearby = Self.context(around: currentRange, characterCount: count, element: currentElement)
        guard DeliverySafety.unchanged(original.characterCount, count),
              DeliverySafety.unchanged(original.contextBefore, nearby.before),
              DeliverySafety.unchanged(original.contextAfter, nearby.after) else {
            return .held("Text around the caret changed")
        }
        if editing || originalRange.length > 0 {
            guard original.selectedText == Self.stringAttribute(kAXSelectedTextAttribute, from: currentElement) else {
                return .held("The selected text changed")
            }
        }

        // Chromium rich-text editors can advertise AXSelectedText as writable and return
        // success without changing their DOM-backed value. Use the editor's normal paste
        // command before attempting that unreliable Accessibility write. The destination,
        // focus, process, window, role, identifier, and caret were all revalidated above.
        if !editing, originalRange.length == 0, original.allowsGuardedPaste,
           DestinationCapabilityClassifier.prefersGuardedPaste(
               appName: original.applicationName,
               bundleIdentifier: original.bundleIdentifier,
               role: original.role) {
            return await Self.guardedPaste(
                text, into: original, focusedElement: currentElement, trace: trace)
        }

        var settable = DarwinBoolean(false)
        guard AXUIElementIsAttributeSettable(
            currentElement, kAXSelectedTextAttribute as CFString, &settable) == .success,
            settable.boolValue else {
            if !editing, original.allowsGuardedPaste {
                return await Self.guardedPaste(
                    text, into: original, focusedElement: currentElement, trace: trace)
            }
            return .unsupported("Direct insertion is unsupported in this field")
        }
        trace?.mark(.accessibilityWriteAttempted)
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

    /// Chromium-backed editors such as Codex can expose a stable focused control without
    /// exposing AXSelectedTextRange. For those explicitly classified destinations, paste is
    /// safer than replacing AXValue: it preserves the editor's own Markdown and undo model.
    private static func guardedPaste(
        _ text: String, into original: AppContextSnapshot,
        focusedElement originalFocusedElement: AXUIElement?, trace: PipelineTrace?
    ) async -> InsertionResult {
        guard PasteDeliveryGate.permits(role: original.role, subrole: original.subrole,
            hasElement: originalFocusedElement != nil, hasWindow: original.windowElement != nil,
            hasRange: original.selectedRange != nil,
            allowsGroupWithoutRange: DestinationCapabilityClassifier.allowsCompatibilityGroupPaste(
                appName: original.applicationName, bundleIdentifier: original.bundleIdentifier)) else {
            return .held("This field cannot be verified. Copy the draft from A1.")
        }
        // Only sample editable controls, never the enclosing page or AXGroup.
        let range = original.selectedRange
        let count = intAttribute(kAXNumberOfCharactersAttribute, from: originalFocusedElement)
        func fieldValue() -> String? {
            guard ["AXTextArea", "AXTextField", "AXComboBox"].contains(original.role),
                  (0...32768).contains(count ?? 0),
                  let value = Self.stringAttribute(kAXValueAttribute, from: originalFocusedElement),
                  value.utf16.count <= 32768 else { return nil }
            return value
        }
        let before = fieldValue()
        let pasteboard = NSPasteboard.general
        let savedItems = pasteboard.pasteboardItems?.map(PasteboardItemSnapshot.init)
        pasteboard.clearContents()
        guard pasteboard.setString(text, forType: .string) else {
            restorePasteboard(savedItems, to: pasteboard)
            return .rejected("A1 could not prepare the local paste operation")
        }
        let a1ChangeCount = pasteboard.changeCount
        defer {
            if pasteboard.changeCount == a1ChangeCount {
                restorePasteboard(savedItems, to: pasteboard)
            }
        }

        guard let source = CGEventSource(stateID: .combinedSessionState),
              let keyDown = CGEvent(keyboardEventSource: source, virtualKey: 9, keyDown: true),
              let keyUp = CGEvent(keyboardEventSource: source, virtualKey: 9, keyDown: false) else {
            return .rejected("A1 could not create the paste event")
        }
        keyDown.flags = .maskCommand
        keyUp.flags = .maskCommand
        guard AXIsProcessTrusted(), !IsSecureEventInputEnabled(),
              pasteboard.changeCount == a1ChangeCount,
              NSWorkspace.shared.frontmostApplication?.processIdentifier == original.processIdentifier,
              focusStillMatches(originalFocusedElement) else {
            return .held("The field or clipboard changed before pasting")
        }
        trace?.mark(.pasteAttempted)
        keyDown.postToPid(original.processIdentifier)
        keyUp.postToPid(original.processIdentifier)

        // Chromium consumes paste asynchronously. Keep the private payload alive briefly
        // without nesting the main run loop, then prove focus did not move before restoring.
        for delay in [60, 100, 140, 200] {
            guard await PasteConfirmationDelay.wait(milliseconds: delay),
                  AXIsProcessTrusted(), !IsSecureEventInputEnabled(),
                  NSWorkspace.shared.frontmostApplication?.processIdentifier == original.processIdentifier,
                  focusStillMatches(originalFocusedElement) else {
                return .uncertain("The destination changed or confirmation stopped during paste")
            }
            guard pasteboard.changeCount == a1ChangeCount else { break }
            let after = before == nil ? nil : fieldValue()
            if PasteEvidence.matches(before: before, after: after, range: range, text: text) {
                return .inserted
            }
            if before == "\n", original.role == "AXTextArea",
               PasteEvidence.replacedPlaceholder(before: before, after: after, range: range, text: text,
                   finalRange: Self.rangeAttribute(kAXSelectedTextRangeAttribute, from: originalFocusedElement)) {
                return .inserted
            }
            // Large documents may only expose parameterized range reads.
            if before == nil, let range, range.location >= 0, range.length == 0,
               let count, count >= range.location, count <= Int.max - text.utf16.count,
               intAttribute(kAXNumberOfCharactersAttribute, from: originalFocusedElement) == count + text.utf16.count,
               stringForRange(TextRange(location: range.location, length: text.utf16.count),
                              from: originalFocusedElement)?.utf16.elementsEqual(text.utf16) == true {
                return .inserted
            }
        }
        return .insertedUnverified
    }

    private static func focusStillMatches(_ original: AXUIElement?) -> Bool {
        guard let original else { return false }
        guard let current = focusedElement() else { return false }
        return CFEqual(current, original)
    }

    private static func restorePasteboard(
        _ snapshots: [PasteboardItemSnapshot]?, to pasteboard: NSPasteboard
    ) {
        pasteboard.clearContents()
        guard let snapshots else { return }
        let items = snapshots.map { snapshot -> NSPasteboardItem in
            let item = NSPasteboardItem()
            for (type, data) in snapshot.values { item.setData(data, forType: type) }
            return item
        }
        if !items.isEmpty { pasteboard.writeObjects(items) }
    }

    private static func focusedElement() -> AXUIElement? {
        let system = AXUIElementCreateSystemWide()
        if let focused = elementAttribute(kAXFocusedUIElementAttribute, from: system) { return focused }
        guard let app = NSWorkspace.shared.frontmostApplication,
              ["com.openai.codex", "com.microsoft.vscode", "com.openai.chat"].contains(app.bundleIdentifier?.lowercased() ?? "") else { return nil }
        return elementAttribute(kAXFocusedUIElementAttribute,
                                from: AXUIElementCreateApplication(app.processIdentifier))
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

    private static func urlAttribute(_ key: String, from element: AXUIElement?) -> String? {
        guard let element else { return nil }
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, key as CFString, &value) == .success else {
            return nil
        }
        if let string = value as? String { return string }
        if let url = value as? URL { return url.absoluteString }
        return nil
    }

    private static func documentIdentifier(
        window: AXUIElement?, element: AXUIElement?
    ) -> String? {
        if let identifier = stringAttribute(kAXDocumentAttribute, from: window)
            ?? urlAttribute(kAXURLAttribute, from: window) {
            return identifier
        }
        var current = element
        for _ in 0..<12 {
            guard let candidate = current else { break }
            if let identifier = stringAttribute(kAXDocumentAttribute, from: candidate)
                ?? urlAttribute(kAXURLAttribute, from: candidate) {
                return identifier
            }
            current = elementAttribute(kAXParentAttribute, from: candidate)
        }
        return nil
    }

    private static func elementAttribute(_ key: String, from element: AXUIElement?) -> AXUIElement? {
        guard let element else { return nil }
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, key as CFString, &value) == .success,
              let value else { return nil }
        return unsafeBitCast(value, to: AXUIElement.self)
    }

    private static func elementsAttribute(_ key: String, from element: AXUIElement?) -> [AXUIElement] {
        guard let element else { return [] }
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, key as CFString, &value) == .success,
              let value else { return [] }
        return value as? [AXUIElement] ?? []
    }

    // A source tab can stay visible while focus is in VS Code chat or the terminal.
    // Never treat a title alone as proof that generated code can be delivered.
    private static func explicitEditor(_ element: AXUIElement?, title: String?, bundle: String, languages: Set<SourceLanguage>) -> Bool {
        let labels = [kAXDescriptionAttribute, kAXTitleAttribute, kAXIdentifierAttribute]
            .compactMap { stringAttribute($0, from: element) }.joined(separator: " ")
        return EditorEvidence.namedSource(bundle: bundle, title: title,
            description: stringAttribute(kAXDescriptionAttribute, from: element) ?? "", languages: languages)
            || EditorEvidence.accepts(labels) || EditorEvidence.untitledSource(
            bundle: bundle, description: stringAttribute(kAXDescriptionAttribute, from: element) ?? "",
            languages: languages)
    }

    private static func isEditorControl(
        application: String, documentIdentifier: String?, windowTitle: String?,
        role: String, element: AXUIElement?
    ) -> Bool {
        guard role == "AXTextArea", let element else { return false }
        let labels = [kAXDescriptionAttribute, kAXTitleAttribute, kAXIdentifierAttribute]
            .compactMap { stringAttribute($0, from: element) }
            .joined(separator: " ")
            .lowercased()
        let nativeEditor = SourceLanguage.isEditor(application)
        let webEditor = WebEditorEvidence.isEditor(
            documentIdentifier: documentIdentifier, windowTitle: windowTitle,
            role: role, labels: labels)
        guard nativeEditor || webEditor else { return false }
        return EditorEvidence.accepts(
            labels, knownEditorApplication: nativeEditor || webEditor)
    }

    /// Unsaved VS Code editors have no filename to inspect, but the active editor contributes
    /// a language-specific toolbar action (for example, “Run Python File”). Read only a small,
    /// bounded portion of the current editor window and accept explicit action labels.
    private static func editorLanguages(window: AXUIElement?) -> Set<SourceLanguage> {
        guard let window else { return [] }
        var queue = Array(elementsAttribute(kAXChildrenAttribute, from: window).prefix(320))
        var labels: [String] = []
        var index = 0
        while index < queue.count && index < 320 {
            let element = queue[index]
            index += 1
            for key in [kAXDescriptionAttribute, kAXTitleAttribute, kAXIdentifierAttribute] {
                if let label = stringAttribute(key, from: element), !label.isEmpty {
                    labels.append(label)
                }
            }
            if queue.count < 320 {
                let remaining = 320 - queue.count
                queue.append(contentsOf: elementsAttribute(kAXChildrenAttribute, from: element).prefix(remaining))
            }
        }
        return EditorLanguageEvidence.matches(labels)
    }

    private static func overlayTarget(element: AXUIElement?, range: TextRange?) -> OverlayTarget {
        guard let element, let top = NSScreen.screens.first?.frame.maxY else {
            return OverlayTarget(field: nil, caret: nil)
        }
        func read(_ key: String, _ type: AXValueType) -> AXValue? {
            var raw: CFTypeRef?
            guard AXUIElementCopyAttributeValue(element, key as CFString, &raw) == .success,
                  let raw, CFGetTypeID(raw) == AXValueGetTypeID() else { return nil }
            let value = unsafeBitCast(raw, to: AXValue.self)
            return AXValueGetType(value) == type ? value : nil
        }
        var origin = CGPoint.zero
        var size = CGSize.zero
        var field: CGRect?
        if let position = read(kAXPositionAttribute, .cgPoint),
           let dimensions = read(kAXSizeAttribute, .cgSize),
           AXValueGetValue(position, .cgPoint, &origin),
           AXValueGetValue(dimensions, .cgSize, &size) {
            field = OverlayTarget.convert(CGRect(origin: origin, size: size), primaryTop: top)
        }
        var caret: CGRect?
        if let range, range.location >= 0 {
            var selected = CFRange(location: range.location, length: 0)
            var raw: CFTypeRef?
            if let parameter = AXValueCreate(.cfRange, &selected),
               AXUIElementCopyParameterizedAttributeValue(
                    element, kAXBoundsForRangeParameterizedAttribute as CFString,
                    parameter, &raw) == .success,
               let raw, CFGetTypeID(raw) == AXValueGetTypeID() {
                let value = unsafeBitCast(raw, to: AXValue.self)
                var rect = CGRect.zero
                if AXValueGetType(value) == .cgRect,
                   AXValueGetValue(value, .cgRect, &rect) {
                    caret = OverlayTarget.convert(rect, primaryTop: top)
                }
            }
        }
        return OverlayTarget(field: field, caret: caret)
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

private struct PasteboardItemSnapshot {
    let values: [NSPasteboard.PasteboardType: Data]

    init(_ item: NSPasteboardItem) {
        values = Dictionary(uniqueKeysWithValues: item.types.compactMap { type in
            item.data(forType: type).map { (type, $0) }
        })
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

enum DestinationCapabilityClassifier {
    /// Compatibility delivery follows the frontmost application's normal paste command
    /// when macOS does not expose a conventional AX text element. It is never enabled for
    /// an unknown app, a detected secure destination, a password manager, or a terminal.
    static func allowsApplicationOnlyPaste(
        appName: String, bundleIdentifier: String, isSecure: Bool, isTerminal: Bool
    ) -> Bool {
        guard !isSecure, !isTerminal else { return false }
        return !bundleIdentifier.isEmpty || appName != "Unknown app"
    }

    /// Keep fallback scope deliberately narrow until each application's undo and focus
    /// behavior has been exercised. Password controls are excluded before this is called.
    static func allowsGuardedPaste(
        appName: String, bundleIdentifier: String, role: String, subrole: String
    ) -> Bool {
        let accessibilityRole = "\(role) \(subrole)".lowercased()
        guard !accessibilityRole.contains("secure"), !accessibilityRole.contains("password") else {
            return false
        }
        // This marks a capture candidate only. PasteDeliveryGate is the stricter final check.
        return !bundleIdentifier.isEmpty || appName != "Unknown app"
    }

    /// Web rich-text editors (including Claude's Chromium editor) can report a successful
    /// AXSelectedText write without applying it. Normal paste follows the editor's own DOM,
    /// Markdown, and undo path, so prefer it after the full destination revalidation.
    static func prefersGuardedPaste(
        appName: String, bundleIdentifier: String, role: String
    ) -> Bool {
        let accessibilityRole = role.lowercased()
        guard !accessibilityRole.contains("secure"), !accessibilityRole.contains("password") else {
            return false
        }
        let identity = "\(appName) \(bundleIdentifier)".lowercased()
        let browserTokens = [
            "google chrome", "com.google.chrome", "chromium", "safari", "com.apple.safari",
            "firefox", "edge", "brave", "opera", "vivaldi", "orion", "arc", "dia",
            "codex", "chatgpt", "claude", "slack", "discord", "notion", "vscode"
        ]
        return browserTokens.contains(where: identity.contains)
            || accessibilityRole.contains("webarea")
    }

    /// Some Electron composers expose their focused editable surface as AXGroup even though
    /// the element and window remain stable. Limit that exception to applications whose
    /// editor behavior A1 explicitly recognizes; arbitrary groups stay in copy-only review.
    static func allowsCompatibilityGroupPaste(appName: String, bundleIdentifier: String) -> Bool {
        let identity = "\(appName) \(bundleIdentifier)".lowercased()
        let supported = [
            "chatgpt", "com.openai.codex", "codex", "google chrome", "com.google.chrome",
            "safari", "com.apple.safari", "firefox", "edge", "brave", "arc", "dia",
            "claude", "slack", "discord", "notion", "vscode", "visual studio code"
        ]
        return supported.contains(where: identity.contains)
    }

    /// Chromium renderer controls can omit AXWindow even while their stable element,
    /// renderer PID, frontmost application, role, and identifier remain verifiable.
    /// Permit only the already-narrow guarded-paste path when both captures omit it.
    static func allowsWindowlessRevalidation(
        allowsGuardedPaste: Bool, currentWindowIsMissing: Bool
    ) -> Bool {
        allowsGuardedPaste && currentWindowIsMissing
    }
}

enum ProcessOwnershipClassifier {
    /// Chromium and Electron may expose an editor through an application-owned helper PID.
    /// Accept only the main process itself, a related bundle identifier, or a helper nested
    /// inside the frontmost application's own bundle.
    static func isSameApplication(
        frontProcessIdentifier: pid_t,
        frontBundleIdentifier: String,
        frontBundlePath: String?,
        focusedProcessIdentifier: pid_t,
        focusedBundleIdentifier: String?,
        focusedBundlePath: String?
    ) -> Bool {
        guard frontProcessIdentifier > 0, focusedProcessIdentifier > 0 else { return false }
        if frontProcessIdentifier == focusedProcessIdentifier { return true }

        let frontID = frontBundleIdentifier.lowercased()
        let focusedID = focusedBundleIdentifier?.lowercased() ?? ""
        if !frontID.isEmpty,
           focusedID == frontID || focusedID.hasPrefix(frontID + ".") {
            return true
        }

        guard let frontBundlePath, let focusedBundlePath else { return false }
        let front = URL(fileURLWithPath: frontBundlePath).standardizedFileURL.path
        let focused = URL(fileURLWithPath: focusedBundlePath).standardizedFileURL.path
        return focused.hasPrefix(front + "/Contents/")
    }
}

/// Recording a recoverable draft and dispatching a paste require different evidence.
enum ReviewDeliveryPolicy {
    static func requiresReview(
        contentNeedsReview: Bool,
        hasSelectionRange: Bool,
        allowsGuardedPaste: Bool,
        destinationRequiresReview: Bool,
        confirmRiskyDestinations: Bool
    ) -> Bool {
        contentNeedsReview
            || (!hasSelectionRange && !allowsGuardedPaste)
            || (destinationRequiresReview && confirmRiskyDestinations)
    }

    static func isCopyOnly(hasSelectionRange: Bool, allowsGuardedPaste: Bool) -> Bool {
        !hasSelectionRange && !allowsGuardedPaste
    }
}

enum CodeDeliveryPolicy {
    static func insertsDirectly(
        grammarMatched: Bool, canPreviewCode: Bool, editorControl: Bool
    ) -> Bool {
        grammarMatched && canPreviewCode && editorControl
    }
}

enum PasteDeliveryGate {
    static func permits(role: String, subrole: String, hasElement: Bool,
                        hasWindow: Bool, hasRange: Bool,
                        allowsGroupWithoutRange: Bool = false) -> Bool {
        let label = (role + " " + subrole).lowercased()
        guard hasElement, hasWindow || hasRange,
              !["terminal", "secure", "password"].contains(where: label.contains) else { return false }
        switch role {
        case "AXTextArea", "AXTextField", "AXComboBox", "AXWebArea": return true
        case "AXGroup": return hasRange || (hasWindow && allowsGroupWithoutRange)
        default: return false
        }
    }
}

enum EditorEvidence {
    static func namedSource(bundle: String, title: String?, description: String, languages: Set<SourceLanguage>) -> Bool {
        guard bundle.lowercased() == "com.microsoft.vscode", let title,
              accepts(description, knownEditorApplication: true),
              title.components(separatedBy: " — ")[0].components(separatedBy: " - ")[0]
                .trimmingCharacters(in: CharacterSet(charactersIn: "●•* ")) == description,
              !description.isEmpty else { return false }
        if description.hasSuffix(".c") || description.hasSuffix(".java") { return languages.isEmpty }
        guard let language = SourceLanguage.detect(bundle: bundle, document: nil, title: title) else { return false }
        return languages.isEmpty || languages == [language]
    }

    static func untitledSource(bundle: String, description: String, languages: Set<SourceLanguage>) -> Bool {
        bundle.lowercased() == "com.microsoft.vscode" && languages.count == 1 &&
            description.range(of: #"^Untitled-[0-9]+(, preview)?$"#, options: .regularExpression) != nil
    }

    static func accepts(_ labels: String, knownEditorApplication: Bool = false) -> Bool {
        let text = labels.lowercased()
        let rejected = ["terminal", "debug", "console", "search", "find", "chat", "input box", "output", "replace"]
        let accepted = ["editor content", "code editor", "source editor", "sourceeditor",
                        "monaco-editor", "codemirror", "ace editor", "ace_text-input"]
        guard !text.isEmpty, !rejected.contains(where: text.contains) else { return false }
        return accepted.contains(where: text.contains) || knownEditorApplication
    }
}

enum WebEditorEvidence {
    static func isEditor(
        documentIdentifier: String?, windowTitle: String?, role: String, labels: String
    ) -> Bool {
        guard role == "AXTextArea" else { return false }
        let label = labels.lowercased()
        let rejected = ["terminal", "console", "output", "shell", "search", "find", "chat"]
        guard !rejected.contains(where: label.contains) else { return false }
        return knownHost(documentIdentifier) || EditorEvidence.accepts(label)
    }

    static func knownHost(_ document: String?) -> Bool {
        WritingProfile.isHostedEditor(document)
    }
}

/// A small reviewed allowlist for hosted editors whose focused source control and
/// terminal are distinguishable through macOS Accessibility. Delivery still uses
/// full destination revalidation and the guarded-paste path.
enum HostedEditorReviewEvidence {
    static func accepts(
        documentIdentifier: String?, role: String, editorControl: Bool,
        languageCount: Int, hasSelectionRange: Bool
    ) -> Bool {
        guard editorControl, role == "AXTextArea", languageCount == 1,
              hasSelectionRange, let documentIdentifier,
              let url = URL(string: documentIdentifier),
              let host = url.host?.lowercased() else { return false }
        return host == "online-ide.com" || host.hasSuffix(".online-ide.com")
    }
}

enum EditorLanguageEvidence {
    static func detect(_ labels: [String]) -> SourceLanguage? {
        let found = matches(labels)
        return found.count == 1 ? found.first : nil
    }

    static func matches(_ labels: [String]) -> Set<SourceLanguage> {
        let normalized = labels.map { $0.lowercased() }
        let actions: [(String, SourceLanguage)] = [
            ("run python file", .python),
            ("python 3 change language", .python),
            ("run javascript file", .javascript),
            ("javascript change language", .javascript),
            ("run typescript file", .typescript),
            ("typescript change language", .typescript),
            ("run swift file", .swift),
            ("swift change language", .swift),
            ("run rust file", .rust),
            ("rust change language", .rust),
            ("run go file", .go),
            ("go change language", .go)
        ]
        return Set(actions.compactMap { action in
            normalized.contains(where: { $0.contains(action.0) }) ? action.1 : nil
        })
    }
}

enum PasteConfirmationDelay {
    static func wait(milliseconds: Int = 300) async -> Bool {
        do {
            try await Task.sleep(for: .milliseconds(milliseconds))
            return true
        } catch {
            return false
        }
    }
}

enum PasteEvidence {
    // Chromium exposes a single LF in an empty composer, removed on first input.
    static func replacedPlaceholder(before: String?, after: String?, range: TextRange?,
                                    text: String, finalRange: TextRange?) -> Bool {
        guard before == "\n", let after, !text.isEmpty, text != before,
              range?.location == 0, range?.length == 0,
              finalRange?.location == text.utf16.count, finalRange?.length == 0 else { return false }
        return after.utf16.elementsEqual(text.utf16)
    }

    static func matches(before: String?, after: String?, range: TextRange?, text: String) -> Bool {
        guard let before, let after, !text.isEmpty else { return false }
        // Without a caret, only an empty field proves the insertion position.
        guard let range else { return before.isEmpty && after.utf16.elementsEqual(text.utf16) }
        guard range.length == 0, range.location >= 0, range.location <= before.utf16.count,
              after.utf16.count == before.utf16.count + text.utf16.count else { return false }
        let tail = after.utf16.dropFirst(range.location)
        return after.utf16.prefix(range.location).elementsEqual(before.utf16.prefix(range.location))
            && tail.starts(with: text.utf16)
            && tail.dropFirst(text.utf16.count).elementsEqual(before.utf16.dropFirst(range.location))
    }
}

/// Literal-only output in named C and Java source files. Never infer a variable's type.
enum LiteralOutput {
    static func render(_ speech: String, title: String?, document: String?) -> String? {
        guard let title, speech.count <= 180, !speech.contains(where: { $0.isNewline }) else { return nil }
        let name = title.components(separatedBy: " — ")[0].components(separatedBy: " - ")[0]
            .trimmingCharacters(in: CharacterSet(charactersIn: "●•* "))
        if let document, !document.isEmpty {
            let path = URL(string: document)?.isFileURL == true ? URL(string: document)?.path : document
            guard let path, path.hasPrefix("/"), (path as NSString).lastPathComponent == name else { return nil }
        }
        var phrase = speech.trimmingCharacters(in: .whitespaces)
        if phrase.last == "." { phrase.removeLast() }
        if name.hasSuffix(".c") {
            let words = phrase.lowercased().replacingOccurrences(of: ",", with: " ").split(whereSeparator: \.isWhitespace)
            let prefix = words.prefix(4)
            if prefix.elementsEqual(["int", "integer", "less", "equals"])
                || prefix.elementsEqual(["int", "integer", "list", "equals"])
                || words.prefix(3).elementsEqual(["int", "list", "equals"]) {
                let numbers = ["zero": "0", "one": "1", "two": "2", "three": "3", "four": "4",
                               "five": "5", "six": "6", "seven": "7", "eight": "8", "nine": "9"]
                let items = words.dropFirst(words[1] == "integer" ? 4 : 3)
                let values = items.compactMap { numbers[String($0)] ?? Int32($0).map(String.init) }
                if !values.isEmpty && values.count == items.count {
                    return "int list[] = {\(values.joined(separator: ", "))};"
                }
            }
        }
        let value: String
        if ["print hello world", "print hello, world", "print, hello world", "print, hello, world"].contains(phrase.lowercased()) { value = "Hello World" }
        else if phrase.lowercased().hasPrefix("print quote "), phrase.lowercased().hasSuffix(" end quote"),
                phrase.count > 22 {
            value = String(phrase.dropFirst(12).dropLast(10))
        } else { return nil }
        guard value.range(of: #"^[a-zA-Z0-9 ,.!?%-]+$"#, options: .regularExpression) != nil else { return nil }
        if name.hasSuffix(".c") { return "puts(\"\(value)\");" }
        if name.hasSuffix(".java") { return "System.out.println(\"\(value)\");" }
        return nil
    }
}
