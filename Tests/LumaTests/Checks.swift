import AppKit
import PDFKit

@main struct Checks {
    @MainActor static func main() throws {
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
        print("Passed \(count) checks")
    }
}
