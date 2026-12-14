import SwiftUI

@MainActor struct ScheduleEditor: View {
    let store: Store
    let original: ResearchSchedule
    @State private var item = ResearchSchedule(query: "", next: Date())
    @State private var saving = false
    @State private var error = ""
    var issue: String? {
        if let problem = item.problem { return problem }
        if item.next <= Date() { return "Choose a future time." }
        if item.cadence == .weekdays && [1, 7].contains(Calendar.current.component(.weekday, from: item.next)) {
            return "Choose a weekday for the first run."
        }
        if !store.webAllowed { return "Enable web tasks in Briefing preferences." }
        return nil
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            Text("What should Luma check?").font(TypeScale.label)
            TextField("Question or a public HTTPS page", text: $item.query, axis: .vertical)
                .textFieldStyle(.plain).lineLimit(2...4).font(TypeScale.body).padding(12).card(radius: 10)
            HStack {
                DatePicker("Start", selection: $item.next)
                Spacer()
                Picker("Repeat", selection: $item.cadence) {
                    Text("Never").tag(nil as Cadence?)
                    ForEach(Cadence.allCases, id: \.self) { Text($0.rawValue).tag(Optional($0)) }
                }.fixedSize()
            }
            Toggle("Notify me when results are ready", isOn: $item.notify)
            Divider()
            Label(item.plan?.targets.isEmpty == false ? "Open the supplied links" : "Search DuckDuckGo or Brave", systemImage: "globe").font(TypeScale.label)
            Text(item.plan?.targets.isEmpty == false
                 ? "On each run Luma opens the URLs above and may follow relevant links on the same site. Only use public pages."
                 : "On each run Luma sends the query above to a search provider and visits relevant results. Keep private information out of your query.").captionStyle().fixedSize(horizontal: false, vertical: true)
            Text("Results appear in Briefing and Recent chats. Leave Luma running in the menu bar. Missed runs are combined into one check when you return.").captionStyle().fixedSize(horizontal: false, vertical: true)
            if !error.isEmpty || issue != nil && !item.query.isEmpty {
                Text(error.isEmpty ? (issue ?? "") : error).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Spacer()
                Button("Cancel") { store.panel = nil }.buttonStyle(.plain).padding(.trailing, 8)
                Button("Save schedule") {
                    guard issue == nil else { return }
                    saving = true
                    Task {
                        defer { saving = false }
                        do {
                            if item.notify { try await Alerts.authorize() }
                            item.query = item.query.clean
                            item.enabled = true
                            store.updateSchedule(item)
                            if ResearchSchedule.parse(store.draft) != nil { store.draft = "" }
                            store.panel = nil
                            store.toast("Research scheduled in Briefing")
                        } catch { self.error = error.localizedDescription }
                    }
                }.buttonStyle(Primary()).disabled(issue != nil)
            }
        }.onAppear { item = original }.disabled(saving)
    }
}

@MainActor struct ScheduleList: View {
    let store: Store
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Scheduled research", systemImage: "calendar.badge.clock").font(.system(size: 17, weight: .semibold))
                Spacer()
                Button("Schedule…") {
                    store.panel = .schedule(ResearchSchedule(query: "", next: Date().addingTimeInterval(3600)))
                }.disabled(!store.webAllowed)
            }
            if store.schedules.isEmpty {
                Text("Give Luma a question to research once or on a recurring schedule.").captionStyle()
            }
            ForEach(store.schedules.sorted { $0.next < $1.next }) { item in
                let running = item.lastChat != nil && store.webJob == item.lastChat
                HStack(spacing: 12) {
                    if running { ProgressView().controlSize(.small) }
                    else if item.unread { Circle().fill(Ink.blue).frame(width: 7, height: 7) }
                    VStack(alignment: .leading, spacing: 5) {
                        Text(item.query).font(TypeScale.label).lineLimit(2)
                        Text(running ? "Working in the browser" : status(item)).captionStyle()
                    }
                    Spacer()
                    if let id = item.lastChat {
                        Button(running ? "Watch" : "View result") {
                            store.navigate(.chat(id))
                            if running { store.showBrowser = true }
                        }
                    }
                    Menu {
                        Button("Edit…") { store.panel = .schedule(item) }.disabled(running || !store.webAllowed)
                        if running { Button("Stop this run") { store.stopWeb() } }
                        if item.enabled || item.cadence != nil || item.lastRun == nil {
                            Button(item.enabled ? "Pause future runs" : "Resume") {
                                var changed = item
                                changed.enabled.toggle()
                                if changed.enabled, changed.next <= Date() {
                                    if let cadence = changed.cadence { changed.next = cadence.next(after: changed.next, relativeTo: Date()) }
                                    else { store.panel = .schedule(item); return }
                                }
                                store.updateSchedule(changed)
                            }.disabled(!store.webAllowed)
                        }
                        Button("Remove…", role: .destructive) {
                            store.ask("Stop and remove this schedule? Existing chats are kept.") {
                                store.removeSchedule(item)
                            }
                        }
                    } label: { Image(systemName: "ellipsis") }.fixedSize()
                }.padding(14).card()
            }
        }
    }
    func status(_ item: ResearchSchedule) -> String {
        if !store.webAllowed { return "Paused · Web tasks off" }
        if item.ready(at: store.clock) { return "Waiting for the browser · Close any manual session to continue" }
        return item.timing
    }
}
