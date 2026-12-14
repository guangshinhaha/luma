import SwiftUI

@MainActor struct Sheet: View {
    var store: Store
    let panel: Panel
    @State private var title = ""
    @State private var bodyText = ""
    @State private var date = Date()
    @State private var cadence: Cadence?
    @State private var dated = false
    @State private var notify = false
    @State private var saving = false
    @State private var quickAccess = false
    @State private var conflict = false
    @State private var alertError = ""
    @State private var calendarMessage = ""
    @FocusState private var focused: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text(heading).font(TypeScale.display(26))
                Spacer()
                IconButton("xmark", "Close", size: 13) { store.panel = nil }.keyboardShortcut(.cancelAction).disabled(saving)
            }
            switch panel {
            case .search: Search(store: store)
            case .openAI(let draft): OpenAISettings(store:store,initial:draft)
            case .connect(let provider): ConnectWorkView(store: store, provider: provider)
            case .workItem(let id):
                if let item = store.workItems.first(where: { $0.id == id }) { WorkItemView(store: store, item: item) }
                else { Text("This item is no longer in the latest refresh.") }
            case .secretary: SecretarySettings(store: store)
            case .schedule(let item): ScheduleEditor(store: store, original: item)
            case .permission(let request, let plan): WebPermission(store: store, request: request, plan: plan)
            case .form: if let agent = store.browser { FieldReview(agent: agent, store: store) }
            case .watch(let address): WatchEditor(store: store, initial: address)
            case .delegate(let task): DelegateTask(store: store, item: task)
            case .settings: settings
            case .guide: guide
            case .organize: organize
            case .task(let item):
                taskEditor(item)
            case .note(let note):
                field("Note title")
                TextEditor(text: $bodyText).font(TypeScale.body).scrollContentBackground(.hidden).padding(10).frame(height: 240).card(radius: 10)
                footer { store.upsert(Note(id: note.id, title: title.clean, body: bodyText)) }
                    .onAppear { title = note.title; bodyText = note.body }
            case .rename(let chat):
                field("Chat title")
                footer {
                    if let i = store.library.chats.firstIndex(where: { $0.id == chat.id }) { store.library.chats[i].title = title.clean }
                }.onAppear { title = chat.title }
            }
        }.padding(26).frame(width: 530).background(Ink.canvas).foregroundStyle(Ink.primary).tint(Ink.blue)
    }
    func taskEditor(_ item: Todo) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            field("Task title")
            HStack {
                Toggle("Due date", isOn: $dated)
                if dated { DatePicker("", selection: $date, displayedComponents: .date).labelsHidden() }
            }.frame(height: 30)
            if dated && !item.done {
                HStack {
                    Toggle("Notify me", isOn: $notify)
                    if notify { DatePicker("", selection: $date, displayedComponents: .hourAndMinute).labelsHidden() }
                }.frame(height: 30)
            }
            if dated && notify && !item.done {
                Picker("Repeat", selection: $cadence) {
                    Text("Never").tag(nil as Cadence?)
                    ForEach(Cadence.allCases, id: \.self) { Text($0.rawValue).tag(Optional($0)) }
                }
                if let rule = cadence {
                    Text("Repeats from the next matching time. " + (rule == .weekly ? "Uses the selected weekday." : "The date sets the time pattern.")).captionStyle()
                }
            }
            if !alertError.isEmpty { Text(alertError).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
            HStack {
                Spacer()
                Button("Cancel") { store.panel = nil }.buttonStyle(.plain).padding(.trailing, 12)
                Button("Save") {
                    var updated = item
                    updated.title = title.clean
                    updated.due = dated ? Calendar.current.dateInterval(of: .minute, for: date)?.start : nil
                    updated.alert = dated && notify && !item.done
                    updated.cadence = updated.alert == true ? cadence : nil
                    if let rule = updated.cadence {
                        var components = Calendar.current.dateComponents([.hour, .minute], from: date)
                        if rule == .weekly { components.weekday = Calendar.current.component(.weekday, from: date) }
                        if let first = Calendar.current.nextDate(after: Date(), matching: components, matchingPolicy: .nextTime) {
                            updated.due = rule == .weekdays && [1,7].contains(Calendar.current.component(.weekday, from: first)) ? rule.next(after: first, relativeTo: Date()) : first
                        }
                    }
                    saving = true
                    Task {
                        defer { saving = false }
                        do {
                            if updated.alert == true { try await Alerts.schedule(updated) }
                            store.upsert(updated)
                            if let original = store.reviewing { store.dismiss(original, added: updated) }
                            store.panel = nil
                        } catch { alertError = error.localizedDescription }
                    }
                }.buttonStyle(Primary()).disabled(title.clean.isEmpty).keyboardShortcut(.defaultAction)
            }
        }.disabled(saving).onAppear {
            title = item.title
            dated = item.due != nil
            date = item.due ?? Date().addingTimeInterval(3600)
            notify = item.alert == true
            cadence = item.cadence
        }
    }
    var heading: String {
        switch panel {
        case .search: return "Search Luma"
        case .openAI(let draft): return draft == nil ? "OpenAI settings" : "Ask OpenAI"
        case .connect(let provider): return provider.rawValue
        case .workItem: return "Work item"
        case .secretary: return "Briefing preferences"
        case .schedule: return "Schedule web research"
        case .permission: return "Open a web task?"
        case .form: return "Review form fields"
        case .watch: return "Watch a page"
        case .delegate: return "Ask Luma"
        case .settings: return "Settings"
        case .guide: return "Luma guide"
        case .organize: return "Organize copies"
        case .task(let todo): return todo.title.isEmpty ? "New task" : "Edit task"
        case .note(let note): return store.library.notes.contains(where: { $0.id == note.id }) ? "Edit note" : "New note"
        case .rename: return "Rename chat"
        }
    }
    func field(_ hint: String) -> some View {
        TextField(hint, text: $title).focused($focused).textFieldStyle(.plain).font(TypeScale.body).padding(12).card(radius: 10)
            .onAppear { focused = true }
    }
    func footer(_ save: @escaping () -> Void) -> some View {
        HStack {
            Spacer()
            Button("Cancel") { store.panel = nil }.buttonStyle(.plain).padding(.trailing, 12)
            Button("Save") { save(); store.panel = nil }.buttonStyle(Primary()).disabled(title.clean.isEmpty).keyboardShortcut(.defaultAction)
        }
    }
    var settings: some View {
        VStack(alignment: .leading, spacing: 11) {
            Text("Your name").font(TypeScale.label)
            field("Display name")
            Toggle("Open Luma from anywhere with ⌘⇧Space", isOn: Binding(get: { quickAccess }, set: { enabled in
                conflict = !QuickAccess.shared.setEnabled(enabled)
                quickAccess = QuickAccess.shared.enabled
                UserDefaults.standard.set(quickAccess, forKey: "quickAccess")
            }))
            if conflict { Text("This shortcut is in use by another app.").foregroundStyle(.red) }
            Text("Custom instructions").font(TypeScale.label)
            TextField("For example, keep answers brief", text: $bodyText, axis: .vertical)
                .textFieldStyle(.plain).lineLimit(2...3).padding(12).card(radius: 10)
                .onChange(of: bodyText) { bodyText = String(bodyText.prefix(600)) }
            Divider()
            HStack {
                Label("Apple Calendar", systemImage: "calendar").font(TypeScale.label)
                Spacer()
                Button(store.library.calendar && store.agenda.authorized ? "Disconnect" : "Connect…") {
                    if store.library.calendar && store.agenda.authorized { store.library.calendar = false; if store.preferences.prep { store.preferences.prep = false; store.updateMeetingAlerts() }; return }
                    Task {
                        do {
                            store.library.calendar = try await store.agenda.connect()
                            calendarMessage = store.library.calendar ? "" : "Allow access in System Settings → Privacy & Security → Calendars."
                        } catch { calendarMessage = error.localizedDescription }
                    }
                }
            }
            Text(calendarMessage.isEmpty ? "Include today's events when you ask for a daily plan. Calendar changes take effect immediately." : calendarMessage).captionStyle().fixedSize(horizontal: false, vertical: true)
            Divider()
            HStack {
                Label(Engine.available ? "Qwen3 1.7B · On device" : "Local model unavailable", systemImage: "lock").font(TypeScale.label)
                Spacer()
                Button("OpenAI…") {
                    store.library.name = String(title.clean.prefix(30))
                    store.library.instructions = bodyText.clean
                    store.panel = .openAI(nil)
                }.disabled(title.clean.isEmpty)
            }
            Toggle("Pause web, connectors and OpenAI", isOn: Binding(get: { !store.online }, set: { store.setOffline($0) }))
            Text("Chats and results are saved locally. Web searches, connected accounts and optional OpenAI requests use the internet. Pausing takes effect immediately.").captionStyle().fixedSize(horizontal: false, vertical: true)
            Button("Show data folder") {
                store.save()
                NSWorkspace.shared.activateFileViewerSelecting([store.location])
            }
            footer { store.library.name = String(title.clean.prefix(30)); store.library.instructions = bodyText.clean }
        }.onAppear {
            title = store.library.name
            bodyText = store.library.instructions
            quickAccess = QuickAccess.shared.enabled
        }
    }
    var organize: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Copy all \(store.library.files.count) files into a new “Luma Files” folder. Originals will stay in place. Choose a destination without an existing folder of that name.").lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            ForEach(Dictionary(grouping: store.library.files, by: Documents.category).keys.sorted(), id: \.self) { group in
                HStack {
                    Label(group, systemImage: "folder")
                    Spacer()
                    Text(String(store.library.files.filter { Documents.category($0) == group }.count)).captionStyle()
                }
            }
            HStack {
                Spacer()
                Button("Choose destination…") {
                    let dialog = NSOpenPanel()
                    dialog.canChooseDirectories = true
                    dialog.canChooseFiles = false
                    dialog.canCreateDirectories = true
                    if dialog.runModal() == .OK, let url = dialog.url { store.organize(into: url) }
                }.buttonStyle(Primary())
            }
        }
    }
    var guide: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Ask a question, draft a reply or drop a file into a chat. A blue globe means your request will use the web. Click it to stay offline. Open Briefing to review commitments, alerts and page watches.").lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            Divider()
            ForEach([["Plan your day", "/today"], ["Add a task", "/task Buy fruit tomorrow"], ["Review an alert", "/remind Call Sam daily at 9am"], ["List open tasks", "/tasks"], ["Capture a note", "/note An idea for later"], ["Browse online", "/web Swift programming guides"], ["Watch a page", "/watch https://www.swift.org"], ["Force offline chat", "/local Find a synonym for fast"], ["Search everything", "⌘K"], ["Start a chat", "⌘N"], ["Attach files", "⌘O"], ["New line", "Shift + Return"]], id: \.self) { row in
                HStack { Text(row[0]); Spacer(); Text(row[1]).font(.system(size: 13, design: .monospaced)).foregroundStyle(Ink.muted).textSelection(.enabled) }
            }
            Divider()
            Text("Right-click chats to pin, rename, export or delete them. Right-click notes to attach, export or delete them.").captionStyle().fixedSize(horizontal: false, vertical: true)
        }
    }
}

@MainActor struct Search: View {
    var store: Store
    @State private var query = ""
    @FocusState private var focused: Bool
    var body: some View {
        let chats = store.library.recent.filter { $0.title.matches(query) || $0.messages.contains { $0.text.matches(query) } }
        let notes = store.library.notes.filter { $0.title.matches(query) || $0.body.matches(query) }
        let tasks = store.library.tasks.filter { $0.title.matches(query) }
        let files = store.library.files.filter { $0.lastPathComponent.matches(query) }
        VStack(alignment: .leading) {
            TextField("Chats, notes, tasks and filenames", text: $query)
                .textFieldStyle(.plain).font(TypeScale.body).padding(12).card(radius: 10).focused($focused).onAppear { focused = true }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    ForEach(chats) { chat in result("bubble.left", chat.title, "Chat") { store.navigate(.chat(chat.id)) } }
                    ForEach(notes) { note in result("note.text", note.title, "Note") { store.panel = .note(note) } }
                    ForEach(tasks) { todo in result("checkmark.circle", todo.title, "Task") { store.panel = .task(todo) } }
                    ForEach(files, id: \.self) { url in result("doc", url.lastPathComponent, "File") { NSWorkspace.shared.activateFileViewerSelecting([url]); store.panel = nil } }
                    if chats.isEmpty && notes.isEmpty && tasks.isEmpty && files.isEmpty {
                        Text(query.isEmpty ? "Your library is empty." : "No results found.").foregroundStyle(Ink.muted).padding()
                    }
                }
            }.frame(height: 300)
        }
    }
    func result(_ icon: String, _ name: String, _ type: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Image(systemName: icon).frame(width: 22).foregroundStyle(Ink.blue)
                Text(name).lineLimit(1)
                Spacer()
                Text(type).captionStyle()
            }.padding(10)
        }.buttonStyle(HoverStyle())
    }
}
