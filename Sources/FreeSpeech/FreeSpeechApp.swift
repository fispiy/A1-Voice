import SwiftUI
import AppKit
import Carbon

@main
struct A1VoiceApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        Settings { EmptyView() }
            .commands {
                CommandGroup(replacing: .appSettings) {
                    Button("Settings…") { appDelegate.showPreferences() }
                        .keyboardShortcut(",", modifiers: .command)
                }
            }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = AppModel()
    private var statusItem: NSStatusItem?
    private var overlay: OverlayController?
    private var hotKey: GlobalHotKey?
    private var editHotKey: GlobalHotKey?
    private var dictationMenuItem: NSMenuItem?
    private var editingMenuItem: NSMenuItem?
    private var settingsWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        if relaunchInstalledCopyIfNeeded() { return }
        // Keep A1 visible in the Dock so installation, relaunching and permission grants
        // behave like a normal Mac app. The menu-bar control remains available as well.
        NSApp.setActivationPolicy(.regular)

        overlay = OverlayController(model: model)
        model.overlay = overlay

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = A1Brand.menuBarImage()
        let menu = NSMenu()
        let dictationItem = menu.addItem(withTitle: "Toggle Dictation", action: #selector(toggleDictation), keyEquivalent: "")
        let editingItem = menu.addItem(withTitle: "Edit Selection", action: #selector(toggleEditing), keyEquivalent: "")
        dictationMenuItem = dictationItem
        editingMenuItem = editingItem
        menu.addItem(withTitle: "Cancel Current Dictation", action: #selector(cancelDictation), keyEquivalent: "\u{1b}")
        menu.addItem(withTitle: "Copy Held Draft and Dismiss", action: #selector(copyHeldDraft), keyEquivalent: "")
        menu.addItem(withTitle: "Copy Recent Successful Dictation", action: #selector(copyRecentSuccess), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Open A1 Voice", action: #selector(openSettings), keyEquivalent: "")
        menu.addItem(withTitle: "Quit A1 Voice", action: #selector(quit), keyEquivalent: "q")
        item.menu = menu
        statusItem = item

        model.onShortcutChange = { [weak self] in self?.configureHotKeys() }
        configureHotKeys()
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(prepareEditorFocus),
            name: NSWorkspace.didActivateApplicationNotification, object: nil)

        let defaults = UserDefaults.standard
        if !model.firstUseComplete && !defaults.bool(forKey: "presentedA1Setup") {
            openSettings()
            if settingsWindow?.isVisible == true { defaults.set(true, forKey: "presentedA1Setup") }
        }
    }

    /// Accessibility and microphone grants are tied to the application identity at a stable
    /// location. Running the read-only copy inside a mounted DMG creates a second identity and
    /// makes System Settings appear enabled while AXIsProcessTrusted remains false.
    private func relaunchInstalledCopyIfNeeded() -> Bool {
        guard LaunchLocation.isMountedDiskImage(Bundle.main.bundleURL.path) else { return false }
        let installed = URL(fileURLWithPath: "/Applications/A1 Voice.app", isDirectory: true)
        guard FileManager.default.fileExists(atPath: installed.path) else {
            let alert = NSAlert()
            alert.messageText = "Move A1 Voice to Applications"
            alert.informativeText = "A1 cannot use macOS permissions reliably while running from the installer. Drag A1 Voice onto Applications, then open the Applications copy."
            alert.addButton(withTitle: "Show Applications")
            alert.addButton(withTitle: "Quit")
            if alert.runModal() == .alertFirstButtonReturn {
                NSWorkspace.shared.open(URL(fileURLWithPath: "/Applications", isDirectory: true))
            }
            NSApp.terminate(nil)
            return true
        }

        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: installed, configuration: configuration) { _, error in
            Task { @MainActor in
                if let error {
                    let alert = NSAlert(error: error)
                    alert.messageText = "A1 could not open the Applications copy"
                    alert.runModal()
                    return
                }
                NSApp.terminate(nil)
            }
        }
        return true
    }

    // Electron may need time to expose its focused text area before the first shortcut.
    @objc private func prepareEditorFocus(_ note: Notification) {
        guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
              app.bundleIdentifier?.lowercased() == "com.microsoft.vscode", AXIsProcessTrusted() else { return }
        let ax = AXUIElementCreateApplication(app.processIdentifier)
        var focused: CFTypeRef?
        AXUIElementSetMessagingTimeout(ax, 0.1)
        if AXUIElementCopyAttributeValue(ax, kAXFocusedUIElementAttribute as CFString, &focused) != .success || focused == nil {
            AXUIElementSetAttributeValue(ax, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
        }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        model.refreshInsertionAccess()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openSettings()
        return true
    }

    private func configureHotKeys() {
        hotKey = nil
        editHotKey = nil
        dictationMenuItem?.isEnabled = model.canInsert
        editingMenuItem?.isEnabled = model.canInsert
        // A modifier-only binding installs a global event monitor. Never start one
        // until macOS reports an existing Accessibility grant.
        guard model.canInsert else { return }
        let dictation = model.dictationShortcut
        let editing = model.editingShortcut
        dictationMenuItem?.title = "\(model.hotKeyBehavior == .hold ? "Hold to Dictate" : "Toggle Dictation")  \(dictation.label)"
        editingMenuItem?.title = "Edit Selection  \(editing.label)"
        hotKey = GlobalHotKey(
            id: 1, binding: dictation,
            onPress: { [weak self] in
                Task { @MainActor in self?.model.dictationHotKeyPressed() }
            },
            onRelease: { [weak self] in
                Task { @MainActor in self?.model.dictationHotKeyReleased() }
            })
        if dictation != editing {
            editHotKey = GlobalHotKey(id: 2, binding: editing) { [weak self] in
                Task { @MainActor in self?.model.toggleEditing() }
            }
        }
        model.reportHotKeyRegistration(
            dictationReady: hotKey != nil, editingReady: editHotKey != nil)
    }

    @objc private func toggleDictation() { model.toggleDictation() }
    @objc private func toggleEditing() { model.toggleEditing() }
    @objc private func cancelDictation() { model.cancelDictation() }
    @objc private func copyHeldDraft() { model.copyPendingDraft() }
    @objc private func copyRecentSuccess() { model.copyRecentSuccess() }

    func showPreferences() {
        model.showingPreferences = true
        openSettings()
    }

    @objc private func openSettings() {
        let window: NSWindow
        if let settingsWindow {
            window = settingsWindow
        } else {
            window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 1050, height: 740),
                styleMask: [.titled, .closable, .miniaturizable, .resizable],
                backing: .buffered,
                defer: false)
            window.title = "A1 Voice"
            window.minSize = NSSize(width: 900, height: 620)
            window.isReleasedWhenClosed = false
            window.setFrameAutosaveName("A1VoiceSettingsWindow")
            window.contentView = NSHostingView(rootView: SettingsView(model: model))
            window.center()
            settingsWindow = window
        }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func quit() { model.shutdown(); NSApp.terminate(nil) }

    func applicationWillTerminate(_ notification: Notification) { model.shutdown() }
}

enum LaunchLocation {
    static func isMountedDiskImage(_ path: String) -> Bool {
        URL(fileURLWithPath: path).standardizedFileURL.path.hasPrefix("/Volumes/")
    }
}
