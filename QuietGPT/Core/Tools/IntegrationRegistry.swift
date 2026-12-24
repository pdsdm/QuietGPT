import Foundation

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
        let servers: [Entry]
    }

    private typealias Server = Result.Entry.Server

    private struct Key {
        let header: String
        let template: String
        let required: Bool
    }

    static func search(_ query: String, fetch: Fetch = { try await ToolHTTP.load($0) }) async throws -> [Integration] {
        var url = URLComponents(string: "https://registry.modelcontextprotocol.io/v0.1/servers")!
        url.queryItems = [.init(name: "version", value: "latest"), .init(name: "limit", value: "40"), .init(name: "search", value: String(query.prefix(80)))]
        let (data, response) = try await fetch(URLRequest(url: url.url!, timeoutInterval: 12))
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw MCPConnectorError.unreachable }
        let entries = try JSONDecoder().decode(Result.self, from: data).servers
        var endpoints = Set(Integration.featured.compactMap(\.endpoint))
        return entries.compactMap { entry in
            guard let item = integration(entry.server), let endpoint = item.endpoint, endpoints.insert(endpoint).inserted else { return nil }
            return item
        }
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
