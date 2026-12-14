import SwiftUI

extension WorkProvider {
    var color: Color {
        switch self {
        case .google: return Color(0xC75245)
        case .microsoft: return Ink.blue
        case .mail: return Color(0x2586BF)
        case .published: return Color(0x8059B7)
        case .github: return Ink.primary
        case .sample: return Ink.good
        }
    }
    var symbol: some View {
        Image(systemName:icon).font(.system(size:18,weight:.medium)).foregroundStyle(color)
            .frame(width:38,height:38).background(color.opacity(0.10),in:RoundedRectangle(cornerRadius:11))
    }
}

@MainActor struct WorkView: View {
    var store: Store
    @State private var sources = false
    @State private var filter: WorkKind?
    @State private var query = ""
    var body: some View {
        let setup = sources || store.connections.isEmpty
        VStack(alignment:.leading,spacing:17) {
            HStack {
                Text("Work").font(TypeScale.display(35))
                Spacer()
                if !store.connections.isEmpty {
                    Picker("View",selection:$sources) {
                        Text("Inbox").tag(false)
                        Text("Connections").tag(true)
                    }.pickerStyle(.segmented).labelsHidden().frame(width:200)
                }
                if !setup {
                    IconButton("arrow.clockwise", "Refresh connections") { store.refreshWork(now:Date(),force:true) }
                        .disabled(!store.online || !store.workBusy.isEmpty)
                    Button("Brief me") { store.send("/work") }.buttonStyle(Primary()).disabled(store.workItems.isEmpty || store.generating != nil)
                }
            }
            if !store.online { Label("Refresh and sign-in paused in Settings",systemImage:"pause.circle").captionStyle() }
            if setup { connections } else { inbox }
        }.padding(.horizontal,34).padding(.top,12).padding(.bottom,14).frame(maxWidth:900)
            .onChange(of:store.connections.count) { old, new in
                if new > old { sources = false; query = ""; filter = nil }
            }
    }
    var connections: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:12) {
                HStack {
                    Label("Read-only connections",systemImage:"lock").font(TypeScale.label)
                    Spacer()
                    if !store.connections.contains(where: { $0.provider == .sample }) {
                        Button("Try sample inbox") {
                            do { try store.addConnection(WorkConnection(provider:.sample,kinds:Set(WorkProvider.sample.kinds))) }
                            catch { store.error = error.localizedDescription }
                        }.buttonStyle(.link)
                    }
                }
                Text("Bring mail, meetings, tasks and files into one inbox. Luma can suggest follow-ups and draft replies on this Mac. You decide which accounts refresh automatically.")
                    .foregroundStyle(Ink.muted).lineSpacing(3).fixedSize(horizontal:false,vertical:true).padding(.bottom,4)
                ForEach(WorkProvider.allCases.filter { provider in provider != .sample || store.connections.contains(where: { $0.provider == .sample }) }) { provider in
                    let connection = store.connections.first { $0.provider == provider }
                    HStack(alignment:.center,spacing:13) {
                        provider.symbol
                        VStack(alignment:.leading,spacing:5) {
                            Text(provider.rawValue).font(TypeScale.label)
                            if let connection {
                                Text(connection.repository ?? provider.kinds.filter(connection.kinds.contains).map(\.rawValue).joined(separator:" · ")).captionStyle().lineLimit(2)
                                if let error = store.workErrors[provider] {
                                    Text(error).font(TypeScale.small).foregroundStyle(.red).fixedSize(horizontal:false,vertical:true)
                                } else if let time = store.workChecked[provider] {
                                    Text("Updated " + time.formatted(date:.omitted,time:.shortened) + (connection.automatic ? " · Every 15 min" : " · Manual")).captionStyle()
                                } else { Text("Use Refresh to load items").captionStyle() }
                            } else {
                                Text(provider.subtitle).captionStyle().fixedSize(horizontal:false,vertical:true)
                            }
                        }
                        Spacer()
                        if let connection {
                            if store.workBusy.contains(provider) { ProgressView().controlSize(.small) }
                            Menu {
                                Button("Refresh now") { store.refreshConnection(connection,force:true) }.disabled(!store.online || store.workBusy.contains(provider))
                                if provider != .sample {
                                    Button(connection.automatic ? "Use manual refresh" : "Refresh every 15 min") {
                                        if let i = store.connections.firstIndex(where: { $0.provider == provider }) {
                                            store.connections[i].automatic.toggle()
                                        }
                                    }
                                }
                                Button("Disconnect…",role:.destructive) {
                                    store.ask("Remove \(provider.rawValue) and its local access? Existing chats, tasks and provider permissions are kept.") {
                                        do { try store.disconnect(provider) }
                                        catch { store.error = error.localizedDescription }
                                    }
                                }
                            } label: { Label("Connected",systemImage:"checkmark.circle").foregroundStyle(Ink.good) }.fixedSize()
                        } else {
                            Button("Connect…") { store.panel = .connect(provider) }.disabled(!store.online)
                        }
                    }.padding(15).card()
                }
                Text("Direct Google and Microsoft connections use your own app registration. To try an existing account without a registration, connect Apple Mail or use Apple Calendar in Settings.").captionStyle().fixedSize(horizontal:false,vertical:true)
            }.padding(.bottom,22)
        }
    }
    var inbox: some View {
        let items = store.workItems.filter { (filter == nil || $0.kind == filter) && $0.summary.matches(query) }
            .sorted(by:WorkItem.prioritize)
        return VStack(alignment:.leading,spacing:14) {
            HStack {
                HStack {
                    Image(systemName:"magnifyingglass").foregroundStyle(Ink.faint)
                    TextField("Search loaded items",text:$query).textFieldStyle(.plain)
                    if !query.isEmpty { IconButton("xmark.circle.fill","Clear",size:13) { query = "" } }
                }.padding(.horizontal,12).frame(height:36).card(radius:10)
                Picker("Source",selection:$filter) {
                    Text("All items").tag(nil as WorkKind?)
                    ForEach(WorkKind.allCases) { kind in Text(kind.rawValue).tag(Optional(kind)) }
                }.labelsHidden().frame(width:120)
            }
            if !store.workErrors.isEmpty {
                Button { sources = true } label: {
                    Label("A connection needs attention. Review connections",systemImage:"exclamationmark.triangle")
                }.buttonStyle(.link)
            }
            if !store.workBusy.isEmpty {
                HStack { ProgressView().controlSize(.small); Text("Refreshing " + store.workBusy.map(\.rawValue).sorted().joined(separator:", ") + "…").captionStyle() }
            } else {
                HStack {
                    Text("\(items.count) loaded · Read only").captionStyle()
                    Spacer()
                    if !store.workItems.isEmpty {
                        Button("Ask about work") { store.navigate(.home); store.draft = "/askwork " + query; store.focus += 1 }
                            .font(TypeScale.small).buttonStyle(.link).disabled(store.generating != nil)
                    }
                    if store.connections.contains(where: { $0.provider == .sample }) { Label("Includes sample data", systemImage:"rectangle.stack").captionStyle() }
                }
            }
            ScrollView {
                LazyVStack(alignment:.leading,spacing:10) {
                    if items.isEmpty && store.workBusy.isEmpty {
                        Text(query.isEmpty ? "No items loaded. Refresh your sources or adjust the filters." : "No matching work items.").foregroundStyle(Ink.muted).padding(.vertical,26)
                    }
                    ForEach(items) { item in
                        Button { store.panel = .workItem(item.id) } label: {
                            HStack(alignment:.top,spacing:12) {
                                Image(systemName:item.kind.icon).foregroundStyle(item.provider.color).frame(width:31,height:31)
                                    .background(item.provider.color.opacity(0.09),in:RoundedRectangle(cornerRadius:9))
                                VStack(alignment:.leading,spacing:5) {
                                    HStack(spacing:7) {
                                        if item.unread { Circle().fill(Ink.blue).frame(width:6,height:6) }
                                        Text(item.title).font(TypeScale.label).lineLimit(2).multilineTextAlignment(.leading)
                                        Spacer()
                                        if let date = item.date { Text(date.formatted(date:.abbreviated,time:item.allDay ? .omitted : .shortened)).captionStyle().fixedSize() }
                                    }
                                    Text(item.label).captionStyle().lineLimit(1)
                                    if !item.preview.isEmpty { Text(item.preview).foregroundStyle(Ink.muted).lineLimit(2).multilineTextAlignment(.leading) }
                                    if item.kind == .mail && item.task != nil {
                                        Label("Possible follow-up", systemImage:"sparkles").font(TypeScale.small).foregroundStyle(Ink.blue)
                                    }
                                }
                            }.padding(14).card(radius:13).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }
                }.padding(.bottom,22)
            }
        }
    }
}

@MainActor struct WorkItemView: View {
    let store: Store
    let item: WorkItem
    @State private var instruction = ""
    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            Label(item.label,systemImage:item.kind.icon).captionStyle().lineLimit(2)
            Text(item.title).font(.system(size:18,weight:.semibold)).lineLimit(4).textSelection(.enabled)
            if let date = item.date { Text(date.formatted(date:.complete,time:item.allDay ? .omitted : .shortened)).captionStyle() }
            if !item.preview.isEmpty {
                ScrollView { Text(verbatim:item.preview).frame(maxWidth:.infinity,alignment:.leading).textSelection(.enabled).lineSpacing(4) }.frame(height:135)
            }
            Divider()
            TextField(item.kind == .mail ? "Optional direction, e.g. Ask for both dates" : "What would you like to know?",text:$instruction,axis:.vertical)
                .textFieldStyle(.plain).lineLimit(1...3).padding(10).card(radius:10)
            Text("Drafts run locally from the available preview. Verify people, dates and commitments before using a reply. Saved chats and tasks remain on this Mac after disconnecting.").captionStyle().fixedSize(horizontal:false,vertical:true)
            HStack {
                if let url = item.link { Button("Open source ↗") { NSWorkspace.shared.open(url) }.disabled(!store.online) }
                Spacer()
                Button("Add task") {
                    let task = item.task ?? Todo(title:"Review " + item.title)
                    if store.library.tasks.contains(where: { Secretary.normalize($0.title) == Secretary.normalize(task.title) }) {
                        store.panel = nil
                        store.toast("Already in Tasks")
                    } else {
                        store.upsert(task)
                        store.panel = nil
                        store.toast("Added to Tasks")
                    }
                }
                Button(item.kind == .mail ? "Draft reply" : "Ask Luma") {
                    store.draftWork(item,reply:item.kind == .mail,instruction:instruction)
                }.buttonStyle(Primary()).disabled(store.working || store.generating != nil)
            }
        }
    }
}

@MainActor struct ConnectWorkView: View {
    let store: Store
    let provider: WorkProvider
    @State private var selected: Set<WorkKind> = [.mail]
    @State private var id = ""
    @State private var secret = ""
    @State private var tenant = ""
    @State private var repository = "swiftlang/swift"
    @State private var calendarURL = ""
    @State private var holidays = true
    @State private var automatic = false
    @State private var issue = ""
    @State private var session: OAuthSession?
    @State private var work: Task<Void,Never>?

    var connection: WorkConnection {
        WorkConnection(provider:provider, kinds:provider.oauth ? selected : Set(provider.kinds), automatic:automatic,
                       repository:provider == .github ? repository.clean : nil, holidayExample:provider == .published ? holidays : nil)
    }
    var client: OAuthClient {
        OAuthClient(source:connection,clientID:id.clean,secret:provider == .google ? secret.clean : nil,tenant:tenant.clean.isEmpty ? "common" : tenant.clean)
    }
    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            HStack {
                provider.symbol
                Text(provider.subtitle).font(TypeScale.label)
            }
            if provider.oauth {
                Text("Choose read-only access").font(TypeScale.label)
                HStack(spacing:14) {
                    ForEach(provider.kinds) { kind in
                        Toggle(kind.rawValue,isOn:Binding(get: { selected.contains(kind) },set: { value in
                            if value { selected.insert(kind) } else { selected.remove(kind) }
                        }))
                    }
                }
                Text("Luma loads recent mail headers and previews, a week of events, open task titles or file listings. Some service permissions allow broader reading than Luma uses.")
                    .captionStyle().fixedSize(horizontal:false,vertical:true)
                Divider()
                if provider == .google {
                    HStack {
                        Text("Desktop OAuth client").font(TypeScale.label)
                        Spacer()
                        Button("Import client JSON…") { importGoogle() }
                    }
                    TextField("Client ID ending in .apps.googleusercontent.com",text:$id)
                    SecureField("Desktop client secret",text:$secret)
                } else {
                    Text("Microsoft Entra public client").font(TypeScale.label)
                    TextField("Application (client) ID",text:$id)
                    TextField("Tenant ID or common",text:$tenant)
                    Text("Register a mobile and desktop application with the redirect URI http://localhost. No client secret is needed.").captionStyle().fixedSize(horizontal:false,vertical:true)
                }
                Link("Registration and permissions guide ↗",destination:URL(string:"https://github.com/guangshinhaha/luma/blob/main/Docs/Connections.md")!)
                Text("Sign in with your default browser. Your organization may require admin consent. Connection credentials are saved in Keychain.").captionStyle().fixedSize(horizontal:false,vertical:true)
            } else if provider == .published {
                Picker("Source",selection:$holidays) {
                    Text("US holidays · Google").tag(true)
                    Text("Published ICS link").tag(false)
                }.pickerStyle(.segmented).labelsHidden()
                if !holidays {
                    SecureField("Published Google or Outlook HTTPS link", text:$calendarURL)
                    Text("Use an already published calendar you have permission to read. Keep private calendars private. Custom links are stored in Keychain.").captionStyle().fixedSize(horizontal:false,vertical:true)
                }
                Text("Loads up to 80 dated events for the next 90 days. For recurring series, connect your Google or Microsoft account instead.").captionStyle().fixedSize(horizontal:false,vertical:true)
            } else if provider == .github {
                Text("Public repository").font(TypeScale.label)
                TextField("owner/repository",text:$repository)
                Text("Luma will send the repository name to GitHub’s public API and load recent open issues. No login or access token is needed.").captionStyle().fixedSize(horizontal:false,vertical:true)
            } else if provider == .mail {
                Text("This opens Mail and asks macOS for permission to control it. Luma reads only sender, subject, time and read status for up to 12 messages from Mail’s combined inbox. It never sends a message or changes read status.").fixedSize(horizontal:false,vertical:true)
                Text("Set up your Google or Exchange account in Apple Mail first. macOS calls this permission Automation.").captionStyle().fixedSize(horizontal:false,vertical:true)
            }
            Toggle("Refresh every 15 minutes while Luma is running",isOn:$automatic)
            Text("Loaded items stay in memory. Titles may appear in local briefings, tasks or chats.").captionStyle().fixedSize(horizontal:false,vertical:true)
            if !issue.isEmpty { Text(issue).font(TypeScale.small).foregroundStyle(.red).fixedSize(horizontal:false,vertical:true) }
            HStack {
                if session != nil { ProgressView().controlSize(.small); Text("Waiting for browser sign-in…").captionStyle() }
                Spacer()
                Button("Cancel") { cancel(); store.panel = nil }.buttonStyle(.plain).padding(.trailing,8)
                Button(provider.oauth ? "Sign in…" : "Connect") { connect() }
                    .buttonStyle(Primary()).disabled(session != nil || !connection.valid || (provider.oauth && !client.valid))
            }
        }.textFieldStyle(.roundedBorder)
        .onDisappear { cancel(); secret = "" }
    }
    func importGoogle() {
        let picker = NSOpenPanel()
        picker.allowedContentTypes = [.json]
        picker.allowsMultipleSelection = false
        guard picker.runModal() == .OK, let url = picker.url else { return }
        guard let size = try? url.resourceValues(forKeys:[.fileSizeKey]).fileSize, size < 100_000,
              let data = try? Data(contentsOf:url), let json = try? JSONSerialization.jsonObject(with:data) as? [String:Any],
              let installed = json["installed"] as? [String:Any], let identifier = installed["client_id"] as? String,
              let value = installed["client_secret"] as? String else {
            issue = "Choose the JSON for a Desktop app OAuth client."
            return
        }
        id = identifier
        secret = value
        issue = ""
    }
    func connect() {
        issue = ""
        let config = connection
        let selectedClient = client
        if !provider.oauth {
            do { try store.addConnection(config, feed:calendarURL); store.panel = nil }
            catch { issue = error.localizedDescription }
            return
        }
        let login = OAuthSession()
        session = login
        work = Task {
            defer { session = nil }
            do {
                let token = try await login.begin(selectedClient)
                try Task.checkCancellation()
                try store.addConnection(config,token:token)
                store.panel = nil
            } catch {
                if !Task.isCancelled { issue = error.localizedDescription }
            }
        }
    }
    func cancel() {
        work?.cancel()
        session?.cancel()
    }
}
