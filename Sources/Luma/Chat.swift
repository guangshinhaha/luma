import SwiftUI

@MainActor struct Home: View {
    var store: Store
    @State private var dropping = false
    static let lake = Bundle.main.url(forResource: "Lake", withExtension: "png").flatMap(NSImage.init(contentsOf:))
    var body: some View {
        GeometryReader { geo in
            ZStack {
                if let lake = Self.lake {
                    Image(nsImage: lake).resizable().frame(width: geo.size.width, height: geo.size.height)
                }
                VStack(spacing: 0) {
                    Spacer(minLength: 54)
                    Bloom(size: geo.size.height < 680 ? 57 : 72)
                        .shadow(color: Ink.blue.opacity(0.15), radius: 10, y: 4)
                    TimelineView(.periodic(from: .now, by: 60)) { time in
                        let hour = Calendar.current.component(.hour, from: time.date)
                        let greeting = hour < 12 ? "Good morning" : hour < 18 ? "Good afternoon" : "Good evening"
                        Text("\(greeting), \(store.library.name)")
                            .font(TypeScale.display(geo.size.width < 730 ? 37 : 44)).tracking(-1.3)
                            .lineLimit(1).minimumScaleFactor(0.6)
                    }.padding(.top, 15).padding(.bottom, 28)
                    Composer(store: store)
                    suggestions.padding(.top, 18).disabled(store.working || store.generating != nil)
                    Spacer(minLength: 12)
                    Color.clear.frame(height: geo.size.height * 0.205)
                }.padding(.horizontal, 40).frame(maxWidth: Layout.column + 80)
            }.frame(width: geo.size.width, height: geo.size.height)
        }.overlay { if dropping { RoundedRectangle(cornerRadius: 20).stroke(Ink.blue, style: StrokeStyle(lineWidth: 3, dash: [8])).padding(8) } }
        .dropDestination(for: URL.self) { urls, _ in
            store.attach(urls.filter(\.isFileURL)); return true
        } isTargeted: { dropping = $0 }
    }
    @ViewBuilder var suggestions: some View {
        HStack(spacing: 10) {
            if !store.draft.clean.isEmpty {
                Text("Return to send   ·   Shift + Return for a new line")
                    .font(TypeScale.small).foregroundStyle(Ink.muted)
                    .padding(.horizontal, 14).frame(height: 36).background(.white.opacity(0.74), in: Capsule())
            } else if store.attachments.isEmpty {
                suggestion("calendar", "Plan my day", Ink.blue) { store.send("Plan my day") }
                suggestion("doc.text", "Summarize a file", Color(0x8256CC)) { store.pick(summarize: true) }
                suggestion("pencil.line", "Take a note", Color(0xBC712D)) { store.panel = .note(Note(title: "")) }
            } else {
                suggestion("doc.text", "Summarize", Ink.blue) { store.send("Summarize the attached material in five concise bullet points.") }
                suggestion("checklist", "Action items", Color(0x8256CC)) { store.send("Extract action items and any stated owners and dates. Do not invent missing details.") }
                suggestion("envelope", "Draft email", Color(0xBC712D)) { store.send("Write a concise email sharing the key points in the attached material. Return only the draft.") }
            }
        }
    }

    func suggestion(_ icon: String, _ title: String, _ color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: icon).font(.system(size: 14, weight: .medium)).foregroundStyle(color)
                Text(title).font(.system(size: 13, weight: .medium)).lineLimit(1)
            }.padding(.horizontal, 14).frame(height: 36)
        }.buttonStyle(HoverStyle(fill: .white.opacity(0.7), radius: 20))
            .background(.white.opacity(0.78), in: Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(0.85))).shadow(color: Ink.primary.opacity(0.055), radius: 5, y: 2)
    }
}

@MainActor struct Composer: View {
    @Bindable var store: Store
    @FocusState private var focused: Bool
    @State private var sources = false
    @State private var actions = false

    func option(_ icon: String, _ name: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: icon).frame(width: 19).foregroundStyle(Ink.blue)
                Text(name).lineLimit(1)
                Spacer()
            }.frame(height: 32).padding(.horizontal, 9)
        }.buttonStyle(HoverStyle(radius: 7))
    }

    var sourcePicker: some View {
        VStack(alignment: .leading, spacing: 2) {
            option("paperclip", "Choose files…") {
                sources = false
                DispatchQueue.main.async { store.pick() }
            }
            if !store.library.notes.isEmpty || !store.library.files.isEmpty {
                Divider()
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(store.library.notes) { note in
                            option("note.text", note.title) {
                                sources = false
                                store.attachments.append(Attachment(title: note.title, content: note.body))
                            }
                        }
                        ForEach(store.library.files, id: \.self) { url in
                            option("doc", url.lastPathComponent) { sources = false; store.attach([url]) }
                        }
                    }
                }.frame(height: min(240, CGFloat(store.library.files.count + store.library.notes.count) * 34))
            }
        }.padding(8).frame(width: 240)
    }

    var actionPicker: some View {
        VStack(spacing: 2) {
            ForEach([["calendar", "Plan my day", "/today"], ["plus.circle", "Add a task", "/task "], ["pencil.line", "Save a note", "/note "], ["checklist", "Show open tasks", "/tasks"], ["note.text", "List notes", "/notes"]], id: \.self) { row in
                option(row[0], row[1]) {
                    actions = false
                    store.draft = row[2] + (row[2].hasSuffix(" ") ? store.draft : "")
                    focused = true
                }
            }
        }.padding(8).frame(width: 210)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !store.attachments.isEmpty {
                ScrollView(.horizontal) {
                    HStack {
                        ForEach(store.attachments) { source in
                            HStack(spacing: 4) {
                                Image(systemName: "doc.text")
                                Text(source.title).lineLimit(1).frame(maxWidth: 180)
                                IconButton("xmark", "Remove attachment", size: 10) { store.attachments.removeAll { $0.id == source.id } }
                            }.padding(.leading, 9).font(TypeScale.small).background(Ink.rail, in: RoundedRectangle(cornerRadius: 8))
                        }
                    }
                }.scrollIndicators(.hidden).frame(height: 32)
                if store.attachments.contains(where: { $0.content.count > 12000 / store.attachments.count }) {
                    Text("Using the first \(12000 / store.attachments.count) characters per source.").captionStyle()
                }
            }
            TextField("", text: $store.draft, axis: .vertical)
                .accessibilityLabel("Ask Luma anything")
                .textFieldStyle(.plain).font(.system(size: 17))
                .background(alignment: .leading) {
                    if store.draft.isEmpty { Text("Ask Luma anything…").font(.system(size: 17)).foregroundStyle(Ink.faint) }
                }
                .lineLimit(1...5).focused($focused).padding(.leading, 5).padding(.top, 5)
                .onKeyPress(.return, phases: .down) { press in
                    if press.modifiers.contains(.shift) {
                        if let editor = NSApp.keyWindow?.firstResponder as? NSTextView {
                            editor.insertText("\n", replacementRange: editor.selectedRange())
                        } else {
                            store.draft.append("\n")
                        }
                        return .handled
                    }
                    if store.canSend { store.send() }
                    return .handled
                }
            Spacer(minLength: 2).frame(height: store.route == .home ? 10 : 0)
            HStack(spacing: 6) {
                Button { sources = true } label: {
                    Image(systemName: "plus").font(.system(size: 17, weight: .medium))
                        .frame(width: 32, height: 32).background(Ink.rail, in: Circle())
                }.buttonStyle(HoverStyle(radius: 16)).disabled(store.working || store.attachments.count >= 5)
                    .accessibilityLabel("Attach files or notes").help("Attach files or notes")
                    .popover(isPresented: $sources, arrowEdge: .bottom) { sourcePicker }
                Button { actions = true } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "bolt").font(.system(size: 14))
                        Text("Actions").font(.system(size: 13, weight: .medium))
                        Image(systemName: "chevron.down").font(.system(size: 10, weight: .medium))
                    }.padding(.horizontal, 8).frame(height: 32)
                }.buttonStyle(HoverStyle())
                    .popover(isPresented: $actions, arrowEdge: .bottom) { actionPicker }
                Spacer()
                if store.working { ProgressView().controlSize(.small) }
                if let id = store.generating, id != store.route.chatID {
                    Button("View response") { store.navigate(.chat(id)) }.buttonStyle(.plain).captionStyle()
                }
                Button { if store.generating != nil { store.stop() } else { store.send() } } label: {
                    Image(systemName: store.generating == nil ? "arrow.up" : "stop.fill")
                        .font(.system(size: store.generating == nil ? 18 : 13, weight: .semibold))
                        .foregroundStyle(.white).frame(width: 35, height: 35).background(Ink.accent, in: Circle())
                }.buttonStyle(.plain).disabled(!store.canSend && store.generating == nil)
                    .help(store.generating == nil ? "Send (Return)" : "Stop generating")
                    .accessibilityLabel(store.generating == nil ? "Send" : "Stop")
            }.foregroundStyle(Ink.muted)
        }.padding(15)
            .background(.white, in: RoundedRectangle(cornerRadius: 22))
            .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(Ink.primary.opacity(0.08)))
            .shadow(color: Ink.primary.opacity(0.09), radius: 18, y: 7)
            .shadow(color: Ink.primary.opacity(0.045), radius: 3, y: 1)
            .onAppear { focused = true }.onChange(of: store.focus) { focused = true }
    }
}

@MainActor struct Conversation: View {
    var store: Store
    @State private var atEnd = true
    var body: some View {
        VStack(spacing: 0) {
            Divider()
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 26) {
                        ForEach(store.chat?.messages ?? []) { message in
                            Bubble(store: store, message: message)
                        }
                        if store.generating == store.route.chatID {
                            HStack(alignment: .top, spacing: 12) {
                                Bloom(size: 26)
                                if store.partial.isEmpty {
                                    HStack(spacing: 9) {
                                        ProgressView().controlSize(.small)
                                        Text("Working on this Mac…").foregroundStyle(Ink.muted)
                                    }.padding(.top, 4)
                                }
                                else { Text(store.partial).font(TypeScale.body).lineSpacing(5).textSelection(.enabled) }
                            }
                        }
                        Color.clear.frame(height: 1).id("end")
                            .onAppear { atEnd = true }
                            .onDisappear { atEnd = false }
                    }.padding(.top, 30).frame(maxWidth: Layout.column).frame(maxWidth: .infinity).padding(.horizontal, 38)
                }.onAppear { proxy.scrollTo("end", anchor: .bottom) }
                    .onChange(of: store.route) { proxy.scrollTo("end", anchor: .bottom) }
                    .onChange(of: store.chat?.messages.last?.id) {
                        if atEnd || store.chat?.messages.last?.user == true { proxy.scrollTo("end", anchor: .bottom) }
                    }
                    .onChange(of: store.partial) {
                        if atEnd && store.generating == store.route.chatID { proxy.scrollTo("end", anchor: .bottom) }
                    }
                    .overlay(alignment: .bottom) {
                        if !atEnd {
                            IconButton("arrow.down", "Latest message") { proxy.scrollTo("end", anchor: .bottom) }
                                .background(.white, in: Circle()).shadow(color: Ink.rule, radius: 5).padding(6)
                        }
                    }
            }
            Composer(store: store).frame(maxWidth: Layout.column).padding(.horizontal, 38).padding(.top, 10)
            Text("Luma runs locally and can make mistakes. Check important details.").captionStyle().padding(.vertical, 12)
        }.dropDestination(for: URL.self) { urls, _ in store.attach(urls.filter(\.isFileURL)); return true }
    }
}

@MainActor struct Bubble: View {
    var store: Store
    let message: Message
    var body: some View {
        if message.user {
            HStack {
                Spacer(minLength: 44)
                VStack(alignment: .trailing, spacing: 6) {
                    ForEach(Array(message.sources.enumerated()), id: \.offset) { _, name in Label(name, systemImage: "paperclip").captionStyle() }
                    Text(message.text).textSelection(.enabled).font(TypeScale.body).lineSpacing(4)
                }.padding(.horizontal, 16).padding(.vertical, 12).background(Ink.selected, in: RoundedRectangle(cornerRadius: 17))
            }
        } else {
            HStack(alignment: .top, spacing: 12) {
                Bloom(size: 27)
                VStack(alignment: .leading, spacing: 10) {
                    Text("Luma").font(.system(size: 15, weight: .semibold)).padding(.top, 4)
                    Text((try? AttributedString(markdown: message.text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(message.text))
                        .textSelection(.enabled).font(TypeScale.body).lineSpacing(5)
                    if let task = store.library.tasks.first(where: { $0.id == message.taskID }) {
                        TaskRow(store: store, item: task)
                    }
                    if let note = store.library.notes.first(where: { $0.id == message.noteID }) {
                        Button { store.panel = .note(note) } label: {
                            Label(note.title, systemImage: "note.text").font(TypeScale.label).padding(12).card(radius: 10)
                        }.buttonStyle(.plain)
                    }
                    HStack(spacing: 1) {
                        IconButton("doc.on.doc", "Copy", size: 13) { store.copy(message.text) }
                        IconButton("note.text.badge.plus", "Save as note", size: 14) {
                            store.panel = .note(Note(title: store.chat?.title ?? "", body: message.text))
                        }
                        IconButton("envelope", "Open email draft", size: 14) {
                            if let service = NSSharingService(named: .composeEmail), service.canPerform(withItems: [message.text]) {
                                service.perform(withItems: [message.text])
                            } else {
                                store.error = "Set up a default email app to compose a draft."
                            }
                        }
                        IconButton("checkmark.circle", "Create task from response", size: 14) {
                            store.panel = .task(Todo(title: String(message.text.firstLine.prefix(120))))
                        }
                    }.foregroundStyle(Ink.muted)
                }
                Spacer(minLength: 0)
            }
        }
    }
}
