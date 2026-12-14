import SwiftUI

extension Store {
    func delegate(_ item: Todo, request: String, online: Bool) {
        guard let i = library.tasks.firstIndex(where: { $0.id == item.id }), !library.tasks[i].done else { return }
        guard !online || (webAllowed && webJob == nil) else { error = "Enable web tasks or wait for the current one to finish."; return }
        let chat = Chat(title: String(item.title.prefix(65)))
        library.chats.insert(chat, at: 0)
        library.tasks[i].workID = chat.id
        navigate(.chat(chat.id))
        send(online ? "/web " + request.clean : "/local Help me finish this task. Provide a useful draft or a concrete next step. Stay offline. Task: " + request.clean, approvedWeb: online)
    }
}

@MainActor struct DelegateTask: View {
    var store: Store
    let item: Todo
    @State private var request = ""
    @State private var online = false
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("What should Luma do?").font(TypeScale.label)
            TextField("Describe the outcome you want", text: $request, axis: .vertical)
                .textFieldStyle(.plain).font(TypeScale.body).lineLimit(3...6).padding(12).card(radius: 10)
            Picker("Mode", selection: $online) {
                Text("Draft on this Mac").tag(false)
                Text("Browse the web").tag(true)
            }.labelsHidden().pickerStyle(.segmented)
            Text(online ? "Luma will send the request above to a search provider or visit its public links. You'll take over before any submission." : "Luma will prepare a draft or a plan locally. It won't contact anyone or change your files.").captionStyle().fixedSize(horizontal: false, vertical: true)
            if let problem { Text(problem).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
            HStack {
                Spacer()
                Button(online ? "Start browser task" : "Start drafting") { store.delegate(item, request: request, online: online) }
                    .buttonStyle(Primary()).disabled(request.clean.isEmpty || problem != nil)
            }
        }.onAppear {
            request = item.title
            online = WebPlan.parse(request) != nil && store.webAllowed
        }
    }
    var problem: String? {
        if request.utf8.count > 12000 { return "Shorten the request first." }
        if online {
            if !store.webAllowed { return "Web tasks are disabled in Briefing preferences." }
            if store.webJob != nil { return "There's already a browser task running." }
            return WebPlan.parse("/web " + request)?.problem
        }
        if store.generating != nil && store.generating != store.webJob { return "Wait for the current draft to finish." }
        return nil
    }
}
