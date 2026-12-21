import Foundation
import Security

nonisolated enum WebSearchKey {
    private static let credential = ToolCredential(service: "web-search", account: "brave")

    static func read() -> String? { credential.read() }
    static func save(_ value: String) -> Bool { credential.save(value) }
    @discardableResult
    static func remove() -> Bool { credential.remove() }
}

nonisolated enum ExaKey {
    private static let credential = ToolCredential(service: "web-search", account: "exa")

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
    static let searchNames = [toolName, "mcp_web_search_exa", "mcp_web_search", NewsFeedTool.toolName, WikipediaSearchTool.toolName]

    static func arguments(query: String, for parameters: [ToolParameter]) -> [String: String] {
        var arguments = ["query": query]
        let names = Set(parameters.map(\.name))
        if names.contains("objective") {
            arguments["objective"] = "Find the facts and figures that answer this question. Prefer the most recent figures and official sources, and give their year."
        }
        if names.contains("numResults") {
            arguments["numResults"] = String(sourceLimit)
        }
        return arguments
    }

    static func links(in text: String, limit: Int = 5) -> [URL] {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return [] }
        var urls: [URL] = []
        for match in detector.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let url = match.url, url.scheme == "https", url.host() != nil, url.user == nil, url.password == nil, !urls.contains(url) else { continue }
            urls.append(url)
            if urls.count == limit { break }
        }
        return urls
    }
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
        let searched = Self.query(for: query, now: context.now)
        let proposal = ToolProposal(tool: name, title: String(localized: "Search the web"), lines: [searched, String(localized: "This query will be sent to Brave Search.")])
        return .proposal(proposal) {
            await search(searched, now: context.now)
        }
    }

    static func query(for prompt: String, now: Date) -> String {
        let text = ToolRouter.normalized(prompt)
        let range = NSRange(text.startIndex..., in: text)
        guard currentWords?.firstMatch(in: text, range: range) != nil else { return prompt }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let year = String(calendar.component(.year, from: now))
        let years = (yearWords?.matches(in: text, range: range) ?? []).compactMap { match in
            Range(match.range, in: text).map { String(text[$0]) }
        }
        guard !years.contains(year) else { return prompt }
        let suffixed = prompt + " " + year
        return suffixed.count <= 400 ? suffixed : prompt
    }

    private func search(_ query: String, now: Date) async -> ToolResult {
        var endpoint = URLComponents()
        endpoint.scheme = "https"
        endpoint.host = "api.search.brave.com"
        endpoint.path = "/res/v1/llm/context"
        endpoint.queryItems = [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "maximum_number_of_urls", value: String(Self.sourceLimit)),
            URLQueryItem(name: "maximum_number_of_tokens", value: "2048"),
        ]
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
            var text = "Search date: \(Self.dateText(now)). Prefer the most recent figures and state their year."
            var urls: [URL] = []
            for source in response.grounding?.generic ?? [] {
                guard urls.count < Self.sourceLimit else { break }
                guard let url = URL(string: source.url), url.scheme == "https", url.host() != nil,
                      url.user == nil, url.password == nil, !urls.contains(url) else { continue }
                let date = Self.pageDate(response.sources?[source.url])
                var block = "\(Self.plain(source.title, limit: 120))\(date.map { " (\($0))" } ?? "")\n\(Self.plain(url.absoluteString, limit: 300))"
                var excerpts = 0
                for snippet in source.snippets.prefix(Self.snippetLimit) {
                    let excerpt = Self.plain(snippet, limit: Self.snippetCharacters)
                    guard !excerpt.isEmpty else { continue }
                    let candidate = block + "\n" + excerpt
                    guard text.count + 2 + candidate.count <= Self.textLimit else { break }
                    block = candidate
                    excerpts += 1
                }
                guard excerpts > 0 else { continue }
                text += "\n\n" + block
                urls.append(url)
            }
            guard !urls.isEmpty else {
                return ToolResult(text: "No usable excerpts were found. Try a public title, author or alternative wording, or tell the user what remains unverified.", summary: String(localized: "No sources found"), ok: false)
            }
            return ToolResult(text: text, summary: String(localized: "Found \(urls.count) web sources"), sources: urls)
        } catch {
            return Self.failed
        }
    }

    static let sourceLimit = 5
    private static let snippetLimit = 3
    private static let snippetCharacters = 500
    private static let textLimit = 3800
    private static let currentWords = try? NSRegularExpression(pattern: #"\b(now|current|currently|today|latest|this year|ahora|actual|actualmente|hoy|hoy en dia|este ano|ultimo|ultima|ara|actualment|avui|aquest any)\b"#)
    private static let yearWords = try? NSRegularExpression(pattern: #"\b\d{4}\b"#)

    private static var failed: ToolResult {
        ToolResult(text: "Web search failed. Tell the user you could not verify the information.", summary: String(localized: "Web search failed"), ok: false)
    }

    private static func plain(_ text: String, limit: Int) -> String {
        ToolHTTP.untrustedText(text, limit: limit)
    }

    private static func dateText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = .gmt
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    private static func pageDate(_ source: Response.Source?) -> String? {
        guard let age = source?.age, age.count > 1, let date = age[1], date.count == 10 else { return nil }
        return date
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
        struct Source: Decodable {
            let age: [String?]?

            init(from decoder: Decoder) throws {
                let container = try? decoder.container(keyedBy: CodingKeys.self)
                age = try? container?.decodeIfPresent([String?].self, forKey: .age)
            }

            private enum CodingKeys: String, CodingKey {
                case age
            }
        }
        let grounding: Grounding?
        let sources: [String: Source]?

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            grounding = try container.decodeIfPresent(Grounding.self, forKey: .grounding)
            sources = try? container.decodeIfPresent([String: Source].self, forKey: .sources)
        }

        private enum CodingKeys: String, CodingKey {
            case grounding
            case sources
        }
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
