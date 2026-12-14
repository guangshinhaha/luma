import Foundation

enum PublishedCalendar {
    static let sample = "https://calendar.google.com/calendar/ical/en.usa%23holiday%40group.v.calendar.google.com/public/basic.ics"
    static func validated(_ text: String) -> URL? {
        guard let url = URL(string:text.clean), WebPlan.accepts(url), url.port == nil, url.query == nil,
              url.fragment == nil, let host = url.host?.lowercased() else { return nil }
        let path = url.path.lowercased()
        guard !path.contains("..") && !path.contains("\\") else { return nil }
        if host == "calendar.google.com", path.hasPrefix("/calendar/ical/"), path.hasSuffix("/public/basic.ics") { return url }
        if ["outlook.office365.com","outlook.office.com","outlook.live.com"].contains(host),
           path.hasPrefix("/owa/calendar/"), path.hasSuffix("/calendar.ics") { return url }
        return nil
    }
    static func load(_ address: String, now: Date = Date(), http: HTTPClient = .live) async throws -> WorkLoad {
        guard let url = validated(address) else { throw Problem("Expected a published Google Calendar or Outlook ICS link.") }
        var request = URLRequest(url:url,timeoutInterval:25)
        request.setValue("text/calendar",forHTTPHeaderField:"Accept")
        let (data,code) = try await http.perform(request)
        guard code == 200 && data.count <= 4_000_000, let body = String(data:data,encoding:.utf8), body.contains("BEGIN:VCALENDAR") else {
            throw Problem("Couldn’t read this published calendar. Check that the ICS address is still available.")
        }
        return parse(body,now:now)
    }

    // Read dated VEVENTs only. Never fetch linked attachments, alarms or remote resources.
    static func parse(_ body: String, now: Date) -> WorkLoad {
        let local = Calendar.current
        let start = local.startOfDay(for:now)
        let horizon = local.date(byAdding:.day,value:90,to:start) ?? start.addingTimeInterval(7776000)
        var found: [WorkItem] = []
        var event: [String:(String,String)]?
        var unavailable = false
        var name = "Published calendar"
        var seen = Set<String>()
        let normalized = body.replacingOccurrences(of:"\r\n",with:"\n").replacingOccurrences(of:"\n ",with:"").replacingOccurrences(of:"\n\t",with:"")
        for raw in normalized.split(separator:"\n") {
            if raw == "BEGIN:VEVENT" { event = [:]; continue }
            if raw == "END:VEVENT" {
                defer { event = nil }
                guard let row = event, row["STATUS"]?.1.uppercased() != "CANCELLED", let d = row["DTSTART"] else { continue }
                if row["RRULE"] != nil { unavailable = true; continue }
                guard let date = date(d), date < horizon else { continue }
                let allDay = d.1.count == 8
                let end = row["DTEND"].flatMap(dateValue) ?? (allDay ? local.date(byAdding:.day,value:1,to:date) : nil) ?? date.addingTimeInterval(1800)
                guard end > start && end > date else { continue }
                let id = (row["UID"]?.1 ?? row["SUMMARY"]?.1 ?? "event") + "|" + d.1
                guard seen.insert(id).inserted else { continue }
                let title = (row["SUMMARY"]?.1 ?? "Busy").replacingOccurrences(of:"\\,",with:",").replacingOccurrences(of:"\\;",with:";").replacingOccurrences(of:"\\n",with:" ")
                found.append(WorkItem(provider:.published,kind:.meeting,externalID:id,title:String(title.prefix(220)),byline:name,date:date,end:end,
                                      allDay:allDay,busy:row["TRANSP"]?.1 != "TRANSPARENT"))
                continue
            }
            guard let separator = raw.firstIndex(of:":") else { continue }
            let property = String(raw[..<separator])
            let key = String(property.prefix(while: { $0 != ";" })).uppercased()
            let value = String(raw[raw.index(after:separator)...])
            if key == "X-WR-CALNAME" && event == nil { name = String(value.prefix(100)) }
            if ["DTSTART","DTEND","UID","SUMMARY","STATUS","TRANSP","RRULE"].contains(key) { event?[key] = (property,value) }
        }
        let results = found.sorted { ($0.date ?? .distantPast) < ($1.date ?? .distantPast) }
        return WorkLoad(items:Array(results.prefix(80)),failures:unavailable ? ["Recurring series are omitted. Connect the account for expanded events."] : [])
    }
    private static func dateValue(_ pair: (String,String)) -> Date? { date(pair) }
    private static func date(_ pair: (String,String)) -> Date? {
        let stamp = pair.1
        guard stamp.wholeMatch(of: #/\d{8}(?:T\d{6}Z?)?/#) != nil else { return nil }
        var cal = Calendar(identifier:.gregorian)
        if stamp.hasSuffix("Z") { cal.timeZone = TimeZone(secondsFromGMT:0)! }
        else if let param = pair.0.components(separatedBy:";").first(where: { $0.hasPrefix("TZID=") }) {
            let name = String(param.dropFirst(5)).trimmingCharacters(in:CharacterSet(charactersIn:"\""))
            let mapped = ["Pacific Standard Time":"America/Los_Angeles","Eastern Standard Time":"America/New_York",
                          "Central Standard Time":"America/Chicago","GMT Standard Time":"Europe/London","Singapore Standard Time":"Asia/Singapore"]
            guard let tz = TimeZone(identifier:mapped[name] ?? name) else { return nil }
            cal.timeZone = tz
        }
        func part(_ offset: Int,_ length: Int) -> Int { Int(stamp.dropFirst(offset).prefix(length)) ?? 0 }
        return cal.date(from:DateComponents(year:part(0,4),month:part(4,2),day:part(6,2),hour:part(9,2),minute:part(11,2),second:part(13,2)))
    }
}
