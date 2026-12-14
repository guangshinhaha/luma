import SwiftUI
import WebKit

@MainActor @Observable final class BrowserAgent: NSObject, WKNavigationDelegate {
    enum Phase: String { case searching = "Searching", reading = "Reading", writing = "Summarizing", manual = "Your turn", finished = "Finished", stopped = "Stopped" }
    let view: WKWebView
    let chatID: UUID
    let plan: WebPlan
    var report: WebReport
    var phase: Phase = .searching
    var status = "Opening a private browser…"
    var address = ""
    var pageTitle = ""
    var canGoBack = false
    var canGoForward = false
    var busy = false
    var automated: Bool { phase == .searching || phase == .reading || phase == .writing }
    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private var loading: WKNavigation?
    @ObservationIgnored private var completion: CheckedContinuation<Void, Error>?
    @ObservationIgnored private var timeout: Task<Void, Never>?
    @ObservationIgnored private var runID = UUID()
    @ObservationIgnored weak var store: Store?

    init(store: Store, chatID: UUID, plan: WebPlan) {
        self.store = store
        self.chatID = chatID
        self.plan = plan
        self.report = WebReport(goal: plan.goal)
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        config.mediaTypesRequiringUserActionForPlayback = .all
        view = WKWebView(frame: CGRect(x: 0, y: 0, width: 760, height: 680), configuration: config)
        super.init()
        view.navigationDelegate = self
        view.allowsBackForwardNavigationGestures = false
    }

    func start(currentPage: Bool = false) {
        let id = UUID()
        runID = id
        phase = .reading
        work = Task { [weak self] in
            guard let self else { return }
            do {
                if currentPage {
                    try await self.capture()
                } else {
                    try await self.research()
                }
                try Task.checkCancellation()
                guard self.runID == id else { return }
                guard self.phase != .manual else { return }
                guard !self.report.sources.isEmpty else { throw Problem("No readable public text found.") }
                self.phase = .writing
                self.status = "Writing from \(self.report.sources.count) sources on your Mac"
                self.store?.summarizeWeb(self, id: id)
            } catch {
                guard !Task.isCancelled && self.runID == id else { return }
                self.phase = .manual
                self.status = error.localizedDescription
                self.store?.completeWeb(self, text: error.localizedDescription + " You can take over, open a result, then choose “Read page”.")
            }
        }
    }
    func matches(_ id: UUID) -> Bool { runID == id }
    func research() async throws {
        var targets = plan.targets
        if targets.isEmpty {
            phase = .searching
            for provider in 0...1 {
                try Task.checkCancellation()
                status = provider == 0 ? "Looking for sources on DuckDuckGo" : "Checking Brave Search"
                do {
                    try await visit(plan.searchURL(provider: provider))
                    let results = try await extract()
                    targets = plan.rankedLinks(results.links).prefix(3).map(\.url)
                    if !targets.isEmpty { break }
                } catch { try Task.checkCancellation() }
            }
            guard !targets.isEmpty else { throw Problem("I couldn't read the search results. The search service may require a manual check.") }
        }
        phase = .reading
        var attempts = 0
        while !targets.isEmpty && attempts < 4 {
            try Task.checkCancellation()
            let target = targets.removeFirst()
            attempts += 1
            status = "Reading \(target.host ?? "page") · \(attempts) of \(targets.count + attempts)"
            do {
                try await visit(target)
                let page = try await extract()
                try Task.checkCancellation()
                if plan.targets.count == 1 && attempts == 1 && !plan.words.isEmpty && !plan.handoff {
                    let next = plan.rankedLinks(page.links, within: view.url).prefix(2).map(\.url)
                    targets.append(contentsOf: next)
                }
                if plan.handoff && plan.goal.contains("=") && plan.targets.count == 1 {
                    phase = .manual
                    status = "Review suggested values before filling anything."
                    store?.completeWeb(self, text: "I opened the page. Review the fields before filling them. You control submission.")
                    if let store, store.route.chatID == chatID && store.panel == nil { store.panel = .form }
                    return
                }
                try add(page)
                if plan.handoff && plan.targets.isEmpty { break }
            } catch {
                try Task.checkCancellation()
                report.history.append("Could not read " + (target.host ?? "page") + " · " + error.localizedDescription)
            }
        }
    }

    func add(_ page: PageText) throws {
        guard let url = view.url, WebPlan.accepts(url) else { throw Problem("Unsupported destination.") }
        let text = plan.passages(page.text)
        guard text.count >= 30, !["just a moment", "access denied", "attention required", "verify you are human", "captcha"].contains(where: { page.title.lowercased().contains($0) }) else { throw Problem("This page needs attention or has too little text.") }
        let source = WebSource(title: page.title.clean.isEmpty ? url.host ?? "Page" : String(page.title.prefix(130)), address: url, excerpt: text)
        report.sources.removeAll { $0.address == url }
        report.sources.append(source)
        report.sources = Array(report.sources.suffix(4))
    }
    func watchPage(_ url: URL) async throws -> String {
        phase = .reading
        try await visit(url)
        let page = try await extract()
        guard view.url?.host == url.host else { throw Problem("The page redirected to a different site.") }
        guard page.text.clean.count >= 10, !["just a moment","access denied","attention required","verify you are human","captcha"].contains(where:{page.title.lowercased().contains($0)}) else {
            throw Problem("No readable public text. The site may require your attention.")
        }
        return page.text
    }
    func capture() async throws {
        status = "Reading the selected page"
        let page = try await extract()
        try Task.checkCancellation()
        try add(page)
    }

    func takeOver() {
        cancel()
        phase = .manual
        status = "You control this page. Only choose Read page on public content."
        store?.yieldBrowser(self)
    }
    func cancel() {
        runID = UUID()
        work?.cancel()
        work = nil
        resolve(CancellationError())
        view.stopLoading()
        phase = .stopped
        status = "Web task stopped"
        busy = false
    }
    func manual(_ url: URL) {
        guard WebPlan.accepts(url), !automated else { return }
        phase = .manual
        _ = view.load(URLRequest(url: url, timeoutInterval: 25))
    }
    private func visit(_ url: URL) async throws {
        guard WebPlan.accepts(url) else { throw Problem("Unsupported address.") }
        try Task.checkCancellation()
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void,Error>) in
            self.completion = c
            self.loading = self.view.load(URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15))
            self.timeout = Task { [weak self] in
                try? await Task.sleep(for: .seconds(18))
                if Task.isCancelled { return }
                self?.resolve(Problem("Page loading timed out."))
                self?.view.stopLoading()
            }
        }
        try await Task.sleep(for: .milliseconds(480))
    }
    private func resolve(_ error: Error?) {
        timeout?.cancel()
        timeout = nil
        busy = false
        let c = completion
        completion = nil
        loading = nil
        if let error { c?.resume(throwing: error) } else { c?.resume() }
    }

    // Fixed script in an isolated content world. No webpage or model text is executed.
    private func extract() async throws -> PageText {
        let script = #"""
        (() => {
          const text = (s, n) => (s || '').trim().slice(0,n);
          const isSearch = /(^|\.)(duckduckgo\.com|search\.brave\.com)$/.test(location.hostname);
          const selector = isSearch ? '.result__a, a.result-link, a.heading-serpresult, .snippet a[href][target], .snippet a.l1, .snippet a[href]:has(.title)' : 'a[href]';
          const links = Array.from(document.querySelectorAll(selector)).filter(a =>
            a.getClientRects().length && a.href.startsWith("https://") && a.href.length < 2900 &&
            !a.hasAttribute("download") && !a.closest(".result--ad, .ad, [data-type=ad]"))
            .slice(0,150).map(a => ({url:a.href,title:text(a.innerText || a.getAttribute("aria-label"),150)}));
          const main = document.querySelector("main, article, [role=main]") || document.body;
          const walker = document.createTreeWalker(main,NodeFilter.SHOW_TEXT);
          const lines = []; let length = 0, count = 0;
          while(walker.nextNode() && length < 55000 && count++ < 12000) {
            const node = walker.currentNode, p = node.parentElement;
            if (!p || p.closest('input,textarea,select,script,style,template,form,[contenteditable],nav,footer,[hidden],[aria-hidden=true]')) continue;
            const value=text(node.nodeValue,4000);
            if (!value || !p.getClientRects().length || getComputedStyle(p).visibility==='hidden') continue;
            lines.push(value); length += value.length;
          }
          return JSON.stringify({title:text(document.title,200),text:lines.join('\n'),links});
        })()
        """#
        for attempt in 0...2 {
            try Task.checkCancellation()
            let json: String = try await withCheckedThrowingContinuation { done in
                view.evaluateJavaScript(script, in: nil, in: .defaultClient) { result in
                    switch result {
                    case .success(let value): done.resume(returning: value as? String ?? "")
                    case .failure(let error): done.resume(throwing: error)
                    }
                }
            }
            if let page = try? JSONDecoder().decode(PageText.self, from: Data(json.utf8)) {
                if attempt == 2 || (phase == .searching ? !page.links.isEmpty : page.text.count > 150) { return page }
            }
            try await Task.sleep(for: .milliseconds(650))
        }
        throw Problem("Could not read this page.")
    }

    // WebKit delivers delegate callbacks on the main thread, including on older SDKs.
    nonisolated func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        MainActor.assumeIsolated {
            guard let url = action.request.url, WebPlan.accepts(url), !action.shouldPerformDownload,
                  !automated || ["GET","HEAD"].contains(action.request.httpMethod ?? "") else {
                decisionHandler(.cancel)
                return
            }
            if action.targetFrame == nil {
                if !automated && action.navigationType == .linkActivated { manual(url) }
                decisionHandler(.cancel)
                return
            }
            if automated && action.navigationType == .linkActivated { decisionHandler(.cancel); return }
            decisionHandler(.allow)
        }
    }
    nonisolated func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse, decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        MainActor.assumeIsolated {
            let allowed = response.canShowMIMEType && response.response.url.map(WebPlan.accepts) == true
            if !allowed && response.isForMainFrame { resolve(Problem("This page cannot be displayed.")) }
            decisionHandler(allowed ? .allow : .cancel)
        }
    }
    nonisolated func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        MainActor.assumeIsolated { busy = true }
    }
    nonisolated func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        MainActor.assumeIsolated {
            address = webView.url?.absoluteString ?? ""
            if automated, let url = webView.url { report.history.append(url.absoluteString) }
        }
    }
    nonisolated func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        MainActor.assumeIsolated {
            address = webView.url?.absoluteString ?? ""
            pageTitle = webView.title ?? ""
            canGoBack = view.canGoBack
            canGoForward = view.canGoForward
            busy = false
            if loading === navigation { resolve(nil) }
        }
    }
    nonisolated func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { MainActor.assumeIsolated { failure(navigation,error) } }
    nonisolated func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { MainActor.assumeIsolated { failure(navigation,error) } }
    private func failure(_ navigation: WKNavigation?, _ error: Error) {
        if loading === navigation { resolve(error) }
        if !automated { status = error.localizedDescription; busy = false }
    }
    nonisolated func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { MainActor.assumeIsolated { resolve(Problem("Browser process closed. Try again.")) } }
}
