import Foundation

nonisolated struct SearchService: Sendable {
    struct Pages: Sendable {
        let tool: String
        let parameters: [ToolParameter]
        let arguments: @Sendable (_ urls: String, _ characters: Int) -> [String: String]
    }

    let connection: MCPConnection
    let tool: String
    let parameters: [ToolParameter]
    let retries: Int
    let rest: TimeInterval
    let arguments: @Sendable (_ query: String, _ objective: String, _ count: Int) -> [String: String]
    let text: @Sendable (_ raw: String) -> String
    var pages: Pages?

    static let all: [SearchService] = [parallel, exa, you, firecrawl].compactMap { $0 }
    static let session = UUID().uuidString.lowercased()

    static let parallel = connection("https://mcp.parallel.ai/mcp").map { connection in
        SearchService(
            connection: connection,
            tool: "web_search",
            parameters: [
                ToolParameter(name: "objective", type: "string", description: "Goal."),
                ToolParameter(name: "search_queries", type: "array", description: "Key words."),
                ToolParameter(name: "session_id", type: "string", description: "Session."),
            ],
            retries: 1,
            rest: 120,
            arguments: { query, objective, _ in
                let words = WikipediaSearchTool.keywords(in: query)
                return ["objective": "\(query)\n\(objective)", "search_queries": list(words == query || words.isEmpty ? [query] : [query, words]), "session_id": session]
            },
            text: { SearchResults.parallel($0) },
            pages: Pages(
                tool: "web_fetch",
                parameters: [
                    ToolParameter(name: "urls", type: "array", description: "Pages."),
                    ToolParameter(name: "full_content", type: "boolean", description: "Whole page."),
                    ToolParameter(name: "session_id", type: "string", description: "Session."),
                ],
                arguments: { urls, _ in ["urls": urls, "full_content": "true", "session_id": session] }
            )
        )
    }

    static let exa = Integration.exa.connection.map { connection in
        SearchService(
            connection: connection,
            tool: "web_search_exa",
            parameters: [
                ToolParameter(name: "query", type: "string", description: "Question."),
                ToolParameter(name: "objective", type: "string", description: "Goal."),
                ToolParameter(name: "numResults", type: "number", description: "Results."),
            ],
            retries: 3,
            rest: 600,
            arguments: { ["query": $0, "objective": $1, "numResults": String($2)] },
            text: { $0 },
            pages: Pages(
                tool: "web_fetch_exa",
                parameters: [
                    ToolParameter(name: "urls", type: "array", description: "Pages."),
                    ToolParameter(name: "maxCharacters", type: "number", description: "Characters for each page."),
                ],
                arguments: { ["urls": $0, "maxCharacters": String($1)] }
            )
        )
    }

    static let you = connection("https://api.you.com/mcp/free").map { connection in
        SearchService(
            connection: connection,
            tool: "you-search",
            parameters: [
                ToolParameter(name: "query", type: "string", description: "Question."),
                ToolParameter(name: "count", type: "integer", description: "Results."),
            ],
            retries: 2,
            rest: 300,
            arguments: { query, _, count in ["query": query, "count": String(count + 4)] },
            text: { SearchResults.you($0) }
        )
    }

    static let firecrawl = connection("https://mcp.firecrawl.dev/v2/mcp").map { connection in
        SearchService(
            connection: connection,
            tool: "firecrawl_search",
            parameters: [
                ToolParameter(name: "query", type: "string", description: "Question."),
                ToolParameter(name: "limit", type: "integer", description: "Results."),
                ToolParameter(name: "objective", type: "string", description: "Goal."),
            ],
            retries: 1,
            rest: 1800,
            arguments: { query, _, count in ["query": query, "limit": String(min(10, count + 4)), "objective": query] },
            text: { SearchResults.firecrawl($0) }
        )
    }

    private static func connection(_ link: String) -> MCPConnection? {
        MCPConnection.endpoint(from: link).map { MCPConnection(endpoint: $0, token: nil, allowedTools: []) }
    }

    private static func list(_ items: [String]) -> String {
        (try? JSONEncoder().encode(items)).map { String(decoding: $0, as: UTF8.self) } ?? "[]"
    }
}

nonisolated enum SearchResults {
    private struct Entry {
        let title: String
        let link: String
        let published: String?
        let text: String
    }

    private static let hidden = ["youtube.com", "youtu.be", "facebook.com", "instagram.com", "tiktok.com", "twitter.com", "x.com", "pinterest.com", "fandom.com", "metapedia.org"]
    private static let official = #"(^|\.)((gov|gob|gouv|govern|go|gc|admin)\.[a-z]{2}|gov|edu|int|europa\.eu|[a-z]{2}\.wikipedia\.org)$"#
    private static let shortLine = 60

    static func parallel(_ raw: String) -> String {
        joined(items(raw, path: ["results"]).map { item in
            let texts = (item["excerpts"] as? [String] ?? []) + [item["full_content"] as? String].compactMap { $0 }
            return Entry(title: string(item["title"]), link: string(item["url"]), published: item["publish_date"] as? String, text: texts.joined(separator: "\n"))
        })
    }

    static func you(_ raw: String) -> String {
        joined((items(raw, path: ["results", "web"]) + items(raw, path: ["results", "news"])).map { item in
            let texts = [string(item["description"])] + (item["snippets"] as? [String] ?? [])
            return Entry(title: string(item["title"]), link: string(item["url"]), published: item["page_age"] as? String, text: string(item["title"]) + ". " + texts.joined(separator: "\n"))
        })
    }

    static func firecrawl(_ raw: String) -> String {
        let entries = items(raw, path: ["data", "web"]).map { item in
            Entry(title: string(item["title"]), link: string(item["url"]), published: nil, text: string(item["title"]) + ". " + string(item["description"]))
        }
        return joined(entries.filter(isOfficial) + entries.filter { !isOfficial($0) })
    }

    static func isHidden(_ url: URL) -> Bool {
        let host = url.host()?.lowercased() ?? ""
        return hidden.contains { host == $0 || host.hasSuffix("." + $0) }
    }

    private static func isOfficial(_ entry: Entry) -> Bool {
        URL(string: entry.link)?.host()?.lowercased().range(of: official, options: .regularExpression) != nil
    }

    static func published(_ text: String) -> String? {
        let day = String(text.prefix(10))
        guard day.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil else { return nil }
        let time = text.dropFirst(10).prefix(9)
        return day + (time.range(of: #"^T\d{2}:\d{2}:\d{2}$"#, options: .regularExpression) == nil ? "T12:00:00" : String(time)) + ".000Z"
    }

    static func filled(_ text: String) -> String {
        var lines: [String] = []
        var short = ""
        func close() {
            if !short.isEmpty { lines.append(short) }
            short = ""
        }
        for line in text.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed == "---" { continue }
            if trimmed.hasPrefix("|") || trimmed.count >= shortLine {
                close()
                lines.append(trimmed)
                continue
            }
            let part = trimmed.replacingOccurrences(of: #"^#+\s*"#, with: "", options: .regularExpression)
            short += (short.isEmpty ? "" : " · ") + part
            if short.count >= shortLine { close() }
        }
        close()
        return lines.joined(separator: "\n")
    }

    private static func joined(_ entries: [Entry]) -> String {
        entries.compactMap { entry -> String? in
            guard let url = URL(string: entry.link), url.scheme == "https", !isHidden(url), !entry.title.isEmpty else { return nil }
            let title = entry.title.replacingOccurrences(of: "\n", with: " ")
            let date = entry.published.flatMap(published).map { "\nPublished: \($0)" } ?? ""
            return "Title: \(title)\nURL: \(entry.link)\(date)\nHighlights:\n\(filled(entry.text))"
        }.joined(separator: "\n\n---\n\n")
    }

    private static func items(_ raw: String, path: [String]) -> [[String: Any]] {
        var value = try? JSONSerialization.jsonObject(with: Data(raw.utf8))
        for key in path { value = (value as? [String: Any])?[key] }
        return value as? [[String: Any]] ?? []
    }

    private static func string(_ value: Any?) -> String {
        (value as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

actor SearchCache {
    static let shared = SearchCache()

    private let lifetime: TimeInterval
    private let limit: Int
    private var entries: [String: (text: String, date: Date)] = [:]

    init(lifetime: TimeInterval = 900, limit: Int = 40) {
        self.lifetime = lifetime
        self.limit = limit
    }

    func text(for key: String, now: Date = .now) -> String? {
        guard let entry = entries[key], now.timeIntervalSince(entry.date) < lifetime else { return nil }
        return entry.text
    }

    func save(_ text: String, for key: String, now: Date = .now) {
        entries[key] = (text, now)
        if entries.count > limit, let oldest = entries.min(by: { $0.value.date < $1.value.date })?.key { entries[oldest] = nil }
    }
}
