import SwiftUI

@MainActor struct Workspace: View {
    var store: Store
    @State private var filter = ""
    @State private var completed = false
    @State private var dropping = false
    var title: String { store.route == .notes ? "Notes" : store.route == .tasks ? "Tasks" : "Files" }
    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack {
                Text(title).font(TypeScale.display(36))
                Spacer()
                if store.route == .files && !store.library.files.isEmpty {
                    Button("Organize copies…") { store.panel = .organize }.controlSize(.large).disabled(store.working)
                }
                Button {
                    switch store.route {
                    case .tasks: store.panel = .task(Todo(title: ""))
                    case .notes: store.panel = .note(Note(title: ""))
                    default: store.pick(importOnly: true)
                    }
                } label: {
                    Label(store.route == .tasks ? "New task" : store.route == .notes ? "New note" : "Add files", systemImage: "plus")
                }.buttonStyle(Primary())
            }
            HStack(spacing: 12) {
                HStack {
                    Image(systemName: "magnifyingglass").foregroundStyle(Ink.muted)
                    TextField("Search \(title.lowercased())", text: $filter).textFieldStyle(.plain)
                    if !filter.isEmpty { IconButton("xmark.circle.fill", "Clear", size: 13) { filter = "" } }
                }.padding(.horizontal, 12).frame(height: 36).card(radius: 10)
                if store.route == .tasks {
                    Picker("", selection: $completed) {
                        Text("Open").tag(false)
                        Text("Completed").tag(true)
                    }.labelsHidden().pickerStyle(.segmented).frame(width: 180)
                }
            }
            switch store.route {
            case .tasks: tasks
            case .notes: notes
            default: files
            }
        }.padding(.horizontal, 42).padding(.top, 20).padding(.bottom, 24).frame(maxWidth: 900)
            .onChange(of: store.route) { filter = ""; completed = false }
    }
    @ViewBuilder var tasks: some View {
        let items = store.library.ordered.filter { $0.done == completed && $0.title.matches(filter) }
        if items.isEmpty {
            Empty(icon: "checkmark.circle", title: filter.isEmpty ? (completed ? "No completed tasks" : "Nothing on your list") : "No matching tasks",
                  detail: completed ? "Tasks you check off will appear here." : "Add a task here or type “/task Call Sam tomorrow” in a chat.")
        } else {
            ScrollView {
                LazyVStack(spacing: 8) {
                    ForEach(items) { task in TaskRow(store: store, item: task) }
                }
            }
        }
    }
    @ViewBuilder var notes: some View {
        let items = store.library.notes.filter { $0.title.matches(filter) || $0.body.matches(filter) }
        if items.isEmpty {
            Empty(icon: "note.text", title: filter.isEmpty ? "A place for your ideas" : "No matching notes", detail: "Write a note or save a response from Luma. Attach notes in chat to work with them.")
        } else {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 225), spacing: 14)], spacing: 14) {
                    ForEach(items) { note in
                        Button { store.panel = .note(note) } label: {
                            VStack(alignment: .leading, spacing: 9) {
                                Text(note.title).font(.system(size: 16, weight: .semibold)).lineLimit(1)
                                Text(note.body).font(.system(size: 14)).foregroundStyle(Ink.muted).lineLimit(3).multilineTextAlignment(.leading).lineSpacing(3)
                                Spacer(minLength: 0)
                                Text(note.modified.formatted(date: .abbreviated, time: .shortened)).captionStyle()
                            }.frame(maxWidth: .infinity, alignment: .leading).padding(18).frame(height: 150).card()
                        }.buttonStyle(.plain)
                            .contextMenu {
                                Button("Ask Luma") { store.newChat(); store.attachments = [Attachment(title: note.title, content: note.body)] }
                                Button("Export…") { store.export("# " + note.title + "\n\n" + note.body, title: note.title) }
                                Button("Delete…", role: .destructive) { store.ask("Delete “\(note.title)”?") { store.library.notes.removeAll { $0.id == note.id } } }
                            }
                    }
                }
            }
        }
    }
    var files: some View {
        let items = store.library.files.filter { $0.lastPathComponent.matches(filter) }
        return VStack {
            if items.isEmpty {
                Empty(icon: "folder", title: filter.isEmpty ? "Drop files here" : "No matching files",
                      detail: "Add files to organize copies or ask about text, PDFs and images. Luma remembers their locations on this Mac.")
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(items, id: \.self) { url in
                            HStack(spacing: 12) {
                                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 34, height: 34)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(url.lastPathComponent).font(TypeScale.label).lineLimit(1)
                                    Text(url.deletingLastPathComponent().path).captionStyle().lineLimit(1).truncationMode(.middle)
                                }
                                Spacer()
                                Button("Ask Luma") { store.attach([url]) }.disabled(store.working)
                                IconButton("magnifyingglass", "Reveal in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                                IconButton("xmark", "Remove from Luma", size: 13) { store.library.files.removeAll { $0 == url } }
                            }.padding(13).card()
                        }
                    }
                }
                Text("Removing a file here leaves the original in place.").captionStyle()
            }
        }.contentShape(Rectangle()).background(dropping ? Ink.selected : .clear)
            .dropDestination(for: URL.self) { urls, _ in
                store.remember(urls.filter(\.isFileURL)); return true
            } isTargeted: { dropping = $0 }
    }
}

@MainActor struct TaskRow: View {
    var store: Store
    var item: Todo
    var body: some View {
        HStack(spacing: 8) {
            IconButton(item.done ? "checkmark.circle.fill" : "circle", item.done ? "Reopen" : "Complete", size: 19) {
                store.toggle(item)
            }.foregroundStyle(item.done ? Ink.good : Ink.blue)
            Button { store.panel = .task(item) } label: {
                HStack {
                    Text(item.title).font(TypeScale.label).strikethrough(item.done).multilineTextAlignment(.leading).lineLimit(3)
                    Spacer(minLength: 10)
                    if let cadence = item.cadence { Image(systemName: "repeat").help(cadence.rawValue) }
                    if item.due != nil {
                        Label(item.dueText, systemImage: item.alert == true ? "bell" : "calendar")
                            .font(TypeScale.small).foregroundStyle(item.overdue ? Color.red : Ink.muted)
                    }
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
            if !item.done {
                if let id = item.workID, store.library.chats.contains(where: { $0.id == id }) {
                    Button(store.busy(id) ? "Working…" : "View work") { store.navigate(.chat(id)) }
                        .font(TypeScale.small).buttonStyle(.link)
                } else {
                    IconButton("sparkles", "Ask Luma to work on this task", size: 15) { store.panel = .delegate(item) }.foregroundStyle(Ink.blue)
                }
                IconButton("clock.arrow.circlepath", "Remind me in 10 minutes", size: 14) { store.snooze(item) }.foregroundStyle(Ink.muted)
            }
            IconButton("trash", "Delete task", size: 13) {
                store.ask("Delete “\(item.title)”?") { if store.canNotify { Alerts.cancel(item) }; store.library.tasks.removeAll { $0.id == item.id } }
            }.foregroundStyle(Ink.muted)
        }.padding(12).card(radius: 12)
    }
}
