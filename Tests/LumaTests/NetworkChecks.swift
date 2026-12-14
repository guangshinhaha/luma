import Foundation

extension Checks {
    @MainActor static func networkChecks(_ expect: (Bool,String) -> Void, tmp:URL) async throws {
        let store = Store(url:tmp.appendingPathComponent("cloud.json"))
        let key = "fixture-" + UUID().uuidString
        let draft = CloudDraft(question:"Suggest a title",sourceText:"Example excerpt")
        expect(!draft.text(includeSources:false).contains("excerpt") && draft.text(includeSources:true).contains("excerpt"), "cloud optional excerpts")
        let actual = try OpenAIService.request(model:OpenAIService.defaultModel,input:draft.question,key:key)
        let data = actual.httpBody!
        let body = try JSONSerialization.jsonObject(with:data) as! [String:Any]
        expect(actual.httpMethod == "POST" && actual.url?.absoluteString == "https://api.openai.com/v1/responses", "fixed Responses endpoint")
        expect(actual.value(forHTTPHeaderField:"Authorization") == "Bearer " + key && !String(decoding:data,as:UTF8.self).contains(key),"key only in header")
        expect(Set(body.keys) == ["input","model","store","max_output_tokens"] && body["store"] as? Bool == false, "cloud payload has no tools and disables storage")
        let fake = HTTPClient { request in
            guard request.url == actual.url, request.value(forHTTPHeaderField:"Authorization") == "Bearer " + key,
                  let json = try JSONSerialization.jsonObject(with:request.httpBody!) as? [String:Any],
                  json["input"] as? String == "Suggest a title" else { throw Problem("Unexpected cloud body") }
            return (Data(#"{"output":[{"type":"reasoning","summary":[]},{"type":"message","content":[{"type":"output_text","text":"A new chapter"}]}]}"#.utf8),200)
        }
        store.send("/openai Suggest a title")
        guard case .openAI(let proposal) = store.panel else { fatalError("missing OpenAI review") }
        expect(proposal?.question == draft.question && store.library.chats.isEmpty && store.generating == nil,"review without sending")
        store.library.instructions = "Keep this local"
        try store.askOpenAI(draft,model:OpenAIService.defaultModel,includeSources:false,key:key,http:fake)
        for _ in 0..<100 where store.generating != nil { try await Task.sleep(for:.milliseconds(10)) }
        expect(store.chat?.messages.last?.text == "A new chapter" && store.chat?.messages.last?.model == OpenAIService.defaultModel,"mock Response output and label")
        expect(!(try String(contentsOf:store.location)).contains(key), "no cloud credentials in library")
        let simulated = "sk-" + String(repeating:"x",count:32)
        store.draft = simulated
        store.send()
        expect(store.error != nil && store.draft.isEmpty && !(try! String(contentsOf:store.location)).contains(simulated),"prevent accidental key paste")
        store.error = nil
        store.attachments = [Attachment(title:"Work",content:"email",work:true)]
        store.send("/openai summarize")
        expect(store.error != nil && store.panel == nil && store.generating == nil, "no cloud attachments")
        store.error = nil
        store.attachments = []
        try store.askOpenAI(draft,model:OpenAIService.defaultModel,includeSources:false,key:key,http:HTTPClient { _ in
            try await Task.sleep(for:.seconds(3))
            throw Problem("cancel failed")
        })
        store.setOffline(true)
        expect(store.generating == nil && store.chat?.messages.last?.text == "Stopped." && !store.webAllowed,"pause cancels cloud")
        store.send("/openai Ask something")
        expect(store.panel == nil && store.error != nil,"pause blocks OpenAI")
        let publicSource = WorkConnection(provider:.github,kinds:[.issue],automatic:true,repository:"swiftlang/swift")
        store.connections = [publicSource]
        store.tick()
        expect(store.workBusy.isEmpty && store.workTransfers.isEmpty, "pause blocks online work")
        store.setOffline(false)
        let authResponse = HTTPClient { request in
            guard request.httpMethod == "POST", let data = request.httpBody else { throw Problem("Missing token exchange") }
            let text = String(decoding:data,as:UTF8.self)
            if text.contains("grant_type=authorization_code") {
                guard text.contains("code=demo-code"), text.contains("code_verifier="), text.contains("redirect_uri=") else { throw Problem("Bad PKCE exchange") }
            } else if !text.contains("grant_type=refresh_token") { throw Problem("Bad refresh") }
            return (Data(#"{"access_token":"new-demo-token","expires_in":3600,"refresh_token":"new-demo-refresh"}"#.utf8),200)
        }
        let source = WorkConnection(provider:.microsoft,kinds:[.mail])
        let old = AccountToken(clientID:UUID().uuidString,secret:nil,tenant:"common",access:"expired",refresh:"refresh",expires:.distantPast,kinds:[.mail])
        let refreshed = try await old.renewed(for:source,http:authResponse)
        expect(refreshed.refresh == "new-demo-refresh" && refreshed.access == "new-demo-token", "refresh token rotation")
        do {
            _ = try await old.renewed(for:WorkConnection(provider:.microsoft,kinds:[.mail,.file]),http:authResponse)
            fatalError("scope escalation")
        } catch { expect(error is Problem,"reject new permissions on refresh") }
        if CommandLine.arguments.contains("--web") || CommandLine.arguments.contains("--connectors") {
            let clients = [OAuthClient(source:source,clientID:UUID().uuidString),
                           OAuthClient(source:WorkConnection(provider:.google,kinds:[.mail]),clientID:"demo-test.apps.googleusercontent.com",secret:"demo")]
            for client in clients {
                // Local round trip only. No sign-in page, real credentials or provider token request.
                let session = OAuthSession()
                let safety = Task { try? await Task.sleep(for:.seconds(10)); if !Task.isCancelled { session.cancel() } }
                let result = try await session.begin(client,http:authResponse) { url in
                    let items = URLComponents(url:url,resolvingAgainstBaseURL:false)!.queryItems!
                    let callback = items.first { $0.name == "redirect_uri" }!.value!
                    let state = items.first { $0.name == "state" }!.value!
                    Task {
                        let local = URLSession(configuration:.ephemeral)
                        defer { local.finishTasksAndInvalidate() }
                        let bad = URL(string:callback + "?code=demo-code&state=wrong")!
                        let (_,response) = try await local.data(from:bad)
                        precondition((response as? HTTPURLResponse)?.statusCode == 400)
                        let good = URL(string:callback + "?code=demo-code&state=" + state)!
                        _ = try await local.data(from:good)
                    }
                    return true
                }
                safety.cancel()
                expect(result.access == "new-demo-token", "loopback callback with mock exchange")
            }
            print("Both provider callbacks passed with local redirects and simulated token exchanges")
        }
    }
}
