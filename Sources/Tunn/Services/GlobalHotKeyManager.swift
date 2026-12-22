import Foundation
import Carbon

@MainActor
final class GlobalHotKeyManager {
    private var hotKeyRefs: [EventHotKeyRef?] = []
    private var handlerRef: EventHandlerRef?
    private var callbacks: [UInt32: () -> Void] = [:]

    func registerDefaultHotKeys(
        onFullScreen: @escaping () -> Void,
        onStandbyLock: @escaping () -> Void,
        onCleanDesktop: @escaping () -> Void,
        onEdgeLight: @escaping () -> Void,
        onParty: @escaping () -> Void
    ) {
        unregisterAll()

        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, userData -> OSStatus in
                guard let userData = userData, let event = event else { return noErr }
                var hotKeyID = EventHotKeyID()
                let err = GetEventParameter(
                    event,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hotKeyID
                )
                guard err == noErr else { return err }
                let manager = Unmanaged<GlobalHotKeyManager>.fromOpaque(userData).takeUnretainedValue()
                let id = hotKeyID.id
                DispatchQueue.main.async {
                    manager.callbacks[id]?()
                }
                return noErr
            },
            1,
            &eventType,
            selfPtr,
            &handlerRef
        )

        let ctrlOpt = UInt32(controlKey | optionKey)
        register(id: 1, keyCode: UInt32(kVK_Space), modifiers: ctrlOpt, handler: onFullScreen)     // ⌃⌥Space
        register(id: 2, keyCode: UInt32(kVK_ANSI_L), modifiers: ctrlOpt, handler: onStandbyLock)   // ⌃⌥L
        register(id: 3, keyCode: UInt32(kVK_ANSI_D), modifiers: ctrlOpt, handler: onCleanDesktop)  // ⌃⌥D
        register(id: 4, keyCode: UInt32(kVK_ANSI_E), modifiers: ctrlOpt, handler: onEdgeLight)     // ⌃⌥E
        register(id: 5, keyCode: UInt32(kVK_ANSI_P), modifiers: ctrlOpt, handler: onParty)         // ⌃⌥P
    }

    private func register(id: UInt32, keyCode: UInt32, modifiers: UInt32, handler: @escaping () -> Void) {
        callbacks[id] = handler
        var ref: EventHotKeyRef?
        let hkID = EventHotKeyID(signature: OSType(0x4C554D41), id: id) // 'LUMA'
        RegisterEventHotKey(keyCode, modifiers, hkID, GetApplicationEventTarget(), 0, &ref)
        hotKeyRefs.append(ref)
    }

    func unregisterAll() {
        for ref in hotKeyRefs {
            if let ref = ref { UnregisterEventHotKey(ref) }
        }
        hotKeyRefs.removeAll()
        callbacks.removeAll()
        if let h = handlerRef {
            RemoveEventHandler(h)
            handlerRef = nil
        }
    }
}
