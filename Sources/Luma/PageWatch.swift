import Foundation
import CryptoKit
import UserNotifications

struct WatchPrice: Codable, Equatable {
    var symbol: String
    var below: Double
    static let symbols = ["$","€","£","RM"]
    static func parse(_ text: String) -> WatchPrice? {
        guard let result = text.firstMatch(of: #/(?i)(?:below|under|less than)\s*(RM|MYR|USD|EUR|GBP|[$€£])\s*([0-9]+(?:\.[0-9]{1,2})?)$/#),
              let limit = Double(result.2), limit > 0 && limit.isFinite else { return nil }
        return WatchPrice(symbol:mark(String(result.1)),below:limit)
    }
    static func mark(_ raw: String) -> String {
        let key = raw.uppercased()
        return ["MYR":"RM","USD":"$","GBP":"£","EUR":"€"][key] ?? key
    }
    func display(_ value: Double) -> String { symbol + String(format:"%.2f",value) }
    func lowest(_ text: String) -> Double? {
        let amounts = text.matches(of: #/(?i)(MYR|RM|USD|GBP|EUR|[$€£])\s*([0-9]{1,9}(?:,[0-9]{3})*(?:\.[0-9]{1,2})?)(?![0-9]|[.,][0-9])/#)
        return amounts.compactMap { match -> Double? in
            guard Self.mark(String(match.1)) == symbol else { return nil }
            return Double(String(match.2).replacingOccurrences(of:",",with:""))
        }.min()
    }
}

struct PageWatch: Identifiable, Codable, Equatable {
    var id = UUID()
    var address: URL
    var phrase = ""
    var hours = 6
    var enabled = true
    var notify = false
    var checked: Date?
    var digest: String?
    var found = false
    var update: Date?
    var failure: String?
    var price: WatchPrice?
    var lastPrice: Double?
    var name: String { address.host ?? "Web page" }
    var label: String {
        if let price { return "Saw a price below " + price.display(price.below) }
        return phrase.isEmpty ? "Page text changed" : "Found “\(phrase)”"
    }
    func ready(at now: Date) -> Bool {
        enabled && now.timeIntervalSince(checked ?? .distantPast) >= Double(max(1,hours)) * 3600
    }
    mutating func record(text: String, at now: Date) -> Bool {
        let body = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let hash = SHA256.hash(data: Data(body.utf8)).map { String(format: "%02x", $0) }.joined()
        var matches = !phrase.isEmpty && body.localizedCaseInsensitiveContains(phrase)
        if let price {
            lastPrice = price.lowest(body)
            matches = lastPrice.map { $0 < price.below } ?? false
        }
        let changed = price == nil && phrase.isEmpty ? digest != nil && digest != hash : matches && !found
        digest = hash
        found = matches
        checked = now
        failure = nil
        if changed { update = now }
        return changed
    }
}

extension Store {
    var watches: [PageWatch] {
        get { library.watches ?? [] }
        set { library.watches = newValue }
    }
    func checkWatches(now: Date) {
        guard webAllowed, activeWatch == nil, webJob == nil, let watch = watches.first(where: { $0.ready(at: now) }) else { return }
        guard WebPlan.accepts(watch.address) else { return }
        let plan = WebPlan(goal: "Check public page", targets: [watch.address])
        let reader = BrowserAgent(store: self, chatID: watch.id, plan: plan)
        activeWatch = reader
        watchWork = Task { [weak self] in
            defer {
                reader.cancel()
                if self?.activeWatch === reader { self?.activeWatch = nil; self?.watchWork = nil }
            }
            do {
                let text = try await reader.watchPage(watch.address)
                try Task.checkCancellation()
                guard let self, self.webAllowed,
                      let i = self.watches.firstIndex(where: { $0.id == watch.id && $0.enabled }) else { return }
                var result = self.watches[i]
                let changed = result.record(text: text, at: Date())
                self.watches[i] = result
                if changed {
                    self.toast(result.name + " · " + result.label)
                    if result.notify && self.canNotify {
                        let content = UNMutableNotificationContent()
                        content.title = result.name
                        content.body = result.label
                        content.sound = .default
                        try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "luma.watch." + result.id.uuidString, content: content, trigger: nil))
                    }
                }
            } catch {
                guard !Task.isCancelled, let self, let i = self.watches.firstIndex(where: { $0.id == watch.id }) else { return }
                self.watches[i].checked = Date()
                self.watches[i].failure = error.localizedDescription
            }
        }
    }
    func haltWatch() {
        watchWork?.cancel()
        activeWatch?.cancel()
        activeWatch = nil
        watchWork = nil
    }
    func openWatch(_ watch: PageWatch) {
        guard webAllowed && webJob == nil else { return }
        let source = WebSource(title: watch.name, address: watch.address, excerpt: watch.label)
        let text = watch.update != nil ? watch.label : "Opening your watched page."
        let chat = Chat(title: "Watch · " + watch.name, messages: [Message(text: text)])
        library.chats.insert(chat, at: 0)
        navigate(.chat(chat.id))
        openSource(source)
        if let i = watches.firstIndex(where: { $0.id == watch.id }) { watches[i].update = nil }
    }
}
