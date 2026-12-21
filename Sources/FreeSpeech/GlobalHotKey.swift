import Carbon

enum HotKeyChoice: String, CaseIterable, Identifiable {
    case optionSpace, controlSpace, controlOptionSpace, commandShiftSpace, f6, f7
    var id: String { rawValue }
    var label: String {
        switch self {
        case .optionSpace: return "⌥ Space"
        case .controlSpace: return "⌃ Space"
        case .controlOptionSpace: return "⌃⌥ Space"
        case .commandShiftSpace: return "⌘⇧ Space"
        case .f6: return "F6"
        case .f7: return "F7"
        }
    }
    var keyCode: UInt32 {
        switch self {
        case .f6: return UInt32(kVK_F6)
        case .f7: return UInt32(kVK_F7)
        default: return UInt32(kVK_Space)
        }
    }
    var modifiers: UInt32 {
        switch self {
        case .optionSpace: return UInt32(optionKey)
        case .controlSpace: return UInt32(controlKey)
        case .controlOptionSpace: return UInt32(controlKey | optionKey)
        case .commandShiftSpace: return UInt32(cmdKey | shiftKey)
        case .f6, .f7: return 0
        }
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
