import Carbon
import Foundation

@MainActor
final class GlobalShortcut {
    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private let action: @MainActor () -> Void
    private let signature: OSType = 0x4E544E54

    private(set) var errorMessage: String?

    init(action: @escaping @MainActor () -> Void) {
        self.action = action

        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        let installStatus = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, context in
                guard let event, let context else { return OSStatus(eventNotHandledErr) }
                let shortcut = Unmanaged<GlobalShortcut>.fromOpaque(context).takeUnretainedValue()
                var identifier = EventHotKeyID()
                let parameterStatus = GetEventParameter(
                    event,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    numericCast(MemoryLayout<EventHotKeyID>.size),
                    nil,
                    &identifier
                )
                guard parameterStatus == noErr,
                      identifier.signature == 0x4E544E54,
                      identifier.id == 1 else {
                    return OSStatus(eventNotHandledErr)
                }
                DispatchQueue.main.async { shortcut.action() }
                return noErr
            },
            1,
            &eventType,
            Unmanaged.passUnretained(self).toOpaque(),
            &handler
        )

        guard installStatus == noErr else {
            errorMessage = "Не удалось включить сочетание ⌃⌥Пробел (\(installStatus))."
            return
        }

        let registerStatus = RegisterEventHotKey(
            UInt32(kVK_Space),
            UInt32(controlKey | optionKey),
            EventHotKeyID(signature: signature, id: 1),
            GetApplicationEventTarget(),
            0,
            &hotKey
        )

        if registerStatus != noErr {
            errorMessage = "Сочетание ⌃⌥Пробел недоступно. Открывайте заметки через край экрана или меню."
            if let handler {
                RemoveEventHandler(handler)
                self.handler = nil
            }
        }
    }

    deinit {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        if let handler { RemoveEventHandler(handler) }
    }
}
