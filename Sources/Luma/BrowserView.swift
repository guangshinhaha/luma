import SwiftUI
import WebKit

@MainActor struct WebPermission: View {
    let store: Store
    let request: String
    let plan: WebPlan
    @State private var remember = false
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(plan.targets.isEmpty ? "Search online" : "Visit public pages", systemImage: "globe").font(TypeScale.label).foregroundStyle(Ink.blue)
            ScrollView {
                Text(verbatim: plan.targets.isEmpty ? plan.goal : plan.targets.map(\.absoluteString).joined(separator: "\n"))
                    .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
            }.frame(height: 74).padding(12).card(radius: 10)
            if plan.targets.isEmpty {
                Text("Luma will send this query to DuckDuckGo, try Brave if needed, and visit relevant results.")
            } else {
                Text("Luma will open these links and may follow relevant links on the same site. No search query is needed.")
            }
            Text("Sites can see your IP address and browser activity. The model runs on this Mac. URLs, excerpts and answers are saved in this chat. Keep private data out of web requests.").captionStyle().fixedSize(horizontal: false, vertical: true)
            Toggle("Skip this review for future web requests", isOn: $remember)
            Text("Change this anytime in Briefing → Preferences.").captionStyle()
            HStack {
                Button("Go back") { store.panel = nil }
                Spacer()
                Button("Browse now") {
                    if remember { store.preferences.allowUnpromptedWeb = true }
                    store.panel = nil
                    store.send(request, approvedWeb: true)
                }.buttonStyle(Primary())
            }
        }.fixedSize(horizontal: false, vertical: true)
    }
}

@MainActor struct WebSurface: NSViewRepresentable {
    var agent: BrowserAgent
    func makeNSView(context: Context) -> WKWebView { agent.view }
    func updateNSView(_ nsView: WKWebView, context: Context) {}
}

@MainActor struct BrowserPanel: View {
    var store: Store
    var agent: BrowserAgent
    @State private var url = ""
    @State private var log = false
    @FocusState private var editing: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "globe").foregroundStyle(Ink.blue)
                Text("Browser").font(TypeScale.label)
                Spacer()
                IconButton("list.bullet.rectangle", "Show activity") { log.toggle() }
                    .popover(isPresented: $log) { Activity(report: agent.report) }
                IconButton("rectangle.compress.vertical", "Hide browser") { store.showBrowser = false }
                IconButton("xmark", "Stop and close browser", size: 13) { store.closeBrowser() }
            }.padding(.horizontal, 13).frame(height: 41)
            HStack(spacing: 2) {
                IconButton("chevron.left", "Back", size: 13) { agent.view.goBack() }.disabled(!agent.canGoBack || agent.automated)
                IconButton("chevron.right", "Forward", size: 13) { agent.view.goForward() }.disabled(!agent.canGoForward || agent.automated)
                HStack(spacing: 6) {
                    Image(systemName: "lock").font(.system(size: 11))
                    TextField("Public HTTPS address", text: $url).textFieldStyle(.plain)
                        .focused($editing).disabled(agent.automated).onSubmit {
                            let value = url.clean.contains("://") ? url.clean : "https://" + url.clean
                            guard let link = URL(string: value), WebPlan.accepts(link) else {
                                store.error = "Enter a public HTTPS URL."; return
                            }
                            editing = false
                            agent.manual(link)
                        }
                    if agent.busy { ProgressView().controlSize(.mini) }
                    else { IconButton("arrow.clockwise","Reload",size: 12) { agent.view.reload() }.disabled(agent.automated) }
                }.padding(.leading, 9).frame(height: 32).card(radius: 9)
            }.foregroundStyle(Ink.muted).padding(.horizontal, 9).padding(.bottom, 10)
            Divider()
            WebSurface(agent: agent).id(ObjectIdentifier(agent)).allowsHitTesting(!agent.automated)
                .overlay { if agent.automated { Color.black.opacity(0.001).onTapGesture { agent.takeOver() } } }
            Divider()
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Circle().fill(agent.automated ? Ink.blue : Ink.good).frame(width: 7, height: 7)
                    Text(agent.phase.rawValue).font(TypeScale.label)
                    Spacer()
                    if agent.automated {
                        Button("Take control") { agent.takeOver() }
                        Button("Stop") { store.stopWeb() }
                    } else {
                        IconButton("square.and.pencil", "Review form fields", size: 14) { store.panel = .form }.disabled(agent.busy || agent.address.isEmpty)
                        IconButton("bell", "Watch this page", size: 14) { store.panel = .watch(agent.address) }.disabled(agent.address.isEmpty)
                        Button("Read page") { store.readCurrent(agent) }.disabled(agent.busy || agent.address.isEmpty || store.generating != nil)
                        Button("Chat") { store.showBrowser = false }
                    }
                }
                Text(agent.status).captionStyle().lineLimit(3).fixedSize(horizontal: false, vertical: true)
            }.padding(14)
        }.background(Ink.rail)
            .onAppear { url = agent.address }
            .onChange(of: agent.address) { if !editing { url = agent.address } }
            .onExitCommand { if agent.automated { agent.takeOver() } else { store.showBrowser = false } }
    }
}

@MainActor struct Activity: View {
    var report: WebReport
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Browser activity").font(.headline)
            Text(report.date.formatted()).captionStyle()
            Divider()
            if report.history.isEmpty { Text("Waiting for a page…").captionStyle() }
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(Array(report.history.enumerated()), id: \.offset) { i, event in
                        HStack(alignment: .top) {
                            Text("\(i + 1)").foregroundStyle(Ink.blue)
                            Text(event).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                        }
                    }
                }
            }.frame(height: min(270, CGFloat(report.history.count * 70)))
        }.padding(18).frame(width: 360)
    }
}

@MainActor struct WebResults: View {
    var store: Store
    var report: WebReport
    @State private var log = false
    @State private var selected: UUID?
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !report.sources.isEmpty {
                Text("Sources").captionStyle()
                ForEach(Array(report.sources.enumerated()), id: \.element.id) { i, source in
                    VStack(alignment: .leading, spacing: 7) {
                        HStack(spacing: 10) {
                            Text(String(i + 1)).font(TypeScale.small).foregroundStyle(Ink.blue)
                                .frame(width: 23, height: 23).background(Ink.selected, in: Circle())
                            Button { store.openSource(source) } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(source.title).font(.system(size: 13, weight: .medium)).lineLimit(2).multilineTextAlignment(.leading)
                                    Text(source.address.host ?? "").captionStyle().lineLimit(1)
                                }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                            }.buttonStyle(.plain).help(source.address.absoluteString)
                            IconButton(selected == source.id ? "chevron.up" : "chevron.down", "Show source text", size: 11) {
                                selected = selected == source.id ? nil : source.id
                            }
                        }
                        if selected == source.id {
                            Text(source.excerpt).foregroundStyle(Ink.muted).lineSpacing(3).textSelection(.enabled)
                        }
                    }.padding(10).card(radius: 12)
                }
            }
            HStack {
                Button("View activity") { log.toggle() }.popover(isPresented: $log) { Activity(report: report) }
                if report.sources.isEmpty {
                    Button("Retry") { store.send("/web " + report.goal) }.disabled(store.generating != nil)
                }
            }.buttonStyle(.link).font(TypeScale.small)
        }
    }
}

@MainActor struct ChatWithBrowser: View {
    var store: Store
    var body: some View {
        GeometryReader { geo in
            let open = store.showBrowser && store.browser?.chatID == store.route.chatID
            HStack(spacing: 0) {
                if !open || geo.size.width > 835 {
                    Conversation(store: store).frame(maxWidth: .infinity)
                }
                if open, let agent = store.browser {
                    Divider()
                    BrowserPanel(store: store, agent: agent).id(ObjectIdentifier(agent))
                        .frame(width: geo.size.width > 835 ? geo.size.width * 0.49 : geo.size.width - 1)
                }
            }.frame(width: geo.size.width, height: geo.size.height)
        }
    }
}

@MainActor struct FieldReview: View {
    let agent: BrowserAgent
    var store: Store
    @State private var fields: [PageField] = []
    @State private var expected = ""
    @State private var error = ""
    @State private var loading = true
    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            Text(expected).font(TypeScale.small).foregroundStyle(Ink.blue).lineLimit(3).textSelection(.enabled)
            if loading { ProgressView().controlSize(.small) }
            else if fields.isEmpty {
                Text("No supported, empty text fields were found. You can continue directly on the page.")
            } else {
                Text("Check each value. The site can see what you fill immediately. Leave fields blank to skip them. Never include passwords, payment details or sensitive data.").fixedSize(horizontal: false, vertical: true)
                ScrollView {
                    VStack(alignment: .leading) {
                        ForEach($fields) { $field in
                            Text(field.label).font(TypeScale.small)
                            TextField("Skip", text: $field.value).textFieldStyle(.plain).padding(10).card(radius: 9)
                        }
                    }
                }.frame(height: min(250, CGFloat(fields.count * 74)))
                HStack {
                    Text("You'll review and submit on the site.").captionStyle()
                    Spacer()
                    Button("Fill fields") { apply() }.buttonStyle(Primary()).disabled(!fields.contains { !$0.value.clean.isEmpty })
                }
            }
            if !error.isEmpty { Text(error).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
        }.task {
            expected = agent.address
            do { fields = try await FormReview.inspect(agent) }
            catch { self.error = error.localizedDescription }
            loading = false
        }
    }
    func apply() {
        guard agent === store.browser, !agent.automated && store.webAllowed else { return }
        loading = true
        Task {
            defer { loading = false }
            do {
                let count = try await FormReview.run(view: agent.view, expected: expected, fields: fields)
                agent.status = "Filled " + count + " fields. Review the page before submitting."
                agent.report.history.append("Approved filling " + count + " fields on " + (URL(string: expected)?.host ?? "page"))
                store.panel = nil
            } catch { self.error = error.localizedDescription }
        }
    }
}
