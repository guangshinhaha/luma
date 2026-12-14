import AppKit
import CryptoKit
import Network
import Security

struct OAuthClient {
    let source: WorkConnection
    let clientID: String
    var secret: String?
    var tenant = "common"
    var valid: Bool {
        guard source.valid, source.provider.oauth else { return false }
        if source.provider == .google {
            return clientID.wholeMatch(of: #/[A-Za-z0-9_-]{4,200}\.apps\.googleusercontent\.com/#) != nil && !(secret ?? "").isEmpty
        }
        return UUID(uuidString: clientID) != nil && (["common","organizations","consumers"].contains(tenant) || UUID(uuidString: tenant) != nil)
    }
    var google: Bool { source.provider == .google }
    var entry: String { google ? "https://accounts.google.com/o/oauth2/v2/auth" : "https://login.microsoftonline.com/\(tenant)/oauth2/v2.0/authorize" }
    var tokenURL: String { google ? "https://oauth2.googleapis.com/token" : "https://login.microsoftonline.com/\(tenant)/oauth2/v2.0/token" }
    var host: String { google ? "127.0.0.1" : "localhost" }

    static func base64URL(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
    static func random() throws -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else { throw Problem("Couldn’t initialize secure sign-in.") }
        return base64URL(Data(bytes))
    }
    static func challenge(_ verifier: String) -> String {
        base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
    }
    func login(redirect: String, state: String, verifier: String) throws -> URL {
        guard valid else { throw Problem("Check the application registration and your selection.") }
        var parameters = ["client_id": clientID, "response_type": "code", "redirect_uri": redirect, "state": state,
                          "scope": source.scopes.joined(separator:" "), "code_challenge": Self.challenge(verifier), "code_challenge_method": "S256"]
        if google { parameters["access_type"] = "offline"; parameters["prompt"] = "consent" }
        else { parameters["response_mode"] = "query"; parameters["prompt"] = "select_account" }
        return try HTTPClient.url(entry, parameters: parameters)
    }
    static func readCallback(_ request: String, state: String, host: String) -> String? {
        let lines = request.components(separatedBy:"\r\n")
        guard let line = lines.first, line.hasPrefix("GET /?"), line.hasSuffix(" HTTP/1.1"),
              lines.dropFirst().contains(where: { $0.lowercased() == "host: " + host.lowercased() }),
              let target = line.split(separator:" ").dropFirst().first, let c = URLComponents(string:String(target)),
              c.path == "/", let items = c.queryItems, items.filter({$0.name == "state"}).count == 1,
              items.first(where: {$0.name == "state"})?.value == state else { return nil }
        if items.contains(where: { $0.name == "error" }) { return "" }
        guard items.filter({$0.name == "code"}).count == 1 else { return nil }
        return items.first(where: { $0.name == "code" })?.value
    }

    func exchange(_ parameters: [String:String], prior: AccountToken? = nil, http: HTTPClient = .live) async throws -> AccountToken {
        guard valid else { throw Problem("Reconnect this account to review permissions.") }
        var body = parameters
        body["client_id"] = clientID
        if google { body["client_secret"] = secret }
        else { body["scope"] = source.scopes.joined(separator: " ") }
        var request = URLRequest(url: try HTTPClient.url(tokenURL), timeoutInterval: 30)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(HTTPClient.encoded(body).utf8)
        let (data, status) = try await http.perform(request)
        guard status == 200, let object = try? JSONSerialization.jsonObject(with: data) as? [String:Any],
              let access = object["access_token"] as? String, !access.isEmpty else {
            throw Problem("Sign-in failed. Check the app ID, redirect URI and consent settings, then reconnect.")
        }
        if let scope = object["scope"] as? String {
            let granted = Set(scope.lowercased().split(separator: " ").map(String.init))
            guard source.scopes.filter({$0 != "offline_access"}).allSatisfy({granted.contains($0.lowercased())}) else {
                throw Problem("Some selected permissions were declined. Deselect those sources and connect again.")
            }
        }
        let refresh = object["refresh_token"] as? String ?? prior?.refresh
        return AccountToken(clientID: clientID, secret: google ? secret : nil, tenant: tenant, access: access, refresh: refresh,
                            expires: Date().addingTimeInterval(object["expires_in"] as? Double ?? 3600), kinds: source.kinds)
    }
}

struct AccountToken: Codable {
    let clientID: String
    let secret: String?
    let tenant: String
    let access: String
    let refresh: String?
    let expires: Date
    let kinds: Set<WorkKind>
    func renewed(for source: WorkConnection, http: HTTPClient = .live) async throws -> AccountToken {
        guard source.kinds == kinds else { throw Problem("The selected permissions have changed. Reconnect the account.") }
        if expires.timeIntervalSinceNow > 120 { return self }
        guard let refresh else { throw Problem("Sign-in expired. Please reconnect your account.") }
        let client = OAuthClient(source: source, clientID: clientID, secret: secret, tenant: tenant)
        return try await client.exchange(["grant_type":"refresh_token","refresh_token":refresh], prior:self, http:http)
    }
}

// Native-app OAuth. Listen on the loopback interface only while the user signs
// in using the default browser. A missing or mismatched state is never accepted.
@MainActor final class OAuthSession {
    private var listener: NWListener?
    private var pending: CheckedContinuation<(String,String),Error>?
    private var timeout: Task<Void,Never>?
    private var redirect = ""
    private var host = ""
    private var state = ""
    private var connections: [NWConnection] = []
    func begin(_ client: OAuthClient, http: HTTPClient = .live, open: @escaping (URL) -> Bool = { NSWorkspace.shared.open($0) }) async throws -> AccountToken {
        let verifier = try OAuthClient.random()
        state = try OAuthClient.random()
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host:"127.0.0.1", port:.any)
        let socket = try NWListener(using:parameters, on:.any)
        listener = socket
        let (code, uri): (String,String) = try await withCheckedThrowingContinuation { done in
            pending = done
            socket.stateUpdateHandler = { [weak self] result in
                MainActor.assumeIsolated {
                    guard let self, self.pending != nil else { return }
                    switch result {
                    case .ready:
                        guard let port = self.listener?.port, self.redirect.isEmpty else { return }
                        self.host = "\(client.host):\(port.rawValue)"
                        self.redirect = "http://" + self.host + "/"
                        do {
                            let url = try client.login(redirect:self.redirect, state:self.state, verifier:verifier)
                            guard open(url) else { throw Problem("Couldn’t open the default browser.") }
                        } catch { self.end(.failure(error)) }
                    case .failed: self.end(.failure(Problem("Couldn’t start the local sign-in callback.")))
                    default: break
                    }
                }
            }
            socket.newConnectionHandler = { [weak self] connection in
                MainActor.assumeIsolated {
                    guard let self, self.connections.count < 8 else { connection.cancel(); return }
                    self.connections.append(connection)
                    connection.start(queue:.main)
                    self.read(connection, buffer:Data())
                }
            }
            socket.start(queue:.main)
            timeout = Task { [weak self] in
                try? await Task.sleep(for:.seconds(240))
                if !Task.isCancelled { self?.end(.failure(Problem("Sign-in timed out. Try again."))) }
            }
        }
        try Task.checkCancellation()
        return try await client.exchange(["grant_type":"authorization_code","code":code,"redirect_uri":uri,"code_verifier":verifier],http:http)
    }
    private func read(_ connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength:1, maximumLength:16384) { [weak self] data,_,ended,error in
            MainActor.assumeIsolated {
                guard let self, self.pending != nil else { connection.cancel(); return }
                let joined = buffer + (data ?? Data())
                if joined.count < 16384, error == nil, !ended, joined.range(of:Data("\r\n\r\n".utf8)) == nil {
                    self.read(connection, buffer:joined)
                    return
                }
                self.connections.removeAll { $0 === connection }
                let code = OAuthClient.readCallback(String(decoding:joined,as:UTF8.self), state:self.state, host:self.host)
                let ok = code?.isEmpty == false
                let result = ok ? "Return to Luma to finish connecting. You may close this tab." : "Sign-in was not completed. Return to Luma."
                let response = "HTTP/1.1 \(ok ? "200 OK" : "400 Bad Request")\r\nCache-Control: no-store\r\nContent-Type: text/plain; charset=utf-8\r\nContent-Length: \(result.utf8.count)\r\nConnection: close\r\n\r\n" + result
                connection.send(content:Data(response.utf8),completion:.contentProcessed { _ in connection.cancel() })
                if let code {
                    if code.isEmpty { self.end(.failure(Problem("Permission was declined. No account was added."))) }
                    else { self.end(.success((code,self.redirect))) }
                }
            }
        }
    }
    func cancel() { end(.failure(CancellationError())) }
    private func end(_ result: Result<(String,String),Error>) {
        timeout?.cancel()
        listener?.cancel()
        connections.forEach { $0.cancel() }
        connections = []
        listener = nil
        let callback = pending
        pending = nil
        callback?.resume(with:result)
    }
}
