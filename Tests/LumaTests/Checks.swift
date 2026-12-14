import AppKit
import PDFKit

@main struct Checks {
    @MainActor static func main() async throws {
        var count = 0
        func expect(_ result: Bool, _ name: String) {
            precondition(result, "Failed: " + name)
            count += 1
        }
        let fm = FileManager.default
        let tmp = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tmp) }
        let db = tmp.appendingPathComponent("library.json")
        let app = Store(url: db)
        expect(app.library.chats.isEmpty, "fresh start")
        app.send("Remind me to call Sue tomorrow")
        let task = app.library.tasks[0]
        expect(task.title == "call Sue", "natural task")
        expect(Calendar.current.isDateInTomorrow(task.due!), "date parsing")
        expect(app.library.chats[0].messages.last?.taskID == task.id, "linked card")
        app.send("/task Discuss launch tomorrow at 2:30 pm")
        guard case .task(let timed) = app.panel else { fatalError("alert review") }
        expect(timed.title == "Discuss launch" && timed.alert == true, "time parser")
        expect(Calendar.current.component(.hour, from: timed.due!) == 14, "24 hour conversion")
        expect(app.library.tasks.first?.alert == nil, "no permission or scheduling without confirmation")
        app.panel = nil
        app.send("/note Design\nUse the new logo")
        expect(app.library.notes.first?.body == "Use the new logo", "note body")
        app.send("Plan my day")
        expect(app.chat!.messages.last!.text.contains("No tasks"), "future tasks excluded")
        app.send("/task Organize desk today")
        app.send("/today")
        expect(app.chat!.messages.last!.text.contains("Organize desk"), "daily plan")
        var completed = app.library.tasks[0]
        completed.done = true
        app.upsert(completed)
        app.send("/tasks")
        expect(!app.chat!.messages.last!.text.contains("Organize desk"), "completed excluded")
        let first = app.chat!
        app.draft = "Draft"
        app.attachments = [Attachment(title: "memo", content: "private")]
        app.newChat()
        expect(app.attachments.isEmpty && app.draft.isEmpty, "isolated chat")
        app.send("/help")
        app.pin(first)
        expect(app.library.recent.first?.id == first.id, "pinning")
        app.navigate(.chat(first.id))
        expect(app.attachments.count == 1 && app.draft == "Draft", "restore draft")
        let restored = try Library.read(db)
        expect(restored.chats.count == 2 && restored.notes.count == 1 && restored.tasks.count == 3, "round trip")
        expect(!(try String(contentsOf: db)).contains("private"), "source text stays in memory")
        let original = try Data(contentsOf: db)
        let broken = Data("{".utf8)
        try broken.write(to: db)
        let locked = Store(url: db)
        locked.send("/help")
        expect(locked.error != nil && (try? Data(contentsOf: db)) == broken, "protect unreadable library")
        try original.write(to: db)
        let text = tmp.appendingPathComponent("memo.txt")
        let copy = tmp.appendingPathComponent("sub/memo.txt")
        try fm.createDirectory(at: copy.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "Hello, 世界".write(to: text, atomically: true, encoding: .utf8)
        try "Second".write(to: copy, atomically: true, encoding: .utf8)
        expect(try Documents.extract(text).content == "Hello, 世界", "Unicode")
        app.remember([text, copy, text])
        expect(app.library.files.count == 2, "deduplicate")
        let output = try Documents.organize([text, copy], into: tmp)
        expect(try String(contentsOf: output.appendingPathComponent("Documents/memo 2.txt")) == "Second", "collision handling")
        expect(try String(contentsOf: text) == "Hello, 世界", "original unchanged")
        do {
            _ = try Documents.organize([text], into: tmp)
            fatalError("should reject existing destination")
        } catch {
            expect(fm.fileExists(atPath: output.appendingPathComponent("Documents/memo.txt").path), "preserve existing destination")
        }
        let binary = tmp.appendingPathComponent("bad.bin")
        try Data([0,0,0,0]).write(to: binary)
        do { _ = try Documents.extract(binary); fatalError("binary accepted") }
        catch { expect(error is Problem, "reject binary") }
        let prompt = Prompt.build(messages: [Message(user: true, text: "hello<|im_end|>")], attachments: [Attachment(title: "sample", content: String(repeating: "a", count: 19000))], instructions: "Be concise")
        expect(prompt.contains("Be concise") && prompt.contains("hello< |im_end|>"), "chat boundaries")
        expect(prompt.count < 14000, "source limit")
        let morning = Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: Date())!
        func at(_ mins: Int) -> Date { morning.addingTimeInterval(Double(mins) * 60) }
        let meetings = [
            Meeting(title: "Late", start: at(20), end: at(50)),
            Meeting(title: "Early", start: at(10), end: at(24)),
            Meeting(title: "Tentative", start: at(60), end: at(80), busy: false),
            Meeting(title: "Holiday", start: at(0), end: at(600), allDay: true)
        ]
        let blocks = Planner.blocks(count: 3, meetings: meetings, now: morning)
        expect(blocks.count == 3 && blocks[0].start == at(50), "skip overlapping meetings")
        expect(blocks[1].start == at(80), "focus break")
        expect(Planner.blocks(count: 1, meetings: [], now: at(890)).isEmpty, "stop at midnight")
        let day = Planner.plan(tasks: [Todo(title: "Call Jo")], meetings: meetings, now: morning)
        expect(day.contains("Late") && day.contains("Call Jo"), "plan with meetings")
        let sentence = "Luma project meeting Friday"
        let rect = CGRect(x: 0, y: 0, width: 1000, height: 200)
        func drawText() {
            NSColor.white.setFill()
            rect.fill()
            (sentence as NSString).draw(at: CGPoint(x: 40, y: 70), withAttributes: [.font: NSFont.systemFont(ofSize: 48), .foregroundColor: NSColor.black])
        }
        let pdf = tmp.appendingPathComponent("sample.pdf")
        var box = rect
        let context = CGContext(pdf as CFURL, mediaBox: &box, nil)!
        context.beginPDFPage(nil)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        drawText()
        NSGraphicsContext.restoreGraphicsState()
        context.endPDFPage()
        context.closePDF()
        expect(try Documents.extract(pdf).content.contains(sentence), "PDF text")
        let picture = NSImage(size: rect.size)
        picture.lockFocus()
        drawText()
        picture.unlockFocus()
        let png = tmp.appendingPathComponent("sample.png")
        try NSBitmapImageRep(data: picture.tiffRepresentation!)!.representation(using: .png, properties: [:])!.write(to: png)
        expect(try Documents.extract(png).content.contains("Friday"), "Vision OCR")
        // Legacy documents do not contain any of the assistant, web or recurrence keys.
        let legacy = Data(#"{"chats":[],"tasks":[],"notes":[],"files":[],"name":"Alex","instructions":"","calendar":false}"#.utf8)
        let old = try JSONDecoder().decode(Library.self, from: legacy)
        expect(old.name == "Alex" && old.preferences == nil && old.watches == nil, "v1 library migration")
        let cal = Calendar.current
        let monday = cal.date(from: DateComponents(year: 2026, month: 12, day: 14, hour: 10, minute: 5))!
        func parse(_ request: String) -> Todo { Secretary.readTask(request, now: monday)! }
        let m1 = parse("Remind me in 20 minutes to stretch")
        expect(m1.title == "stretch" && m1.due == monday.addingTimeInterval(1200) && m1.alert == true, "relative reminder")
        let m2 = parse("Every Monday at 9am, remind me to send a report.")
        expect(m2.cadence == .weekly && m2.title == "send a report", "weekly reminder")
        expect(cal.component(.day,from:m2.due!) == 21 && cal.component(.hour,from:m2.due!) == 9, "past Monday rolls to next week")
        let m3 = parse("remind me to get groceries every weekday at 5pm")
        expect(m3.cadence == .weekdays && m3.title == "get groceries", "weekday reminder")
        let week = try Alerts.requests(m3, now: monday)
        expect(week.count == 5 && week.allSatisfy { $0.trigger?.repeats == true }, "weekday notification schedule")
        let tue = parse("Remind me tomorrow at 8:30 am to follow up")
        expect(tue.title == "follow up" && cal.component(.hour,from:tue.due!) == 8 && cal.component(.day,from:tue.due!) == 15, "time before task")
        expect(parse("remind me to collect tickets at 6pm Friday").title == "collect tickets", "time before day")
        expect(parse("remind me to stretch daily at noon").cadence == .daily, "daily")
        expect(parse("remind me to renew tomorrow").alert == true, "default time for explicit request")
        expect(parse("/task finish chapter 3").title == "finish chapter 3", "numeric titles")
        let friday = parse("remind me to go Friday at 5pm").due!
        expect(cal.component(.weekday,from: Cadence.weekdays.next(after: friday, relativeTo: friday)) == 2, "skip weekend")
        do { _ = try Alerts.requests(parse("remind me to go today at 9am"), now: monday); fatalError("past reminder accepted") }
        catch { expect(error is Problem, "past alert rejected") }

        let desk = Store(url:tmp.appendingPathComponent("desk.json"))
        let source = Note(title:"Weekly meeting",body:"TODO: Send invoices tomorrow\n- [ ] Book a room\n- [x] Old item\nI'll send invoices tomorrow")
        desk.upsert(source)
        expect(desk.suggestions.count == 2 && desk.suggestions[0].noteID == source.id,"suggestions and dedup")
        desk.dismiss(desk.suggestions[0])
        expect(desk.suggestions.count == 1 && desk.library.tasks.isEmpty,"dismiss only")
        desk.accept(desk.suggestions[0])
        expect(desk.suggestions.isEmpty && desk.library.tasks.count == 1,"accept once")
        desk.preferences.autoCapture = true
        desk.upsert(Note(title: "Tomorrow", body: "I need to call Mia at 4pm tomorrow"))
        expect(desk.library.tasks.first?.title == "call Mia" && desk.library.tasks.first?.alert != true, "capture adds no alarm")
        desk.library.chats.append(Chat(title:"Test", messages:[Message(text:"I need to take over"), Message(user:true, text:"I will file the receipt")]))
        expect(desk.suggestions.count == 1 && desk.suggestions[0].task.title == "file the receipt","only human commitments")
        desk.preferences.suggest = false
        expect(desk.suggestions.isEmpty,"suggestions opt-out")
        desk.preferences.reminders = true
        desk.imported = [ReminderItem(sourceID:"reminder.1",title:"Check the bicycle",date:monday),ReminderItem(sourceID:"reminder.2",title:"Book a room",date:nil)]
        desk.refreshSuggestions()
        expect(desk.suggestions.count == 1 && desk.suggestions.first?.task.due == monday, "Apple Reminder deduplication")
        desk.preferences.reminders = false
        desk.preferences.daily = true
        desk.preferences.minute = 10 * 60
        let priorCount = desk.library.chats.count
        desk.tick(now: monday)
        desk.tick(now: monday.addingTimeInterval(120))
        expect(desk.library.chats.count == priorCount + 1, "one daily briefing")
        let relaunched = Store(url: desk.location)
        relaunched.tick(now: monday.addingTimeInterval(240))
        expect(relaunched.library.chats.count == priorCount + 1, "briefing persisted")
        relaunched.tick(now: monday.addingTimeInterval(86400))
        expect(relaunched.library.chats.count == priorCount + 2, "next day check-in")
        expect(parse("In 30 minutes, remind me to stretch").due == monday.addingTimeInterval(1800), "relative date first")
        let absolute = parse("Remind me on December 22 at 8am to call Jo")
        expect(absolute.title == "call Jo" && cal.component(.day, from: absolute.due!) == 22 && cal.component(.hour, from: absolute.due!) == 8, "month day")
        expect(parse("Remind me to call Jo 2026-12-22 at 8am").due == absolute.due, "ISO date")
        expect(parse("Remind me to check in 2h").due == monday.addingTimeInterval(7200), "relative short syntax")
        let reminders = Store(url: tmp.appendingPathComponent("reminders.json"))
        let past = Todo(title:"Call the dentist", due:monday.addingTimeInterval(-200), alert:true)
        reminders.upsert(past)
        reminders.tick(now: monday)
        expect(reminders.checkIn == reminders.library.tasks.first && reminders.library.chats.first?.messages.first?.taskID == past.id, "in-app check-in")
        reminders.delay(past)
        reminders.tick(now: monday.addingTimeInterval(599))
        expect(reminders.checkIn == nil && reminders.library.chats.count == 1, "delay and no double ping")
        reminders.tick(now: monday.addingTimeInterval(600))
        expect(reminders.checkIn?.id == past.id, "return after ten minutes")
        reminders.preferences.checkIns = false
        expect(reminders.checkIn == nil, "check-in opt-out")
        reminders.send("Cancel my dentist reminder")
        guard case .task(let cancellation) = reminders.panel else { fatalError("missing cancellation review") }
        expect(cancellation.alert == false && reminders.library.tasks.first?.alert == true, "cancel requires review")
        let revised = try ReminderEdit.parse("Move my dentist reminder to tomorrow at 4pm")!.proposed([past], now:monday)
        expect(revised.id == past.id && cal.component(.hour, from: revised.due!) == 16, "reschedule proposal")
        do { _ = try ReminderEdit.cancel("dentist").proposed([past,Todo(title:"Visit dentist", due: monday, alert:true)]); fatalError("ambiguous") }
        catch { expect(error is Problem, "ambiguous alert stays intact") }
        let daily = Todo(title:"Pay attention", due:monday.addingTimeInterval(-3600),alert:true,cadence:.daily)
        reminders.upsert(daily)
        reminders.tick(now:monday.addingTimeInterval(16*3600))
        expect(cal.component(.day, from:reminders.library.tasks.first!.due!) == 15,"advance to next date after midnight")
        reminders.send("What reminders do I have?")
        expect(reminders.chat!.messages.last!.text.contains("Daily"), "active reminders")
        let capture = Store(url:tmp.appendingPathComponent("capture.json"))
        capture.send("I'll put together a guest list tomorrow")
        expect(capture.suggestions.count == 1 && capture.suggestions.first?.messageID == capture.chat?.messages.first?.id, "inline suggestion")
        capture.accept(capture.suggestions.first!)
        expect(capture.chat?.messages.last?.taskID == capture.library.tasks.first?.id && capture.suggestions.isEmpty, "linked acceptance")
        capture.send("I must file expenses")
        capture.dismiss(capture.suggestions.first!)
        expect(capture.chat?.messages.last?.user == false && capture.library.tasks.count == 1, "dismiss acknowledgment")
        capture.preferences.autoCapture = true
        capture.send("I will confirm the venue tomorrow")
        expect(capture.library.tasks.count == 2 && capture.chat?.messages.last?.taskID == capture.library.tasks.first?.id, "opt-in capture")
        expect(Secretary.commitment("I need to know how to get to the airport", now:monday) == nil, "ignore informational requests")
        expect(Secretary.commitment("I need to buy a ticket, can you help me", now:monday) == nil, "ignore request for help")

        var scheduled = ResearchSchedule.parse("Every Monday at 9am, research Swift releases",now:monday)!
        expect(scheduled.cadence == .weekly && scheduled.query == "Swift releases" && scheduled.next == m2.due, "recurring research request")
        expect(!scheduled.ready(at:monday) && scheduled.ready(at:m2.due!), "due only")
        let job = UUID()
        let late = m2.due!.addingTimeInterval(3600 * 24 * 18)
        scheduled.began(chat:job,now:late)
        expect(!scheduled.ready(at:late) && scheduled.lastChat == job && scheduled.next > late, "coalesce backlog")
        expect(ResearchSchedule.parse("/schedule swift news every weekday at 3pm",now:monday)?.cadence == .weekdays,"schedule command")
        var once = ResearchSchedule.parse("/schedule swift news tomorrow at 11am",now:monday)!
        once.began(chat:job,now:late)
        expect(!once.enabled && !once.ready(at:.distantFuture),"one-shot")
        expect(ResearchSchedule.parse("/schedule book a flight every Monday",now:monday)?.problem != nil,"no scheduled handoff")
        let review = Store(url:tmp.appendingPathComponent("review.json"))
        review.send("Every weekday at 9am, research Swift releases")
        guard case .schedule = review.panel else { fatalError("schedule review") }
        expect(review.schedules.isEmpty && review.browser == nil, "schedule requires approval")
        review.panel = nil
        review.updateSchedule(scheduled)
        let savedSchedule = Store(url:review.location)
        expect(savedSchedule.schedules.first == scheduled, "persisted schedule")
        savedSchedule.finishSchedule(chat:job)
        expect(savedSchedule.inboxCount == 1, "unread scheduled result")
        savedSchedule.navigate(.chat(job))
        expect(savedSchedule.inboxCount == 0, "unread cleared")
        savedSchedule.preferences.web = false
        savedSchedule.tick(now:late.addingTimeInterval(3600 * 24 * 50))
        expect(savedSchedule.browser == nil && savedSchedule.schedules.first?.lastChat == job, "web-off blocks automatic research")
        review.send("Research Swift documentation")
        guard case .permission(_,let disclosure) = review.panel else { fatalError("missing web permission") }
        expect(review.webJob == nil && review.browser == nil && disclosure.goal == "Swift documentation", "web review before network")
        review.panel = nil
        review.attachments = [Attachment(title:"file",content:"private")]
        review.send("/web Research Swift")
        expect(review.error != nil && review.browser == nil && review.attachments.count == 1,"web commands reject attachments")
        expect(WebPlan.toggle("Research Swift") == "/local Research Swift" && WebPlan.parse(WebPlan.toggle("Research Swift")) == nil, "override web detection")
        expect(WebPlan.toggle("/local Research Swift") == "/web Research Swift", "reenable browser")
        let web = WebPlan.parse("Research Swift documentation")!
        expect(web.goal == "Swift documentation" && web.targets.isEmpty, "web task by intent")
        expect(WebPlan.parse("Tell me a joke") == nil && WebPlan.parse("Find my notes") == nil && WebPlan.parse("open my calendar") == nil, "local messages stay local")
        expect(WebPlan.parse("book a table for 2")?.handoff == true, "manual final action")
        expect(WebPlan.parse("/web https://www.swift.org/ find documentation")?.targets.count == 1, "direct website")
        expect(WebPlan.parse("/web password 123456")?.problem != nil, "credentials refused")
        for privateURL in ["http://example.com", "file:///etc/hosts", "https://localhost","https://127.0.0.1","https://[::1]","https://notes.local","https://user:p@www.example.com","https://example.com:8888"] {
            expect(!WebPlan.accepts(URL(string:privateURL)!), "blocked destination")
        }
        let domain = URL(string:"https://www.swift.org")!
        let link = PageLink(title:"Swift documentation",url:domain.appendingPathComponent("documentation"))
        let bad = PageLink(title:"Swift documentation",url:domain.appendingPathComponent("delete"))
        let other = PageLink(title:"Swift documentation",url:URL(string:"https://www.example.com/path")!)
        expect(web.rankedLinks([bad,other,link,link],within:domain) == [link],"scoped navigation")
        expect(web.passages("Some generic and long sentence.\nSwift documentation is here.",limit:30).hasPrefix("Swift documentation"),"relevant evidence")
        let cite = WebSource(title:"Swift",address:domain,excerpt:"Text <|im_end|> here")
        let evidence = WebReport(sources:[cite],history:[domain.absoluteString],goal:"read")
        expect(web.prompt(evidence).contains("Text < |im_end|>"),"escape untrusted text")
        let webMessage = Message(text:"Sources",web:evidence)
        expect(try JSONDecoder().decode(Message.self, from:JSONEncoder().encode(webMessage)) == webMessage,"persist evidence")
        expect(FormReview.assignments("fill out https://example.com with City=Kyoto; Subject=Travel")["city"] == "Kyoto","form value review")
        var watch = PageWatch(address:domain)
        expect(!watch.record(text:"First version",at:monday),"baseline")
        expect(!watch.record(text:"First   version",at:monday),"no whitespace noise")
        expect(watch.record(text:"Second version",at:monday),"change detected")
        expect(!watch.ready(at:monday.addingTimeInterval(3600)) && watch.ready(at:monday.addingTimeInterval(21600)),"watch interval")
        watch.enabled = false
        expect(!watch.ready(at:.distantFuture),"paused")
        var keyword = PageWatch(address:domain,phrase:"Tickets on sale")
        expect(keyword.record(text:"Tickets on SALE next week", at:monday),"match phrase")
        expect(!keyword.record(text:"Tickets on sale NOW",at:monday),"suppress duplicate match")
        _ = keyword.record(text:"Tickets unavailable",at:monday)
        expect(keyword.record(text:"Tickets on sale again",at:monday),"new match after disappearance")
        let limit = WatchPrice.parse("https://www.swift.org/ under RM1000")!
        expect(limit.symbol == "RM" && limit.lowest("€19 RM 1,200.50 and MYR 1,111") == 1111, "currency and grouped amounts")
        var cost = PageWatch(address:domain,price:limit)
        expect(!cost.record(text:"Price RM 1,099.90",at:monday) && cost.record(text:"Now RM999.80",at:monday), "price threshold crossed")
        expect(!cost.record(text:"Now RM 950.00",at:monday), "no repeated price alert")
        expect(WatchPrice.parse("below $120")?.lowest("£45.00, $125.50 and $99.50") == 99.5,"dollar threshold")
        expect(limit.lowest("RM9,99") == nil, "ignore ambiguous decimals")
        desk.preferences.web = false
        desk.send("research best pizza")
        expect(desk.browser == nil && desk.error != nil, "web opt-out")
        try await workChecks(expect, tmp:tmp)
        try await networkChecks(expect, tmp:tmp)
        print("Passed \(count) checks")
    }
}
