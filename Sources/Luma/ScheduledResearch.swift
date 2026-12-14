import Foundation
import UserNotifications

struct ResearchSchedule: Identifiable, Codable, Equatable {
    var id = UUID()
    var query: String
    var next: Date
    var cadence: Cadence?
    var notify = false
    var enabled = true
    var lastChat: UUID?
    var lastRun: Date?
    var unread = false

    var plan: WebPlan? { WebPlan.parse("/web " + query.clean) }
    var problem: String? {
        guard !query.clean.isEmpty, let plan else { return "Enter a question or public HTTPS link." }
        if let issue = plan.problem { return issue }
        if plan.handoff { return "Only schedule research. Use a new chat for actions that need you to take over." }
        return nil
    }
    var timing: String {
        guard enabled else { return cadence == nil && lastRun != nil ? "Finished" : "Paused" }
        return (cadence?.rawValue ?? "Once") + " · " + next.formatted(date: .abbreviated, time: .shortened)
    }
    func ready(at date: Date) -> Bool { enabled && next <= date && problem == nil }

    mutating func began(chat: UUID, now: Date) {
        lastRun = now
        lastChat = chat
        unread = false
        if let cadence { next = cadence.next(after: next, relativeTo: now) }
        else { enabled = false }
    }

    static func parse(_ text: String, now: Date = Date()) -> ResearchSchedule? {
        let value = text.clean
        guard !value.isEmpty else { return nil }
        if value.lowercased() == "/schedule" {
            return ResearchSchedule(query: "", next: now.addingTimeInterval(3600))
        }
        var instruction: String
        if let match = value.firstMatch(of: #/(?i)^((?:every|each) (?:day|weekday|week|monday|tuesday|wednesday|thursday|friday|saturday|sunday)(?: at (?:\d{1,2}(?::\d\d)? ?(?:am|pm)?|noon|midnight))?),? (?:please )?(?:research|look up|check online for|search (?:online |the web )?for|browse|\/web) (.+)$/#) {
            instruction = String(match.2) + " " + String(match.1)
        } else if value.lowercased().hasPrefix("/schedule ") {
            instruction = String(value.dropFirst(10)).clean
        } else if let match = value.firstMatch(of: #/(?i)^(?:please )?(?:research|search (?:online |the web )?for|look up|check online for|\/web) (.+ (?:every \w+|daily|weekly|weekdays)(?: at (?:\d{1,2}(?::\d\d)? ?(?:am|pm)?|noon|midnight))?)\.?$/#) {
            instruction = String(match.1)
        } else { return nil }
        guard let parsed = Secretary.readTask("/remind " + instruction, now: now) else { return nil }
        return ResearchSchedule(query: parsed.title, next: parsed.due ?? now.addingTimeInterval(3600), cadence: parsed.cadence)
    }
}

extension Store {
    var schedules: [ResearchSchedule] {
        get { library.schedules ?? [] }
        set { library.schedules = newValue }
    }
    var canStartSchedule: Bool {
        guard webAllowed, webJob == nil, !working, panel == nil else { return false }
        // A person may still be using a page even while working in another chat.
        if let browser, browser.phase == .manual || (showBrowser && route.chatID == browser.chatID) { return false }
        return true
    }
    func runScheduledResearch(now: Date) {
        guard canStartSchedule, let i = schedules.firstIndex(where: { $0.ready(at: now) }),
              let plan = schedules[i].plan else { return }
        var schedule = schedules[i]
        let chat = Chat(title: "Research · " + String(schedule.query.prefix(56)),
                        messages: [Message(user: true, text: schedule.query, skipSuggestions: true)], modified: now)
        schedule.began(chat: chat.id, now: now)
        var changed = library
        changed.chats.insert(chat, at: 0)
        changed.schedules?[i] = schedule
        library = changed
        launchWeb(plan, in: chat.id)
    }
    func finishSchedule(chat id: UUID) {
        guard let index = schedules.firstIndex(where: { $0.lastChat == id }) else { return }
        schedules[index].unread = route.chatID != id
        guard schedules[index].notify && canNotify else { return }
        let note = UNMutableNotificationContent()
        note.title = "Scheduled research"
        note.body = "Your latest browser task has an update. Open Luma to review it."
        note.userInfo = ["chat": id.uuidString]
        note.sound = .default
        let request = UNNotificationRequest(identifier: "luma.research." + id.uuidString, content: note, trigger: nil)
        Task { try? await UNUserNotificationCenter.current().add(request) }
    }
    func updateSchedule(_ schedule: ResearchSchedule) {
        if let i = schedules.firstIndex(where: { $0.id == schedule.id }) {
            var updated = schedule
            updated.lastRun = schedules[i].lastRun
            updated.lastChat = schedules[i].lastChat
            updated.unread = schedules[i].unread
            schedules[i] = updated
        } else { schedules.append(schedule) }
    }
    func removeSchedule(_ schedule: ResearchSchedule) {
        schedules.removeAll { $0.id == schedule.id }
        if let chatID = schedule.lastChat, webJob == chatID { stopWeb() }
    }
}
