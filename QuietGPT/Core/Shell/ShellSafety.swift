import Foundation

nonisolated struct ShellRisk: Equatable, Sendable {
    var writes = false
    var deletes = false
    var network = false
    var sendsData = false
    var unknownAddress = false
    var hosts: [String] = []

    var needsApproval: Bool { writes || network }

    var permissions: ShellPermissions {
        ShellPermissions(writes: writes, network: network, hosts: unknownAddress ? nil : Set(hosts))
    }
}

nonisolated enum ShellSafety {
    private static let readers: Set<String> = [
        "help", "echo", "pwd", "cd", "ls", "cat", "head", "tail", "grep", "sort", "uniq", "wc", "cut", "tr", "sed", "find", "date", "calc", "jq", "clear",
    ]
    private static let changers: Set<String> = ["mkdir", "touch", "cp", "mv", "rm"]

    static func assess(_ pipelines: [ShellPipeline], installed: [Integration]) -> ShellRisk {
        var risk = ShellRisk()
        func host(_ value: String) {
            if !risk.hosts.contains(value) { risk.hosts.append(value) }
        }

        for command in pipelines.flatMap(\.commands) {
            if command.redirects.contains(where: { $0.target.literal != "/dev/null" }) { risk.writes = true }
            guard let first = command.words.first else { continue }
            guard !first.isDynamic, let name = first.literal else {
                risk.writes = true
                risk.deletes = true
                risk.network = true
                risk.sendsData = true
                risk.unknownAddress = true
                continue
            }
            let arguments = Array(command.words.dropFirst())
            if arguments.first?.literal == "--help" { continue }
            if readers.contains(name) { continue }
            if changers.contains(name) {
                risk.writes = true
                if name == "rm" || name == "mv" { risk.deletes = true }
                continue
            }
            switch name {
            case "history":
                if arguments.contains(where: { $0.isDynamic || $0.literal?.hasPrefix("-") == true }) {
                    risk.writes = true
                    risk.deletes = true
                }
            case "curl":
                risk.network = true
                if arguments.contains(where: \.hasVariable) { risk.unknownAddress = true }
                let literal = arguments.compactMap(\.literal)
                if literal.first == "--help" { continue }
                guard let options = try? ShellCurl.parse(literal) else {
                    risk.unknownAddress = true
                    continue
                }
                if !options.data.isEmpty { risk.sendsData = true }
                for address in options.urls {
                    if let url = try? ShellAddress.url(address) { host(ShellAddress.host(of: url)) }
                }
            case "mcp":
                guard let action = arguments.first else { continue }
                if action.literal == "list" { continue }
                risk.network = true
                if action.isDynamic { risk.unknownAddress = true }
                let target = arguments.dropFirst().first
                switch action.literal {
                case "search":
                    risk.sendsData = true
                    host(ShellMCP.registryHost)
                case "tools", "call":
                    if action.literal == "call" { risk.sendsData = true }
                    if let target, !target.isDynamic, let value = target.literal, let server = ShellMCP.server(value, in: installed),
                       let address = (server.kind == .savedBridge ? server.connection?.endpoint : server.endpoint)?.host()?.lowercased() {
                        host(address)
                    } else {
                        risk.unknownAddress = true
                    }
                case "add":
                    risk.writes = true
                    if let target, !target.isDynamic, let value = target.literal {
                        if let featured = Integration.featured.first(where: { $0.kind == .mcp && $0.id == value.lowercased() }), let address = featured.endpoint?.host() {
                            host(address)
                        } else if let url = try? ShellMCP.endpoint(value) {
                            host(ShellAddress.host(of: url))
                        }
                    } else {
                        risk.unknownAddress = true
                    }
                default:
                    risk.writes = true
                    risk.unknownAddress = true
                }
            default:
                continue
            }
        }
        return risk
    }
}
