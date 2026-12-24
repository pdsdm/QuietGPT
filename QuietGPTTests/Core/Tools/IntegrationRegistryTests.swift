import Foundation
import os
import Testing
@testable import QuietGPT

struct IntegrationRegistryTests {
    static func server(_ name: String, title: String? = nil, description: String = "Fixture", url: String, headers: [[String: Any]] = []) -> [String: Any] {
        var server: [String: Any] = ["name": name, "description": description, "remotes": [["type": "streamable-http", "url": url, "headers": headers]]]
        server["title"] = title
        return ["server": server]
    }

    static func reply(_ request: URLRequest, _ servers: [[String: Any]], cursor: String? = nil, status: Int = 200) throws -> (Data, URLResponse) {
        var body: [String: Any] = ["servers": servers]
        if let cursor { body["metadata"] = ["nextCursor": cursor] }
        return (try JSONSerialization.data(withJSONObject: body), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
    }

    @Test func keepsServersThatNeedOneKeyAndDropsTheRest() async throws {
        let bearer: [String: Any] = ["name": "Authorization", "value": "Bearer {api_key}", "isRequired": true, "isSecret": true]
        let plain: [String: Any] = ["name": "X-API-Key", "isRequired": true, "isSecret": true]
        let servers = [
            Self.server("a.one/bearer", url: "https://one.a.test/mcp", headers: [bearer]),
            Self.server("a.two/plain", url: "https://two.a.test/mcp", headers: [plain]),
            Self.server("a.three/both", url: "https://three.a.test/mcp", headers: [bearer, plain]),
            Self.server("a.four/template", url: "https://{tenant}.a.test/mcp"),
            Self.server("a.five/http", url: "http://five.a.test/mcp"),
            Self.server("a.six/local", url: "https://six.local/mcp"),
            Self.server("a.seven/payment", url: "https://seven.a.test/mcp", headers: [["name": "X-PAYMENT", "isRequired": true, "isSecret": true]]),
            Self.server("a.eight/two-values", url: "https://eight.a.test/mcp", headers: [["name": "Authorization", "value": "{user}:{password}", "isRequired": true]]),
            Self.server("a.nine/optional", url: "https://nine.a.test/mcp", headers: [["name": "Authorization", "isSecret": true]]),
        ]
        let found = try await IntegrationRegistry.search("fixture") { try Self.reply($0, servers) }
        let byID = Dictionary(uniqueKeysWithValues: found.map { ($0.id, $0) })
        #expect(Set(byID.keys) == ["a.one/bearer", "a.two/plain", "a.nine/optional"])
        #expect(byID["a.one/bearer"]?.needsKey == true)
        #expect(byID["a.one/bearer"]?.header(for: "Bearer secret") == MCPHeader(name: "Authorization", value: "Bearer secret"))
        #expect(byID["a.two/plain"]?.header(for: " secret ") == MCPHeader(name: "X-API-Key", value: "secret"))
        #expect(byID["a.two/plain"]?.header(for: "two words") == nil)
        #expect(byID["a.nine/optional"]?.needsKey == false)
        #expect(byID["a.nine/optional"]?.keyHeader == "Authorization")
    }

    private static func term(_ request: URLRequest, _ name: String = "search") -> String? {
        URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == name }?.value
    }

    @Test func ranksTitleMatchesAndKeylessServersAndRemovesDuplicates() async throws {
        let key: [String: Any] = ["name": "X-API-Key", "isRequired": true]
        let servers = [
            Self.server("z.a/other", description: "Reads rail data", url: "https://described.z.test/mcp"),
            Self.server("z.b/live-rail", url: "https://inside.z.test/mcp"),
            Self.server("z.c/rail-keyed", url: "https://keyed.z.test/mcp", headers: [key]),
            Self.server("z.d/rail-open", url: "https://open.z.test/mcp"),
            Self.server("z.e/copy", title: "Rail", url: "https://copy.z.test/mcp"),
            Self.server("z.f/rail", url: "https://copy.z.test/mcp/"),
        ]
        let found = try await IntegrationRegistry.search("rail") { try Self.reply($0, servers) }
        #expect(found.map(\.id) == ["z.e/copy", "z.d/rail-open", "z.c/rail-keyed", "z.b/live-rail", "z.a/other"])
    }

    @Test(arguments: [
        ("sentry", "dev.sentry/mcp", "com.insightfulpipe/sentry", "https://mcp.sentry.dev/mcp"),
        ("asana", "com.asana/mcp", "ai.collinearity/asana", "https://mcp.asana.com/mcp"),
        ("todoist", "net.todoist/mcp", "com.mr-bridge/todoist", "https://api.todoist.net/mcp"),
    ])
    func putsTheOwnerOfTheDomainFirst(query: String, owner: String, other: String, endpoint: String) async throws {
        let servers = [
            Self.server(other, title: query, url: "https://other.example.test/mcp"),
            Self.server(owner, url: endpoint),
        ]
        let found = try await IntegrationRegistry.search(query) { try Self.reply($0, servers) }
        #expect(found.first?.id == owner)
        #expect(found.first?.host == URL(string: endpoint)?.host())
    }

    @Test func leavesFeaturedServersOutOfTheResults() async throws {
        let featured = Integration.featured.compactMap(\.endpoint)
        #expect(featured.allSatisfy { $0.scheme == "https" })
        #expect(Set(Integration.featured.map(\.id)).count == Integration.featured.count)
        let servers = featured.enumerated().map { Self.server("z.a/copy-\($0.offset)", url: $0.element.absoluteString) }
        let found = try await IntegrationRegistry.search("copy") { try Self.reply($0, servers) }
        #expect(found.isEmpty)
    }

    @Test func searchesEachWordAndRanksByMatches() async throws {
        let terms = OSAllocatedUnfairLock(initialState: [String]())
        let found = try await IntegrationRegistry.search("google calendar") { request in
            let term = Self.term(request) ?? ""
            terms.withLock { $0.append(term) }
            switch term {
            case "calendar": return try Self.reply(request, [
                Self.server("z.a/calendar", url: "https://calendar.z.test/mcp"),
                Self.server("z.b/google-calendar", url: "https://both.z.test/mcp"),
            ])
            case "google": return try Self.reply(request, [Self.server("z.c/google-maps", url: "https://maps.z.test/mcp")])
            default: return try Self.reply(request, [])
            }
        }
        #expect(Set(terms.withLock { $0 }) == ["google-calendar", "calendar", "google"])
        #expect(found.first?.id == "z.b/google-calendar")
        #expect(found.count == 3)
    }

    @Test(arguments: [("tiempo", "weather"), ("Trenes", "trains"), ("traducción", "translate"), ("notícies", "news")])
    func searchesSpanishAndCatalanWordsInEnglish(word: String, english: String) async throws {
        let found = try await IntegrationRegistry.search(word) { request in
            try Self.reply(request, Self.term(request) == english ? [Self.server("z.a/\(english)", url: "https://\(english).z.test/mcp")] : [])
        }
        #expect(found.map(\.id) == ["z.a/\(english)"])
    }

    @Test func readsOneMorePageOnlyWhenFewResultsRemainAndCachesThem() async throws {
        let requests = OSAllocatedUnfairLock(initialState: [String]())
        let cache = IntegrationRegistry.Cache()
        let fetch: IntegrationRegistry.Fetch = { request in
            let cursor = Self.term(request, "cursor")
            requests.withLock { $0.append(cursor ?? "first") }
            let name = cursor == nil ? "one" : "two"
            return try Self.reply(request, [Self.server("z.a/\(name)-rail", url: "https://\(name).z.test/mcp")], cursor: cursor == nil ? "next" : "more")
        }
        for _ in 0..<2 {
            let found = try await IntegrationRegistry.search("rail", cache: cache, fetch: fetch)
            #expect(found.count == 2)
        }
        #expect(requests.withLock { $0 } == ["first", "next"])
        let many = (0..<6).map { Self.server("z.a/rail-\($0)", url: "https://\($0)-many.z.test/mcp") }
        let pages = OSAllocatedUnfairLock(initialState: 0)
        _ = try await IntegrationRegistry.search("rail") { request in
            pages.withLock { $0 += 1 }
            return try Self.reply(request, many, cursor: "next")
        }
        #expect(pages.withLock { $0 } == 1)
    }

    @Test func failsOnlyWhenEveryRequestFails() async throws {
        let found = try await IntegrationRegistry.search("google calendar") { request in
            try Self.reply(request, [Self.server("z.a/calendar", url: "https://calendar.z.test/mcp")], status: Self.term(request) == "calendar" ? 200 : 500)
        }
        #expect(found.count == 1)
        await #expect(throws: MCPConnectorError.unreachable) {
            _ = try await IntegrationRegistry.search("google calendar") { try Self.reply($0, [], status: 500) }
        }
    }

    @Test func decodesIntegrationsSavedByTheCurrentVersion() throws {
        let saved = #"[{"id":"x","name":"X","detail":"d","symbol":"shippingbox","kind":"mcp","endpoint":"https://x.test/mcp"}]"#
        let items = try JSONDecoder().decode([Integration].self, from: Data(saved.utf8))
        #expect(items.first?.keyHeader == nil)
        #expect(items.first?.needsKey == false)
        #expect(items.first?.connection?.header == nil)
    }

    @Test @MainActor func keepsTheKeyInTheKeychainAndDeletesItWithTheIntegration() throws {
        let endpoint = try #require(URL(string: "https://key-\(UUID().uuidString.lowercased()).example.test/mcp"))
        let item = Integration(id: "key", name: "Key", detail: "", symbol: "shippingbox", kind: .mcp, endpoint: endpoint, keyHeader: "X-API-Key", keyTemplate: "{key}", keyRequired: true)
        let suite = "registry-tests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let installed = InstalledIntegrations(defaults: defaults)
        #expect(MCPKey.save("fixture-secret", for: endpoint))
        installed.add(item)
        #expect(item.connection?.header == MCPHeader(name: "X-API-Key", value: "fixture-secret"))
        let stored = String(decoding: defaults.data(forKey: "installedIntegrations") ?? Data(), as: UTF8.self)
        #expect(!stored.contains("fixture-secret"))
        installed.remove(item)
        #expect(MCPKey.read(for: endpoint) == nil)
    }

    @Test func explainsDeadAndPaidServers() async throws {
        let cases: [(Int, MCPConnectorError)] = [(402, .paymentRequired), (404, .gone), (410, .gone), (502, .serverFailed), (400, .invalidResponse)]
        for (status, expected) in cases {
            let endpoint = try #require(URL(string: "https://dead.example.test/mcp"))
            let connector = MCPConnector(connection: MCPConnection(endpoint: endpoint, token: nil, allowedTools: [])) { _ in
                (Data(), HTTPURLResponse(url: endpoint, statusCode: status, httpVersion: nil, headerFields: nil)!)
            }
            await #expect(throws: expected) { _ = try await connector.tools() }
        }
        let endpoint = try #require(URL(string: "https://slow.example.test/mcp"))
        let slow = MCPConnector(connection: MCPConnection(endpoint: endpoint, token: nil, allowedTools: [])) { _ in throw URLError(.timedOut) }
        await #expect(throws: MCPConnectorError.timedOut) { _ = try await slow.tools() }
    }

    @Test func sendsTheKeyHeaderOnlyToItsServer() async throws {
        let endpoint = try #require(URL(string: "https://header-\(UUID().uuidString.lowercased()).example.test/mcp"))
        let hosts = OSAllocatedUnfairLock(initialState: Set<String>())
        let connection = MCPConnection(endpoint: endpoint, token: nil, allowedTools: [], header: MCPHeader(name: "X-API-Key", value: "fixture-secret"))
        let connector = MCPConnector(connection: connection) { request in
            hosts.withLock { _ = $0.insert(request.url?.absoluteString ?? "") }
            #expect(request.value(forHTTPHeaderField: "X-API-Key") == "fixture-secret")
            #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
            return (Data(), HTTPURLResponse(url: endpoint, statusCode: 401, httpVersion: nil, headerFields: nil)!)
        }
        await #expect(throws: MCPConnectorError.unauthorized) { _ = try await connector.tools() }
        #expect(hosts.withLock { $0 } == [endpoint.absoluteString])
    }

    @Test func matchesFeaturedAppsAcrossLanguages() {
        #expect(RegistryWords.matches("vuelos", in: "Kiwi.com Find flights and prices"))
        #expect(RegistryWords.matches("vuelos baratos", in: "Kiwi.com Find flights and prices"))
        #expect(!RegistryWords.matches("find recipes", in: "Kiwi.com Find flights and prices"))
        #expect(RegistryWords.matches("flights", in: "Kiwi.com Busca vuelos y precios"))
        #expect(!RegistryWords.matches("recetas", in: "Kiwi.com Find flights and prices"))
    }
}
