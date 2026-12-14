import Foundation

private typealias Record = [String:Any]
private extension Dictionary where Key == String, Value == Any {
    func string(_ key: String, _ fallback: String = "") -> String {
        let value = (self[key] as? String ?? "").clean
        return value.isEmpty ? fallback : String(value.prefix(1024))
    }
    func child(_ key: String) -> Record { self[key] as? Record ?? [:] }
    func rows(_ key: String) -> [Record] { self[key] as? [Record] ?? [] }
    func flag(_ key: String) -> Bool { self[key] as? Bool == true }
}

struct WorkAPI {
    let source: WorkConnection
    var token: String?
    var http: HTTPClient = .live
    var now = Date()
    private var provider: WorkProvider { source.provider }

    private func get(_ path: String, _ query: [String:String] = [:]) async throws -> Any {
        try Task.checkCancellation()
        let url = try HTTPClient.url(path, parameters: query)
        var request = URLRequest(url:url, timeoutInterval:25)
        request.setValue("LumaMac/1.1", forHTTPHeaderField:"User-Agent")
        request.setValue("application/json", forHTTPHeaderField:"Accept")
        if provider.oauth {
            let allowed = provider == .google ? ["gmail.googleapis.com", "www.googleapis.com", "tasks.googleapis.com"] : ["graph.microsoft.com"]
            guard let token, !token.isEmpty, allowed.contains(url.host ?? "") else { throw Problem("Reconnect your account.") }
            request.setValue("Bearer " + token, forHTTPHeaderField:"Authorization")
            if provider == .microsoft { request.setValue("outlook.timezone=\"UTC\"", forHTTPHeaderField:"Prefer") }
        }
        return try await http.json(request)
    }
    private func object(_ path: String, _ query: [String:String] = [:]) async throws -> Record {
        guard let result = try await get(path,query) as? Record else { throw Problem("Unexpected service response.") }
        return result
    }
    private func key(_ item: Record) throws -> String {
        let id = item.string("id")
        guard !id.isEmpty, id.count <= 600, id.wholeMatch(of: #/[A-Za-z0-9_+=-]+/#) != nil else { throw Problem("Unrecognized item identifier.") }
        return id
    }
    private func dates() -> (String,String) {
        let f = ISO8601DateFormatter()
        let start = Calendar.current.startOfDay(for:now)
        let end = Calendar.current.date(byAdding:.day,value:7,to:start) ?? start.addingTimeInterval(604800)
        return (f.string(from:start), f.string(from:end))
    }
    static func time(_ string: String, day: Bool = false) -> Date? {
        if string.isEmpty { return nil }
        if day || string.count == 10 {
            let parts = string.prefix(10).split(separator:"-").compactMap { Int($0) }
            guard parts.count == 3 else { return nil }
            return Calendar.current.date(from:DateComponents(year:parts[0],month:parts[1],day:parts[2]))
        }
        var text = string
        if !text.hasSuffix("Z") && !text.dropFirst(10).contains(where: { $0 == "+" || $0 == "-" }) { text += "Z" }
        let f = ISO8601DateFormatter()
        if text.contains(".") { f.formatOptions.insert(.withFractionalSeconds) }
        return f.date(from:text)
    }
    static func safeLink(_ value: String, provider: WorkProvider) -> URL? {
        guard let url = URL(string:value), WebPlan.accepts(url), let host = url.host?.lowercased() else { return nil }
        switch provider {
        case .github: return host == "github.com" ? url : nil
        case .google: return ["mail.google.com","calendar.google.com","tasks.google.com","drive.google.com","docs.google.com"].contains(host) ? url : nil
        case .microsoft:
            return ["outlook.office.com","outlook.office365.com","outlook.live.com","onedrive.live.com","to-do.office.com","to-do.live.com"].contains(host) || host.hasSuffix(".sharepoint.com") ? url : nil
        default: return nil
        }
    }
    private func link(_ url: String) -> URL? { Self.safeLink(url,provider:provider) }

    func load() async throws -> WorkLoad {
        guard source.valid else { throw Problem("Review the connection settings.") }
        if provider == .sample { return WorkLoad(items:WorkItem.examples(now:now)) }
        if provider == .mail { return WorkLoad(items:try await MacMail.fetch()) }
        var result = WorkLoad()
        for kind in provider.kinds where source.kinds.contains(kind) {
            try Task.checkCancellation()
            do {
                switch provider {
                case .google: result.items += try await google(kind)
                case .microsoft: result.items += try await microsoft(kind)
                case .github: result.items += try await issues()
                default: break
                }
            } catch {
                try Task.checkCancellation()
                result.failures.append(kind.rawValue + " · " + error.localizedDescription)
            }
        }
        var seen = Set<String>()
        result.items = result.items.filter { !$0.externalID.isEmpty && seen.insert($0.id).inserted }
        return result
    }

    private func issues() async throws -> [WorkItem] {
        guard let repo = source.repository, let rows = try await get("https://api.github.com/repos/" + repo + "/issues",
            ["state":"open","sort":"updated","direction":"desc","per_page":"30"]) as? [Record] else { throw Problem("Check the public repository name.") }
        return rows.filter { $0["pull_request"] == nil }.prefix(12).compactMap { row in
            guard let number = row["number"] as? Int, let url = link(row.string("html_url")) else { return nil }
            let id = repo + "#" + String(number)
            return WorkItem(provider:provider,kind:.issue,externalID:id,title:row.string("title","Issue"),byline:id,
                            preview:String(row.string("body").prefix(350)),date:Self.time(row.string("updated_at")),link:url)
        }
    }
    private func google(_ kind: WorkKind) async throws -> [WorkItem] {
        let api = "https://www.googleapis.com/"
        switch kind {
        case .mail:
            let inbox = "https://gmail.googleapis.com/gmail/v1/users/me/messages"
            let list = try await object(inbox,["labelIds":"INBOX","maxResults":"10","fields":"messages(id)"])
            var items: [WorkItem] = []
            for message in list.rows("messages") {
                let id = try key(message)
                let row = try await object(inbox + "/" + id,["format":"full","fields":"id,threadId,snippet,internalDate,labelIds,payload(headers)"])
                let headers = row.child("payload").rows("headers")
                func header(_ name: String) -> String { headers.first { $0.string("name").lowercased() == name }?.string("value") ?? "" }
                let date = Double(row.string("internalDate")).map { Date(timeIntervalSince1970:$0 / 1000) }
                let thread = row.string("threadId",id)
                items.append(WorkItem(provider:provider,kind:kind,externalID:id,title:header("subject").isEmpty ? "(No subject)" : header("subject"),
                                      byline:header("from"),preview:String(row.string("snippet").prefix(500)),date:date,
                                      link:link("https://mail.google.com/mail/u/0/#inbox/" + thread),unread:(row["labelIds"] as? [String])?.contains("UNREAD") == true))
            }
            return items
        case .meeting:
            let (start,end) = dates()
            let page = try await object(api + "calendar/v3/calendars/primary/events",
                ["timeMin":start,"timeMax":end,"singleEvents":"true","orderBy":"startTime","maxResults":"50","fields":"items(id,status,summary,start,end,transparency,htmlLink)"])
            return page.rows("items").filter { $0.string("status") != "cancelled" }.map { row in
                let first = row.child("start"), last = row.child("end")
                return WorkItem(provider:provider,kind:kind,externalID:row.string("id"),title:row.string("summary","Busy"),byline:"Google Calendar",
                                date:Self.time(first.string("dateTime",first.string("date"))),end:Self.time(last.string("dateTime",last.string("date"))),
                                link:link(row.string("htmlLink")),allDay:first["date"] != nil,busy:row.string("transparency") != "transparent")
            }
        case .task:
            let page = try await object("https://tasks.googleapis.com/tasks/v1/lists/@default/tasks",
                ["maxResults":"30","showCompleted":"false","fields":"items(id,title,due,status,webViewLink)"])
            return page.rows("items").filter { $0.string("status") != "completed" }.map { row in
                WorkItem(provider:provider,kind:kind,externalID:row.string("id"),title:row.string("title","Untitled task"),byline:"Google Tasks",
                         date:Self.time(row.string("due"),day:true),link:link(row.string("webViewLink")),allDay:true)
            }
        case .file:
            let page = try await object(api + "drive/v3/files",["pageSize":"15","q":"trashed = false","orderBy":"modifiedTime desc","fields":"files(id,name,modifiedTime,webViewLink)"])
            return page.rows("files").map { row in
                WorkItem(provider:provider,kind:kind,externalID:row.string("id"),title:row.string("name","Untitled file"),
                         byline:"Google Drive",date:Self.time(row.string("modifiedTime")),link:link(row.string("webViewLink")))
            }
        default: return []
        }
    }
    private func microsoft(_ kind: WorkKind) async throws -> [WorkItem] {
        let graph = "https://graph.microsoft.com/v1.0/me/"
        switch kind {
        case .mail:
            let page = try await object(graph + "mailFolders/inbox/messages",
                ["$top":"12","$orderby":"receivedDateTime desc","$select":"id,subject,from,bodyPreview,receivedDateTime,isRead,webLink"])
            return page.rows("value").map { row in
                let from = row.child("from").child("emailAddress")
                return WorkItem(provider:provider,kind:kind,externalID:row.string("id"),title:row.string("subject","(No subject)"),
                                byline:from.string("name",from.string("address","Outlook")),preview:String(row.string("bodyPreview").prefix(500)),
                                date:Self.time(row.string("receivedDateTime")),link:link(row.string("webLink")),unread:!row.flag("isRead"))
            }
        case .meeting:
            let (start,end) = dates()
            let page = try await object(graph + "calendar/calendarView",["startDateTime":start,"endDateTime":end,"$top":"50","$orderby":"start/dateTime",
                "$select":"id,subject,start,end,showAs,isAllDay,isCancelled,webLink"])
            return page.rows("value").filter { !$0.flag("isCancelled") }.map { row in
                WorkItem(provider:provider,kind:kind,externalID:row.string("id"),title:row.string("subject","Busy"),byline:"Outlook Calendar",
                         date:Self.time(row.child("start").string("dateTime")),end:Self.time(row.child("end").string("dateTime")),
                         link:link(row.string("webLink")),allDay:row.flag("isAllDay"),busy:row.string("showAs") != "free")
            }
        case .task:
            let page = try await object(graph + "todo/lists",["$top":"10","$select":"id,displayName,wellknownListName"])
            var items: [WorkItem] = []
            let lists = page.rows("value")
            for list in lists.sorted(by: { $0.string("wellknownListName") == "defaultList" && $1.string("wellknownListName") != "defaultList" }).prefix(3) {
                let id = try key(list)
                let tasks = try await object(graph + "todo/lists/" + id + "/tasks", ["$top":"30","$select":"id,title,dueDateTime,status"])
                for task in tasks.rows("value") where task.string("status") != "completed" {
                    items.append(WorkItem(provider:provider,kind:kind,externalID:task.string("id"), title:task.string("title","Untitled task"),
                                          byline:"To Do · " + list.string("displayName","Tasks"),
                                          date:Self.time(task.child("dueDateTime").string("dateTime"),day:true), allDay:true))
                }
            }
            return items
        case .file:
            let page = try await object(graph + "drive/root/children",["$top":"20","$select":"id,name,webUrl,lastModifiedDateTime,folder"])
            return page.rows("value").filter { $0["folder"] == nil }.map { row in
                WorkItem(provider:provider,kind:kind,externalID:row.string("id"),title:row.string("name","Untitled file"),
                         byline:"OneDrive",date:Self.time(row.string("lastModifiedDateTime")),link:link(row.string("webUrl")))
            }
        default: return []
        }
    }
}

// Static, read-only Apple Event operations. No message content or user input is
// interpolated into the script. Reading the unified inbox can launch Mail.
enum MacMail {
    static let script = #"""
    const inbox = Application('Mail').inbox.messages;
    const result = [];
    const count = Math.min(12, inbox.length);
    for (let i = 0; i < count; i++) {
      const m = inbox[i];
      result.push({id:String(m.id()),subject:String(m.subject()||''),sender:String(m.sender()||''),
                   date:m.dateReceived().toISOString(),unread:!m.readStatus()});
    }
    JSON.stringify(result)
    """#
    static func fetch() async throws -> [WorkItem] {
        try await Task.detached(priority:.utility) {
            let run = Process()
            run.executableURL = URL(fileURLWithPath:"/usr/bin/osascript")
            run.arguments = ["-l","JavaScript","-e",script]
            let output = Pipe()
            run.standardOutput = output
            run.standardError = FileHandle.nullDevice
            try run.run()
            let data = output.fileHandleForReading.readDataToEndOfFile()
            run.waitUntilExit()
            guard run.terminationStatus == 0, let rows = try? JSONSerialization.jsonObject(with:data) as? [Record] else {
                throw Problem("Check Mail setup and allow Luma to read Mail in System Settings → Privacy & Security → Automation.")
            }
            return rows.map { row in
                WorkItem(provider:.mail, kind:.mail, externalID:row.string("id"), title:row.string("subject","(No subject)"),
                         byline:row.string("sender","Mail"),date:WorkAPI.time(row.string("date")),unread:row.flag("unread"))
            }
        }.value
    }
}
