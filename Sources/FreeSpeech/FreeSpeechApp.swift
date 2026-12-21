import SwiftUI
import AppKit
import Carbon

@main
struct A1VoiceApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        Settings {
            SettingsView(model: appDelegate.model)
                .frame(width: 760, height: 600)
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

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        overlay = OverlayController(model: model)
        model.overlay = overlay
        model.requestInitialPermissions()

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
        menu.addItem(withTitle: "Open A1 Voice", action: #selector(openSettings), keyEquivalent: ",")
        menu.addItem(withTitle: "Quit A1 Voice", action: #selector(quit), keyEquivalent: "q")
        item.menu = menu
        statusItem = item

        model.onShortcutChange = { [weak self] in self?.configureHotKeys() }
        configureHotKeys()

        if !UserDefaults.standard.bool(forKey: "hasShownWelcome") {
            UserDefaults.standard.set(true, forKey: "hasShownWelcome")
            openSettings()
        }
    }

    private func configureHotKeys() {
        hotKey = nil
        editHotKey = nil
        let dictation = model.dictationShortcut
        let editing = model.editingShortcut
        dictationMenuItem?.title = "Toggle Dictation  \(dictation.label)"
        editingMenuItem?.title = "Edit Selection  \(editing.label)"
        guard dictation != editing else {
            model.reportHotKeyRegistration(dictationReady: false, editingReady: false)
            return
        }
        hotKey = GlobalHotKey(
            id: 1, keyCode: dictation.keyCode, modifiers: dictation.modifiers,
            onPress: { [weak self] in
                Task { @MainActor in self?.model.dictationHotKeyPressed() }
            },
            onRelease: { [weak self] in
                Task { @MainActor in self?.model.dictationHotKeyReleased() }
            })
        editHotKey = GlobalHotKey(id: 2, keyCode: editing.keyCode, modifiers: editing.modifiers) { [weak self] in
            Task { @MainActor in self?.model.toggleEditing() }
        }
        model.reportHotKeyRegistration(
            dictationReady: hotKey != nil, editingReady: editHotKey != nil)
    }

    @objc private func toggleDictation() { model.toggleDictation() }
    @objc private func toggleEditing() { model.toggleEditing() }
    @objc private func cancelDictation() { model.cancelDictation() }
    @objc private func copyHeldDraft() { model.copyPendingDraft() }
    @objc private func copyRecentSuccess() { model.copyRecentSuccess() }

    @objc private func openSettings() {
        NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func quit() { model.shutdown(); NSApp.terminate(nil) }

    func applicationWillTerminate(_ notification: Notification) { model.shutdown() }
}
