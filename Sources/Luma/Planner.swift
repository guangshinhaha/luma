import Foundation

struct Meeting {
    let title: String
    let start: Date
    let end: Date
    var allDay = false
    var busy = true

    var label: String {
        let stamp = allDay ? "All day" : Planner.range(start, end)
        return stamp + "   " + title
    }
}

enum Planner {
    static func range(_ from: Date, _ to: Date) -> String {
        from.formatted(date: .omitted, time: .shortened) + " – " + to.formatted(date: .omitted, time: .shortened)
    }

    // Round up to five minutes and leave a five-minute break between focus sessions.
    static func blocks(count: Int, meetings: [Meeting], now: Date) -> [DateInterval] {
        let calendar = Calendar.current
        guard let midnight = calendar.dateInterval(of: .day, for: now)?.end else { return [] }
        let busy = meetings.filter { $0.busy && !$0.allDay && $0.end > now }.sorted { $0.start < $1.start }
        func rounded(_ date: Date) -> Date {
            Date(timeIntervalSince1970: ceil(date.timeIntervalSince1970 / 300) * 300)
        }
        var cursor = rounded(now)
        var intervals: [DateInterval] = []
        for _ in 0..<count {
            for meeting in busy where meeting.end > cursor && meeting.start < cursor.addingTimeInterval(1500) {
                cursor = rounded(meeting.end)
            }
            let end = cursor.addingTimeInterval(1500)
            if end > midnight { break }
            intervals.append(DateInterval(start: cursor, end: end))
            cursor = end.addingTimeInterval(300)
        }
        return intervals
    }

    static func plan(tasks: [Todo], meetings: [Meeting]?, now: Date = Date()) -> String {
        let tomorrow = Calendar.current.dateInterval(of: .day, for: now)!.end
        let start = Calendar.current.startOfDay(for: now)
        let due = tasks.filter { !$0.done && ($0.due ?? .distantFuture) < tomorrow }
        let other = tasks.filter { !$0.done && $0.due == nil }
        let priorities = Array((due + other).prefix(3))
        var parts = ["**\(now.formatted(.dateTime.weekday(.wide).month(.wide).day()))**"]
        if let meetings {
            parts.append(meetings.isEmpty ? "Your calendar is clear." : "**Calendar**\n" + meetings.map(\.label).joined(separator: "\n"))
        }
        if !due.isEmpty {
            let lines = due.map { item in
                let overdue = (item.due ?? .distantFuture) < start
                let time = item.alert == true ? " · " + item.dueText : ""
                return "• " + item.title + time + (overdue ? " (overdue)" : "")
            }
            parts.append("**Due or overdue**\n" + lines.joined(separator: "\n"))
        }
        if priorities.isEmpty {
            parts.append("No tasks to tackle today. What's one thing you'd like to get done? Type /task followed by your priority.")
        } else {
            let slots = blocks(count: priorities.count, meetings: meetings ?? [], now: now)
            let lines = zip(slots, priorities).map { range($0.start, $0.end) + "   " + $1.title }
            if !lines.isEmpty { parts.append("**Suggested focus blocks**\n" + lines.joined(separator: "\n")) }
            if slots.count < priorities.count {
                parts.append("There isn't room for another 25-minute block today. Consider moving “\(priorities[slots.count].title)” to tomorrow.")
            }
        }
        if meetings == nil { parts.append("Connect Apple Calendar in Settings to include meetings here.") }
        return parts.joined(separator: "\n\n")
    }
}
