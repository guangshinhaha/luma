import Foundation
import CryptoKit

enum Cadence: String, Codable, CaseIterable {
    case daily = "Daily", weekly = "Weekly", weekdays = "Weekdays"

    func next(after date: Date, relativeTo now: Date, calendar: Calendar = .current) -> Date {
        let unit: Calendar.Component = self == .weekly ? .weekOfYear : .day
        var next = date
        repeat {
            guard let later = calendar.date(byAdding: unit, value: 1, to: next), later > next else { return .distantFuture }
            next = later
        } while next <= now || (self == .weekdays && [1, 7].contains(calendar.component(.weekday, from: next)))
        return next
    }
}

struct SecretaryPreferences: Codable, Equatable {
    var suggest = true
    var checkIns: Bool?
    var workAlerts: Bool?
    var reminders: Bool?
    var daily = false
    var minute = 9 * 60
    var prep = false
    var web = true
    var offline: Bool?
    var allowUnpromptedWeb: Bool?
    var autoCapture = false
    var dismissed: [String] = []
    var lastBrief: Date?
}

struct Suggestion: Identifiable {
    var id: String
    var source: String
    var task: Todo
    var chatID: UUID?
    var noteID: UUID?
    var messageID: UUID?
    var workID: String?
}

enum Secretary {
    static let days = ["sunday","monday","tuesday","wednesday","thursday","friday","saturday"]
    static let months = ["jan","feb","mar","apr","may","jun","jul","aug","sep","oct","nov","dec"]
    static func normalize(_ text: String) -> String {
        text.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).joined(separator: " ")
    }
    static func readTask(_ input: String, now: Date = Date()) -> Todo? {
        var line = input.clean.trimmingCharacters(in: CharacterSet(charactersIn: ".!"))
        if let prefix = line.firstMatch(of: #/(?i)^(?:please |can you |could you )/#) {
            line = String(line[prefix.range.upperBound...])
        }
        if let m = line.firstMatch(of: #/(?i)^((?:(?:every|each|next|on|by|at) \w+|today|tomorrow|tonight|in \d{1,4} ?(?:minutes?|mins?|hours?|hrs?|days?|m|h|d))(?: at (?:\d{1,2}(?::\d\d)? ?(?:am|pm)?|noon|midnight))?),? remind me to (.+)$/#) {
            line = "remind me to \(m.2) \(m.1)"
        }
        if let m = line.firstMatch(of: #/(?i)^remind me (.{1,55}?) to (.+)$/#), !line.lowercased().hasPrefix("remind me to ") {
            line = "remind me to \(m.2) \(m.1)"
        }
        guard let prefix = ["/task ", "/remind ", "task:", "add task:", "add task ", "create task ", "add a task to ", "create a task to ", "remind me to ", "remind me about ", "set a reminder to "].first(where: { line.lowercased().hasPrefix($0) }) else { return nil }
        var title = String(line.dropFirst(prefix.count)).clean
        let calendar = Calendar.current
        var due: Date?
        var repeatRule: Cadence?
        var clock: (Int, Int)?
        var weekday: Int?
        var relative = false
        var explicitDay = false
        // Peel suffixes from either order, e.g. "at 3pm Friday" or "Friday at 3pm".
        for _ in 0..<3 {
            if let m = title.firstMatch(of: #/(?i) in (\d{1,4}) ?(minutes?|mins?|hours?|hrs?|days?|m|h|d)$/#),
               let n = Int(m.1), n > 0 {
                let unit = m.2.lowercased().prefix(1)
                let component: Calendar.Component = unit == "d" ? .day : unit == "h" ? .hour : .minute
                due = calendar.date(byAdding: component, value: n, to: now)
                relative = true
                title = String(title[..<m.range.lowerBound]).clean
            } else if let m = title.firstMatch(of: #/(?i) (?:at |by )?(\d{1,2})(?::([0-9]{2}))? ?(am|pm)?$/#),
                      (m.0.lowercased().contains("at ") || m.0.lowercased().contains("by ") || m.2 != nil || m.3 != nil),
                      var hour = Int(m.1), let min = Int(m.2 ?? "00"), min < 60,
                      m.3 == nil ? hour < 24 : (1...12).contains(hour) {
                if let meridiem = m.3 { hour = hour % 12 + (meridiem.lowercased() == "pm" ? 12 : 0) }
                clock = (hour, min)
                title = String(title[..<m.range.lowerBound]).clean
            } else if let m = title.firstMatch(of: #/(?i) (?:at )?(noon|midnight|morning|tonight|evening)$/#) {
                let h = ["noon":12, "midnight":0, "morning":9, "tonight":20, "evening":18]
                clock = (h[m.1.lowercased()]!, 0)
                title = String(title[..<m.range.lowerBound]).clean
            } else if let m = title.firstMatch(of: #/(?i) (?:by |on )?(today|tomorrow|daily|weekly|weekdays|every day|every week|every weekday|each day|each weekday|each week)$/#) {
                switch m.1.lowercased() {
                case "today", "tomorrow":
                    explicitDay = true
                    due = calendar.date(byAdding: .day, value: m.1.lowercased() == "today" ? 0 : 1, to: now)
                case "weekly", "every week", "each week": repeatRule = .weekly
                case "weekdays", "each weekday", "every weekday": repeatRule = .weekdays
                default: repeatRule = .daily
                }
                title = String(title[..<m.range.lowerBound]).clean
            } else if let m = title.firstMatch(of: #/(?i) (?:by |on )?(jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|jun(?:e)?|jul(?:y)?|aug(?:ust)?|sep(?:t(?:ember)?)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?) (\d{1,2})(?:st|nd|rd|th)?(?:,? (\d{4}))?$/#),
                      let month = months.firstIndex(of: String(m.1.prefix(3)).lowercased()), let day = Int(m.2) {
                var year = m.3.flatMap { Int($0) } ?? calendar.component(.year, from: now)
                if m.3 == nil && (month + 1, day) < (calendar.component(.month, from: now), calendar.component(.day, from: now)) { year += 1 }
                guard let exact = calendar.date(from: DateComponents(year: year, month: month + 1, day: day)),
                      calendar.component(.day, from: exact) == day else { break }
                explicitDay = true
                due = exact
                title = String(title[..<m.range.lowerBound]).clean
            } else if let m = title.firstMatch(of: #/(?i) (?:by |on )?(\d{4})-(\d{2})-(\d{2})$/#),
                      let y = Int(m.1), let month = Int(m.2), let day = Int(m.3),
                      let exact = calendar.date(from: DateComponents(year: y, month: month, day: day)),
                      calendar.component(.month, from: exact) == month, calendar.component(.day, from: exact) == day {
                explicitDay = true
                due = exact
                title = String(title[..<m.range.lowerBound]).clean
            } else if let m = title.firstMatch(of: #/(?i) (?:(each|every|next|on|by) )?(sunday|monday|tuesday|wednesday|thursday|friday|saturday)$/#) {
                weekday = days.firstIndex(of: m.2.lowercased())! + 1
                if ["each","every"].contains(m.1?.lowercased() ?? "") { repeatRule = .weekly }
                let offset = (weekday! - calendar.component(.weekday, from: now) + 7) % 7
                due = calendar.date(byAdding: .day, value: offset == 0 && m.1?.lowercased() == "next" ? 7 : offset, to: now)
                title = String(title[..<m.range.lowerBound]).clean
            } else { break }
        }
        guard !title.isEmpty else { return nil }
        let requested = prefix.contains("remind")
        if requested && clock == nil && due == nil && repeatRule == nil {
            due = now.addingTimeInterval(3600)
            relative = true
        }
        if clock == nil && !relative && (repeatRule != nil || (requested && due != nil)) {
            clock = (9, 0)
            if let date = due, calendar.isDate(date, inSameDayAs: now), explicitDay {
                due = now.addingTimeInterval(3600)
                clock = (calendar.component(.hour, from: due!), calendar.component(.minute, from: due!))
            }
        }
        if let (hour, minute) = clock {
            due = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: due ?? now)
            if let date = due, date <= now && !explicitDay {
                due = calendar.date(byAdding: .day, value: weekday == nil && repeatRule != .weekly ? 1 : 7, to: date)
            }
        }
        if repeatRule == .weekdays, let date = due, [1,7].contains(calendar.component(.weekday, from: date)) {
            due = Cadence.weekdays.next(after: date, relativeTo: now)
        }
        return Todo(title: title, due: due, alert: clock != nil || relative ? true : nil, cadence: repeatRule)
    }

    static func commitment(_ line: String, now: Date) -> Todo? {
        let clean = line.clean.trimmingCharacters(in: CharacterSet(charactersIn: "•- *"))
        guard clean.count <= 260, !clean.contains("?"),
              let m = clean.firstMatch(of: #/(?i)^(?:\[ \]|☐|to-?do:|action(?: item)?:|follow[ -]up:|i need to|i have to|i must|i['’]ll|i will|don['’]t forget to|remember to)\s+(.+)$/#) else { return nil }
        let body = String(m.1).clean
        guard body.count > 2, body.firstMatch(of: #/(?i)^(?:not |know |understand |learn about |know$|ask |find out |understand$|think about |be |see if )|\b(?:please help|can you|could you|help me|tell me how|show me how)\b/#) == nil else { return nil }
        return readTask("/task " + body, now: now)
    }

    static func candidates(in library: Library, now: Date) -> [Suggestion] {
        let prefs = library.preferences ?? SecretaryPreferences()
        guard prefs.suggest else { return [] }
        var seen = Set(library.tasks.map { normalize($0.title) })
        let hidden = Set(prefs.dismissed)
        var result: [Suggestion] = []
        func scan(_ text: String, from source: String, id: UUID, note: Bool, date: Date, messageID: UUID? = nil) {
            for line in text.prefix(16000).split(whereSeparator: \.isNewline).prefix(100) {
                guard let task = commitment(String(line), now: date) else { continue }
                let key = normalize(task.title)
                let token = id.uuidString + "|" + SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
                guard !hidden.contains(token), seen.insert(key).inserted else { continue }
                result.append(Suggestion(id: token, source: source, task: task, chatID: note ? nil : id, noteID: note ? id : nil, messageID: messageID))
            }
        }
        for note in library.notes.prefix(100) {
            scan(note.title + "\n" + note.body, from: note.title, id: note.id, note: true, date: note.modified)
        }
        for chat in library.chats.prefix(60) {
            for message in chat.messages.suffix(30) where message.user && message.sources.isEmpty && message.skipSuggestions != true && !message.text.hasPrefix("/") {
                scan(message.text, from: chat.title, id: chat.id, note: false, date: message.sent ?? chat.modified, messageID: message.id)
            }
        }
        return result
    }
}

// Edits produce a review in the native task editor. Only Save changes the reminder.
enum ReminderEdit: Equatable {
    case cancel(String), move(String, String)
    static func parse(_ value: String) -> ReminderEdit? {
        let line = value.clean.trimmingCharacters(in: CharacterSet(charactersIn: ".?!"))
        if let m = line.firstMatch(of: #/(?i)^(?:please )?(?:cancel|remove|stop|turn off) (?:my |the )?(.+?) reminder$/#) {
            return .cancel(String(m.1))
        }
        if let m = line.firstMatch(of: #/(?i)^(?:please )?(?:(?:cancel|remove|stop|turn off) (?:my |the )?reminder (?:for |to |about )?|stop reminding me to )(.+)$/#) {
            return .cancel(String(m.1))
        }
        if let m = line.firstMatch(of: #/(?i)^(?:please )?(?:move|reschedule|change) (?:my |the )?(.+?) reminder to (.+)$/#) {
            return .move(String(m.1), String(m.2))
        }
        if let m = line.firstMatch(of: #/(?i)^(?:please )?(?:move|reschedule|change) (?:my |the )?reminder (?:for |to |about )?(.+?) to (.+)$/#) {
            return .move(String(m.1), String(m.2))
        }
        return nil
    }
    var query: String {
        switch self { case .cancel(let name), .move(let name, _): return Secretary.normalize(name) }
    }
    func proposed(_ tasks: [Todo], now: Date = Date()) throws -> Todo {
        let candidates = tasks.filter { !$0.done && $0.alert == true }
        let exact = candidates.filter { Secretary.normalize($0.title) == query }
        let found = exact.isEmpty ? candidates.filter { item in
            if let due = item.due, Secretary.days[Calendar.current.component(.weekday, from: due) - 1] == query { return true }
            return !query.isEmpty && (" " + Secretary.normalize(item.title) + " ").contains(" " + query + " ")
        } : exact
        guard var item = found.first else { throw Problem("I couldn’t find a matching active reminder. Use /reminders to see your alerts.") }
        guard found.count == 1 else { throw Problem("More than one reminder matched. Use the full task title or select it from Tasks.") }
        switch self {
        case .cancel:
            item.alert = false
            item.cadence = nil
        case .move(_, let time):
            guard let proposed = Secretary.readTask("/remind task " + time, now: now), proposed.title == "task",
                  var due = proposed.due, due > now else { throw Problem("Give a future time, such as tomorrow at 4pm.") }
            if time.firstMatch(of: #/(?i)\d|noon|midnight|morning|evening|tonight/#) == nil, let saved = item.due {
                let cal = Calendar.current
                due = cal.date(bySettingHour: cal.component(.hour, from: saved), minute: cal.component(.minute, from: saved), second: 0, of: due) ?? due
            }
            item.due = due
            item.cadence = proposed.cadence ?? (item.cadence == .weekly ? .weekly : nil)
        }
        return item
    }
}
