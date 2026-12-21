import Carbon.HIToolbox

/// Global shortcuts through Carbon's hot key API, which needs no permission of its own and
/// costs nothing while idle: the system wakes the app only when a shortcut is pressed.
final class HotKeys {
    private var actions: [UInt32: () -> Void] = [:]
    private var registered: [EventHotKeyRef] = []
    private var nextID: UInt32 = 1
    private var handler: EventHandlerRef?

    init() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(
            GetEventDispatcherTarget(),
            { _, event, context in
                guard let event, let context else { return OSStatus(eventNotHandledErr) }
                var id = EventHotKeyID()
                let status = GetEventParameter(
                    event,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &id
                )
                guard status == noErr else { return status }
                Unmanaged<HotKeys>.fromOpaque(context).takeUnretainedValue().actions[id.id]?()
                return noErr
            },
            1,
            &spec,
            Unmanaged.passUnretained(self).toOpaque(),
            &handler
        )
    }

    /// False when the system refuses the shortcut.
    @discardableResult
    func add(keyCode: UInt32, modifiers: UInt32, action: @escaping () -> Void) -> Bool {
        let id = nextID
        nextID += 1
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(
            keyCode,
            modifiers,
            EventHotKeyID(signature: 0x54594C52, id: id), // "TYLR"
            GetEventDispatcherTarget(),
            0,
            &ref
        )
        guard status == noErr, let ref else { return false }
        actions[id] = action
        registered.append(ref)
        return true
    }

    /// Gives every shortcut back to the system: while Settings records a new one, and before
    /// registering them again after a change.
    func removeAll() {
        for ref in registered {
            UnregisterEventHotKey(ref)
        }
        registered = []
        actions = [:]
    }
}
