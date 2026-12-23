import Foundation
import Security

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

nonisolated enum WebSearchTool {
    static let searchNames = [NewsFeedTool.toolName, WebLookupTool.toolName, "mcp_web_search_exa", "mcp_web_search", WikipediaSearchTool.toolName]
    private static let sourceLimit = 5
    private static let currentWords = try? NSRegularExpression(pattern: #"\b(now|current|currently|today|latest|this year|ahora|actual|actualmente|hoy|hoy en dia|este ano|ultimo|ultima|ara|actualment|avui|aquest any)\b"#)
    private static let yearWords = try? NSRegularExpression(pattern: #"\b\d{4}\b"#)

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
}

nonisolated struct WebLookupTool: AssistantTool {
    static let toolName = "web_search"
    let name = Self.toolName
    let description = "Search the web for public facts."
    let parameters = [
        ToolParameter(name: "query", type: "string", description: "Public question or key words."),
        ToolParameter(name: "objective", type: "string", description: "What to find.", required: false),
    ]
    let tier = ToolTier.internet

    private static let textLimit = 3200
    private let research: DeepResearch

    init(research: DeepResearch = .live()) {
        self.research = research
    }

    func step(_ arguments: [String: String], context: ToolContext) async -> ToolStep {
        let query = arguments["query"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !query.isEmpty, query.count <= 400 else {
            return .result(ToolResult(text: "Use a public search query of 1–400 characters.", summary: String(localized: "Invalid search query"), ok: false))
        }
        let objective = arguments["objective"] ?? "Find the facts and figures that answer this question. Prefer recent figures, official sources and quality press."
        return .proposal(ToolProposal(tool: name, title: String(localized: "Search the web"), lines: [query])) {
            await search(query, objective: objective)
        }
    }

    private func search(_ query: String, objective: String) async -> ToolResult {
        let sources = Array(await research.search(query, objective).prefix(5))
        let found = DeepText.passages(for: query, question: query, in: sources, used: [], limit: Self.textLimit, perSource: 6, prefersAmounts: SearchIntent.asksFigure(query))
        guard !found.text.isEmpty else {
            let summary = research.isLimited() ? String(localized: "Search limit reached") : String(localized: "No sources found")
            return ToolResult(text: "The web search found no sources. Tell the user that you could not check this now.", summary: summary, ok: false)
        }
        return ToolResult(text: found.text, summary: String(localized: "Searched the web"), sources: Array(found.urls.prefix(3)))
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
