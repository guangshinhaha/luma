#if DEBUG
import SwiftUI
import WebKit

@MainActor func snapshots(_ store: Store) {
    Task {
        try? await Task.sleep(for: .milliseconds(650))
        guard let window = NSApp.windows.first(where: { $0.contentView != nil && $0.frame.width >= 800 }) else { exit(2) }
        @MainActor func capture(_ key: String) async {
            try? await Task.sleep(for: .milliseconds(420))
            guard let image = CGWindowListCreateImage(.null, .optionIncludingWindow, CGWindowID(window.windowNumber), [.boundsIgnoreFraming, .nominalResolution]) else { exit(3) }
            try! NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: ".local/\(key).png"))
        }
        @MainActor func captureSheet(_ key: String) async {
            try? await Task.sleep(for: .milliseconds(600))
            guard let sheet = window.attachedSheet,
                  let image = CGWindowListCreateImage(.null, .optionIncludingWindow, CGWindowID(sheet.windowNumber), [.boundsIgnoreFraming, .nominalResolution]) else { exit(25) }
            try! NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: ".local/\(key).png"))
            store.panel = nil
            try? await Task.sleep(for: .milliseconds(350))
        }
        store.library.name = "Alex"
        window.setContentSize(NSSize(width: 1130, height: 766))
        await capture("home")
        if CommandLine.arguments.contains("--web-check") {
            store.upsert(Note(title: "Launch meeting", body: "TODO: Proofread the venue guide tomorrow\n- [ ] Confirm the catering quote"))
            store.upsert(Todo(title: "Send the launch brief", due: Date()))
            store.upsert(Todo(title: "Book a team lunch", due: Date().addingTimeInterval(172800)))
            store.navigate(.briefing)
            await capture("briefing")
            store.panel = .secretary
            await captureSheet("preferences")
            store.newChat()
            store.send("Every Monday at 9am, research Swift language releases")
            await captureSheet("schedule")
            store.send("Research Swift programming language official documentation")
            guard case .permission = store.panel, store.browser == nil else { exit(23) }
            await captureSheet("web-permission")
            store.newChat()
            // In-memory page with no network resources, accounts or submissions.
            let fixture = WebPlan(goal: "Fill out https://example.org/contact with City=Kyoto; Subject=Travel", targets: [URL(string:"https://example.org/contact")!])
            let review = BrowserAgent(store: store, chatID: UUID(), plan: fixture)
            review.phase = .manual
            review.view.loadHTMLString("""
            <html><body>
            <form onsubmit="document.title='submitted';return false">
            <label>City<input id="city" type="text"></label><label>Subject<input type="text"></label>
            <label>Message<input type="hidden"></label><label>Notes<input name="credit_card"></label>
            <button>Send</button></form><form id="other"><input type="password"><label>City<input type="text"></label></form>
            </body></html>
            """, baseURL: fixture.targets.first!)
            try? await Task.sleep(for: .milliseconds(1400))
            do {
                let fields = try await FormReview.inspect(review)
                print("Reviewable form fields", fields)
                guard fields.count == 2 && fields.first?.value == "Kyoto" else { exit(16) }
                let count = try await FormReview.run(view: review.view, expected: review.address, fields: fields)
                let city = try await review.view.evaluateJavaScript("document.getElementById('city').value") as? String
                guard count == "2", city == "Kyoto", review.view.title != "submitted" else { exit(17) }
                print("In-memory reviewed fields passed")
            } catch { print("Fixture failed",review.address,error); exit(18) }
            let sampleWatch = PageWatch(address: URL(string:"https://www.swift.org/")!, phrase:"Swift")
            store.watches = [sampleWatch]
            store.checkWatches(now: Date())
            for _ in 0..<100 {
                if store.activeWatch == nil { break }
                try? await Task.sleep(for: .milliseconds(300))
            }
            guard store.watches.first?.found == true else { print("Watch failed",store.watches); exit(19) }
            print("Read-only page check passed")
            store.watches = []
            store.newChat()
            let delegation = store.library.tasks.first!
            store.delegate(delegation, request: "Swift programming language official documentation", online: true)
            guard let job = store.webJob, store.library.tasks.first?.workID == job else { exit(20) }
            store.newChat()
            store.send("/task Check flight options tomorrow")
            guard store.library.tasks.count == 3 && store.webJob == job else { exit(21) }
            store.navigate(.chat(job))
            for step in 0..<500 {
                if store.generating == nil { break }
                if step == 6 { await capture("browser") }
                if step == 24 { await capture("browser2") }
                try? await Task.sleep(for: .milliseconds(250))
            }
            await capture("web-answer")
            guard let answer = store.chat?.messages.last, let report = answer.web else { exit(11) }
            print("Browser visited:", report.history)
            print("Browser answer:", answer.text)
            guard !report.sources.isEmpty, answer.text.lowercased().contains("swift") else { exit(12) }
            store.send("/web https://www.swift.org/ summarize", approvedWeb: true)
            store.browser?.takeOver()
            guard store.generating == nil, store.browser?.phase == .manual else { exit(13) }
            store.send("/web https://www.swift.org/ summarize", approvedWeb: true)
            store.stop()
            guard store.generating == nil && store.browser?.phase == .stopped else { exit(14) }
            print("Browser takeover and cancellation passed")
            store.closeBrowser()
            store.navigate(.briefing)
            let oneShot = ResearchSchedule(query: "Summarize https://www.swift.org/documentation/", next: Date().addingTimeInterval(-1))
            store.updateSchedule(oneShot)
            store.tick()
            guard let research = store.webJob, store.schedules.first?.lastChat == research else { exit(24) }
            for _ in 0..<240 {
                if store.webJob == nil { break }
                try? await Task.sleep(for: .milliseconds(250))
            }
            // The landing page can perform a client-side redirect to the docs subdomain.
            let scheduledAnswer = store.library.chats.first(where: { $0.id == research })?.messages.last
            let host = scheduledAnswer?.web?.sources.first?.address.host ?? ""
            guard store.schedules.first?.unread == true, store.schedules.first?.enabled == false,
                  ["www.swift.org","docs.swift.org"].contains(host),
                  scheduledAnswer?.web?.sources.first?.excerpt.localizedCaseInsensitiveContains("Swift") == true else {
                print("Scheduled browser check failed",scheduledAnswer?.web?.history ?? [],scheduledAnswer?.text ?? "")
                exit(26)
            }
            print("Isolated scheduled research passed")
            store.navigate(.chat(research))
            store.showBrowser = true
            store.notice = nil
            await capture("research")
            let folder = store.location.deletingLastPathComponent()
            if UUID(uuidString: folder.lastPathComponent) != nil { try? FileManager.default.removeItem(at: folder) }
            exit(0)
        }
        if CommandLine.arguments.contains("--work-check") {
            store.navigate(.work)
            await capture("connections")
            store.panel = .connect(.google)
            await captureSheet("google")
            store.panel = .connect(.microsoft)
            await captureSheet("microsoft")
            try! store.addConnection(WorkConnection(provider:.sample,kinds:Set(WorkProvider.sample.kinds)))
            await capture("work")
            guard let sample = store.workItems.first(where: { $0.kind == .mail }) else { exit(45) }
            store.panel = .workItem(sample.id)
            await captureSheet("work-item")
            store.send("/work")
            await capture("work-brief")
            store.navigate(.work)
            guard !sample.replyContext.contains("update the partner brief") else { exit(47) }
            store.draftWork(sample,reply:true,instruction:"Ask Maya to share both proposed dates before I decide.")
            for _ in 0..<240 {
                if store.generating == nil { break }
                try? await Task.sleep(for:.milliseconds(500))
            }
            guard let answer = store.chat?.messages.last, !answer.user, answer.workContext == true, store.browser == nil, answer.text.count > 30 else { exit(46) }
            print("On-device draft from the sample inbox:",answer.text)
            await capture("reply")
            store.newChat()
            store.send("/askwork Who asked me to review launch dates?")
            guard store.attachments.first?.work == true, store.browser == nil, store.cloudModel == nil else { exit(48) }
            for _ in 0..<240 {
                if store.generating == nil { break }
                try? await Task.sleep(for:.milliseconds(500))
            }
            print("Work search:",store.chat?.messages.last?.text ?? "")
            guard store.chat?.messages.last?.text.localizedCaseInsensitiveContains("Maya") == true else { exit(49) }
            await capture("askwork")
            store.newChat()
            store.send("/openai Suggest a title for a launch event")
            await captureSheet("cloud")
            store.panel = .settings
            await captureSheet("updated-settings")
            store.panel = .guide
            await captureSheet("guide")
            store.panel = .secretary
            await captureSheet("updated-prefs")
            window.setContentSize(NSSize(width:860,height:610))
            store.navigate(.work)
            await capture("compact-work")
            store.panel = .connect(.google)
            await captureSheet("compact-google")
            let folder = store.location.deletingLastPathComponent()
            if UUID(uuidString:folder.lastPathComponent) != nil { try? FileManager.default.removeItem(at:folder) }
            print("Work UI checks passed")
            exit(0)
        }
        window.setContentSize(NSSize(width: 860, height: 610))
        await capture("compact")
        store.sidebar = false
        await capture("collapsed")
        store.sidebar = true
        try? await Task.sleep(for: .milliseconds(300))
        window.makeKeyAndOrderFront(nil)
        store.draft = "First line"
        try? await Task.sleep(for: .milliseconds(200))
        let multiline = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.shift], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36)!
        window.sendEvent(multiline)
        try? await Task.sleep(for: .milliseconds(200))
        print("Multiline input:", store.draft.debugDescription)
        guard store.draft.contains(where: { $0.isNewline }) else { exit(8) }
        store.draft = "/task Prepare the launch brief tomorrow"
        try? await Task.sleep(for: .milliseconds(200))
        let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36)!
        window.sendEvent(event)
        try? await Task.sleep(for: .milliseconds(250))
        print("Return submitted task:", store.library.tasks.count == 1)
        guard store.library.tasks.count == 1 else { exit(5) }
        store.send("/note Design critique\nReview the new icons with the team.")
        store.send("Plan my day")
        await capture("chat")
        store.navigate(.tasks)
        await capture("tasks")
        store.navigate(.notes)
        await capture("notes")
        store.navigate(.files)
        await capture("files")
        store.panel = .settings
        try? await Task.sleep(for: .milliseconds(500))
        if let sheet = window.attachedSheet,
           let image = CGWindowListCreateImage(.null, .optionIncludingWindow, CGWindowID(sheet.windowNumber), [.boundsIgnoreFraming, .nominalResolution]) {
            try! NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: ".local/settings.png"))
        }
        store.panel = nil
        try? await Task.sleep(for: .milliseconds(400))
        store.newChat()
        store.send("I’ll check the venue availability tomorrow")
        guard store.suggestions.count == 1 else { exit(30) }
        await capture("commitment")
        store.accept(store.suggestions[0])
        guard store.chat?.messages.last?.taskID != nil else { exit(31) }
        store.upsert(Todo(title: "Follow up with the design team", due: Date().addingTimeInterval(-60), alert: true))
        store.tick()
        store.newChat()
        store.notice = nil
        await capture("checkin")
        store.send("Every weekday at 9am, remind me to plan the day")
        await captureSheet("repeat")
        store.newChat()
        let source = store.location.deletingLastPathComponent().appendingPathComponent("Roadmap.txt")
        try! "The project launch is on Friday. The team chose the name Cloud Nine.".write(to: source, atomically: true, encoding: .utf8)
        store.attach([source])
        for _ in 0..<50 {
            if !store.working { break }
            try? await Task.sleep(for: .milliseconds(100))
        }
        guard store.attachments.count == 1 else { exit(6) }
        await capture("attached")
        store.send("What day is the launch? Answer with only the day of the week.")
        await capture("thinking")
        for _ in 0..<240 {
            if store.generating == nil { break }
            try? await Task.sleep(for: .milliseconds(500))
        }
        let answer = store.chat?.messages.last?.text ?? ""
        print("Model response:", answer)
        await capture("answer")
        guard answer.lowercased().contains("friday") else { exit(4) }
        store.send("Write a very long fictional tale.")
        try? await Task.sleep(for: .milliseconds(260))
        store.stop()
        print("Cancellation:", store.generating == nil)
        guard store.chat?.messages.last?.text.contains("Stopped") == true else { exit(7) }
        let folder = store.location.deletingLastPathComponent()
        if UUID(uuidString: folder.lastPathComponent) != nil { try? FileManager.default.removeItem(at: folder) }
        exit(0)
    }
}
#endif
