import Foundation
import Security

// Connectors and cloud requests use a dedicated, cookie-free transport. Only a
// provider adapter constructs requests. No token is sent along a redirect.
final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

struct HTTPClient {
    let perform: (URLRequest) async throws -> (Data, Int)
    static let live = HTTPClient { request in
        guard let url = request.url, url.scheme == "https", url.port == nil, url.user == nil, url.password == nil,
              let host = url.host, allowedHosts.contains(host) else { throw Problem("Unsupported service address.") }
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForResource = 110
        let session = URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let (data, response) = try await session.data(for: request)
        try Task.checkCancellation()
        guard let http = response as? HTTPURLResponse, data.count < 8_000_000 else { throw Problem("Unexpected or oversized response.") }
        return (data, http.statusCode)
    }
    private static let allowedHosts: Set<String> = [
        "oauth2.googleapis.com","login.microsoftonline.com","www.googleapis.com","gmail.googleapis.com",
        "tasks.googleapis.com","graph.microsoft.com","api.github.com","api.openai.com",
        "calendar.google.com","outlook.office365.com","outlook.office.com","outlook.live.com"
    ]
    static func encoded(_ pairs: [String: String]) -> String {
        let allowed = CharacterSet(charactersIn: "0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ-._~")
        func escape(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: allowed) ?? "" }
        return pairs.sorted { $0.key < $1.key }.map { escape($0.key) + "=" + escape($0.value) }.joined(separator: "&")
    }
    static func url(_ path: String, parameters: [String: String] = [:]) throws -> URL {
        guard let url = URL(string: path + (parameters.isEmpty ? "" : "?" + encoded(parameters))) else { throw Problem("Invalid service address.") }
        return url
    }
    func json(_ request: URLRequest) async throws -> Any {
        let (data,status) = try await perform(request)
        switch status {
        case 200..<300: break
        case 401: throw Problem("Sign-in expired. Disconnect this account and connect again.")
        case 403: throw Problem("Access denied. Check permissions, enabled APIs and your organization’s policy.")
        case 404: throw Problem("The requested resource is unavailable. Check your account or public repository.")
        case 429: throw Problem("The service is busy or rate-limited. Try again later.")
        default: throw Problem("The service returned HTTP \(status). Try again later.")
        }
        guard let object = try? JSONSerialization.jsonObject(with: data) else { throw Problem("The service returned an unexpected response.") }
        return object
    }
}

enum KeyVault {
    private static func base(_ account: String) -> [String: Any] {
        let service = (Bundle.main.bundleIdentifier ?? "studio.luma.tests") + ".credentials"
        return [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                kSecAttrAccount as String: account, kSecAttrSynchronizable as String: false]
    }
    static func put(_ data: Data, for account: String) throws {
        let query = base(account)
        let change = [kSecValueData as String: data]
        var status = SecItemUpdate(query as CFDictionary, change as CFDictionary)
        if status == errSecItemNotFound {
            var new = query
            new[kSecValueData as String] = data
            new[kSecAttrLabel as String] = "Luma · " + account
            status = SecItemAdd(new as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw Problem("Couldn’t save in Keychain (\(status)). Check your login keychain.") }
    }
    static func get(_ account: String) throws -> Data? {
        var query = base(account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = item as? Data else { throw Problem("Keychain access was unavailable (\(status)).") }
        return data
    }
    static func delete(_ account: String) throws {
        let status = SecItemDelete(base(account) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw Problem("Couldn’t remove the credential from Keychain (\(status)).") }
    }
}
