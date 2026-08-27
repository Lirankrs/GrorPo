import Carbon
import Foundation

@MainActor
final class GlobalHotKeyCenter {
    struct Registration {
        var reference: EventHotKeyRef
        var action: () -> Void
    }

    private var registrations: [UInt32: Registration] = [:]
    private var eventHandler: EventHandlerRef?

    init() {
        var specification = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: OSType(kEventHotKeyPressed))
        InstallEventHandler(
            GetApplicationEventTarget(),
            Self.handler,
            1,
            &specification,
            Unmanaged.passUnretained(self).toOpaque(),
            &eventHandler
        )
    }

    @discardableResult
    func register(id: UInt32, keyCode: UInt32, modifiers: UInt32, action: @escaping () -> Void) -> Bool {
        if let old = registrations.removeValue(forKey: id) { UnregisterEventHotKey(old.reference) }
        var reference: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: Self.signature, id: id)
        let status = RegisterEventHotKey(keyCode, modifiers, hotKeyID, GetApplicationEventTarget(), 0, &reference)
        guard status == noErr, let reference else {
            Log.gesture.error("Could not register global hot key \(id)")
            return false
        }
        registrations[id] = Registration(reference: reference, action: action)
        return true
    }

    private func perform(id: UInt32) { registrations[id]?.action() }

    private static let signature: OSType = 0x4853_4846 // HSHF
    private static let handler: EventHandlerUPP = { _, event, userData in
        guard let event, let userData else { return OSStatus(eventNotHandledErr) }
        var hotKeyID = EventHotKeyID()
        let status = GetEventParameter(
            event,
            EventParamName(kEventParamDirectObject),
            EventParamType(typeEventHotKeyID),
            nil,
            MemoryLayout<EventHotKeyID>.size,
            nil,
            &hotKeyID
        )
        guard status == noErr, hotKeyID.signature == signature else { return status }
        let center = Unmanaged<GlobalHotKeyCenter>.fromOpaque(userData).takeUnretainedValue()
        Task { @MainActor in center.perform(id: hotKeyID.id) }
        return noErr
    }
}
