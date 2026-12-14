import SwiftUI
import WebKit

struct PageField: Codable, Identifiable, Equatable {
    var id: Int
    var label: String
    var value = ""
}

enum FormReview {
    static func assignments(_ text: String) -> [String:String] {
        var values: [String:String] = [:]
        for part in text.split(separator: ";") {
            let pair = part.split(separator: "=", maxSplits: 1)
            guard pair.count == 2 else { continue }
            var name = String(pair[0]).clean
            if let with = name.range(of: " with ", options: [.caseInsensitive, .backwards]) { name = String(name[with.upperBound...]) }
            let key = Secretary.normalize(name)
            if !key.isEmpty && key.count < 60 { values[key] = String(pair[1].prefix(500)).clean }
        }
        return values
    }

    // Only labels are returned to native code. No form values are read into the app.
    private static let script = #"""
    if (location.href !== expected) throw new Error("Page changed");
    const fields = Array.from(document.querySelectorAll('input,textarea')).slice(0,200);
    const allowed = /^(?:search|query|where|location|destination|origin|from|to|city|country|region|subject|topic|message|comments?|request|details|description|notes?|company|organi[sz]ation|job title|number of guests|guests|product|event|title|keywords?)$/i;
    const inspect = (el,id) => {
      if (!el || !['text','search','textarea'].includes(el.type) || el.readOnly || el.disabled || el.value ||
          !el.getClientRects().length || getComputedStyle(el).visibility !== 'visible' ||
          el.closest('[hidden],[aria-hidden="true"],[inert]') || el.form?.querySelector('input[type=password],input[autocomplete^="cc-"]')) return null;
      const label = (el.labels?.[0]?.innerText || el.getAttribute("aria-label") || el.placeholder || el.name || "").trim().replace(/[\s:*]+$/,'');
      const meta = [el.id,el.name,el.autocomplete,el.placeholder].join(' ');
      if (!allowed.test(label) || /password|token|secret|passcode|\bpin\b|card|payment|account|ssn|otp|billing|username|login|address|e-?mail|phone|credit|social.security|passport|birth/i.test(meta)) return null;
      return {id,label,value:""};
    }
    if (payload.length === 0) return JSON.stringify(fields.map(inspect).filter(Boolean).slice(0,10));
    if (!payload.every(row => inspect(fields[row.id],row.id)?.label === row.label)) throw new Error("Form changed");
    let applied = 0;
    for (const row of payload) {
      const el = fields[row.id];
      if (location.href !== expected || inspect(el, row.id)?.label !== row.label) break;
      el.value = row.value;
      el.dispatchEvent(new Event("input",{bubbles:true}));
      el.dispatchEvent(new Event("change",{bubbles:true}));
      applied++;
    }
    return String(applied);
    """#

    @MainActor static func run(view: WKWebView, expected: String, fields: [PageField] = []) async throws -> String {
        guard let current = view.url, WebPlan.accepts(current), current.absoluteString == expected else { throw Problem("The page changed. Review it again.") }
        let rows = fields.filter { !$0.value.clean.isEmpty }.map { ["id":$0.id, "label":$0.label, "value":$0.value] as [String:Any] }
        return try await withCheckedThrowingContinuation { done in
            view.callAsyncJavaScript(script, arguments: ["expected":expected, "payload":rows], in: nil, in: .defaultClient) { result in
                switch result {
                case .success(let value): done.resume(returning: value as? String ?? "")
                case .failure: done.resume(throwing: Problem("The form changed or cannot be read. Take control to continue."))
                }
            }
        }
    }
    @MainActor static func inspect(_ agent: BrowserAgent) async throws -> [PageField] {
        let json = try await run(view: agent.view, expected: agent.address)
        var fields = try JSONDecoder().decode([PageField].self, from: Data(json.utf8))
        let values = assignments(agent.plan.goal)
        for i in fields.indices { fields[i].value = values[Secretary.normalize(fields[i].label)] ?? "" }
        return fields
    }
}
