import EventKit
import CryptoKit

struct ReminderItem {
    var sourceID: String
    var title: String
    var date: Date?
}

@MainActor final class ReminderSource {
    private let events = EKEventStore()
    var authorized: Bool { EKEventStore.authorizationStatus(for: .reminder) == .fullAccess }

    func request() async throws -> Bool { try await events.requestFullAccessToReminders() }

    func read() async -> [ReminderItem] {
        guard authorized else { return [] }
        let predicate = events.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)
        return await withCheckedContinuation { done in
            events.fetchReminders(matching: predicate) { items in
                let rows = (items ?? []).compactMap { reminder -> ReminderItem? in
                    guard let title = reminder.title?.clean, !title.isEmpty else { return nil }
                    let date = reminder.dueDateComponents.flatMap { Calendar.current.date(from: $0) }
                    let digest = SHA256.hash(data: Data(reminder.calendarItemIdentifier.utf8)).map { String(format: "%02x", $0) }.joined()
                    return ReminderItem(sourceID: "reminder." + digest, title: title, date: date)
                }.sorted { ($0.date ?? .distantFuture) < ($1.date ?? .distantFuture) }
                done.resume(returning: Array(rows.prefix(40)))
            }
        }
    }
}

extension Store {
    func refreshReminders(now: Date = Date(), force: Bool = false) {
        guard preferences.reminders == true, reminderSource.authorized else {
            if !imported.isEmpty { imported = []; refreshSuggestions() }
            return
        }
        guard !readingReminders && (force || now.timeIntervalSince(lastReminderFetch) > 600) else { return }
        lastReminderFetch = now
        readingReminders = true
        Task {
            defer { readingReminders = false }
            let fresh = await reminderSource.read()
            guard preferences.reminders == true, reminderSource.authorized else { return }
            imported = fresh
            refreshSuggestions()
        }
    }
    func importSuggestions() -> [Suggestion] {
        guard preferences.reminders == true else { return [] }
        var seen = Set(library.tasks.map { Secretary.normalize($0.title) } + suggestions.map { Secretary.normalize($0.task.title) })
        let hidden = Set(preferences.dismissed)
        return imported.compactMap { item in
            guard !hidden.contains(item.sourceID), seen.insert(Secretary.normalize(item.title)).inserted else { return nil }
            return Suggestion(id: item.sourceID, source: "Apple Reminders", task: Todo(title: item.title, due: item.date))
        }
    }
}
