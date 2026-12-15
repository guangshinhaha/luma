import SwiftUI
import AppKit
import UserNotifications

@main @MainActor struct LumaApp: App {
    @State private var store = CommandLine.arguments.contains(where: { ["--snapshot","--icon"].contains($0) }) ? Store(url: URL.temporaryDirectory.appending(path: UUID().uuidString + "/library.json")) : Store()
    @Environment(\.openWindow) private var openWindow
    init() {
        if CommandLine.arguments.contains("--icon") {
            let renderer = ImageRenderer(content: AppTile())
            if let data = renderer.nsImage?.tiffRepresentation,
               let png = NSBitmapImageRep(data: data)?.representation(using: .png, properties: [:]) {
                try! png.write(to: URL(fileURLWithPath: ".local/icon.png"))
            }
            exit(0)
        }
        if Bundle.main.bundleIdentifier != nil {
            UNUserNotificationCenter.current().delegate = NotificationPresenter.shared
        }
    }
    private func show(_ action: () -> Void) {
        openWindow(id: "luma")
        NSApp.activate(ignoringOtherApps: true)
        action()
    }
    var body: some Scene {
        Window("Luma", id: "luma") {
            Root(store: store)
                .frame(minWidth: 860, minHeight: 610)
                .preferredColorScheme(.light)
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in store.stopWeb(); store.stopLocal() }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1130, height: 766)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Chat") { show { store.newChat() } }.keyboardShortcut("n")
                Button("New Task") { show { store.panel = .task(Todo(title: "")) } }.keyboardShortcut("t")
                Button("New Note") { show { store.panel = .note(Note(title: "")) } }.keyboardShortcut("n", modifiers: [.command, .shift])
                Button("Attach Files…") { show { store.pick() } }.keyboardShortcut("o")
                Button("Search Luma") { show { store.panel = .search } }.keyboardShortcut("k")
            }
            CommandGroup(replacing: .appSettings) {
                Button("Settings…") { show { store.panel = .settings } }.keyboardShortcut(",")
            }
            CommandGroup(after: .sidebar) {
                Button("Toggle Sidebar") { store.sidebar.toggle() }.keyboardShortcut("s", modifiers: [.command, .control])
            }
            CommandGroup(replacing: .help) {
                Button("Luma Guide") { show { store.panel = .guide } }.keyboardShortcut("/", modifiers: [.command, .shift])
            }
        }
        MenuBarExtra("Luma", systemImage: "sun.max") {
            Button("Open Luma") { show {} }
            Button("New Chat") { show { store.newChat() } }
            Button("Briefing") { show { store.navigate(.briefing) } }
            Button("Work") { show { store.navigate(.work) } }
            Button("Quick Note…") { show { store.panel = .note(Note(title: "")) } }
            Button("Add Task…") { show { store.panel = .task(Todo(title: "")) } }
            Divider()
            ForEach(store.library.ordered.filter { !$0.done }.prefix(5)) { task in
                Button("○  " + String(task.title.prefix(38))) { show { store.panel = .task(task) } }
            }
            Divider()
            Button("Quit Luma") { NSApp.terminate(nil) }
        }
    }
}

@MainActor struct Root: View {
    @Bindable var store: Store
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        HStack(spacing: 0) {
            if store.sidebar {
                Sidebar(store: store).frame(width: Layout.rail)
                Rectangle().fill(Ink.rule).frame(width: 1)
            }
            ZStack(alignment: .top) {
                Ink.canvas
                switch store.route {
                case .home: Home(store: store)
                case .briefing: BriefingView(store: store).padding(.top, 52)
                case .work: WorkView(store: store).padding(.top, 52)
                case .chat: ChatWithBrowser(store: store).padding(.top, 55)
                default: Workspace(store: store).padding(.top, 52)
                }
                HStack(spacing: 6) {
                    if !store.sidebar {
                        IconButton("sidebar.left", "Show sidebar") { store.sidebar = true }.padding(.leading, 76)
                        IconButton("square.and.pencil", "New chat") { store.newChat() }
                    }
                    if let chat = store.chat {
                        Text(chat.title).font(TypeScale.label).lineLimit(1).padding(.leading, 6)
                        Spacer()
                        if let agent = store.browser, agent.chatID == chat.id {
                            Button { store.showBrowser.toggle() } label: {
                                Label(store.showBrowser ? "Chat" : "Browser", systemImage: store.showBrowser ? "bubble.left" : "globe")
                                    .font(TypeScale.small).padding(7)
                            }.buttonStyle(HoverStyle()).foregroundStyle(Ink.blue)
                        }
                        Menu { ChatActions(store: store, chat: chat) } label: {
                            Image(systemName: "ellipsis").frame(width: 30, height: 30)
                        }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("Chat options")
                    } else {
                        Spacer()
                        if store.route == .home {
                            if store.inboxCount > 0 {
                                Button { store.navigate(.briefing) } label: {
                                    Label("\(store.inboxCount) for you", systemImage: "sun.horizon")
                                        .font(TypeScale.small).padding(7).background(.white.opacity(0.6), in: Capsule())
                                }.buttonStyle(.plain)
                            }
                            Button { store.panel = .settings } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: "lock").font(.system(size: 12))
                                    Text("Local model").font(TypeScale.small)
                                }.padding(.horizontal, 9).padding(.vertical, 6)
                            }.buttonStyle(HoverStyle()).help("Privacy and model settings")
                        }
                    }
                }.foregroundStyle(Ink.muted).padding(.horizontal, 18).frame(height: 54)
                    .background(WindowDrag())
                if let notice = store.notice {
                    Text(notice).foregroundStyle(.white).padding(.horizontal, 14).padding(.vertical, 8).background(Ink.primary, in: Capsule()).padding(.top, 52)
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .ignoresSafeArea()
        .onAppear {
            store.startSecretary()
            let opener = openWindow
            NotificationPresenter.shared.receive { action, id in
                let item = store.library.tasks.first(where: { $0.id == id && !$0.done })
                if action == "COMPLETE", let item { store.toggle(item); return }
                if action == "SNOOZE", let item { store.snooze(item); return }
                opener(id: "luma")
                NSApp.activate(ignoringOtherApps: true)
                store.tick()
                if let id, store.library.chats.contains(where: { $0.id == id }) {
                    store.navigate(.chat(id))
                    return
                }
                store.navigate(.briefing)
                if let item { store.panel = .task(item) }
            }
            QuickAccess.shared.open = {
                opener(id: "luma")
                NSApp.activate(ignoringOtherApps: true)
                store.focus += 1
            }
            if UserDefaults.standard.bool(forKey: "quickAccess") && !QuickAccess.shared.setEnabled(true) {
                store.toast("⌘⇧Space is in use by another app")
            }
        }
        .foregroundStyle(Ink.primary).tint(Ink.blue)
        .sheet(item: $store.panel, onDismiss: {
            store.reviewing = nil
            store.focus += 1
        }) { panel in Sheet(store: store, panel: panel).preferredColorScheme(.light) }
        .alert("Luma", isPresented: Binding(get: { store.error != nil }, set: { if !$0 { store.error = nil } })) {
            Button("OK") { store.error = nil }
        } message: { Text(store.error ?? "") }
        .alert(store.confirmation ?? "", isPresented: Binding(get: { store.confirmation != nil }, set: { if !$0 { store.confirmation = nil } })) {
            Button("Cancel", role: .cancel) { store.confirmed = nil }
            Button("Delete", role: .destructive) { store.confirmed?(); store.confirmed = nil }
        }
        #if DEBUG
        .onAppear { if CommandLine.arguments.contains("--snapshot") { snapshots(store) } }
        #endif
    }
}

struct WindowDrag: NSViewRepresentable {
    class Drag: NSView {
        override var mouseDownCanMoveWindow: Bool { true }
        override func mouseDown(with event: NSEvent) {
            if event.clickCount == 2 { window?.zoom(nil) } else { window?.performDrag(with: event) }
        }
    }
    func makeNSView(context: Context) -> NSView { Drag() }
    func updateNSView(_ nsView: NSView, context: Context) {}
}

@MainActor struct Sidebar: View {
    var store: Store
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Spacer()
                IconButton("sidebar.left", "Hide sidebar") { store.sidebar = false }.foregroundStyle(Ink.muted)
            }.padding(.trailing, 1).frame(height: 50)
            HStack(spacing: 9) {
                Bloom(size: 31)
                Text("Luma").font(.system(size: 23, weight: .semibold, design: .rounded)).tracking(-0.7)
            }.padding(.leading, 9).padding(.top, 4).padding(.bottom, 22)
            Button { store.newChat() } label: {
                HStack(spacing: 10) {
                    Image(systemName: "square.and.pencil").font(.system(size: 16, weight: .medium)).frame(width: 20)
                    Text("New chat").font(TypeScale.label)
                    Spacer()
                    Text("⌘N").font(TypeScale.small).opacity(0.8)
                }.padding(.horizontal, 12).frame(height: 39)
            }.buttonStyle(HoverStyle(fill: .white.opacity(0.09))).foregroundStyle(.white)
                .background(Ink.accent, in: RoundedRectangle(cornerRadius: Layout.pill))
                .shadow(color: Ink.blue.opacity(0.18), radius: 4, y: 2).padding(.bottom, 10)
            row("magnifyingglass", "Search", shortcut: "⌘K") { store.panel = .search }
            row("sun.horizon", "Briefing", .briefing, shortcut: store.inboxCount > 0 ? String(store.inboxCount) : "") { store.navigate(.briefing) }
            row("tray.full", "Work", .work, shortcut: store.workUnread > 0 ? String(store.workUnread) : "") { store.navigate(.work) }
            row("checkmark.circle", "Tasks", .tasks, shortcut: count) { store.navigate(.tasks) }
            row("note.text", "Notes", .notes) { store.navigate(.notes) }
            row("folder", "Files", .files) { store.navigate(.files) }
            if let id = store.webJob, id != store.route.chatID {
                row("globe", "Web task", shortcut: "Live") { store.navigate(.chat(id)); store.showBrowser = true }
            }
            Divider().padding(.horizontal, 8).padding(.vertical, 17)
            Text("Recent chats").captionStyle().padding(.horizontal, 12).padding(.bottom, 8)
            ScrollView {
                LazyVStack(spacing: 2) {
                    if store.library.chats.isEmpty {
                        Text("Your chats will appear here.").font(.system(size: 12)).foregroundStyle(Ink.faint)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 12).padding(.vertical, 6)
                    }
                    ForEach(store.library.recent) { chat in
                        Button { store.navigate(.chat(chat.id)) } label: {
                            HStack(spacing: 7) {
                                if chat.pinned { Image(systemName: "pin.fill").foregroundStyle(Ink.blue).font(.caption) }
                                Text(chat.title).lineLimit(1)
                                Spacer(minLength: 0)
                                if store.busy(chat.id) { ProgressView().controlSize(.mini) }
                            }.padding(.horizontal, 12).frame(height: 33)
                        }.buttonStyle(HoverStyle()).background(store.route == .chat(chat.id) ? Ink.selected : .clear, in: RoundedRectangle(cornerRadius: 9))
                            .contextMenu { ChatActions(store: store, chat: chat) }
                    }
                }
            }
            row("questionmark.circle", "Luma guide") { store.panel = .guide }
            Divider().padding(.horizontal, 7).padding(.vertical, 8)
            Button { store.panel = .settings } label: {
                HStack(spacing: 10) {
                    Text(String(store.library.name.prefix(1)).uppercased()).font(TypeScale.label).foregroundStyle(Ink.blue)
                        .frame(width: 32, height: 32).background(Color(0xDFE8FF), in: Circle())
                    Text(store.library.name).font(TypeScale.label).lineLimit(1)
                    Spacer()
                    Image(systemName: "gearshape").font(.system(size: 16)).foregroundStyle(Ink.muted)
                }.padding(8)
            }.buttonStyle(HoverStyle()).help("Settings")
        }.padding(.horizontal, 13).padding(.bottom, 12).background(Ink.rail)
    }
    var count: String {
        let n = store.library.tasks.filter { !$0.done }.count
        return n > 0 ? String(n) : ""
    }
    func row(_ icon: String, _ title: String, _ route: Route? = nil, shortcut: String = "", action: @escaping () -> Void) -> some View {
        let selected = store.route == route
        return Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon).font(.system(size: 16)).frame(width: 20).foregroundStyle(selected ? Ink.blue : Ink.muted)
                Text(title).font(TypeScale.label)
                Spacer()
                Text(shortcut).font(TypeScale.small).foregroundStyle(Ink.faint)
            }.frame(height: 39).padding(.horizontal, 12)
        }.buttonStyle(HoverStyle()).foregroundStyle(selected ? Ink.blue : Ink.primary)
            .background(selected ? Ink.selected : .clear, in: RoundedRectangle(cornerRadius: 10))
    }
}

@MainActor struct ChatActions: View {
    var store: Store
    var chat: Chat
    var body: some View {
        Button(chat.pinned ? "Unpin" : "Pin") { store.pin(chat) }
        Button("Rename…") { store.panel = .rename(chat) }
        Button("Export…") {
            store.export(chat.messages.map { "## " + ($0.user ? "You" : "Luma") + "\n\n" + $0.text }.joined(separator: "\n\n"), title: chat.title)
        }
        Divider()
        Button("Delete…", role: .destructive) { store.remove(chat) }
    }
}
