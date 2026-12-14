import SwiftUI

enum Route: Hashable {
    case home, chat(UUID), tasks, notes, files
    var chatID: UUID? { if case let .chat(id) = self { return id }; return nil }
}
enum Panel: Identifiable {
    case search, settings, note(Note), task(Todo), rename(Chat), organize, guide
    var id: String { String(describing: self) }
}

@Observable @MainActor final class Store {
    var library: Library { didSet { save() } }
    let location: URL
    var route = Route.home
    var panel: Panel?
    var sidebar = true
    @ObservationIgnored private var drafts: [Route: (String, [Attachment])] = [:]
    var draft = ""
    var attachments: [Attachment] = []
    var working = false
    var error: String?
    var focus = 0
    var generating: UUID?
    var partial = ""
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
    var canSend: Bool { generating == nil && !working && (!draft.clean.isEmpty || !attachments.isEmpty) }
    func navigate(_ next: Route) {
        panel = nil
        if next != route {
            if route == .home || route.chatID != nil { drafts[route] = (draft, attachments) }
            (draft, attachments) = drafts.removeValue(forKey: next) ?? ("", [])
            route = next
        }
        focus += 1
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
            if self.generating == chat.id { self.stop() }
            self.drafts[.chat(chat.id)] = nil
            self.library.chats.removeAll { $0.id == chat.id }
            if self.route == .chat(chat.id) { self.navigate(.home) }
        }
    }
    func pin(_ chat: Chat) {
        if let i = library.chats.firstIndex(where: { $0.id == chat.id }) { library.chats[i].pinned.toggle() }
    }
    func upsert(_ item: Todo) {
        if let i = library.tasks.firstIndex(where: { $0.id == item.id }) {
            var updated = item
            if item.done || item.alert != true {
                if library.tasks[i].alert == true { Alerts.cancel(item) }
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
        case .task(let item):
            var task = item
            task.alert = nil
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
            let meetings = library.calendar && agenda.authorized ? agenda.today() : nil
            return Message(text: Planner.plan(tasks: library.ordered, meetings: meetings))
        case .help:
            return Message(text: "I can draft, brainstorm and work with documents on this Mac. Attach a file or note with the + button.\n\n**Try these commands**\n/today — Plan today\n/task Call Alex tomorrow — Add a task\n/tasks — List open tasks\n/note Trip ideas — Save a note\n/notes — List notes")
        case .chat: return nil
        }
    }
    func send(_ value: String? = nil) {
        guard generating == nil && !working else { return }
        let text = (value ?? draft).clean
        guard !text.isEmpty || !attachments.isEmpty else { return }
        guard text.utf8.count <= 24000 else { error = "Please shorten that message or attach it as a file."; return }
        let question = text.isEmpty ? "Summarize the attached material." : text
        var current = chat ?? Chat(title: question.firstLine.count > 55 ? String(question.firstLine.prefix(54)) + "…" : question.firstLine)
        let intent = Intent.parse(question)
        let files = question.hasPrefix("/") && intent != .chat ? [] : attachments
        current.messages.append(Message(user: true, text: question, sources: files.map(\.title)))
        current.modified = Date()
        draft = ""
        route = .chat(current.id)
        let answer = files.isEmpty ? response(to: intent) : nil
        if let answer { current.messages.append(answer) }
        library.chats = [current] + library.chats.filter { $0.id != current.id }
        focus += 1
        guard answer == nil else { return }
        let prompt = Prompt.build(messages: current.messages, attachments: files, instructions: library.instructions)
        generating = current.id
        let token = UUID()
        request = token
        do {
            process = try Engine.start(prompt: prompt) { [weak self] text, status in
                guard let self, self.request == token else { return }
                self.partial = text
                guard let status else { return }
                switch status {
                case 0 where !text.isEmpty: self.finish(text)
                case 3: self.finish("That exceeds my context window. Try a shorter excerpt or a new chat.")
                case 6: self.finish(text + "\n\n[Output limit reached. Ask me to continue.]")
                default: self.finish("The on-device model couldn't finish. Try a shorter request or restart Luma.")
                }
            }
        } catch { finish(error.localizedDescription) }
    }
    func stop() {
        if process?.isRunning == true { process?.terminate() }
        finish(partial.isEmpty ? "Stopped." : partial + "\n\n[Stopped]")
    }
    private func finish(_ text: String) {
        if let i = library.chats.firstIndex(where: { $0.id == generating }) {
            library.chats[i].messages.append(Message(text: text))
        }
        generating = nil
        request = nil
        process = nil
        partial = ""
    }
}
