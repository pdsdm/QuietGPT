import Foundation

nonisolated struct MCPHeader: Codable, Equatable, Sendable {
    let name: String
    let value: String
}

nonisolated enum MCPKey {
    static let service = "mcp-key"

    private static func credential(_ endpoint: URL) -> ToolCredential {
        ToolCredential(service: service, account: endpoint.absoluteString)
    }

    static func cleaned(_ key: String, template: String) -> String? {
        var key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        for scheme in ["Bearer ", "Token ", "Basic "] where template.hasPrefix(scheme) {
            if key.lowercased().hasPrefix(scheme.lowercased()) {
                key = String(key.dropFirst(scheme.count)).trimmingCharacters(in: .whitespaces)
            }
        }
        guard !key.isEmpty, key.utf8.count <= 2048, key.utf8.allSatisfy({ (33...126).contains($0) }) else { return nil }
        return key
    }

    static func read(for endpoint: URL) -> String? { credential(endpoint).read() }

    static func save(_ key: String, for endpoint: URL) -> Bool { credential(endpoint).save(key) }

    @discardableResult
    static func remove(for endpoint: URL) -> Bool { credential(endpoint).remove() }

    @discardableResult
    static func removeAll() -> Bool { ToolCredential.removeAll(service: service) }
}
