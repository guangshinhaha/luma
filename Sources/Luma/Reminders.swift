import Foundation
import UserNotifications

enum Alerts {
    static let dailyID = "luma.brief"
    static let prepPrefix = "luma.prep."
    static func identifier(_ task: Todo) -> String { "luma.task." + task.id.uuidString }

    static func ids(_ task: Todo) -> [String] {
        let base = identifier(task)
        return [base, base + ".snooze"] + (2...6).map { base + ".\($0)" }
    }
    static func cancel(_ task: Todo) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: ids(task))
        center.removeDeliveredNotifications(withIdentifiers: ids(task))
    }
    static func authorize() async throws {
        guard try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) else {
            throw Problem("Enable Luma in System Settings → Notifications, or save without an alert.")
        }
    }

    static func requests(_ task: Todo, now: Date = Date()) throws -> [UNNotificationRequest] {
        guard let due = task.due, due > now else { throw Problem("Choose a future time for the alert.") }
        let cal = Calendar.current
        let content = UNMutableNotificationContent()
        content.title = "Luma reminder"
        content.body = task.title
        content.sound = .default
        content.categoryIdentifier = "LUMA_TASK"
        content.userInfo = ["task": task.id.uuidString]
        let days: [Int?] = task.cadence == .weekdays ? [2,3,4,5,6] : [nil]
        return days.map { weekday in
            var components = cal.dateComponents([.year,.month,.day,.hour,.minute], from: due)
            if task.cadence != nil {
                components = cal.dateComponents([.hour,.minute], from: due)
                if task.cadence == .weekly { components.weekday = cal.component(.weekday, from: due) }
                if let weekday { components.weekday = weekday }
            } else if let second = cal.dateComponents([.second], from: due).second {
                components.second = second
            }
            let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: task.cadence != nil)
            let key = identifier(task) + (weekday.map { ".\($0)" } ?? "")
            return UNNotificationRequest(identifier: key, content: content, trigger: trigger)
        }
    }
    static func schedule(_ task: Todo) async throws {
        let pending = try requests(task)
        try await authorize()
        let center = UNUserNotificationCenter.current()
        guard pending.allSatisfy({ $0.trigger.flatMap { ($0 as? UNCalendarNotificationTrigger)?.nextTriggerDate() } != nil }) else {
            throw Problem("Choose a later time for the reminder.")
        }
        let previous = await center.pendingNotificationRequests().filter { ids(task).contains($0.identifier) }
        do {
            for item in pending { try await center.add(item) }
            center.removePendingNotificationRequests(withIdentifiers: ids(task).filter { id in !pending.contains { $0.identifier == id } })
        } catch {
            center.removePendingNotificationRequests(withIdentifiers: ids(task))
            for request in previous { try? await center.add(request) }
            throw error
        }
    }
    static func snooze(_ task: Todo) async throws {
        try await authorize()
        let content = UNMutableNotificationContent()
        content.title = "Luma reminder"
        content.body = task.title
        content.sound = .default
        content.userInfo = ["task":task.id.uuidString]
        content.categoryIdentifier = "LUMA_TASK"
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 600, repeats: false)
        try await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: identifier(task) + ".snooze", content: content, trigger: trigger))
    }

    static func briefing(_ prefs: SecretaryPreferences) async throws {
        let center = UNUserNotificationCenter.current()
        guard prefs.daily else {
            center.removePendingNotificationRequests(withIdentifiers: [dailyID])
            return
        }
        try await authorize()
        let content = UNMutableNotificationContent()
        content.title = "Your daily briefing"
        content.body = "Review your priorities, meetings and suggested follow-ups."
        content.sound = .default
        let time = DateComponents(hour: prefs.minute / 60, minute: prefs.minute % 60)
        let trigger = UNCalendarNotificationTrigger(dateMatching: time, repeats: true)
        try await center.add(UNNotificationRequest(identifier: dailyID, content: content, trigger: trigger))
    }

    static func prepare(_ meetings: [Meeting], now: Date) async throws {
        let center = UNUserNotificationCenter.current()
        let previous = await center.pendingNotificationRequests().filter { $0.identifier.hasPrefix(prepPrefix) }
        var current: [String] = []
        for item in meetings.filter({ $0.busy && !$0.allDay && $0.start.timeIntervalSince(now) > 600 }).prefix(12) {
            let id = prepPrefix + String(Int(item.start.timeIntervalSince1970)) + ".\(current.count)"
            current.append(id)
            if previous.contains(where: { $0.identifier == id && $0.content.body == item.title }) { continue }
            let content = UNMutableNotificationContent()
            content.title = "Meeting in 10 minutes"
            content.body = item.title
            content.sound = .default
            let time = Calendar.current.dateComponents([.year,.month,.day,.hour,.minute,.second], from: item.start.addingTimeInterval(-600))
            try await center.add(UNNotificationRequest(identifier: id, content: content, trigger: UNCalendarNotificationTrigger(dateMatching: time, repeats: false)))
        }
        center.removePendingNotificationRequests(withIdentifiers: previous.map(\.identifier).filter { !current.contains($0) })
    }
}
