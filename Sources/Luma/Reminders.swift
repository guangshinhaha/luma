import Foundation
import UserNotifications

enum Alerts {
    static func identifier(_ task: Todo) -> String { "luma.task." + task.id.uuidString }
    static func cancel(_ task: Todo) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [identifier(task)])
    }
    static func schedule(_ task: Todo) async throws {
        guard let due = task.due, due > Date() else { throw Problem("Choose a future time for the alert.") }
        let center = UNUserNotificationCenter.current()
        guard try await center.requestAuthorization(options: [.alert, .sound]) else {
            throw Problem("Enable Luma in System Settings → Notifications, or save without an alert.")
        }
        let content = UNMutableNotificationContent()
        content.title = "Luma reminder"
        content.body = task.title
        content.sound = .default
        let components = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: due)
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
        guard trigger.nextTriggerDate() != nil else { throw Problem("Choose a future minute for the alert.") }
        try await center.add(UNNotificationRequest(identifier: identifier(task), content: content, trigger: trigger))
    }
}
