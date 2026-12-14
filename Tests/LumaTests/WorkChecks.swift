import Foundation

extension Checks {
    @MainActor static func workChecks(_ expect: (Bool,String) -> Void, tmp:URL) async throws {
        let google = WorkConnection(provider:.google, kinds:Set(WorkProvider.google.kinds))
        let microsoft = WorkConnection(provider:.microsoft, kinds:Set(WorkProvider.microsoft.kinds))
        let github = WorkConnection(provider:.github, kinds:[.issue], repository:"swiftlang/swift")
        expect(WorkProvider.parse("Connect my Gmail") == .google && WorkProvider.parse("Connect M365") == .microsoft, "work requests routed")
        expect(google.scopes.count == 4 && google.scopes.allSatisfy { $0.contains("readonly") }, "read-only Google scopes")
        expect(microsoft.scopes.contains("offline_access") && microsoft.scopes.contains("Mail.Read") && !microsoft.scopes.contains(where: { $0.contains("Write") }), "read-only Graph scopes")
        expect(WorkConnection(provider:.microsoft,kinds:[.mail]).scopes == ["Mail.Read","offline_access"], "scope minimization")
        expect(github.valid && !WorkConnection(provider:.github,kinds:[.issue],repository:"a/b?secret").valid, "fixed public repository path")
        expect(WorkAPI.safeLink("https://malicious.example.org/path",provider:.microsoft) == nil && WorkAPI.safeLink("https://onedrive.live.com/file",provider:.microsoft) != nil, "provider links")
        expect(WorkAPI.time("2026-12-21T10:03:00.0000000") == WorkAPI.time("2026-12-21T10:03:00Z") && WorkAPI.time("2026-12-21T10:03:00Z") != nil, "Graph dates in UTC")
        expect(HTTPClient.encoded(["q":"a+b/c = d&x"]) == "q=a%2Bb%2Fc%20%3D%20d%26x", "form encoding")
        let googleClient = OAuthClient(source:google, clientID:"local-test.apps.googleusercontent.com",secret:"fixture")
        let microsoftClient = OAuthClient(source:microsoft,clientID:UUID().uuidString)
        for client in [googleClient,microsoftClient] {
            let login = try client.login(redirect:"http://localhost:32123/", state:"example", verifier:"challenge")
            expect(!login.absoluteString.contains("fixture") && login.absoluteString.contains("code_challenge_method=S256"),"no secret, use PKCE")
            let callback = "GET /?code=abc%2B123&state=one HTTP/1.1\r\nHost: localhost:32123\r\n\r\n"
            expect(OAuthClient.readCallback(callback,state:"one",host:"localhost:32123") == "abc+123", "callback accepted")
            expect(OAuthClient.readCallback(callback,state:"two",host:"localhost:32123") == nil && OAuthClient.readCallback(callback,state:"one",host:"example.org") == nil, "state & host checked")
        }
        expect(try OAuthClient.random().count == 43, "verifier length")
        expect(OAuthClient.challenge("dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk") == "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM", "RFC 7636 PKCE test vector")
        let mock = HTTPClient { request in
            guard request.httpMethod == "GET", request.value(forHTTPHeaderField:"Authorization") == "Bearer fixture" else { throw Problem("Unexpected request") }
            let path = request.url!.path
            let json: String
            if path.hasSuffix("/users/me/messages") { json = #"{"messages":[{"id":"m1"}]}"# }
            else if path.hasSuffix("/messages/m1") {
                json = #"{"id":"m1","snippet":"Please review the changes","internalDate":"1797249600000","labelIds":["UNREAD"],"payload":{"headers":[{"name":"Subject","value":"Launch timings"},{"name":"From","value":"Maya"}]}}"#
            } else if path.hasSuffix("/events") {
                json = #"{"items":[{"id":"m2","summary":"Test meeting","start":{"dateTime":"2026-12-21T10:03:00Z"},"end":{"dateTime":"2026-12-21T10:33:00Z"}},{"id":"cancel","status":"cancelled"}]}"#
            } else if path.hasSuffix("/@default/tasks") {
                json = #"{"items":[{"id":"t0","title":"Review the outline","due":"2026-12-31T00:00:00Z"}]}"#
            } else if path.hasSuffix("/drive/v3/files") {
                json = #"{"files":[{"id":"d1","name":"Deck","webViewLink":"https://docs.google.com/doc"}]}"#
            } else if path.hasSuffix("/inbox/messages") {
                json = #"{"value":[{"id":"m3","subject":"Next steps","from":{"emailAddress":{"name":"Alex"}},"bodyPreview":"Could you send over the deck?","isRead":false,"webLink":"https://outlook.office.com/mail"}]}"#
            } else if path.hasSuffix("/calendarView") {
                json = #"{"value":[{"id":"e3","subject":"Test meeting","start":{"dateTime":"2026-12-21T10:03:00.0000000"},"end":{"dateTime":"2026-12-21T10:33:00.0000000"}}]}"#
            } else if path.hasSuffix("/todo/lists") { json = #"{"value":[{"id":"list-a","displayName":"Todo"}]}"# }
            else if path.hasSuffix("/list-a/tasks") {
                json = #"{"value":[{"id":"t3","title":"Revise pitch","status":"notStarted"},{"id":"t4","title":"Old","status":"completed"}]}"#
            } else if path.hasSuffix("/drive/root/children") {
                json = #"{"value":[{"id":"a2","name":"Images","folder":{}},{"id":"f1","name":"New slides","webUrl":"https://onedrive.live.com/file"}]}"#
            } else { throw Problem("Unrecognized source") }
            return (Data(json.utf8),200)
        }
        let a = try await WorkAPI(source:google, token:"fixture",http:mock).load()
        let b = try await WorkAPI(source:microsoft, token:"fixture",http:mock).load()
        for source in [a,b] {
            expect(source.failures.isEmpty && source.items.count == 4, "work API fixture")
            expect(source.items.first?.task != nil && source.items.first?.unread == true, "actionable mail")
            expect(source.items.last?.kind == .file && source.items.last?.link != nil, "metadata only")
            expect(source.items[1].meeting != nil && source.items[2].task != nil, "event and tasks parsed")
        }
        let publicStub = HTTPClient { request in
            guard request.value(forHTTPHeaderField:"Authorization") == nil, request.url?.host == "api.github.com" else { throw Problem("Unexpected authorization") }
            return (Data(#"[{"number":4,"title":"Issue","html_url":"https://github.com/example/test/issues/4"},{"number":1,"pull_request":{}}]"#.utf8),200)
        }
        let open = try await WorkAPI(source:github, token:"unused",http:publicStub).load()
        expect(open.items.count == 1 && open.items[0].title == "Issue", "public issues filter and credential isolation")
        let denied = try await WorkAPI(source:google,token:"fixture",http:HTTPClient { _ in (Data(),403) }).load()
        expect(denied.items.isEmpty && denied.failures.count == 4, "denied sources stay unavailable")
        let desk = Store(url:tmp.appendingPathComponent("work.json"))
        desk.send("Connect my Gmail")
        guard case .connect(.google) = desk.panel else { fatalError("missing Gmail setup") }
        expect(desk.route == .work && desk.browser == nil, "natural-language connect is local")
        desk.panel = nil
        desk.clock = WorkAPI.time("2026-12-21T10:05:00Z")!
        desk.workResults[.google] = a.items
        desk.workResults[.microsoft] = b.items
        desk.connections = [google,microsoft]
        expect(desk.workUnread == 2 && desk.workSuggestions().isEmpty && desk.suggestions.count == 4, "distinct suggestions without repeats")
        expect(desk.meetings?.count == 1, "deduplicate calendar sources")
        let raw = try String(contentsOf:desk.location)
        expect(!raw.contains("Next steps") && !raw.contains("Launch timings") && !raw.contains("fixture"), "work bodies not persisted on load")
        desk.send("Find my emails about Launch")
        expect(desk.browser == nil && desk.chat?.messages.last?.text.contains("Launch timings") == true, "in-memory work lookup")
        desk.send("/inbox")
        expect(desk.chat?.messages.last?.text.contains("Next steps") == true && desk.chat?.messages.last?.workContext == true, "inbox digest")
        let demo = Store(url:tmp.appendingPathComponent("demo.json"))
        try demo.addConnection(WorkConnection(provider:.sample,kinds:Set(WorkProvider.sample.kinds)))
        expect(demo.workItems.count == 4 && demo.suggestions.isEmpty && demo.meetings == nil, "sample cannot pollute real agenda")
        let sample = demo.relevantWork("Who asked me about the launch dates?").first!
        let prompt = ReplyDraft(item:sample,direction:"Please request the dates.")
        expect(sample.byline.contains("Maya") && prompt.sender == "Maya Chen","relevant preview and sender")
        expect(!sample.replyContext.contains("update the partner brief") && !prompt.prompt.contains("by tomorrow"),"separate sender and user commitments")
        expect(prompt.needsReview("I’ll deliver by Friday.") && !prompt.needsReview("Could you share the dates?"),"flag unrequested commitments")
        let mixed = Store(url:tmp.appendingPathComponent("mixed.json"))
        mixed.workResults[.google] = a.items
        mixed.workResults[.sample] = demo.workItems
        mixed.connections = [google] + demo.connections
        expect(mixed.relevantWork("what needs review").allSatisfy { $0.provider != .sample }, "sample excluded from real account Q&A")
        try demo.disconnect(.sample)
        expect(demo.workItems.isEmpty && demo.connections.isEmpty,"disconnect discards sample")
        let outlookCalendar = "https://outlook.office365.com/owa/calendar/example@example.org/public/calendar.ics"
        expect(PublishedCalendar.validated(outlookCalendar) != nil && PublishedCalendar.validated(PublishedCalendar.sample) != nil, "approved calendar publishers")
        expect(PublishedCalendar.validated("https://calendar.google.com/calendar/ical/example/private/basic.ics") == nil &&
               PublishedCalendar.validated("https://outlook.office.com.other.example/owa/calendar/a/calendar.ics") == nil, "decline secret Google links and unrelated sources")
        let events = PublishedCalendar.parse("""
        BEGIN:VCALENDAR
        X-WR-CALNAME:Company events
        BEGIN:VEVENT
        DTSTART;TZID=Singapore Standard Time:20261221T120000
        DTEND;TZID=Singapore Standard Time:20261221T130000
        SUMMARY:Partner
         s review
        END:VEVENT
        BEGIN:VEVENT
        DTSTART;VALUE=DATE:20261222
        SUMMARY:Out of office
        END:VEVENT
        BEGIN:VEVENT
        DTSTART;VALUE=DATE:20261222
        STATUS:CANCELLED
        SUMMARY:No longer meeting
        END:VEVENT
        END:VCALENDAR
        """,now:WorkAPI.time("2026-12-20T01:00:00Z")!)
        expect(events.items.count == 2 && events.items.first?.title == "Partners review" && events.items.last?.allDay == true,"unfold ICS and remove cancelled events")
        expect(events.items.first?.date == WorkAPI.time("2026-12-21T04:00:00Z"),"published time zone")
        if CommandLine.arguments.contains("--web") || CommandLine.arguments.contains("--connectors") {
            let publicCalendar = try await PublishedCalendar.load(PublishedCalendar.sample)
            expect(!publicCalendar.items.isEmpty && publicCalendar.items.allSatisfy { $0.kind == .meeting }, "live public Google calendar")
            print("Google public calendar passed with \(publicCalendar.items.count) upcoming events")
            let publicLoad = try await WorkAPI(source:github).load()
            if !publicLoad.failures.isEmpty { print(publicLoad.failures) }
            expect(!publicLoad.items.isEmpty && publicLoad.items.allSatisfy { $0.link?.host == "github.com" }, "public GitHub API")
            print("Public GitHub connection passed with \(publicLoad.items.count) open issues")
        }
    }
}
