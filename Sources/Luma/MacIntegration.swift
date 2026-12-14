import AppKit
import Carbon
import UserNotifications

// Register only the chosen combination. This does not monitor the keyboard.
@MainActor final class QuickAccess {
    static let shared = QuickAccess()
    private var key: EventHotKeyRef?
    private var handler: EventHandlerRef?
    var open: (() -> Void)?

    var enabled: Bool { key != nil }

    func setEnabled(_ enabled: Bool) -> Bool {
        if !enabled {
            if let key { UnregisterEventHotKey(key) }
            key = nil
            return true
        }
        if key != nil { return true }
        if handler == nil {
            var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
                var id = EventHotKeyID()
                guard let event, GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &id) == noErr,
                      id.signature == 0x4C554D41 else { return OSStatus(eventNotHandledErr) }
                Task { @MainActor in QuickAccess.shared.open?() }
                return noErr
            }, 1, &type, nil, &handler)
            if status != noErr { return false }
        }
        let id = EventHotKeyID(signature: 0x4C554D41, id: 1)
        return RegisterEventHotKey(UInt32(kVK_Space), UInt32(cmdKey | shiftKey), id, GetApplicationEventTarget(), 0, &key) == noErr
    }
}

final class NotificationPresenter: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationPresenter()
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }
}
