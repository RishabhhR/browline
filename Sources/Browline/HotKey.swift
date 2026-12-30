import Carbon.HIToolbox

/// A system-wide shortcut. This older API is the one that needs no special permission.
@MainActor
final class HotKey {
    private var key: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private let action: () -> Void
    private let number: UInt32

    /// Nil when another app already has the shortcut.
    init?(keyCode: Int, modifiers: Int, id number: UInt32 = 1, action: @escaping () -> Void) {
        self.action = action
        self.number = number
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, me in
            guard let me else { return noErr }
            let hotKey = Unmanaged<HotKey>.fromOpaque(me).takeUnretainedValue()
            // Every handler hears every shortcut, so each one has to check that it is its own.
            var pressed = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                              MemoryLayout<EventHotKeyID>.size, nil, &pressed)
            guard pressed.id == hotKey.number else { return OSStatus(eventNotHandledErr) }
            MainActor.assumeIsolated { hotKey.action() }
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &handler)
        let id = EventHotKeyID(signature: 0x4E44_434B, id: number)
        guard RegisterEventHotKey(UInt32(keyCode), UInt32(modifiers), id, GetApplicationEventTarget(), 0, &key) == noErr else {
            stop()
            return nil
        }
    }

    func stop() {
        if let key { UnregisterEventHotKey(key) }
        if let handler { RemoveEventHandler(handler) }
        key = nil; handler = nil
    }

    /// Test runs only: what macOS sends when the shortcut is pressed.
    static func simulate(_ number: UInt32) {
        var event: EventRef?, id = EventHotKeyID(signature: 0x4E44_434B, id: number)
        CreateEvent(nil, OSType(kEventClassKeyboard), UInt32(kEventHotKeyPressed), 0, 0, &event)
        SetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), MemoryLayout<EventHotKeyID>.size, &id)
        SendEventToEventTarget(event, GetApplicationEventTarget())
    }
}
