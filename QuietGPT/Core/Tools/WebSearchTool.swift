import Foundation
import Security

nonisolated enum WebSearchKey {
    private static let credential = ToolCredential(service: "web-search", account: "brave")

    static func read() -> String? { credential.read() }
    static func save(_ value: String) -> Bool { credential.save(value) }
    @discardableResult
    static func remove() -> Bool { credential.remove() }
}

nonisolated struct ToolCredential {
    let service: String
    let account: String

    private var item: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: (Bundle.main.bundleIdentifier ?? "QuietGPT") + "." + service,
            kSecAttrAccount as String: account,
        ]
    }

    func read() -> String? {
        var query = item
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    func save(_ value: String) -> Bool {
        let query = item
        let data = Data(value.utf8)
        let update = [kSecValueData as String: data]
        switch SecItemUpdate(query as CFDictionary, update as CFDictionary) {
        case errSecSuccess: return true
        case errSecItemNotFound:
            var entry = query
            entry[kSecValueData as String] = data
            entry[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            return SecItemAdd(entry as CFDictionary, nil) == errSecSuccess
        default: return false
        }
    }

    @discardableResult
    func remove() -> Bool {
        let status = SecItemDelete(item as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }

    @discardableResult
    static func removeAll(service: String) -> Bool {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: (Bundle.main.bundleIdentifier ?? "QuietGPT") + "." + service,
        ]
        let status = SecItemDelete(query as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }
}

nonisolated struct WebSearchTool: AssistantTool {
    static let toolName = "web_search"
    let name = Self.toolName
    let description = "Search public web sources for this request. Send a concise public query or the public URL the user wants researched. Returns source links and relevant excerpts."
    let parameters = [ToolParameter(name: "query", type: "string", description: "Public search terms or URL. Omit private information, conversation history and credentials.")]
    let tier = ToolTier.internet

    private let key: String
    private let fetch: @Sendable (URLRequest) async throws -> (Data, URLResponse)

    init(key: String, fetch: @escaping @Sendable (URLRequest) async throws -> (Data, URLResponse) = { try await ToolHTTP.load($0) }) {
        self.key = key
        self.fetch = fetch
    }

    func step(_ arguments: [String: String], context: ToolContext) async -> ToolStep {
        let query = arguments["query"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !query.isEmpty, query.count <= 400 else {
            return .result(ToolResult(text: "Use a public search query of 1–400 characters.", summary: "Invalid search query", ok: false))
        }
        let proposal = ToolProposal(tool: name, title: String(localized: "Search the web"), lines: [query, String(localized: "This query will be sent to Brave Search.")])
        return .proposal(proposal) {
            await search(query)
        }
    }

    private func search(_ query: String) async -> ToolResult {
        var endpoint = URLComponents()
        endpoint.scheme = "https"
        endpoint.host = "api.search.brave.com"
        endpoint.path = "/res/v1/llm/context"
        endpoint.queryItems = [URLQueryItem(name: "q", value: query)]
        endpoint.percentEncodedQuery = endpoint.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        guard let url = endpoint.url else { return Self.failed }
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue(key, forHTTPHeaderField: "X-Subscription-Token")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        do {
            let (data, response) = try await fetch(request)
            guard let http = response as? HTTPURLResponse else { return Self.failed }
            if http.statusCode == 401 || http.statusCode == 403 {
                return ToolResult(text: "Brave Search did not accept the API key. Tell the user to check their key and plan.", summary: String(localized: "Search key rejected"), ok: false)
            }
            if http.statusCode == 429 {
                return ToolResult(text: "Brave Search rate limit was reached. Do not retry this turn.", summary: String(localized: "Search limit reached"), ok: false)
            }
            guard http.statusCode == 200,
                  let response = try? JSONDecoder().decode(Response.self, from: data)
            else { return Self.failed }
            var urls: [URL] = []
            var passages: [String] = []
            for source in response.grounding?.generic ?? [] {
                guard let url = URL(string: source.url), url.scheme == "https", url.host() != nil,
                      url.user == nil, url.password == nil, !urls.contains(url) else { continue }
                let excerpt = source.snippets.prefix(2).map { Self.plain($0, limit: 450) }.filter { !$0.isEmpty }.joined(separator: "\n")
                guard !excerpt.isEmpty else { continue }
                urls.append(url)
                passages.append("\(Self.plain(source.title, limit: 120))\n\(Self.plain(url.absoluteString, limit: 300))\n\(excerpt)")
                if urls.count == 3 { break }
            }
            guard !urls.isEmpty else {
                return ToolResult(text: "No usable excerpts were found. Try a public title, author or alternative wording, or tell the user what remains unverified.", summary: String(localized: "No sources found"), ok: false)
            }
            return ToolResult(text: passages.joined(separator: "\n\n"), summary: String(localized: "Found \(urls.count) web sources"), sources: urls)
        } catch {
            return Self.failed
        }
    }

    private static var failed: ToolResult {
        ToolResult(text: "Web search failed. Tell the user you could not verify the information.", summary: String(localized: "Web search failed"), ok: false)
    }

    private static func plain(_ text: String, limit: Int) -> String {
        ToolHTTP.untrustedText(text, limit: limit)
    }

    private struct Response: Decodable {
        struct Grounding: Decodable {
            struct Result: Decodable {
                let url: String
                let title: String
                let snippets: [String]
            }
            let generic: [Result]?
        }
        let grounding: Grounding?
    }
}

nonisolated enum ToolHTTP {
    static func untrustedText(_ text: String, limit: Int) -> String {
        String(text.prefix(limit)).replacingOccurrences(of: "<", with: "‹").replacingOccurrences(of: ">", with: "›")
    }

    static func load(_ request: URLRequest) async throws -> (Data, URLResponse) {
        let session = URLSession(configuration: .ephemeral, delegate: NoRedirect(), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        return try await session.data(for: request)
    }

    private final class NoRedirect: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

}
