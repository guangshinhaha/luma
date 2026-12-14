import SwiftUI

enum Route: Hashable {
    case home, chat(UUID), tasks, notes, files, briefing, work
    var chatID: UUID? { if case let .chat(id) = self { return id }; return nil }
}
enum Panel: Identifiable {
    case openAI(CloudDraft?)
    case connect(WorkProvider), workItem(String)
    case schedule(ResearchSchedule)
    case search, settings, secretary, form, permission(String, WebPlan), watch(String), delegate(Todo), note(Note), task(Todo), rename(Chat), organize, guide
    var id: String { String(describing: self) }
}

@Observable @MainActor final class Store {
    var library: Library { didSet { save(); refreshSuggestions() } }
    var suggestions: [Suggestion] = []
    var workResults: [WorkProvider:[WorkItem]] = [:]
    var workErrors: [WorkProvider:String] = [:]
    var workBusy: Set<WorkProvider> = []
    var workChecked: [WorkProvider:Date] = [:]
    @ObservationIgnored var workTransfers: [WorkProvider:Task<Void,Never>] = [:]
    var clock = Date()
    var quietUntil: [UUID:Date] = [:]
    let reminderSource = ReminderSource()
    var imported: [ReminderItem] = []
    var readingReminders = false
    @ObservationIgnored var lastReminderFetch = Date.distantPast
    @ObservationIgnored var heartbeat: Task<Void, Never>?
    @ObservationIgnored var updatingPrep = false
    let location: URL
    var route = Route.home
    var panel: Panel?
    var reviewing: Suggestion?
    var sidebar = true
    @ObservationIgnored private var drafts: [Route: (String, [Attachment])] = [:]
    var draft = ""
    var attachments: [Attachment] = []
    var working = false
    var error: String?
    var focus = 0
    var activeWatch: BrowserAgent?
    @ObservationIgnored var watchWork: Task<Void,Never>?
    var browser: BrowserAgent?
    var showBrowser = false
    var webJob: UUID?
    private var localJob: UUID?
    @ObservationIgnored private var cloudRequest: Task<Void,Never>?
    var cloudModel: String?
    var online: Bool { preferences.offline != true }
    var webAllowed: Bool { online && preferences.web }
    func setOffline(_ enabled: Bool) {
        preferences.offline = enabled
        if enabled {
            haltWatch()
            closeBrowser()
            if cloudRequest != nil { stopLocal() }
            for job in workTransfers.values { job.cancel() }
            workTransfers.removeAll()
            workBusy.removeAll()
        }
    }
    var generating: UUID? { webJob != nil && webJob == route.chatID ? webJob : localJob }
    private var webPartial = ""
    private var localPartial = ""
    var partial: String { webJob != nil && route.chatID == webJob ? webPartial : localPartial }
    @ObservationIgnored private var webProcess: Process?
    var notice: String?
    var confirmation: String?
    @ObservationIgnored var confirmed: (() -> Void)?
    @ObservationIgnored private var process: Process?
    @ObservationIgnored private var request: UUID?
    @ObservationIgnored private var locked = false
    let agenda = Agenda()

    init(url: URL = URL.applicationSupportDirectory.appending(path: "Luma/library.json")) {
        location = url
        do { library = try Library.read(url) }
        catch {
            library = Library()
            locked = true
            self.error = "Luma couldn't open the library. Changes won't be saved. Your original file is untouched at \(url.path)."
        }
        refreshSuggestions()
    }
    func save() {
        guard !locked else { return }
        do { try library.write(location) }
        catch { self.error = "Unable to save changes. " + error.localizedDescription }
    }
    func ask(_ question: String, action: @escaping () -> Void) {
        confirmed = action
        confirmation = question
    }
    func toast(_ text: String) {
        notice = text
        Task {
            try? await Task.sleep(for: .seconds(2))
            if notice == text { notice = nil }
        }
    }
    var chat: Chat? { library.chats.first { $0.id == route.chatID } }
    func busy(_ id: UUID) -> Bool { id == localJob || id == webJob }
    var canSend: Bool { generating == nil && !working && (!draft.clean.isEmpty || !attachments.isEmpty) }
    func navigate(_ next: Route) {
        panel = nil
        if next != route {
            if route == .home || route.chatID != nil { drafts[route] = (draft, attachments) }
            (draft, attachments) = drafts.removeValue(forKey: next) ?? ("", [])
            route = next
        }
        focus += 1
        if let id = next.chatID, let i = schedules.firstIndex(where: { $0.lastChat == id && $0.unread }) {
            schedules[i].unread = false
        }
    }
    func newChat() {
        if route == .home {
            draft = ""
            attachments = []
        }
        navigate(.home)
    }
    func remove(_ chat: Chat) {
        ask("Delete “\(chat.title)” and all its messages?") {
            if self.localJob == chat.id { self.stopLocal() }
            if self.browser?.chatID == chat.id { self.closeBrowser() }
            self.drafts[.chat(chat.id)] = nil
            self.library.chats.removeAll { $0.id == chat.id }
            for i in self.schedules.indices where self.schedules[i].lastChat == chat.id {
                self.schedules[i].lastChat = nil
                self.schedules[i].unread = false
            }
            for i in self.library.tasks.indices where self.library.tasks[i].workID == chat.id {
                self.library.tasks[i].workID = nil
            }
            if self.route == .chat(chat.id) { self.navigate(.home) }
        }
    }
    func pin(_ chat: Chat) {
        if let i = library.chats.firstIndex(where: { $0.id == chat.id }) { library.chats[i].pinned.toggle() }
    }
    func upsert(_ item: Todo) {
        quietUntil[item.id] = nil
        if let i = library.tasks.firstIndex(where: { $0.id == item.id }) {
            var updated = item
            if item.done || item.alert != true {
                if library.tasks[i].alert == true && canNotify { Alerts.cancel(item) }
                updated.alert = nil
            }
            library.tasks[i] = updated
        }
        else { library.tasks.insert(item, at: 0) }
    }
    func upsert(_ item: Note) {
        var note = item
        note.modified = Date()
        library.notes = [note] + library.notes.filter { $0.id != item.id }
        captureNew(from: note.id)
    }
    func copy(_ value: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(value, forType: .string)
        toast("Copied")
    }
    func export(_ value: String, title: String) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = title.replacingOccurrences(of: "/", with: "-") + ".md"
        if panel.runModal() == .OK, let url = panel.url {
            do { try value.write(to: url, atomically: true, encoding: .utf8) }
            catch { self.error = error.localizedDescription }
        }
    }
    func pick(importOnly: Bool = false, summarize: Bool = false) {
        let open = NSOpenPanel()
        open.allowsMultipleSelection = true
        open.prompt = importOnly ? "Add to Files" : "Attach"
        guard open.runModal() == .OK else { return }
        if importOnly { remember(open.urls) }
        else { attach(open.urls, summarize: summarize) }
    }
    func remember(_ urls: [URL]) {
        var seen = Set<URL>()
        library.files = (urls + library.files).filter { $0.isFileURL && seen.insert($0).inserted }
    }
    func attach(_ urls: [URL], summarize: Bool = false) {
        guard !working && !urls.isEmpty else { return }
        if route != .home && route.chatID == nil { navigate(.home) }
        let target = route
        guard urls.count + attachments.count <= 5 else { error = "Attach up to five sources at once."; return }
        working = true
        Task {
            defer { working = false }
            do {
                let files = try await Task.detached { try urls.map(Documents.extract) }.value
                guard route == target else { toast("Attachment cancelled when you switched chats"); return }
                attachments += files
                remember(urls)
                if summarize { draft = "Summarize the attached material and highlight any action items." }
                focus += 1
            } catch { self.error = error.localizedDescription }
        }
    }
    func organize(into folder: URL) {
        let urls = library.files
        working = true
        panel = nil
        Task {
            defer { working = false }
            do {
                let destination = try await Task.detached { try Documents.organize(urls, into: folder) }.value
                NSWorkspace.shared.open(destination)
                toast("Organized \(urls.count) copies")
            } catch { self.error = error.localizedDescription }
        }
    }

    func response(to intent: Intent) -> Message? {
        switch intent {
        case .edit(let edit):
            do {
                let change = try edit.proposed(library.tasks)
                panel = .task(change)
                let action = change.alert == true ? "move the alert to " + change.dueText : "turn off this alert and keep the task"
                return Message(text: "Review and save to " + action + ".", taskID: change.id)
            } catch { return Message(text: error.localizedDescription) }
        case .reminders:
            var lines = library.ordered.filter { !$0.done && $0.alert == true }.map { "• " + $0.title + " · " + $0.dueText + ($0.cadence.map { " · " + $0.rawValue } ?? "") }
            if preferences.daily {
                let time = Calendar.current.date(bySettingHour: preferences.minute / 60, minute: preferences.minute % 60, second: 0, of: Date()) ?? Date()
                lines.append("• Briefing · Daily at " + time.formatted(date: .omitted, time: .shortened))
            }
            if webAllowed {
                lines += schedules.filter(\.enabled).map { "• Research · " + $0.query + " · " + $0.timing }
                lines += watches.filter(\.enabled).map { "• Page watch · " + $0.name + " · Every \($0.hours)h" }
            }
            return Message(text: lines.isEmpty ? "No active reminders or scheduled checks." : "**Upcoming**\n\n" + lines.joined(separator: "\n"))
        case .task(let item):
            var task = item
            task.alert = nil
            task.cadence = nil
            upsert(task)
            if item.alert == true {
                panel = .task(item)
                return Message(text: "Task added. Review and save the alert time in the task editor to enable a notification.", taskID: item.id)
            }
            return Message(text: "Added to Tasks. Open the task to set an alert.", taskID: item.id)
        case .note(let item):
            upsert(item)
            return Message(text: "Saved to Notes.", noteID: item.id)
        case .tasks:
            let items = library.ordered.filter { !$0.done }
            return Message(text: items.isEmpty ? "You're all caught up. Add a task with “/task Book the train tomorrow”." : "**Open tasks**\n\n" + items.map { "• " + $0.title + ($0.due == nil ? "" : " · " + $0.dueText) }.joined(separator: "\n"))
        case .notes:
            return Message(text: library.notes.isEmpty ? "No notes yet. Start one with /note followed by your idea." : "**Your notes**\n\n" + library.notes.map { "• " + $0.title }.joined(separator: "\n"))
        case .day:
            return Message(text: Planner.plan(tasks: library.ordered, meetings: meetings))
        case .help:
            return Message(text: "I can draft on this Mac, pick up commitments in your messages or notes, and research public sites. Open Briefing for suggestions and recurring work.\n\n**Try these commands**\n/today — Plan today\n/task Call Alex tomorrow — Add a task\n/remind Stretch every weekday at 3pm — Review an alert\n/tasks — List open tasks\n/note Trip ideas — Save a note\n/notes — List notes\n/web Swift programming guides — Browse online\n/watch https://www.swift.org — Monitor a page\n/local — Keep the following request offline")
        case .chat: return nil
        }
    }
    func send(_ value: String? = nil, approvedWeb: Bool = false, reply: ReplyDraft? = nil) {
        guard !working else { return }
        let text = (value ?? draft).clean
        guard !text.isEmpty || !attachments.isEmpty else { return }
        guard text.utf8.count <= 24000 else { error = "Please shorten that message or attach it as a file."; return }
        if OpenAIService.looksLikeKey(text) {
            draft = ""
            error = "Use Settings → OpenAI for API keys. This message wasn’t saved or sent."
            return
        }
        if text.lowercased() == "/openai" || text.lowercased().hasPrefix("/openai ") {
            guard online else { error = "Online features are paused in Settings."; return }
            guard attachments.isEmpty else { error = "OpenAI requests can’t include attachments. Remove them to continue."; return }
            panel = .openAI(CloudDraft(question:String(text.dropFirst(7)).clean,fromComposer:true))
            return
        }
        if text.lowercased().hasPrefix("/askwork ") {
            guard attachments.isEmpty else { error = "Remove current attachments before asking about work."; return }
            askWork(String(text.dropFirst(9)).clean)
            return
        }
        if attachments.isEmpty, let provider = WorkProvider.parse(text) {
            guard online else { error = "Online features are paused in Settings."; return }
            draft = ""
            navigate(.work)
            if !connections.contains(where: { $0.provider == provider }) { panel = .connect(provider) }
            return
        }
        if attachments.isEmpty && ["/connect", "/connections", "show my connections"].contains(text.lowercased()) {
            draft = ""
            navigate(.work)
            return
        }
        if ["/web","/browse","/research","/watch","/task","/note","/remind","/local","/askwork"].contains(text.lowercased()) {
            toast("Add a request after " + text)
            focus += 1
            return
        }
        if !attachments.isEmpty && (WebPlan.isCommand(text) || text.lowercased().hasPrefix("/schedule")) {
            error = "Remove attachments before using web commands. Your files and notes stay on this Mac."
            return
        }
        if attachments.isEmpty, let schedule = ResearchSchedule.parse(text) {
            guard webAllowed else { error = "Enable web tasks in Briefing → Preferences."; return }
            panel = .schedule(schedule)
            draft = text
            return
        }
        if text.lowercased().hasPrefix("/watch ") || text.lowercased().hasPrefix("watch https://") {
            guard webAllowed else { error = "Enable web tasks in Briefing preferences."; return }
            panel = .watch(String(text.drop(while: { !$0.isWhitespace })).clean)
            draft = ""
            return
        }
        let offline = text.lowercased().hasPrefix("/local ")
        let question = offline ? String(text.dropFirst(7)).clean : (text.isEmpty ? "Summarize the attached material." : text)
        var current = chat ?? Chat(title: question.firstLine.count > 55 ? String(question.firstLine.prefix(54)) + "…" : question.firstLine)
        let intent = offline ? Intent.chat : Intent.parse(question)
        let files = question.hasPrefix("/") && intent != .chat ? [] : attachments
        let workspace = !offline && intent == .chat && attachments.isEmpty ? WorkQuestion.parse(question) : nil
        let webPlan = workspace == nil && !offline && intent == .chat && attachments.isEmpty ? WebPlan.parse(question) : nil
        guard !busy(current.id) && (webPlan != nil || localJob == nil) else { toast("Wait for the current response to finish"); return }
        if let plan = webPlan {
            guard webJob == nil else { error = "A browser task is already running. Open it in Recent chats to take over or stop it."; return }
            guard webAllowed else { error = "Web tasks are off. Enable them in Briefing → Preferences."; return }
            if let problem = plan.problem { error = problem; return }
            if !approvedWeb && preferences.allowUnpromptedWeb != true {
                draft = text
                panel = .permission(text, plan)
                return
            }
        }
        current.messages.append(Message(user: true, text: question, sources: files.map(\.title), skipSuggestions: offline || intent != .chat || webPlan != nil || workspace != nil, workContext: workspace != nil || files.contains(where: \.work)))
        current.modified = Date()
        draft = ""
        route = .chat(current.id)
        let answer = workspace.map(answerWork) ?? (files.isEmpty ? response(to: intent) : nil)
        if let answer { current.messages.append(answer) }
        library.chats = [current] + library.chats.filter { $0.id != current.id }
        if let plan = webPlan {
            launchWeb(plan, in: current.id)
            return
        }
        if intent == .chat && files.isEmpty {
            let fresh = suggestions.filter { $0.chatID == current.id && $0.messageID == current.messages.last?.id }
            if preferences.autoCapture, !fresh.isEmpty {
                for item in fresh { accept(item, review: false) }
                if let i = library.chats.firstIndex(where: { $0.id == current.id }) {
                    for item in fresh {
                        library.chats[i].messages.append(Message(text: "I picked this up and added it to Tasks. Open the task to set an alert.", taskID: item.task.id))
                    }
                }
                focus += 1
                return
            }
            if !fresh.isEmpty && !question.contains("?") && !question.contains("\n") {
                focus += 1
                return
            }
        }
        focus += 1
        guard answer == nil else { return }
        var evidence = files
        if evidence.isEmpty, let report = current.messages.dropLast().suffix(6).reversed().compactMap(\.web).first {
            evidence = report.sources.map { Attachment(title: $0.title, content: $0.excerpt) }
        }
        let prompt = reply?.prompt ?? Prompt.build(messages: current.messages, attachments: evidence, instructions: library.instructions)
        localJob = current.id
        let token = UUID()
        request = token
        do {
            process = try Engine.start(prompt: prompt) { [weak self] text, status in
                guard let self, self.request == token else { return }
                // Audit a complete email before displaying the draft.
                if reply == nil { self.localPartial = text }
                guard let status else { return }
                switch status {
                case 0 where !text.isEmpty: self.finish(text, review: reply?.needsReview(text))
                case 3: self.finish("That exceeds my context window. Try a shorter excerpt or a new chat.")
                case 6: self.finish(text + "\n\n[Output limit reached. Ask me to continue.]", review: reply?.needsReview(text))
                default: self.finish("The on-device model couldn't finish. Try a shorter request or restart Luma.")
                }
            }
        } catch { finish(error.localizedDescription) }
    }
    func stop() {
        if webJob != nil && route.chatID == webJob { stopWeb() }
        else { stopLocal() }
    }
    func stopWeb() {
        guard let agent = browser, webJob == agent.chatID else { return }
        agent.cancel()
        if webProcess?.isRunning == true { webProcess?.terminate() }
        completeWeb(agent, text: "Stopped the browser task.")
    }
    func stopLocal() {
        cloudRequest?.cancel()
        if process?.isRunning == true { process?.terminate() }
        finish(localPartial.isEmpty ? "Stopped." : localPartial + "\n\n[Stopped]")
    }
    private func finish(_ text: String, review: Bool? = nil) {
        if let i = library.chats.firstIndex(where: { $0.id == localJob }) {
            let workContext = library.chats[i].messages.last?.workContext
            library.chats[i].messages.append(Message(text: text, workContext: workContext, model: cloudModel, reviewCommitment: review))
        }
        localJob = nil
        request = nil
        process = nil
        cloudRequest = nil
        cloudModel = nil
        localPartial = ""
    }
    func askOpenAI(_ proposal: CloudDraft, model: String, includeSources: Bool, key: String, http: HTTPClient = .live) throws {
        guard online, localJob == nil, !working, webJob == nil || webJob != route.chatID else { throw Problem("Finish the current task or enable online features first.") }
        let input = proposal.text(includeSources:includeSources)
        _ = try OpenAIService.request(model:model,input:input,key:key)
        var current = chat ?? Chat(title:String(proposal.question.firstLine.prefix(55)))
        current.messages.append(Message(user:true,text:proposal.question.clean,sources:includeSources && !proposal.sourceText.isEmpty ? ["Reviewed web excerpts"] : [],skipSuggestions:true,model:model))
        current.modified = Date()
        library.chats = [current] + library.chats.filter { $0.id != current.id }
        if proposal.fromComposer { draft = "" }
        panel = nil
        route = .chat(current.id)
        let id = UUID()
        request = id
        localJob = current.id
        cloudModel = model
        cloudRequest = Task { [weak self] in
            do {
                let text = try await OpenAIService.answer(model:model,input:input,key:key,http:http)
                guard !Task.isCancelled && self?.request == id else { return }
                self?.finish(text)
            } catch {
                guard !Task.isCancelled && self?.request == id else { return }
                self?.finish("OpenAI request failed. " + error.localizedDescription)
            }
        }
    }
}

extension Store {
    func launchWeb(_ plan: WebPlan, in chatID: UUID) {
        guard webJob == nil, webAllowed, plan.problem == nil else { return }
        browser?.cancel()
        let agent = BrowserAgent(store: self, chatID: chatID, plan: plan)
        browser = agent
        showBrowser = true
        webJob = chatID
        webPartial = ""
        agent.start()
    }

    func openSource(_ source: WebSource) {
        guard webAllowed, let id = route.chatID else { error = "Enable web tasks in Briefing → Preferences."; return }
        guard webJob == nil else { toast("Stop the current response first"); return }
        browser?.cancel()
        let agent = BrowserAgent(store: self, chatID: id, plan: WebPlan(goal: "Summarize this page", targets: [source.address]))
        browser = agent
        showBrowser = true
        agent.phase = .manual
        agent.status = "You control this page."
        agent.manual(source.address)
    }
    func readCurrent(_ agent: BrowserAgent) {
        guard browser === agent && webJob == nil && localJob != agent.chatID && webAllowed else { return }
        webJob = agent.chatID
        webPartial = ""
        agent.start(currentPage: true)
    }
    func closeBrowser() {
        if let agent = browser, agent.automated { stopWeb() }
        browser?.cancel()
        browser = nil
        showBrowser = false
    }
    func yieldBrowser(_ agent: BrowserAgent) {
        guard browser === agent && webJob == agent.chatID else { return }
        if webProcess?.isRunning == true { webProcess?.terminate() }
        completeWeb(agent, text: "You have control. I paused browsing. Choose Read page to include the current page in my answer.")
    }
    func summarizeWeb(_ agent: BrowserAgent, id: UUID) {
        guard browser === agent, webJob == agent.chatID, agent.matches(id) else { return }
        do {
            webProcess = try Engine.start(prompt: agent.plan.prompt(agent.report)) { [weak self, weak agent] text, status in
                guard let self, let agent, self.browser === agent, agent.matches(id), self.webJob == agent.chatID else { return }
                self.webPartial = text
                guard let status else { return }
                let result: String
                if (status == 0 || status == 6) && !text.isEmpty {
                    result = text + (status == 6 ? "\n\n[Output limit reached.]" : "")
                } else {
                    result = "I read the following excerpts, but couldn't finish a summary.\n\n" + agent.report.sources.enumerated().map { "[\($0.offset + 1)] " + String($0.element.excerpt.prefix(350)) }.joined(separator: "\n\n")
                }
                self.completeWeb(agent, text: result)
            }
        } catch {
            completeWeb(agent, text: error.localizedDescription)
        }
    }
    func completeWeb(_ agent: BrowserAgent, text: String) {
        guard browser === agent, webJob == agent.chatID else { return }
        let handoff = agent.plan.handoff && agent.phase == .writing
        if agent.phase == .writing {
            agent.phase = handoff ? .manual : .finished
            agent.status = handoff ? "Your turn to review and finish on the site." : "Research complete · You control the browser"
        }
        if agent.phase == .manual && route.chatID != agent.chatID && schedules.contains(where: { $0.lastChat == agent.chatID }) {
            // A scheduled site challenge should not occupy the browser forever.
            agent.phase = .finished
        }
        let ending = handoff ? "\n\nThe browser is yours. No booking, payment or submission was made." : ""
        if let i = library.chats.firstIndex(where: { $0.id == agent.chatID }) {
            library.chats[i].messages.append(Message(text: text + ending, web: agent.report))
        }
        webJob = nil
        webProcess = nil
        webPartial = ""
        finishSchedule(chat: agent.chatID)
        if agent.phase == .finished { showBrowser = false }
        if route.chatID != agent.chatID { toast("Web task updated · " + String(agent.plan.goal.prefix(38))) }
    }
}
