import Carbon.HIToolbox

/// The arrow keys, only while the row of languages is open (then also Tab and Return) or while SayPill reads the screen. Without access to all apps, SayPill can listen to keys but not keep them from the app in front, and there they would move the cursor. macOS does that for shortcuts, without any permission.
@MainActor class ArrowKeys {
    /// With Fn held, the arrow keys arrive as Home and End.
    /// 0 takes the language.
    static let steps: [Int: Int] = [kVK_LeftArrow: -1, kVK_Home: -1, kVK_RightArrow: 1, kVK_End: 1, kVK_Tab: 1, kVK_Return: 0, kVK_ANSI_KeypadEnter: 0]
    private static let extra: Set<Int> = [kVK_Tab, kVK_Return, kVK_ANSI_KeypadEnter]
    var onStep: (Int) -> Void = { _ in }
    private var keys: [EventHotKeyRef] = [], handler: EventHandlerRef?
    private static let signature: OSType = 0x5361_7950  // SayP

    /// `modifiers`: of the dictation key, which may be held. False if another app has one of the keys already.
    func start(modifiers: Int, onlyArrows: Bool = false) -> Bool {
        stop()
        var kind = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, me in
            var id = EventHotKeyID()
            guard let me, GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &id) == noErr, id.signature == 0x5361_7950 else { return OSStatus(eventNotHandledErr) }
            MainActor.assumeIsolated { if let step = ArrowKeys.steps[Int(id.id)] { Unmanaged<ArrowKeys>.fromOpaque(me).takeUnretainedValue().onStep(step) } }
            return noErr
        }, 1, &kind, Unmanaged.passUnretained(self).toOpaque(), &handler)
        for code in Self.steps.keys where !onlyArrows || code == kVK_LeftArrow || code == kVK_RightArrow { for modifiers in Set([0, modifiers]) where !Self.extra.contains(code) || modifiers != cmdKey {  // Command + Tab changes the app
            var key: EventHotKeyRef?
            guard RegisterEventHotKey(UInt32(code), UInt32(modifiers), EventHotKeyID(signature: Self.signature, id: UInt32(code)), GetApplicationEventTarget(), 0, &key) == noErr, let key else {
                if Self.extra.contains(code) { continue }  // the arrow keys are enough
                stop(); return false
            }
            keys.append(key)
        } }
        return true
    }
    func stop() {
        keys.forEach { UnregisterEventHotKey($0) }; keys = []
        if let handler { RemoveEventHandler(handler) }
        handler = nil
    }
}
