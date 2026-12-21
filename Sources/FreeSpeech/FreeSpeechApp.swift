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

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        overlay = OverlayController(model: model)
        model.overlay = overlay
        model.requestInitialPermissions()

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = A1Brand.menuBarImage()
        let menu = NSMenu()
        menu.addItem(withTitle: "Toggle Dictation  ⌥Space", action: #selector(toggleDictation), keyEquivalent: "")
        menu.addItem(withTitle: "Edit Selection  ⌘⌥Space", action: #selector(toggleEditing), keyEquivalent: "")
        menu.addItem(withTitle: "Cancel Current Dictation", action: #selector(cancelDictation), keyEquivalent: "\u{1b}")
        menu.addItem(withTitle: "Copy Held Draft and Dismiss", action: #selector(copyHeldDraft), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Open A1 Voice", action: #selector(openSettings), keyEquivalent: ",")
        menu.addItem(withTitle: "Quit A1 Voice", action: #selector(quit), keyEquivalent: "q")
        item.menu = menu
        statusItem = item

        hotKey = GlobalHotKey(
            id: 1, keyCode: UInt32(kVK_Space), modifiers: UInt32(optionKey),
            onPress: { [weak self] in
                Task { @MainActor in self?.model.dictationHotKeyPressed() }
            },
            onRelease: { [weak self] in
                Task { @MainActor in self?.model.dictationHotKeyReleased() }
            })
        editHotKey = GlobalHotKey(id: 2, keyCode: UInt32(kVK_Space), modifiers: UInt32(optionKey | cmdKey)) { [weak self] in
            Task { @MainActor in self?.model.toggleEditing() }
        }
        model.reportHotKeyRegistration(
            dictationReady: hotKey != nil, editingReady: editHotKey != nil)

        if !UserDefaults.standard.bool(forKey: "hasShownWelcome") {
            UserDefaults.standard.set(true, forKey: "hasShownWelcome")
            openSettings()
        }
    }

    @objc private func toggleDictation() { model.toggleDictation() }
    @objc private func toggleEditing() { model.toggleEditing() }
    @objc private func cancelDictation() { model.cancelDictation() }
    @objc private func copyHeldDraft() { model.copyPendingDraft() }

    @objc private func openSettings() {
        NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func quit() { model.shutdown(); NSApp.terminate(nil) }

    func applicationWillTerminate(_ notification: Notification) { model.shutdown() }
}
