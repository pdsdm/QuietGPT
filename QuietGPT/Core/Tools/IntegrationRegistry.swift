import Foundation
import os

nonisolated enum IntegrationRegistry {
    typealias Fetch = @Sendable (URLRequest) async throws -> (Data, URLResponse)

    private struct Result: Decodable {
        struct Entry: Decodable {
            struct Server: Decodable {
                struct Remote: Decodable {
                    struct Header: Decodable {
                        let name: String?
                        let value: String?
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
        struct Metadata: Decodable {
            let nextCursor: String?
        }
        let servers: [Entry]
        let metadata: Metadata?
    }

    private typealias Server = Result.Entry.Server

    private struct Key {
        let header: String
        let template: String
        let required: Bool
    }

    final class Cache: Sendable {
        static let session = Cache()
        private let pages = OSAllocatedUnfairLock(initialState: [URL: Data]())

        fileprivate func data(for url: URL) -> Data? { pages.withLock { $0[url] } }

        fileprivate func store(_ data: Data, for url: URL) {
            pages.withLock {
                if $0.count >= 40 { $0.removeAll() }
                $0[url] = data
            }
        }
    }

    private struct Query {
        let terms: [String]
        let concepts: [Set<String>]
        let phrases: Set<String>

        init(_ text: String) {
            let words = RegistryWords.meaningful(String(text.prefix(80)))
            let translated = words.map(RegistryWords.translated)
            concepts = zip(words, translated).map { [$0, $1] }
            phrases = words.isEmpty ? [] : [words.joined(), translated.joined()]
            var terms: [String] = []
            if translated.count == 1 {
                terms = [translated[0], words[0]]
            } else if !translated.isEmpty {
                terms = [translated.joined(separator: "-")] + translated.enumerated()
                    .sorted { $0.element.count == $1.element.count ? $0.offset < $1.offset : $0.element.count > $1.element.count }
                    .map(\.element)
            }
            var seen: Set<String> = []
            self.terms = Array(terms.filter { seen.insert($0).inserted }.prefix(3))
        }
    }

    private struct Rank: Comparable {
        let values: [Int]
        static func < (left: Rank, right: Rank) -> Bool { left.values.lexicographicallyPrecedes(right.values) }
    }

    private static let enough = 5

    static func search(_ text: String, cache: Cache? = nil, fetch: @escaping Fetch = { try await ToolHTTP.load($0) }) async throws -> [Integration] {
        let query = Query(text)
        guard !query.terms.isEmpty else { return [] }
        var pages = await withTaskGroup(of: (Int, Swift.Result<Result, Error>).self) { group in
            for (index, term) in query.terms.enumerated() {
                group.addTask {
                    do {
                        return (index, .success(try await page(term, cursor: nil, cache: cache, fetch: fetch)))
                    } catch {
                        return (index, .failure(error))
                    }
                }
            }
            var found: [(Int, Swift.Result<Result, Error>)] = []
            for await item in group { found.append(item) }
            return found.sorted { $0.0 < $1.0 }
        }
        try Task.checkCancellation()
        let loaded = pages.compactMap { index, result in (try? result.get()).map { (query.terms[index], $0) } }
        if loaded.isEmpty, case .failure(let error) = pages.removeFirst().1 { throw error }
        var servers = loaded.flatMap { $0.1.servers.map(\.server) }
        var found = ranked(servers, for: query)
        if found.count < enough, let (term, first) = loaded.first(where: { $0.1.metadata?.nextCursor != nil }),
           let next = try? await page(term, cursor: first.metadata?.nextCursor, cache: cache, fetch: fetch) {
            servers += next.servers.map(\.server)
            found = ranked(servers, for: query)
        }
        return found
    }

    private static func page(_ term: String, cursor: String?, cache: Cache?, fetch: Fetch) async throws -> Result {
        var components = URLComponents(string: "https://registry.modelcontextprotocol.io/v0.1/servers")!
        components.queryItems = [.init(name: "version", value: "latest"), .init(name: "limit", value: "100"), .init(name: "search", value: term)]
        if let cursor { components.queryItems?.append(.init(name: "cursor", value: cursor)) }
        let url = components.url!
        if let data = cache?.data(for: url) { return try JSONDecoder().decode(Result.self, from: data) }
        let (data, response) = try await fetch(URLRequest(url: url, timeoutInterval: 12))
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw MCPConnectorError.unreachable }
        let result = try JSONDecoder().decode(Result.self, from: data)
        cache?.store(data, for: url)
        return result
    }

    private static func ranked(_ servers: [Server], for query: Query) -> [Integration] {
        let items = servers.enumerated().compactMap { index, server -> (Rank, Integration)? in
            guard let item = integration(server) else { return nil }
            return (rank(server, item, for: query, index: index), item)
        }
        var seen = Set(Integration.featured.compactMap(\.endpoint).map(address))
        var names: Set<String> = []
        return items.sorted { $0.0 < $1.0 }.compactMap { _, item in
            guard let endpoint = item.endpoint, !names.contains(item.id), seen.insert(address(endpoint)).inserted else { return nil }
            names.insert(item.id)
            return item
        }
    }

    private static func address(_ endpoint: URL) -> String {
        var path = endpoint.path(percentEncoded: true)
        while path.hasSuffix("/") { path.removeLast() }
        return (endpoint.host()?.lowercased() ?? "") + (endpoint.port.map { ":\($0)" } ?? "") + path
    }

    private static func rank(_ server: Server, _ item: Integration, for query: Query, index: Int) -> Rank {
        let slug = RegistryWords.words(String(server.name.split(separator: "/").last ?? "")).joined()
        let title = RegistryWords.words(server.title ?? "").joined()
        let heading = ToolRouter.normalized(server.name + " " + (server.title ?? ""))
        let detail = ToolRouter.normalized(server.description)
        let exact = query.phrases.contains(slug) || query.phrases.contains(title)
        let prefix = query.phrases.contains { slug.hasPrefix($0) || title.hasPrefix($0) }
        let inHeading = query.concepts.filter { $0.contains { heading.contains($0) } }.count
        let matched = query.concepts.filter { $0.contains { heading.contains($0) || detail.contains($0) } }.count
        let tier = prefix ? 0 : inHeading > 0 ? 1 : matched > 0 ? 2 : 3
        return Rank(values: [isOwner(server.name, of: item, for: query) ? 0 : 1, exact ? 0 : 1, -matched, tier, -inHeading, item.needsKey ? 1 : 0, index])
    }

    private static func isOwner(_ name: String, of item: Integration, for query: Query) -> Bool {
        let namespace = (name.split(separator: "/").first ?? "").lowercased().split(separator: ".").map(String.init)
        guard namespace.count == 2, let host = item.endpoint?.host()?.lowercased() else { return false }
        let domain = namespace[1] + "." + namespace[0]
        return query.phrases.contains(namespace[1].replacingOccurrences(of: "-", with: "")) && (host == domain || host.hasSuffix("." + domain))
    }

    private static func integration(_ server: Server) -> Integration? {
        let usable = (server.remotes ?? []).compactMap { remote -> (URL, Key?)? in
            guard remote.type == "streamable-http", let text = remote.url, let endpoint = endpoint(text) else { return nil }
            let headers = remote.headers ?? []
            let required = headers.filter { $0.isRequired == true }
            guard required.count <= 1 else { return nil }
            if let header = required.first {
                guard let key = key(header, required: true) else { return nil }
                return (endpoint, key)
            }
            return (endpoint, headers.lazy.compactMap { key($0, required: false) }.first)
        }
        guard let (endpoint, key) = usable.first(where: { $0.1?.required != true }) ?? usable.first else { return nil }
        let icon = server.icons?.lazy.compactMap { icon -> URL? in
            guard let url = URL(string: icon.src), url.scheme == "https", icon.mimeType != "image/svg+xml",
                  !icon.src.lowercased().hasSuffix(".svg")
            else { return nil }
            return url
        }.first
        return Integration(
            id: server.name, name: String((server.title ?? server.name).prefix(80)), detail: String(server.description.prefix(160)),
            symbol: "shippingbox", kind: .mcp, endpoint: endpoint, icon: icon,
            keyHeader: key?.header, keyTemplate: key?.template, keyRequired: key?.required
        )
    }

    private static func endpoint(_ text: String) -> URL? {
        guard !text.contains("{"), !text.contains("}"),
              let url = MCPConnection.endpoint(from: text), url.scheme == "https",
              let host = url.host()?.lowercased(), host.contains("."), !host.hasSuffix(".local"),
              !host.hasSuffix(".localhost"), host.contains(where: \.isLetter)
        else { return nil }
        return url
    }

    private static func key(_ header: Result.Entry.Server.Remote.Header, required: Bool) -> Key? {
        guard let name = header.name, name.wholeMatch(of: /[A-Za-z][A-Za-z0-9\-]{0,63}/) != nil else { return nil }
        let lower = name.lowercased()
        let credential = lower == "authorization" || ["key", "token", "secret"].contains { lower.contains($0) }
        let blocked = ["payment", "cookie", "session", "mcp-", "content-", "host", "accept"].contains { lower.contains($0) }
        guard !blocked, credential || (required && header.isSecret == true) else { return nil }
        var template = (header.value ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if template.isEmpty { template = lower == "authorization" ? "Bearer {key}" : "{key}" }
        guard template.count <= 120, template.matches(of: /\{[^{}]*\}/).count == 1,
              template.unicodeScalars.allSatisfy({ (32...126).contains($0.value) }) else { return nil }
        return Key(header: name, template: template, required: required)
    }
}
