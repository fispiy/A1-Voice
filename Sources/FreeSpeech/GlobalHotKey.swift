import AppKit
import Carbon
import SwiftUI

struct HotKeyChoice: RawRepresentable, Hashable, Identifiable {
    let keyCode: UInt32
    let modifiers: UInt32
    let keyName: String

    static let optionSpace = HotKeyChoice(keyCode: UInt32(kVK_Space), modifiers: UInt32(optionKey), keyName: "Space")
    static let controlOptionSpace = HotKeyChoice(keyCode: UInt32(kVK_Space), modifiers: UInt32(controlKey | optionKey), keyName: "Space")

    init(keyCode: UInt32, modifiers: UInt32, keyName: String) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.keyName = keyName
    }

    init?(rawValue: String) {
        let legacy: [String: HotKeyChoice] = [
            "optionSpace": .optionSpace,
            "controlSpace": HotKeyChoice(keyCode: UInt32(kVK_Space), modifiers: UInt32(controlKey), keyName: "Space"),
            "controlOptionSpace": .controlOptionSpace,
            "commandShiftSpace": HotKeyChoice(keyCode: UInt32(kVK_Space), modifiers: UInt32(cmdKey | shiftKey), keyName: "Space"),
            "f6": HotKeyChoice(keyCode: UInt32(kVK_F6), modifiers: 0, keyName: "F6"),
            "f7": HotKeyChoice(keyCode: UInt32(kVK_F7), modifiers: 0, keyName: "F7")
        ]
        if let choice = legacy[rawValue] { self = choice; return }
        let pieces = rawValue.split(separator: "|", maxSplits: 2).map(String.init)
        guard pieces.count == 3, let keyCode = UInt32(pieces[0]), let modifiers = UInt32(pieces[1]) else {
            return nil
    }
        self.init(keyCode: keyCode, modifiers: modifiers, keyName: pieces[2])
    }

    var rawValue: String { "\(keyCode)|\(modifiers)|\(keyName)" }
    var id: String { rawValue }
    var label: String {
        var result = ""
        if modifiers & UInt32(controlKey) != 0 { result += "⌃" }
        if modifiers & UInt32(optionKey) != 0 { result += "⌥" }
        if modifiers & UInt32(shiftKey) != 0 { result += "⇧" }
        if modifiers & UInt32(cmdKey) != 0 { result += "⌘" }
        return result + (result.isEmpty ? "" : " ") + keyName
    }

    init?(event: NSEvent) {
        let flags = event.modifierFlags.intersection([.control, .option, .shift, .command])
        var carbon: UInt32 = 0
        if flags.contains(.control) { carbon |= UInt32(controlKey) }
        if flags.contains(.option) { carbon |= UInt32(optionKey) }
        if flags.contains(.shift) { carbon |= UInt32(shiftKey) }
        if flags.contains(.command) { carbon |= UInt32(cmdKey) }
        let functionKeys = Set([UInt32(kVK_F1), UInt32(kVK_F2), UInt32(kVK_F3), UInt32(kVK_F4),
                                UInt32(kVK_F5), UInt32(kVK_F6), UInt32(kVK_F7), UInt32(kVK_F8),
                                UInt32(kVK_F9), UInt32(kVK_F10), UInt32(kVK_F11), UInt32(kVK_F12),
                                UInt32(kVK_F13), UInt32(kVK_F14), UInt32(kVK_F15), UInt32(kVK_F16),
                                UInt32(kVK_F17), UInt32(kVK_F18), UInt32(kVK_F19), UInt32(kVK_F20)])
        guard carbon != 0 || functionKeys.contains(UInt32(event.keyCode)) else { return nil }
        self.init(keyCode: UInt32(event.keyCode), modifiers: carbon,
                  keyName: Self.name(for: event))
    }

    private static func name(for event: NSEvent) -> String {
        let names: [UInt16: String] = [
            UInt16(kVK_Space): "Space", UInt16(kVK_Return): "Return", UInt16(kVK_Tab): "Tab",
            UInt16(kVK_Escape): "Esc", UInt16(kVK_Delete): "Delete", UInt16(kVK_ForwardDelete): "Forward Delete",
            UInt16(kVK_LeftArrow): "←", UInt16(kVK_RightArrow): "→", UInt16(kVK_UpArrow): "↑", UInt16(kVK_DownArrow): "↓",
            UInt16(kVK_Home): "Home", UInt16(kVK_End): "End", UInt16(kVK_PageUp): "Page Up", UInt16(kVK_PageDown): "Page Down",
            UInt16(kVK_F1): "F1", UInt16(kVK_F2): "F2", UInt16(kVK_F3): "F3", UInt16(kVK_F4): "F4",
            UInt16(kVK_F5): "F5", UInt16(kVK_F6): "F6", UInt16(kVK_F7): "F7", UInt16(kVK_F8): "F8",
            UInt16(kVK_F9): "F9", UInt16(kVK_F10): "F10", UInt16(kVK_F11): "F11", UInt16(kVK_F12): "F12"
        ]
        if let name = names[event.keyCode] { return name }
        return event.charactersIgnoringModifiers?.uppercased() ?? "Key \(event.keyCode)"
    }
}

struct ShortcutRecorder: NSViewRepresentable {
    @Binding var shortcut: HotKeyChoice

    func makeNSView(context: Context) -> RecorderButton {
        let button = RecorderButton()
        button.shortcut = shortcut
        button.onChange = { shortcut = $0 }
        return button
    }

    func updateNSView(_ button: RecorderButton, context: Context) {
        button.shortcut = shortcut
        if !button.isRecording { button.title = shortcut.label }
    }
}

final class RecorderButton: NSButton {
    var shortcut: HotKeyChoice = .optionSpace
    var onChange: ((HotKeyChoice) -> Void)?
    fileprivate var isRecording = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        bezelStyle = .rounded
        target = self
        action = #selector(beginRecording)
        setButtonType(.momentaryPushIn)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override var acceptsFirstResponder: Bool { true }

    @objc private func beginRecording() {
        isRecording = true
        title = "Type shortcut…"
        window?.makeFirstResponder(self)
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == UInt16(kVK_Escape) { finish(); return }
        guard let choice = HotKeyChoice(event: event) else { NSSound.beep(); return }
        shortcut = choice
        onChange?(choice)
        finish()
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard isRecording else { return super.performKeyEquivalent(with: event) }
        keyDown(with: event)
        return true
    }

    private func finish() {
        isRecording = false
        title = shortcut.label
        window?.makeFirstResponder(nil)
    }
}

final class GlobalHotKey {
    private var hotKeyRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?
    private let onPress: () -> Void
    private let onRelease: (() -> Void)?
    private let identifier: EventHotKeyID

    init?(
        id: UInt32, keyCode: UInt32, modifiers: UInt32,
        onPress: @escaping () -> Void, onRelease: (() -> Void)? = nil
    ) {
        self.onPress = onPress
        self.onRelease = onRelease
        identifier = EventHotKeyID(signature: OSType(0x41315643), id: id) // A1VC
        var eventTypes = [
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased))
        ]
        let pointer = Unmanaged.passUnretained(self).toOpaque()
        let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, userData in
            guard let userData else { return noErr }
            let instance = Unmanaged<GlobalHotKey>.fromOpaque(userData).takeUnretainedValue()
            var received = EventHotKeyID(signature: 0, id: 0)
            let status = GetEventParameter(
                event,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &received)
            guard status == noErr,
                  received.signature == instance.identifier.signature,
                  received.id == instance.identifier.id else { return OSStatus(eventNotHandledErr) }
            if GetEventKind(event) == UInt32(kEventHotKeyReleased) {
                instance.onRelease?()
            } else {
                instance.onPress()
            }
            return noErr
        }, eventTypes.count, &eventTypes, pointer, &handlerRef)

        guard status == noErr else { return nil }
        guard RegisterEventHotKey(keyCode, modifiers, identifier, GetApplicationEventTarget(), 0, &hotKeyRef) == noErr else {
            return nil
        }
    }

    convenience init?(id: UInt32, keyCode: UInt32, modifiers: UInt32, action: @escaping () -> Void) {
        self.init(id: id, keyCode: keyCode, modifiers: modifiers, onPress: action)
    }

    deinit {
        if let hotKeyRef { UnregisterEventHotKey(hotKeyRef) }
        if let handlerRef { RemoveEventHandler(handlerRef) }
    }
}
