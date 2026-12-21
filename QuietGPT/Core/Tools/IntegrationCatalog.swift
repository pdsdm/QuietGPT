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

    static var exa: Self {
        Self(id: "exa", name: "Exa", detail: String(localized: "Find web sources and recent information"), symbol: "globe", kind: .mcp, endpoint: URL(string: "https://mcp.exa.ai/mcp"))
    }

    static var featured: [Self] {
        [
            exa,
            Self(id: "deepwiki", name: "DeepWiki", detail: String(localized: "Ask about public GitHub repositories"), symbol: "book.closed", kind: .mcp, endpoint: URL(string: "https://mcp.deepwiki.com/mcp")),
            Self(id: "github", name: "GitHub", detail: String(localized: "Find public projects and repositories"), symbol: "chevron.left.forwardslash.chevron.right", kind: .github),
            Self(id: "weather", name: "Open‑Meteo", detail: String(localized: "Get a forecast for any city"), symbol: "cloud.sun", kind: .weather),
        ]
    }

    static var savedBridge: Self {
        Self(id: "saved-bridge", name: String(localized: "My CLI server"), detail: String(localized: "Use your saved server and command-line tools"), symbol: "terminal", kind: .savedBridge)
    }

    var connection: MCPConnection? {
        if kind == .savedBridge { return MCPConnection.read() }
        guard kind == .mcp, var endpoint else { return nil }
        if id == Self.exa.id, let key = ExaKey.read(), var parts = URLComponents(url: endpoint, resolvingAgainstBaseURL: false) {
            parts.queryItems = [URLQueryItem(name: "exaApiKey", value: key)]
            endpoint = parts.url ?? endpoint
        }
        return MCPConnection(endpoint: endpoint, token: nil, allowedTools: id == "exa" ? ["web_search_exa", "web_search"] : [])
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
        items.removeAll { $0.id == item.id }
        save()
    }

    func removeAll() {
        items = []
        defaults.removeObject(forKey: key)
    }

    private func save() {
        defaults.set(try? JSONEncoder().encode(items), forKey: key)
    }
}

nonisolated enum IntegrationRegistry {
    private struct Result: Decodable {
        struct Entry: Decodable {
            struct Server: Decodable {
                struct Remote: Decodable {
                    struct Header: Decodable {
                        let isRequired: Bool?
                        let isSecret: Bool?
                    }
                    let type: String
                    let url: String?
                    let headers: [Header]?
                }
                struct Icon: Decodable {
                    let src: String
                    let mimeType: String?
                }
                let name: String
                let title: String?
                let description: String
                let remotes: [Remote]?
                let icons: [Icon]?
            }
            let server: Server
        }
        let servers: [Entry]
    }

    static func search(_ query: String, fetch: @Sendable (URLRequest) async throws -> (Data, URLResponse) = { try await ToolHTTP.load($0) }) async throws -> [Integration] {
        var url = URLComponents(string: "https://registry.modelcontextprotocol.io/v0.1/servers")!
        url.queryItems = [.init(name: "version", value: "latest"), .init(name: "limit", value: "40"), .init(name: "search", value: String(query.prefix(80)))]
        let (data, response) = try await fetch(URLRequest(url: url.url!, timeoutInterval: 12))
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw MCPConnectorError.unreachable }
        let entries = try JSONDecoder().decode(Result.self, from: data).servers
        var endpoints = Set(Integration.featured.compactMap(\.endpoint))
        return entries.compactMap { entry in
            let server = entry.server
            let endpoint = server.remotes?.lazy.compactMap { remote -> URL? in
                guard remote.type == "streamable-http", let text = remote.url,
                      !(remote.headers ?? []).contains(where: { $0.isRequired == true || $0.isSecret == true }),
                      !text.contains("{"), !text.contains("}"),
                      let url = MCPConnection.endpoint(from: text), url.scheme == "https",
                      let host = url.host()?.lowercased(), host.contains("."), !host.hasSuffix(".local"),
                      !host.hasSuffix(".localhost"), host.contains(where: \.isLetter)
                else { return nil }
                return url
            }.first
            guard let endpoint, endpoints.insert(endpoint).inserted else { return nil }
            let icon = server.icons?.lazy.compactMap { icon -> URL? in
                guard let url = URL(string: icon.src), url.scheme == "https", icon.mimeType != "image/svg+xml",
                      !icon.src.lowercased().hasSuffix(".svg")
                else { return nil }
                return url
            }.first
            return Integration(id: server.name, name: server.title ?? server.name, detail: String(server.description.prefix(160)), symbol: "shippingbox", kind: .mcp, endpoint: endpoint, icon: icon)
        }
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
