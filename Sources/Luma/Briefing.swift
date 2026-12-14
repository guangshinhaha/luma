import Foundation
import UserNotifications

extension Store {
    var preferences: SecretaryPreferences {
        get { library.preferences ?? SecretaryPreferences() }
        set { library.preferences = newValue }
    }

    var inboxCount: Int {
        let results = watches.filter { $0.update != nil }.count + schedules.filter(\.unread).count
        return results + suggestions.count + library.tasks.filter { !$0.done && ($0.overdue || ($0.due.map(Calendar.current.isDateInToday) ?? false)) }.count
    }
    var meetings: [Meeting]? {
        let local = library.calendar && agenda.authorized ? agenda.today() : nil
        let connected = connections.contains { $0.provider != .sample && $0.kinds.contains(.meeting) && workResults[$0.provider] != nil && workErrors[$0.provider] == nil }
        let work = workMeetings
        guard local != nil || connected || !work.isEmpty else { return nil }
        var seen = Set<String>()
        return ((local ?? []) + work).filter { item in
            seen.insert(Secretary.normalize(item.title) + "|" + String(item.start.timeIntervalSince1970)).inserted
        }.sorted { $0.start < $1.start }
    }

    func startSecretary() {
        guard heartbeat == nil else { return }
        if canNotify {
            let actions = [
                UNNotificationAction(identifier: "COMPLETE", title: "Done"),
                UNNotificationAction(identifier: "SNOOZE", title: "In 10 minutes")
            ]
            UNUserNotificationCenter.current().setNotificationCategories([UNNotificationCategory(identifier: "LUMA_TASK", actions: actions, intentIdentifiers: [])])
        }
        heartbeat = Task { [weak self] in
            while !Task.isCancelled {
                self?.tick()
                try? await Task.sleep(for: .seconds(60))
            }
        }
    }

    func tick(now: Date = Date()) {
        clock = now
        refreshWork(now:now)
        runScheduledResearch(now: now)
        checkWatches(now: now)
        refreshReminders(now: now)
        let cal = Calendar.current
        let prefs = preferences
        let start = cal.startOfDay(for: now)
        for item in library.tasks where !item.done && item.alert == true {
            guard let date = item.due, let rule = item.cadence, date < start else { continue }
            var updated = item
            updated.due = rule.next(after: date, relativeTo: start.addingTimeInterval(-1))
            upsert(updated)
        }
        deliverCheckIns(now: now)
        if prefs.daily && workBusy.isEmpty && !readingReminders && cal.component(.hour, from: now) * 60 + cal.component(.minute, from: now) >= prefs.minute,
           prefs.lastBrief.map({ !cal.isDate($0, inSameDayAs: now) }) ?? true {
            let chat = makeBrief(now: now)
            preferences.lastBrief = now
            toast("New briefing · " + chat.title)
        }
        if prefs.prep && canNotify { updateMeetingAlerts() }
    }
    func deliverCheckIns(now: Date) {
        guard preferences.checkIns != false else { return }
        let due = library.ordered.filter { item in
            guard !item.done, item.alert == true, let time = item.due, time <= now else { return false }
            return item.lastPing != time && now.timeIntervalSince(time) < 86400
        }
        guard !due.isEmpty else { return }
        var changed = library
        for item in due {
            guard let i = changed.tasks.firstIndex(where: { $0.id == item.id }) else { continue }
            let message = Message(sent: now, text: "Reminder · " + item.title, taskID: item.id)
            if let j = changed.chats.firstIndex(where: { $0.messages.contains { $0.taskID == item.id } }) {
                if busy(changed.chats[j].id) { continue }
                changed.chats[j].messages.append(message)
                changed.chats[j].modified = now
            } else {
                changed.chats.insert(Chat(title: String(message.text.prefix(64)), messages: [message], modified: now), at: 0)
            }
            changed.tasks[i].lastPing = item.due
        }
        library = changed
    }
    func updateMeetingAlerts() {
        guard !updatingPrep else { return }
        updatingPrep = true
        Task {
            defer { updatingPrep = false }
            do { try await Alerts.prepare(preferences.prep ? (meetings ?? []) : [], now: Date()) }
            catch { toast("Meeting alerts unavailable") }
        }
    }
    @discardableResult
    func makeBrief(now: Date = Date()) -> Chat {
        var text = Planner.plan(tasks: library.ordered, meetings: meetings, now: now)
        if !suggestions.isEmpty {
            text += "\n\n**Suggested follow-ups**\n" + suggestions.prefix(5).map { "• " + $0.task.title }.joined(separator: "\n")
        }
        let updates = schedules.filter(\.unread).map { "• Research ready · " + $0.query } + watches.filter { $0.update != nil }.map { "• " + $0.name + " · " + $0.label }
        if !updates.isEmpty { text += "\n\n**Updates in Briefing**\n" + updates.joined(separator: "\n") }
        let chat = Chat(title: "Briefing · " + now.formatted(.dateTime.month().day()), messages: [Message(text: text)])
        library.chats.insert(chat, at: 0)
        return chat
    }

    func refreshSuggestions() {
        suggestions = Secretary.candidates(in: library, now: Date())
        let extra = importSuggestions()
        suggestions += extra
        let work = workSuggestions()
        suggestions += work
    }
    func dismiss(_ suggestion: Suggestion, added: Todo? = nil, acknowledge: Bool = true) {
        preferences.dismissed = Array((preferences.dismissed + [suggestion.id]).suffix(1000))
        guard acknowledge, let chat = library.chats.firstIndex(where: { $0.id == suggestion.chatID }),
              let index = library.chats[chat].messages.firstIndex(where: { $0.id == suggestion.messageID }) else { return }
        if let added {
            library.chats[chat].messages.insert(Message(text: "Added to Tasks.", taskID: added.id), at: index + 1)
        } else if library.chats[chat].messages.count == index + 1 && !suggestions.contains(where: { $0.messageID == suggestion.messageID }) {
            library.chats[chat].messages.append(Message(text: "I’ll leave this off your task list."))
        }
    }
    func accept(_ suggestion: Suggestion, review: Bool = true) {
        var task = suggestion.task
        task.alert = nil
        task.cadence = nil
        upsert(task)
        dismiss(suggestion, added: task, acknowledge: review)
        if review && suggestion.task.alert == true { panel = .task(suggestion.task) }
        else { toast("Added to Tasks") }
    }
    func captureNew(from id: UUID) {
        guard preferences.autoCapture else { return }
        for suggestion in suggestions.filter({ $0.noteID == id || $0.chatID == id }) {
            accept(suggestion, review: false)
        }
    }
    func toggle(_ item: Todo) {
        var updated = item
        if let rule = item.cadence, let due = item.due, !item.done {
            updated.due = rule.next(after: due, relativeTo: Date())
            toast("Next up · " + updated.dueText)
        } else {
            updated.done.toggle()
            if item.alert != true && canNotify { Alerts.cancel(item) }
        }
        upsert(updated)
    }
    func snooze(_ item: Todo) {
        Task {
            do { try await Alerts.snooze(item); toast("Reminder in 10 minutes") }
            catch { self.error = error.localizedDescription }
        }
    }
    var canNotify: Bool { Bundle.main.bundleIdentifier != nil && !CommandLine.arguments.contains("--snapshot") }
}

extension Store {
    var checkIn: Todo? {
        guard preferences.checkIns != false, route == .home, draft.isEmpty, attachments.isEmpty, panel == nil else { return nil }
        let calendar = Calendar.current
        let hour = calendar.component(.hour, from: clock)
        return library.ordered.first { item in
            guard let date = item.due, !item.done else { return false }
            if let delayed = quietUntil[item.id] { return delayed <= clock }
            if item.alert == true { return date <= clock }
            return (9..<20).contains(hour) && (calendar.isDate(date, inSameDayAs: clock) || date < clock)
        }
    }
    func delay(_ item: Todo) {
        quietUntil[item.id] = clock.addingTimeInterval(600)
        toast("I’ll check in here in 10 minutes")
    }
}
