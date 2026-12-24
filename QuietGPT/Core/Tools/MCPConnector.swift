import Foundation
import os

nonisolated struct MCPConnection: Codable, Equatable, Sendable {
    let endpoint: URL
    let token: String?
    let allowedTools: [String]
    var header: MCPHeader? = nil

    var authenticated: Bool { token != nil || header != nil }

    private static let credential = ToolCredential(service: "mcp", account: "connection")

    static func endpoint(from text: String) -> URL? {
        guard let url = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)),
              let host = url.host(), !host.isEmpty, url.user == nil, url.password == nil,
              url.fragment == nil, url.query() == nil else { return nil }
        if url.scheme == "https" { return url }
        #if targetEnvironment(simulator)
        if url.scheme == "http", host == "127.0.0.1" || host == "localhost" { return url }
        #endif
        return nil
    }

    static func read() -> Self? {
        guard let value = credential.read(),
              let connection = try? JSONDecoder().decode(Self.self, from: Data(value.utf8)),
              endpoint(from: connection.endpoint.absoluteString) != nil else { return nil }
        return connection
    }

    func save() -> Bool {
        guard let bytes = try? JSONEncoder().encode(self) else { return false }
        return Self.credential.save(String(decoding: bytes, as: UTF8.self))
    }

    @discardableResult
    static func remove() -> Bool { credential.remove() }
}

nonisolated enum MCPConnectorError: LocalizedError {
    case unauthorized, signInRequired, unreachable, invalidResponse, noTools, unsavedKey
    case paymentRequired, gone, serverFailed, timedOut

    var leavesResultUnknown: Bool {
        switch self {
        case .unreachable, .invalidResponse, .serverFailed, .timedOut: true
        case .unauthorized, .signInRequired, .noTools, .unsavedKey, .paymentRequired, .gone: false
        }
    }

    var errorDescription: String? {
        switch self {
        case .unauthorized: String(localized: "The connector rejected its access token.")
        case .unsavedKey: String(localized: "Could not save the key on this iPhone.")
        case .paymentRequired: String(localized: "This service asks for payment. QuietGPT cannot use it.")
        case .gone: String(localized: "This server is no longer at this address.")
        case .serverFailed: String(localized: "This server has a problem now. Try again later.")
        case .timedOut: String(localized: "This server did not answer in time.")
        case .signInRequired: String(localized: "This app needs you to sign in. Open Settings, then Apps, and install it again.")
        case .unreachable: String(localized: "Could not reach the MCP connector.")
        case .invalidResponse: String(localized: "The connector returned a response QuietGPT could not read.")
        case .noTools: String(localized: "The connector has no matching tools that QuietGPT can use.")
        }
    }
}

actor MCPConnector {
    private let connection: MCPConnection
    private let fetch: @Sendable (URLRequest) async throws -> (Data, URLResponse)
    private var protocolVersion: String?
    private var sessionID: String?
    private var signIn: MCPSignIn?
    private var signInLoaded = false
    private(set) var challenge: String?
    private let limitPause: Duration
    private let retries: Int
    private let rest: TimeInterval?
    private let timeout: TimeInterval

    init(connection: MCPConnection, limitPause: Duration = .seconds(1), retries: Int = 3, rest: TimeInterval? = nil, timeout: TimeInterval = 40, fetch: @escaping @Sendable (URLRequest) async throws -> (Data, URLResponse) = { try await ToolHTTP.load($0) }) {
        self.connection = connection
        self.limitPause = limitPause
        self.retries = retries
        self.rest = rest
        self.timeout = timeout
        self.fetch = fetch
    }

    func open() async throws {
        try await initialize()
    }

    private static let offered = 6
    private static let listPages = 10
    private static let listCap = 200

    func tools(for prompt: String = "") async throws -> [MCPTool] {
        try await initialize()
        var tools: [(tool: MCPTool, readRank: Int)] = []
        var pages = 0
        var cursor: String?
        var seenCursors: Set<String> = []
        repeat {
            let result = try await request("tools/list", parameters: cursor.map { ["cursor": $0] } ?? [:])
            guard let listed = result["tools"] as? [[String: Any]] else { throw MCPConnectorError.invalidResponse }
            for entry in listed {
                guard let name = entry["name"] as? String,
                      connection.allowedTools.isEmpty || connection.allowedTools.contains(name),
                      tools.count < Self.listCap,
                      let tool = tool(for: entry, name: name), !tools.contains(where: { $0.tool.name == tool.name })
                else { continue }
                let readOnly = (entry["annotations"] as? [String: Any])?["readOnlyHint"] as? Bool
                tools.append((tool, readOnly.map { $0 ? 0 : 2 } ?? 1))
            }
            pages += 1
            guard pages < Self.listPages, tools.count < Self.listCap, let next = result["nextCursor"] as? String, seenCursors.insert(next).inserted else { break }
            cursor = next
        } while !Task.isCancelled
        try Task.checkCancellation()
        guard !tools.isEmpty else { throw MCPConnectorError.noTools }
        return Self.relevant(tools, to: prompt)
    }

    private static let fillers: Set<String> = ["about", "are", "can", "does", "from", "get", "how", "please", "that", "this", "was", "you"]

    private static func relevant(_ tools: [(tool: MCPTool, readRank: Int)], to prompt: String) -> [MCPTool] {
        let concepts = Set(RegistryWords.meaningful(String(prompt.prefix(600))).filter { $0.count > 2 && !fillers.contains($0) })
            .map { Set([stem($0), stem(RegistryWords.translated($0))]) }
        let scored = tools.enumerated().map { index, item in
            let name = words(in: item.tool.remoteName)
            let description = words(in: item.tool.description)
            let score = concepts.reduce(0) { $0 + (!$1.isDisjoint(with: name) ? 2 : !$1.isDisjoint(with: description) ? 1 : 0) }
            return (score: score, readRank: item.readRank, index: index, tool: item.tool)
        }
        return scored.sorted { ($1.score, $0.readRank, $0.index) < ($0.score, $1.readRank, $1.index) }.prefix(offered).map(\.tool)
    }

    private static func words(in text: String) -> Set<String> {
        let spaced = text.replacingOccurrences(of: "([a-z0-9])([A-Z])", with: "$1 $2", options: .regularExpression)
        return Set(RegistryWords.words(spaced).map(stem))
    }

    private static func stem(_ word: String) -> String {
        word.count > 3 && word.hasSuffix("s") ? String(word.dropLast()) : word
    }

    func call(_ name: String, arguments: [String: String], parameters: [ToolParameter], limit: Int = 2800, repeats: Bool = true) async throws -> (text: String, ok: Bool, rejected: Bool) {
        let typed = Dictionary(uniqueKeysWithValues: parameters.compactMap { parameter -> (String, Any)? in
            guard let value = arguments[parameter.name], let decoded = Self.argument(value, for: parameter) else { return nil }
            return (parameter.name, decoded)
        })
        let result = try await request("tools/call", parameters: ["name": name, "arguments": typed], waits: repeats ? nil : 0)
        let contents = result["content"] as? [[String: Any]] ?? []
        var text = contents.compactMap { $0["text"] as? String }.joined(separator: "\n")
        if text.isEmpty, let structured = result["structuredContent"],
           let data = try? JSONSerialization.data(withJSONObject: structured, options: [.sortedKeys, .fragmentsAllowed]) {
            text = String(decoding: data, as: UTF8.self)
        }
        let rejected = result["isError"] as? Bool == true
        let ok = !rejected && !text.isEmpty
        if text.isEmpty { text = "The connector did not return text or structured data." }
        return (ToolHTTP.untrustedText(text, limit: limit), ok, rejected)
    }

    func close() async {
        guard sessionID != nil else { return }
        var request = await makeRequest(method: "DELETE")
        request.timeoutInterval = 5
        _ = try? await fetch(request)
        sessionID = nil
        protocolVersion = nil
    }

    private func initialize() async throws {
        guard protocolVersion == nil else { return }
        let result = try await request("initialize", parameters: [
            "protocolVersion": "2025-11-25",
            "capabilities": [:],
            "clientInfo": ["name": "QuietGPT", "version": "1.0"],
        ])
        guard let version = result["protocolVersion"] as? String,
              ["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"].contains(version) else {
            throw MCPConnectorError.invalidResponse
        }
        protocolVersion = version
        _ = try await post(["jsonrpc": "2.0", "method": "notifications/initialized"])
    }

    private func request(_ method: String, parameters: [String: Any], waits: Int? = nil) async throws -> [String: Any] {
        let id = UUID().uuidString
        let (data, response) = try await post(["jsonrpc": "2.0", "id": id, "method": method, "params": parameters], waits: waits)
        if method == "initialize" { sessionID = response.value(forHTTPHeaderField: "MCP-Session-Id") }
        let contentType = response.value(forHTTPHeaderField: "Content-Type") ?? ""
        let messages: [Data]
        if contentType.contains("text/event-stream") {
            let stream = String(decoding: data, as: UTF8.self).replacingOccurrences(of: "\r\n", with: "\n")
            messages = stream.components(separatedBy: "\n\n").compactMap { event in
                let lines = event.split(separator: "\n").filter { $0.hasPrefix("data:") }
                guard !lines.isEmpty else { return nil }
                return Data(lines.map { $0.dropFirst(5).trimmingCharacters(in: .whitespaces) }.joined(separator: "\n").utf8)
            }
        } else {
            messages = [data]
        }
        for bytes in messages {
            guard let envelope = try? JSONSerialization.jsonObject(with: bytes) as? [String: Any],
                  envelope["id"] as? String == id else { continue }
            if let result = envelope["result"] as? [String: Any] { return result }
            if envelope["error"] != nil { throw MCPConnectorError.invalidResponse }
        }
        throw MCPConnectorError.invalidResponse
    }

    private static let limits = OSAllocatedUnfairLock(initialState: [String: Date]())

    nonisolated static func isLimited(_ endpoint: URL, now: Date = .now) -> Bool {
        limits.withLock { $0[endpoint.host() ?? ""] ?? .distantPast } > now
    }

    nonisolated static func limit(_ endpoint: URL, for seconds: TimeInterval) {
        limits.withLock { $0[endpoint.host() ?? ""] = Date.now.addingTimeInterval(min(seconds, 86_400)) }
    }

    private func post(_ message: [String: Any], retry: Bool = true, waits: Int? = nil) async throws -> (Data, HTTPURLResponse) {
        let waits = waits ?? retries
        if !connection.authenticated, Self.isLimited(connection.endpoint) { throw MCPConnectorError.invalidResponse }
        var request = await makeRequest(method: "POST")
        request.httpBody = try JSONSerialization.data(withJSONObject: message)
        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await fetch(request)
        } catch {
            try Task.checkCancellation()
            throw (error as? URLError)?.code == .timedOut ? MCPConnectorError.timedOut : MCPConnectorError.unreachable
        }
        guard let http = response as? HTTPURLResponse else { throw MCPConnectorError.invalidResponse }
        if http.statusCode == 429, !connection.authenticated, let wait = http.value(forHTTPHeaderField: "Retry-After").flatMap(Double.init), wait > 10 {
            Self.limit(connection.endpoint, for: wait)
            throw MCPConnectorError.invalidResponse
        }
        if waits > 0, http.statusCode == 429 || data.range(of: Data(#""ai.exa/rateLimited":true"#.utf8)) != nil {
            try await Task.sleep(for: limitPause)
            return try await post(message, retry: retry, waits: waits - 1)
        }
        if http.statusCode == 429, let rest {
            Self.limit(connection.endpoint, for: rest)
            throw MCPConnectorError.invalidResponse
        }
        if http.statusCode == 401 || http.statusCode == 403 {
            challenge = http.value(forHTTPHeaderField: "WWW-Authenticate")
            if connection.authenticated { throw MCPConnectorError.unauthorized }
            if retry, http.statusCode == 401, await renew() { return try await post(message, retry: false) }
            throw MCPConnectorError.signInRequired
        }
        if http.statusCode == 402 { throw MCPConnectorError.paymentRequired }
        if sessionID == nil, [404, 410].contains(http.statusCode) { throw MCPConnectorError.gone }
        if (500..<600).contains(http.statusCode) { throw MCPConnectorError.serverFailed }
        guard (200..<300).contains(http.statusCode), data.count <= 2_000_000 else { throw MCPConnectorError.invalidResponse }
        return (data, http)
    }

    private func makeRequest(method: String) async -> URLRequest {
        var request = URLRequest(url: connection.endpoint, timeoutInterval: timeout)
        request.httpMethod = method
        request.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let header = connection.header {
            request.setValue(header.value, forHTTPHeaderField: header.name)
        } else if let token = await bearer() {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        request.setValue(protocolVersion, forHTTPHeaderField: "MCP-Protocol-Version")
        request.setValue(sessionID, forHTTPHeaderField: "MCP-Session-Id")
        return request
    }

    private func bearer() async -> String? {
        if let token = connection.token { return token }
        if !signInLoaded {
            signIn = MCPSignIn.read(for: connection.endpoint)
            signInLoaded = true
        }
        if signIn?.expired == true { await renew() }
        return signIn?.accessToken
    }

    @discardableResult
    private func renew() async -> Bool {
        guard let current = signIn, current.refreshToken != nil,
              let renewed = try? await MCPOAuth.refresh(current, fetch: fetch) else { return false }
        signIn = renewed
        _ = renewed.save(for: connection.endpoint)
        return true
    }

    private func tool(for entry: [String: Any], name: String) -> MCPTool? {
        guard Self.validName(name), let schema = entry["inputSchema"] as? [String: Any],
              schema["type"] as? String == "object" else { return nil }
        let properties = (schema["properties"] as? [String: Any] ?? [:]).compactMapValues { $0 as? [String: Any] }
        let required = Set(schema["required"] as? [String] ?? [])
        var parameters = properties.keys.sorted().compactMap { key -> ToolParameter? in
            guard Self.validName(key), let property = properties[key] else { return nil }
            return Self.parameter(key, property, required: required.contains(key))
        }
        guard required.isSubset(of: Set(parameters.map(\.name))), required.count <= 12 else { return nil }
        var optional = 12 - required.count
        parameters = parameters.filter { parameter in
            if parameter.required { return true }
            optional -= 1
            return optional >= 0
        }
        let description = ToolHTTP.untrustedText(entry["description"] as? String ?? name, limit: 280)
        let writes = (entry["annotations"] as? [String: Any])?["readOnlyHint"] as? Bool != true
        return MCPTool(remoteName: name, description: description, parameters: parameters, writes: writes, connection: connection, connector: self)
    }

    private static let scalars = ["string", "integer", "number", "boolean"]

    private static func type(of property: [String: Any]) -> String? {
        if let type = property["type"] as? String { return type }
        let listed = property["type"] as? [String] ?? (property["anyOf"] as? [[String: Any]])?.compactMap { $0["type"] as? String } ?? []
        let types = listed.filter { $0 != "null" }
        return types.count == 1 ? types.first : types.contains("string") ? "string" : nil
    }

    private static func parameter(_ key: String, _ property: [String: Any], required: Bool) -> ToolParameter? {
        let nested = (property["anyOf"] as? [[String: Any]])?.first { $0["type"] as? String != "null" }
        let shape = property["type"] == nil ? nested.map { property.merging($0) { _, new in new } } ?? property : property
        guard let type = type(of: property) else { return nil }
        var items: String?
        var fields: [String: String]?
        var requiredFields: [String] = []
        var hint = (property["enum"] as? [String]).map { " Allowed values: \($0.joined(separator: ", "))." } ?? ""
        switch type {
        case "array":
            let element = shape["items"] as? [String: Any]
            guard shape["items"] == nil || element != nil else { return nil }
            let kind = element.map { self.type(of: $0) } ?? "string"
            guard let kind, ["string", "integer", "number"].contains(kind) else { return nil }
            items = kind
            hint = " JSON array of \(kind)s."
        case "object":
            guard let declared = shape["properties"] as? [String: Any], !declared.isEmpty, declared.count <= 8 else { return nil }
            var kinds: [String: String] = [:]
            for (name, value) in declared {
                guard validName(name), let value = value as? [String: Any], let kind = self.type(of: value), scalars.contains(kind) else { return nil }
                kinds[name] = kind
            }
            fields = kinds
            requiredFields = shape["required"] as? [String] ?? []
            guard Set(requiredFields).isSubset(of: kinds.keys) else { return nil }
            hint = " JSON object with " + kinds.keys.sorted().map { "\($0) (\(kinds[$0] ?? "string"))" }.joined(separator: ", ") + "."
        default:
            guard scalars.contains(type) else { return nil }
        }
        let detail = ToolHTTP.untrustedText(property["description"] as? String ?? key, limit: 160)
        return ToolParameter(name: key, type: type, description: detail + ToolHTTP.untrustedText(hint, limit: 160), required: required, items: items, fields: fields, requiredFields: requiredFields)
    }

    private static func validName(_ value: String) -> Bool {
        value.range(of: #"^[a-zA-Z0-9_.-]{1,60}$"#, options: .regularExpression) != nil
    }

    nonisolated static func argument(_ value: String, for parameter: ToolParameter) -> Any? {
        switch parameter.type {
        case "array":
            guard value.utf8.count <= 12_000, let list = json(value) as? [Any],
                  list.allSatisfy({ matches($0, parameter.items ?? "string") }) else { return nil }
            return list
        case "object":
            guard value.utf8.count <= 4000, let fields = parameter.fields, let object = json(value) as? [String: Any],
                  object.allSatisfy({ key, value in fields[key].map { matches(value, $0) } ?? false }),
                  parameter.requiredFields.allSatisfy({ object[$0] != nil }) else { return nil }
            return object
        default:
            guard value.utf8.count <= 1200 else { return nil }
            switch parameter.type {
            case "string": return value
            case "integer": return Int(value)
            case "number": return Double(value).flatMap { $0.isFinite ? $0 : nil }
            case "boolean": return ["true": true, "false": false][value.lowercased()]
            default: return nil
            }
        }
    }

    private nonisolated static func json(_ value: String) -> Any? {
        try? JSONSerialization.jsonObject(with: Data(value.utf8))
    }

    private nonisolated static func matches(_ value: Any, _ type: String) -> Bool {
        if type == "string" { return value is String }
        guard let number = value as? NSNumber else { return false }
        let boolean = CFGetTypeID(number) == CFBooleanGetTypeID()
        switch type {
        case "boolean": return boolean
        case "integer": return !boolean && Int(exactly: number.doubleValue) != nil
        case "number": return !boolean
        default: return false
        }
    }
}

nonisolated struct MCPTool: AssistantTool {
    let remoteName: String
    let description: String
    let parameters: [ToolParameter]
    let writes: Bool
    let connection: MCPConnection
    let connector: MCPConnector

    var name: String { "mcp_" + remoteName }
    var tier: ToolTier { .internet }

    func step(_ arguments: [String: String], context: ToolContext) async -> ToolStep {
        let known = Dictionary(uniqueKeysWithValues: parameters.map { ($0.name, $0) })
        if let missing = parameters.first(where: { $0.required && arguments[$0.name] == nil }) {
            return ToolStep.result(ToolResult(text: "Missing argument: \(missing.name).", summary: String(localized: "Incomplete tool call"), ok: false))
        }
        for (key, value) in arguments {
            guard let parameter = known[key], MCPConnector.argument(value, for: parameter) != nil else {
                return .result(ToolResult(text: "Invalid argument: \(key).", summary: String(localized: "Invalid tool call"), ok: false))
            }
        }
        let target = connection.endpoint.host() ?? connection.endpoint.absoluteString
        let details = arguments.sorted { $0.key < $1.key }.map { "\($0.key): \($0.value)" }
        let proposal = ToolProposal(tool: name, title: String(localized: "Run connected tool"), lines: [remoteName, target] + details)
        return .proposal(proposal) {
            do {
                let result = try await connector.call(remoteName, arguments: arguments, parameters: parameters, repeats: !writes)
                let limited = !result.ok && result.text.localizedCaseInsensitiveContains("rate limit")
                let found = WebSearchTool.searchNames.contains(name) ? String(localized: "Searched the web") : remoteName
                let summary = result.ok ? found : limited ? String(localized: "Search limit reached") : String(localized: "Connected tool failed")
                return ToolResult(text: result.text, summary: summary, ok: result.ok, performedAction: writes && !result.rejected)
            } catch let error as MCPConnectorError where writes && error.leavesResultUnknown {
                return ToolResult(text: "\(error.localizedDescription) The result is unknown. The action may be done already. Do not repeat it. Tell the user to check the service first.", summary: String(localized: "Result unknown"), ok: false, performedAction: true)
            } catch {
                return ToolResult(text: error.localizedDescription, summary: String(localized: "Connected tool failed"), ok: false)
            }
        }
    }
}
