import SwiftUI

@MainActor struct WatchEditor: View {
    var store: Store
    var initial: String
    @State private var address = ""
    @State private var phrase = ""
    @State private var byPrice = false
    @State private var amount = ""
    @State private var symbol = "$"
    var price: WatchPrice? {
        guard byPrice, let number = Double(amount.clean), number > 0, number.isFinite else { return nil }
        return WatchPrice(symbol:symbol, below:number)
    }
    @State private var hours = 6
    @State private var notify = false
    @State private var error = ""
    @State private var saving = false
    var target: URL? {
        let value = address.clean.contains("://") ? address.clean : "https://" + address.clean
        guard let url = URL(string: value), WebPlan.accepts(url), WebPlan(goal: value, targets: [url]).problem == nil else { return nil }
        return url
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            Text("Public page").font(TypeScale.label)
            TextField("https://…", text: $address).textFieldStyle(.plain).padding(12).card(radius: 10)
            Picker("Watch for",selection:$byPrice) {
                Text("Page text").tag(false)
                Text("Price below").tag(true)
            }.labelsHidden().pickerStyle(.segmented)
            if byPrice {
                HStack {
                    Picker("Currency",selection:$symbol) {
                        ForEach(WatchPrice.symbols,id:\.self) { Text($0).tag($0) }
                    }.labelsHidden().frame(width:80)
                    TextField("Amount, e.g. 99.50",text:$amount).textFieldStyle(.plain).padding(12).card(radius:10)
                }
                Text("Matches any visible price below this value, including accessories or monthly rates. Use a single-product page and verify the offer.").captionStyle().fixedSize(horizontal:false,vertical:true)
            } else {
                TextField("Optional phrase, e.g. Tickets on sale", text: $phrase).textFieldStyle(.plain).padding(12).card(radius: 10)
                Text("Leave the phrase blank to detect changes in readable page text. Dynamic pages can change often.").captionStyle().fixedSize(horizontal: false, vertical: true)
            }
            Picker("Check", selection: $hours) {
                Text("Hourly").tag(1)
                Text("Every 6 hours").tag(6)
                Text("Daily").tag(24)
            }
            Toggle("Send a macOS notification on a match", isOn: $notify)
            Text("Luma will visit this URL in a separate private session while running. Only use public URLs. Results appear under Briefing.").captionStyle().fixedSize(horizontal: false, vertical: true)
            if !error.isEmpty { Text(error).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
            HStack {
                Spacer()
                Button("Start watching") {
                    guard let url = target else { return }
                    saving = true
                    Task {
                        defer { saving = false }
                        do {
                            if notify { try await Alerts.authorize() }
                            let item = PageWatch(address: url, phrase: byPrice ? "" : phrase.clean, hours: hours, notify: notify, price:price)
                            guard !store.watches.contains(where: { $0.address == url && $0.phrase == item.phrase && $0.price == item.price }) else {
                                error = "Already watching this page for that condition."
                                return
                            }
                            store.watches.insert(item, at: 0)
                            store.panel = nil
                            store.checkWatches(now: Date())
                            store.toast("Watch added to Briefing")
                        } catch { self.error = error.localizedDescription }
                    }
                }.buttonStyle(Primary()).disabled(target == nil || phrase.count > 160 || (byPrice && price == nil) || !store.webAllowed || saving)
            }
        }.onAppear {
            if let price = WatchPrice.parse(initial), let first = initial.split(separator:" ").first {
                address = String(first)
                symbol = price.symbol
                amount = String(price.below)
                byPrice = true
            } else { address = initial }
        }
    }
}

@MainActor struct WatchList: View {
    var store: Store
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Page watches", systemImage: "globe").font(.system(size: 17, weight: .semibold))
                Spacer()
                Button("Watch a page") { store.panel = .watch("") }.disabled(!store.webAllowed)
            }
            if store.watches.isEmpty {
                Text("Have Luma check a public page for a phrase or a text change while the app is running.").captionStyle()
            }
            ForEach(store.watches) { watch in
                HStack {
                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            if watch.update != nil { Circle().fill(Ink.blue).frame(width: 7, height: 7) }
                            Text(watch.name).font(TypeScale.label)
                            Text("Every \(watch.hours)h").captionStyle()
                        }
                        if let price = watch.price {
                            Text("Below " + price.display(price.below) + (watch.lastPrice.map { " · Lowest seen on page " + price.display($0) } ?? ""))
                        } else { Text(watch.phrase.isEmpty ? "Text changes" : "“\(watch.phrase)”").lineLimit(2) }
                        Text(status(watch)).captionStyle().lineLimit(3)
                    }.help(watch.address.absoluteString)
                    Spacer()
                    if store.activeWatch?.chatID == watch.id { ProgressView().controlSize(.small) }
                    Button("Open") { store.openWatch(watch) }.disabled(store.webJob != nil || !store.webAllowed)
                    Menu {
                        Button("Check now") {
                            if let i = store.watches.firstIndex(where: { $0.id == watch.id }) { store.watches[i].checked = nil }
                            store.checkWatches(now: Date())
                        }.disabled(!watch.enabled || !store.webAllowed || store.activeWatch != nil || store.webJob != nil)
                        Button(watch.enabled ? "Pause" : "Resume") {
                            if store.activeWatch?.chatID == watch.id { store.haltWatch() }
                            if let i = store.watches.firstIndex(where: { $0.id == watch.id }) { store.watches[i].enabled.toggle() }
                            store.checkWatches(now: Date())
                        }
                        Button("Remove…", role: .destructive) {
                            store.ask("Stop watching \(watch.name) and remove its history?") {
                                if store.activeWatch?.chatID == watch.id { store.haltWatch() }
                                store.watches.removeAll { $0.id == watch.id }
                            }
                        }
                    } label: { Image(systemName: "ellipsis") }.fixedSize()
                }.padding(14).card()
            }
        }
    }
    func status(_ watch: PageWatch) -> String {
        if !store.webAllowed || !watch.enabled { return "Paused" }
        if let error = watch.failure { return "Check failed · " + error }
        if let update = watch.update { return watch.label + " · " + update.formatted() }
        if let checked = watch.checked { return "Checked " + checked.formatted() }
        return "Waiting to check"
    }
}
