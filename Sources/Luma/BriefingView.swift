import SwiftUI

@MainActor struct BriefingView: View {
    var store: Store
    var body: some View {
        let pending = store.library.ordered.filter { !$0.done }
        let today = pending.filter { $0.overdue || ($0.due.map(Calendar.current.isDateInToday) ?? false) }
        let later = pending.filter { $0.due != nil && !today.contains($0) }
        let meetings = store.meetings?.filter { $0.end > store.clock } ?? []
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack(spacing: 10) {
                    Text("Briefing").font(TypeScale.display(35))
                    Spacer()
                    Button { store.panel = .secretary } label: {
                        Label("Preferences", systemImage: "slider.horizontal.3").padding(8)
                    }.buttonStyle(HoverStyle()).foregroundStyle(Ink.muted)
                    Button("Plan my day") { store.navigate(.chat(store.makeBrief().id)) }.buttonStyle(Primary())
                }
                VStack(alignment: .leading, spacing: 9) {
                    Label(store.clock.formatted(.dateTime.weekday(.wide).month(.wide).day()), systemImage: "sun.max")
                        .font(TypeScale.label).foregroundStyle(Ink.muted)
                    Text(today.isEmpty ? "Your list is clear for today." : "\(today.count) task\(today.count == 1 ? "" : "s") to check in on.")
                        .font(TypeScale.display(25))
                    HStack(spacing: 16) {
                        Label("\(store.suggestions.count) suggested", systemImage: "sparkles")
                        if store.meetings != nil { Label("\(meetings.count) upcoming", systemImage: "calendar") }
                    }.captionStyle()
                }.padding(22).frame(maxWidth: .infinity, alignment: .leading)
                    .background {
                        GeometryReader { area in
                            if let lake = Home.lake {
                                Image(nsImage: lake).resizable().scaledToFill().frame(width: area.size.width, height: area.size.height, alignment: .bottom)
                            }
                        }.overlay(LinearGradient(colors: [Ink.rail, Ink.rail.opacity(0.95), .clear], startPoint: .leading, endPoint: .trailing))
                    }.clipShape(RoundedRectangle(cornerRadius: 18))
                if !store.preferences.daily {
                    Button { store.panel = .secretary } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "bell.badge").font(.title3).foregroundStyle(Ink.blue)
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Start every day with a briefing").font(TypeScale.label)
                                Text("Pick a time for a daily check-in and meeting reminders.").captionStyle()
                            }
                            Spacer()
                            Text("Set up").foregroundStyle(Ink.blue).font(TypeScale.label)
                        }.padding(16).card()
                    }.buttonStyle(.plain)
                }
                if !today.isEmpty {
                    section("Today & overdue", "checkmark.circle")
                    ForEach(today) { TaskRow(store: store, item: $0) }
                }
                if !meetings.isEmpty {
                    section("On your calendar", "calendar")
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(Array(meetings.enumerated()), id: \.offset) { _, event in
                            HStack {
                                Text(event.label).lineLimit(2)
                                Spacer()
                                Button("Prep task") { store.panel = .task(Todo(title: "Prepare for " + event.title, due: event.start.addingTimeInterval(-900))) }
                            }
                        }
                    }.padding(15).card()
                }
                if store.preferences.suggest || store.preferences.reminders == true {
                    HStack {
                        section("Suggested follow-ups", "sparkles")
                        Spacer()
                        if store.preferences.reminders == true {
                            Button(store.readingReminders ? "Refreshing…" : "Refresh Reminders") {
                                store.refreshReminders(force: true)
                            }.disabled(store.readingReminders)
                        }
                    }
                    if store.suggestions.isEmpty {
                        Text(store.preferences.suggest ? "Luma looks for commitments in your notes and chat messages. Try writing “I need to send the outline tomorrow” or “TODO: Book the venue”." : "No new items from Apple Reminders.")
                            .foregroundStyle(Ink.muted).lineSpacing(4).frame(maxWidth: .infinity, alignment: .leading).padding(16).card()
                    }
                    ForEach(store.suggestions) { suggestion in
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(suggestion.task.title).font(TypeScale.label).lineLimit(3)
                                if suggestion.task.due != nil { Text(suggestion.task.dueText).captionStyle() }
                                if let source = suggestion.workID {
                                    Button { store.panel = .workItem(source) } label: {
                                        Label(suggestion.source, systemImage: "tray").lineLimit(1).captionStyle()
                                    }.buttonStyle(.plain)
                                } else if suggestion.id.hasPrefix("reminder.") {
                                    Label("Apple Reminders · local copy", systemImage: "list.bullet").captionStyle()
                                } else {
                                Button {
                                    if let id = suggestion.chatID { store.navigate(.chat(id)) }
                                    if let note = store.library.notes.first(where: { $0.id == suggestion.noteID }) { store.panel = .note(note) }
                                } label: {
                                    Label(suggestion.source, systemImage: suggestion.noteID == nil ? "bubble.left" : "note.text").lineLimit(1)
                                }.buttonStyle(.plain).font(TypeScale.small).foregroundStyle(Ink.muted)
                                }
                            }
                            Spacer()
                            Button("Add task") { store.accept(suggestion) }
                            IconButton("pencil", "Edit before adding") { store.panel = .task(suggestion.task); store.reviewing = suggestion }
                            IconButton("xmark", "Dismiss", size: 12) { store.dismiss(suggestion) }
                        }.padding(16).card()
                    }
                }
                if store.webAllowed || !store.schedules.isEmpty { ScheduleList(store: store) }
                if store.webAllowed || !store.watches.isEmpty { WatchList(store: store) }
                if !later.isEmpty {
                    section("Upcoming", "clock")
                    ForEach(later) { TaskRow(store: store, item: $0) }
                }
            }.padding(.horizontal, 34).padding(.top, 12).padding(.bottom, 40).frame(maxWidth: 850)
        }
    }
    func section(_ name: String, _ icon: String) -> some View {
        Label(name, systemImage: icon).font(.system(size: 17, weight: .semibold)).padding(.bottom, -8)
    }
}

@MainActor struct SecretarySettings: View {
    var store: Store
    @State private var prefs = SecretaryPreferences()
    @State private var time = Date()
    @State private var saving = false
    @State private var error = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ScrollView {
            VStack(alignment: .leading, spacing: 9) {
            HStack {
                Toggle("Daily briefing", isOn: $prefs.daily)
                Spacer()
                DatePicker("Time", selection: $time, displayedComponents: .hourAndMinute).labelsHidden().disabled(!prefs.daily)
            }.font(TypeScale.label)
            Text("Receive a notification and a fresh plan in Recent chats. If Luma is closed, your plan is created when you return.").captionStyle().fixedSize(horizontal: false, vertical: true)
            Toggle("Check in on Home and post reminders in chat", isOn: Binding(get: { prefs.checkIns != false }, set: { prefs.checkIns = $0 }))
            Toggle("Notify me 10 minutes before meetings", isOn: $prefs.prep)
                .disabled(store.meetings == nil)
            Text(store.meetings == nil ? "Connect and refresh a calendar first." : "Checks today's busy events while Luma is running.").captionStyle()
            Divider()
            Toggle("Suggest open tasks from Apple Reminders", isOn: Binding(get: { prefs.reminders == true }, set: { prefs.reminders = $0 }))
            Text("Read titles and due dates. Added tasks are separate local copies.").captionStyle()
            Toggle("Suggest tasks from notes, chats and connected work", isOn: $prefs.suggest)
            Toggle("Notify me about new work follow-ups after refresh", isOn: Binding(get: { prefs.workAlerts == true }, set: { prefs.workAlerts = $0 })).disabled(!prefs.suggest)
            Toggle("Automatically add new commitments to Tasks", isOn: $prefs.autoCapture).disabled(!prefs.suggest)
            Text("Looks locally for phrases like “I’ll” and unchecked list items. Automatic additions never trigger web requests or alerts.").captionStyle().fixedSize(horizontal: false, vertical: true)
            Divider()
            Toggle("Allow web tasks in the built-in browser", isOn: $prefs.web).disabled(!store.online)
            Toggle("Review chat requests before browsing", isOn: Binding(get: { prefs.allowUnpromptedWeb != true }, set: { prefs.allowUnpromptedWeb = !$0 })).disabled(!prefs.web)
            Text(store.online ? "Queries go to DuckDuckGo or Brave. Websites receive browser requests. Turning this off pauses scheduled browsing." : "Online features are paused in Settings.").captionStyle().fixedSize(horizontal: false, vertical: true)
            }.padding(.trailing, 8).padding(.vertical, 3)
            }.frame(height: 423)
            if !error.isEmpty { Text(error).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
            HStack {
                if !prefs.dismissed.isEmpty { Button("Restore dismissed suggestions") { prefs.dismissed = [] } }
                Spacer()
                Button("Save") {
                    saving = true
                    prefs.minute = Calendar.current.component(.hour, from: time) * 60 + Calendar.current.component(.minute, from: time)
                    Task {
                        defer { saving = false }
                        do {
                            if prefs.reminders == true && !store.reminderSource.authorized {
                                guard try await store.reminderSource.request() else {
                                    throw Problem("Allow Reminders in System Settings → Privacy & Security or turn off this option.")
                                }
                            }
                            if prefs.prep || (prefs.suggest && prefs.workAlerts == true) { try await Alerts.authorize() }
                            if prefs.daily || store.preferences.daily { try await Alerts.briefing(prefs) }
                            let prior = store.preferences
                            prefs.lastBrief = prior.lastBrief
                            if !prefs.web { store.haltWatch(); store.closeBrowser() }
                            store.preferences = prefs
                            if prior.prep && !prefs.prep { store.updateMeetingAlerts() }
                            store.refreshReminders(force: true)
                            store.tick()
                            store.panel = nil
                        } catch { self.error = error.localizedDescription }
                    }
                }.buttonStyle(Primary()).keyboardShortcut(.defaultAction)
            }
        }.disabled(saving).onAppear {
            prefs = store.preferences
            if store.meetings == nil { prefs.prep = false }
            time = Calendar.current.date(bySettingHour: prefs.minute / 60, minute: prefs.minute % 60, second: 0, of: Date()) ?? Date()
        }
    }
}

@MainActor struct CommitmentCard: View {
    var store: Store
    let suggestion: Suggestion
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Suggested task", systemImage: "sparkles").font(TypeScale.small).foregroundStyle(Ink.blue)
                Spacer()
                IconButton("xmark", "Dismiss", size: 11) { store.dismiss(suggestion) }
            }
            Text(suggestion.task.title).font(TypeScale.label).lineLimit(3)
            HStack {
                if suggestion.task.due != nil { Text(suggestion.task.dueText).captionStyle() }
                Spacer()
                Button("Edit") { store.reviewing = suggestion; store.panel = .task(suggestion.task) }
                Button("Add task") { store.accept(suggestion) }
            }
        }.padding(12).card(radius: 13)
    }
}

@MainActor struct CheckIn: View {
    var store: Store
    let task: Todo
    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: "bell.badge.fill").foregroundStyle(Ink.blue).frame(width: 30, height: 30).background(Ink.selected, in: Circle())
            Button {
                store.panel = .task(task)
            } label: {
                VStack(alignment: .leading, spacing: 3) {
                    Text(task.overdue ? "Overdue" : "Due today").captionStyle()
                    Text(task.title).font(TypeScale.label).lineLimit(1)
                }
            }.buttonStyle(.plain)
            Spacer()
            Button("Done") { store.toggle(task) }
            Button("In 10 min") { store.delay(task) }
            IconButton("xmark", "Dismiss this check-in", size: 11) { store.quietUntil[task.id] = Calendar.current.dateInterval(of: .day, for: store.clock)?.end }
        }.padding(12).frame(maxWidth: 510).card().shadow(color: Ink.primary.opacity(0.12), radius: 12, y: 5)
    }
}
