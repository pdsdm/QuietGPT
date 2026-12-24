import Foundation
import Observation

nonisolated struct Integration: Codable, Equatable, Identifiable, Sendable {
    enum Kind: String, Codable, Sendable {
        case mcp, github, weather, savedBridge
    }

    let id: String
    let name: String
    let detail: String
    let symbol: String
    let kind: Kind
    var endpoint: URL?
    var icon: URL? = nil
    var keyHeader: String? = nil
    var keyTemplate: String? = nil
    var keyRequired: Bool? = nil
    var signsIn: Bool? = nil

    var needsKey: Bool { keyHeader != nil && keyRequired == true }
    var host: String? { kind == .mcp ? endpoint?.host() : nil }

    func header(for key: String) -> MCPHeader? {
        guard let keyHeader, let keyTemplate, let key = MCPKey.cleaned(key, template: keyTemplate) else { return nil }
        let value = keyTemplate.replacing(/\{[^{}]*\}/, with: { _ in key })
        return MCPHeader(name: keyHeader, value: value)
    }

    func connection(key: String?) -> MCPConnection? {
        guard kind == .mcp, let endpoint else { return nil }
        return MCPConnection(endpoint: endpoint, token: nil, allowedTools: id == "exa" ? ["web_search_exa", "web_search"] : [], header: key.flatMap { header(for: $0) })
    }

    static var exa: Self {
        Self(id: "exa", name: "Exa", detail: String(localized: "Find web sources and recent information"), symbol: "globe", kind: .mcp, endpoint: URL(string: "https://mcp.exa.ai/mcp"))
    }

    static var featured: [Self] {
        [
            exa,
            Self(id: "deepwiki", name: "DeepWiki", detail: String(localized: "Ask about public GitHub repositories"), symbol: "book.closed", kind: .mcp, endpoint: URL(string: "https://mcp.deepwiki.com/mcp")),
            Self(id: "github", name: "GitHub", detail: String(localized: "Find public projects and repositories"), symbol: "chevron.left.forwardslash.chevron.right", kind: .github),
            Self(id: "weather", name: "Open‑Meteo", detail: String(localized: "Get a forecast for any city"), symbol: "cloud.sun", kind: .weather),
            Self(id: "notion", name: "Notion", detail: String(localized: "Find and edit your Notion pages"), symbol: "note.text", kind: .mcp, endpoint: URL(string: "https://mcp.notion.com/mcp")),
            Self(id: "todoist", name: "Todoist", detail: String(localized: "See and change your tasks"), symbol: "checklist", kind: .mcp, endpoint: URL(string: "https://ai.todoist.net/mcp")),
            Self(id: "linear", name: "Linear", detail: String(localized: "Follow the issues of your projects"), symbol: "list.bullet.rectangle", kind: .mcp, endpoint: URL(string: "https://mcp.linear.app/mcp")),
            Self(id: "kiwi", name: "Kiwi.com", detail: String(localized: "Find flights and prices"), symbol: "airplane", kind: .mcp, endpoint: URL(string: "https://mcp.kiwi.com")),
            Self(id: "trivago", name: "trivago", detail: String(localized: "Compare hotel prices"), symbol: "bed.double", kind: .mcp, endpoint: URL(string: "https://mcp.trivago.com/mcp")),
            Self(id: "context7", name: "Context7", detail: String(localized: "Read current documentation of code libraries"), symbol: "books.vertical", kind: .mcp, endpoint: URL(string: "https://mcp.context7.com/mcp")),
            Self(id: "github-account", name: String(localized: "GitHub account"), detail: String(localized: "Read your repositories, issues and pull requests"), symbol: "chevron.left.forwardslash.chevron.right", kind: .mcp, endpoint: URL(string: "https://api.githubcopilot.com/mcp/readonly"), keyHeader: "Authorization", keyTemplate: "Bearer {key}", keyRequired: true),
            Self(id: "supabase", name: "Supabase", detail: String(localized: "Read your projects and databases"), symbol: "cylinder.split.1x2", kind: .mcp, endpoint: URL(string: "https://mcp.supabase.com/mcp?read_only=true"), keyHeader: "Authorization", keyTemplate: "Bearer {key}", keyRequired: false),
            Self(id: "supabase-write", name: String(localized: "Supabase with changes"), detail: String(localized: "Read and change your projects and databases"), symbol: "cylinder.split.1x2", kind: .mcp, endpoint: URL(string: "https://mcp.supabase.com/mcp"), keyHeader: "Authorization", keyTemplate: "Bearer {key}", keyRequired: false),
            Self(id: "stripe", name: "Stripe", detail: String(localized: "See and manage payments and customers"), symbol: "creditcard", kind: .mcp, endpoint: URL(string: "https://mcp.stripe.com"), keyHeader: "Authorization", keyTemplate: "Bearer {key}", keyRequired: false),
            Self(id: "perplexity", name: "Perplexity", detail: String(localized: "Search the web with your Perplexity account"), symbol: "magnifyingglass", kind: .mcp, endpoint: URL(string: "https://api.perplexity.ai/mcp"), keyHeader: "Authorization", keyTemplate: "Bearer {key}", keyRequired: false),
            Self(id: "firecrawl", name: "Firecrawl", detail: String(localized: "Search the web and read pages"), symbol: "flame", kind: .mcp, endpoint: URL(string: "https://mcp.firecrawl.dev/v2/mcp"), keyHeader: "Authorization", keyTemplate: "Bearer {key}", keyRequired: true),
            Self(id: "browser-use", name: "Browser Use", detail: String(localized: "Let a cloud browser do web tasks"), symbol: "macwindow", kind: .mcp, endpoint: URL(string: "https://api.browser-use.com/v3/mcp"), keyHeader: "Authorization", keyTemplate: "Bearer {key}", keyRequired: true),
            Self(id: "telnyx", name: "Telnyx", detail: String(localized: "Manage calls, messages and phone numbers"), symbol: "phone", kind: .mcp, endpoint: URL(string: "https://api.telnyx.com/v2/ai/mcp"), signsIn: true),
            Self(id: "aws", name: "AWS", detail: String(localized: "Search the AWS documentation"), symbol: "cloud", kind: .mcp, endpoint: URL(string: "https://knowledge-mcp.global.api.aws")),
        ]
    }

    static var savedBridge: Self {
        Self(id: "saved-bridge", name: String(localized: "My CLI server"), detail: String(localized: "Use your saved server and command-line tools"), symbol: "terminal", kind: .savedBridge)
    }

    var connection: MCPConnection? {
        if kind == .savedBridge { return MCPConnection.read() }
        return connection(key: keyHeader == nil ? nil : endpoint.flatMap { MCPKey.read(for: $0) })
    }

    var nativeTool: (any AssistantTool)? {
        switch kind {
        case .github: PublicLookupTool(service: .github)
        case .weather: PublicLookupTool(service: .weather)
        case .mcp, .savedBridge: nil
        }
    }
}

@MainActor
@Observable
final class InstalledIntegrations {
    static let shared = InstalledIntegrations()

    private let defaults: UserDefaults
    private let key = "installedIntegrations"
    private(set) var items: [Integration]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let data = defaults.data(forKey: key) ?? Data()
        items = (try? JSONDecoder().decode([Integration].self, from: data)) ?? []
        if MCPConnection.read() != nil, !items.contains(where: { $0.id == Integration.savedBridge.id }) {
            items.append(.savedBridge)
        }
    }

    func add(_ item: Integration) {
        guard !items.contains(where: { $0.id == item.id }) else { return }
        items.append(item)
        save()
    }

    func remove(_ item: Integration) {
        if item.kind == .mcp, let endpoint = item.endpoint {
            MCPKey.remove(for: endpoint)
            MCPSignIn.remove(for: endpoint)
        }
        items.removeAll { $0.id == item.id }
        save()
    }

    func removeAll() {
        MCPKey.removeAll()
        items = []
        defaults.removeObject(forKey: key)
    }

    private func save() {
        defaults.set(try? JSONEncoder().encode(items), forKey: key)
    }
}

nonisolated struct PublicLookupTool: AssistantTool {
    enum Service: Sendable { case github, weather }
    let service: Service
    var name: String { service == .github ? "github_public_search" : "weather_forecast" }
    var description: String {
        service == .github ? "Find public GitHub repositories by name or topic." : "Get the weather forecast for the next seven days in a named city, including temperature and chance of rain."
    }
    var parameters: [ToolParameter] {
        [ToolParameter(name: "query", type: "string", description: service == .github ? "Public repository search terms" : "City to look up, e.g. Barcelona")]
    }
    let tier = ToolTier.internet

    func step(_ arguments: [String: String], context: ToolContext) async -> ToolStep {
        let query = arguments["query"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !query.isEmpty, query.count <= 160 else {
            return .result(ToolResult(text: "Provide a short public query.", summary: String(localized: "Invalid search query"), ok: false))
        }
        let provider = service == .github ? "GitHub" : "Open‑Meteo"
        let proposal = ToolProposal(tool: name, title: String(localized: "Search \(provider)"), lines: [query, provider])
        return .proposal(proposal) {
            do {
                switch service {
                case .github: return try await github(query)
                case .weather: return try await weather(query)
                }
            } catch {
                return ToolResult(text: "The service could not return data. Tell the user what remains unverified.", summary: String(localized: "Connected tool failed"), ok: false)
            }
        }
    }

    private func github(_ query: String) async throws -> ToolResult {
        let response: GitHubResponse = try await get("https://api.github.com/search/repositories", ["q": query, "per_page": "4"])
        let repositories = response.items.prefix(4)
        guard !repositories.isEmpty else {
            return ToolResult(text: "No public repositories matched this query.", summary: "GitHub", ok: false)
        }
        let text = repositories.map { "\($0.full_name) — \($0.description ?? "") (\($0.stargazers_count) stars)" }.joined(separator: "\n")
        return ToolResult(text: ToolHTTP.untrustedText(text, limit: 2300), summary: "GitHub", sources: repositories.map(\.html_url))
    }

    private func weather(_ query: String) async throws -> ToolResult {
        let matches: Places = try await get("https://geocoding-api.open-meteo.com/v1/search", ["name": query, "count": "4"])
        guard let place = matches.results?.first else {
            return ToolResult(text: "No place matched. Ask for the city and country.", summary: "Open‑Meteo", ok: false)
        }
        let forecast: Forecast = try await get("https://api.open-meteo.com/v1/forecast", [
            "latitude": String(place.latitude), "longitude": String(place.longitude), "timezone": "auto",
            "daily": "temperature_2m_max,temperature_2m_min,precipitation_probability_max",
        ])
        let days = forecast.daily
        let count = min(days.time.count, days.temperature_2m_min.count, days.temperature_2m_max.count, days.precipitation_probability_max.count)
        let conditions = (0..<count).map { index in
            let low = days.temperature_2m_min[index].map { "\($0) °C" } ?? "unavailable"
            let high = days.temperature_2m_max[index].map { "\($0) °C" } ?? "unavailable"
            let rain = days.precipitation_probability_max[index].map { "\($0)%" } ?? "unavailable"
            return "\(days.time[index]): low \(low), high \(high); rain probability \(rain)"
        }.joined(separator: "\n")
        let location = [place.name, place.country].compactMap { $0 }.joined(separator: ", ")
        return ToolResult(text: "\(location)\n\(conditions)", summary: "Open‑Meteo", sources: [URL(string: "https://open-meteo.com/")!])
    }

    private func get<T: Decodable>(_ path: String, _ parameters: [String: String]) async throws -> T {
        var url = URLComponents(string: path)!
        url.queryItems = parameters.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        var request = URLRequest(url: url.url!, timeoutInterval: 15)
        request.setValue("QuietGPT", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await ToolHTTP.load(request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw MCPConnectorError.unreachable }
        return try JSONDecoder().decode(T.self, from: data)
    }

    private struct GitHubResponse: Decodable {
        struct Repository: Decodable {
            let full_name: String
            let description: String?
            let stargazers_count: Int
            let html_url: URL
        }
        let items: [Repository]
    }

    private struct Places: Decodable {
        struct Place: Decodable {
            let name: String
            let country: String?
            let latitude: Double
            let longitude: Double
        }
        let results: [Place]?
    }

    private struct Forecast: Decodable {
        struct Days: Decodable {
            let time: [String]
            let temperature_2m_max: [Double?]
            let temperature_2m_min: [Double?]
            let precipitation_probability_max: [Int?]
        }
        let daily: Days
    }
}
