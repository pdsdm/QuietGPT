import Foundation

nonisolated enum ShellMCP {
    static let registryHost = "registry.modelcontextprotocol.io"
    static let signInMessage = "mcp: this server needs sign-in or a key. Connect it in Apps."

    static func servers(_ installed: [Integration]) -> [Integration] {
        let usable = installed.filter { $0.kind == .mcp || $0.kind == .savedBridge }
        return usable + Integration.featured.filter { item in item.kind == .mcp && !usable.contains { $0.id == item.id } }
    }

    static func server(_ name: String, in installed: [Integration]) -> Integration? {
        let all = servers(installed)
        return all.first { $0.id.caseInsensitiveCompare(name) == .orderedSame } ?? all.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }

    static func endpoint(_ text: String) throws -> URL {
        let url = try ShellAddress.url(text)
        guard let endpoint = MCPConnection.endpoint(from: url.absoluteString) else {
            throw ShellError("mcp: the server address cannot have a query or a fragment", status: 2)
        }
        return endpoint
    }
}

extension Shell {
    func mcp(_ arguments: [String]) async throws -> ShellStreams {
        guard let action = arguments.first else { return ShellStreams(out: ShellCatalog.help("mcp") ?? "") }
        let rest = Array(arguments.dropFirst())
        switch action {
        case "list": return await listServers()
        case "search": return try await searchServers(rest.joined(separator: " "))
        case "tools":
            guard rest.count == 1 else { throw ShellError("usage: mcp tools server", status: 2) }
            return try await serverTools(rest[0])
        case "call":
            guard rest.count >= 2 else { throw ShellError("usage: mcp call server tool key=value...", status: 2) }
            return try await callTool(rest[0], rest[1], Array(rest.dropFirst(2)))
        case "add":
            guard rest.count == 1 else { throw ShellError("usage: mcp add url", status: 2) }
            return try await addServer(rest[0])
        default:
            throw ShellError("unknown action '\(action)'. Try 'mcp --help'", status: 2)
        }
    }

    private func listServers() async -> ShellStreams {
        let installed = await services.servers()
        let lines = ShellMCP.servers(installed).map { item in
            let place = item.kind == .savedBridge ? "your saved server" : item.endpoint?.host() ?? ""
            let state = installed.contains { $0.id == item.id } ? "installed" : "built in"
            return "\(item.id)\t\(state)\t\(place)"
        }
        return ShellStreams(out: ShellText.joined(lines))
    }

    private func searchServers(_ words: String) async throws -> ShellStreams {
        guard !words.trimmingCharacters(in: .whitespaces).isEmpty else { throw ShellError("usage: mcp search words", status: 2) }
        try requireNetwork(ShellMCP.registryHost)
        let fetch = services.mcpFetch
        let found = try await bounded { try await IntegrationRegistry.search(words, fetch: fetch) }
        guard !found.isEmpty else { return ShellStreams(error: "mcp: no servers match\n", status: 1) }
        let lines = found.prefix(10).map { "\($0.id)\($0.needsKey ? " (needs a key)" : "")\n  \($0.endpoint?.absoluteString ?? "")\n  \($0.detail.replacingOccurrences(of: "\n", with: " "))" }
        return ShellStreams(out: ShellText.joined(lines))
    }

    private func connector(_ name: String) async throws -> MCPConnector {
        let installed = await services.servers()
        guard let item = ShellMCP.server(name, in: installed) else { throw ShellError("no server named '\(name)'. Try 'mcp list'") }
        guard let connection = item.connection else { throw ShellError("'\(name)' is not ready. Connect it in Apps.") }
        try requireNetwork(connection.endpoint.host()?.lowercased() ?? "")
        return MCPConnector(connection: connection, fetch: services.mcpFetch)
    }

    private func connected<Value: Sendable>(_ connector: MCPConnector, _ work: @escaping @Sendable () async throws -> Value) async throws -> Value {
        do {
            let value = try await bounded(work)
            Task { await connector.close() }
            return value
        } catch MCPConnectorError.signInRequired, MCPConnectorError.unauthorized {
            throw ShellError(ShellMCP.signInMessage)
        } catch {
            Task { await connector.close() }
            throw error
        }
    }

    private func serverTools(_ name: String) async throws -> ShellStreams {
        let connector = try await connector(name)
        let tools = try await connected(connector) { try await connector.tools(limit: 200) }
        let lines = tools.map { tool in
            let parameters = tool.parameters.map { "\($0.name)\($0.required ? "" : "?"):\($0.type)" }.joined(separator: " ")
            return "\(tool.remoteName) \(parameters)\n  \(tool.description.replacingOccurrences(of: "\n", with: " "))"
        }
        return ShellStreams(out: ShellText.joined(lines))
    }

    private func callTool(_ server: String, _ name: String, _ pairs: [String]) async throws -> ShellStreams {
        var values: [String: String] = [:]
        for pair in pairs {
            guard let equals = pair.firstIndex(of: "="), equals != pair.startIndex else { throw ShellError("arguments must look like key=value", status: 2) }
            values[String(pair[..<equals])] = String(pair[pair.index(after: equals)...])
        }
        let arguments = values
        let connector = try await connector(server)
        let tools = try await connected(connector) { try await connector.tools(limit: 200) }
        guard let tool = tools.first(where: { $0.remoteName == name }) else { throw ShellError("no tool named '\(name)'. Try 'mcp tools \(server)'") }
        for (key, value) in arguments {
            guard let parameter = tool.parameters.first(where: { $0.name == key }), MCPConnector.argument(value, for: parameter) != nil else {
                throw ShellError("invalid argument '\(key)'", status: 2)
            }
        }
        if let missing = tool.parameters.first(where: { $0.required && arguments[$0.name] == nil }) {
            throw ShellError("missing argument '\(missing.name)'", status: 2)
        }
        let result = try await connected(connector) { try await connector.call(name, arguments: arguments, parameters: tool.parameters, limit: 40_000) }
        let text = result.text.hasSuffix("\n") ? result.text : result.text + "\n"
        return result.ok ? ShellStreams(out: text) : ShellStreams(error: text, status: 1)
    }

    private func addServer(_ name: String) async throws -> ShellStreams {
        try requireWrites()
        let installed = await services.servers()
        let item: Integration
        if let featured = Integration.featured.first(where: { $0.kind == .mcp && ($0.id == name.lowercased() || $0.endpoint?.absoluteString == name) }) {
            item = featured
        } else if name.contains(".") {
            let endpoint = try ShellMCP.endpoint(name)
            let host = ShellAddress.host(of: endpoint)
            let id = host + endpoint.path()
            item = Integration(id: id, name: host, detail: endpoint.absoluteString, symbol: "shippingbox", kind: .mcp, endpoint: endpoint)
        } else {
            throw ShellError("give the https address of the server. Use 'mcp search words' to find it", status: 2)
        }
        if installed.contains(where: { $0.id == item.id || $0.endpoint == item.endpoint }) {
            return ShellStreams(out: "\(item.id) is already added\n")
        }
        guard let connection = item.connection else { throw ShellError("'\(name)' is not an MCP server") }
        let host = connection.endpoint.host()?.lowercased() ?? ""
        try requireNetwork(host)
        let resolve = services.resolve
        let addresses = try await bounded { await resolve(host) }
        guard !addresses.isEmpty, addresses.allSatisfy(ShellAddress.isPublic(address:)) else {
            throw ShellError("\(host) is not a public address", status: 7)
        }
        let connector = MCPConnector(connection: connection, fetch: services.mcpFetch)
        _ = try await connected(connector) { try await connector.tools().map(\.remoteName) }
        await services.addServer(item)
        return ShellStreams(out: "added \(item.id)\n")
    }
}
