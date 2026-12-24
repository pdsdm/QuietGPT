import Foundation

nonisolated struct ShellPermissions: Sendable {
    var writes = true
    var network = true
    var hosts: Set<String>?

    static let all = ShellPermissions()
    static let readOnly = ShellPermissions(writes: false, network: false)
}

nonisolated struct ShellServices: Sendable {
    var fetch: @Sendable (URLRequest) async throws -> (Data, URLResponse) = { try await ShellHTTP.load($0) }
    var resolve: @Sendable (String) async -> [String] = { await ShellAddress.resolve($0) }
    var mcpFetch: @Sendable (URLRequest) async throws -> (Data, URLResponse) = { try await ToolHTTP.load($0) }
    var servers: @Sendable () async -> [Integration] = { await InstalledIntegrations.shared.items }
    var addServer: @Sendable (Integration) async -> Void = { item in await InstalledIntegrations.shared.add(item) }
    var files: @Sendable () async -> [LibraryFile] = { await LocalLibrary.shared.files }
    var now: @Sendable () -> Date = { .now }
}

nonisolated struct ShellOutput: Equatable, Sendable {
    struct Piece: Equatable, Sendable {
        let text: String
        let isError: Bool
    }

    var pieces: [Piece] = []
    var status: Int32 = 0
    var clears = false

    var text: String { pieces.map(\.text).joined() }
    var standard: String { pieces.filter { !$0.isError }.map(\.text).joined() }
    var errors: String { pieces.filter(\.isError).map(\.text).joined() }
}

nonisolated struct ShellStreams: Sendable {
    var out = ""
    var error = ""
    var status: Int32 = 0
    var clears = false

    static func failure(_ message: String, status: Int32 = 1) -> Self {
        Self(error: message + "\n", status: status)
    }
}

actor Shell {
    let workspace: ShellWorkspace
    let services: ShellServices
    let permissions: ShellPermissions
    let history: ShellHistory?
    var current = ShellPath.root
    var variables: [String: String] = [:]
    var status: Int32 = 0
    var deadline = ContinuousClock.now

    private static let maximumVariable = 64_000
    private static let maximumPipelines = 100

    init(workspace: ShellWorkspace = ShellWorkspace(), services: ShellServices = ShellServices(), permissions: ShellPermissions = .all, history: ShellHistory? = nil) {
        self.workspace = workspace
        self.services = services
        self.permissions = permissions
        self.history = history
    }

    var directory: String { current.text }

    func run(_ line: String) async -> ShellOutput {
        var output = ShellOutput()
        var size = 0
        var truncated = false
        deadline = ContinuousClock.now.advanced(by: workspace.limits.time)

        func emit(_ text: String, error: Bool) {
            guard !text.isEmpty, !truncated else { return }
            let room = workspace.limits.outputCharacters - size
            let length = text.count
            if length <= room {
                output.pieces.append(.init(text: text, isError: error))
                size += length
            } else {
                output.pieces.append(.init(text: String(text.prefix(room)) + "\n[output truncated]\n", isError: error))
                truncated = true
            }
        }

        do {
            let pipelines = try ShellSyntax.parse(line)
            guard pipelines.count <= Self.maximumPipelines else { throw ShellError.syntax("too many commands on one line") }
            try? workspace.prepare()
            for pipeline in pipelines {
                if pipeline.join == .ifSucceeded, status != 0 { continue }
                if pipeline.join == .ifFailed, status == 0 { continue }
                let start = current
                var input: String?
                for (index, command) in pipeline.commands.enumerated() {
                    try check()
                    let isLast = index == pipeline.commands.count - 1
                    var streams = await execute(command, input: input, inPipeline: pipeline.commands.count > 1, redirected: isLast ? nil : "")
                    if streams.out.utf8.count > workspace.limits.pipeCharacters {
                        streams = .failure("shell: output too large")
                    }
                    try check()
                    if streams.clears {
                        output.pieces = []
                        output.clears = true
                        size = 0
                        truncated = false
                    }
                    emit(streams.error, error: true)
                    if isLast { emit(streams.out, error: false) } else { input = streams.out }
                    status = streams.status
                }
                if pipeline.commands.count > 1 { current = start }
            }
        } catch let error as ShellError {
            status = error.status
            emit("shell: \(error.message)\n", error: true)
        } catch is ShellStop {
            status = Task.isCancelled ? 130 : 124
            emit(Task.isCancelled ? "shell: stopped\n" : "shell: time limit reached\n", error: true)
        } catch {
            status = 130
            emit("shell: stopped\n", error: true)
        }
        output.status = status
        return output
    }

    func check() throws {
        if Task.isCancelled || ContinuousClock.now >= deadline { throw ShellStop() }
    }

    private func execute(_ command: ShellCommandNode, input: String?, inPipeline: Bool, redirected: String?) async -> ShellStreams {
        do {
            var arguments: [String] = []
            for word in command.words {
                arguments += try expand(word)
                guard arguments.count <= 1_000 else { throw ShellError("too many arguments") }
            }
            var targets: [(path: ShellPath?, append: Bool, name: String)] = []
            for redirect in command.redirects {
                let name = value(of: redirect.target)
                if name == "/dev/null" {
                    targets.append((nil, redirect.append, name))
                    continue
                }
                guard permissions.writes else { throw ShellError("\(name): Permission denied, this run cannot write files") }
                do {
                    let path = try workspace.path(name, from: current)
                    try workspace.checkWritable(path)
                    targets.append((path, redirect.append, name))
                } catch let error as ShellError {
                    throw ShellError("\(name): \(error.message)")
                }
            }

            var streams = ShellStreams()
            if command.words.isEmpty, !inPipeline {
                for assignment in command.assignments {
                    let text = value(of: assignment.value)
                    guard text.utf8.count <= Self.maximumVariable, variables.count < 100 else { throw ShellError("\(assignment.name): variable too large") }
                    variables[assignment.name] = text
                }
            } else if !command.words.isEmpty, !command.assignments.isEmpty {
                throw ShellError("assignments before a command are not supported, use \(command.assignments[0].name)=value; command", status: 2)
            } else if let name = arguments.first {
                streams = await invoke(name, Array(arguments.dropFirst()), input: input)
            }

            for (index, target) in targets.enumerated() {
                guard let path = target.path else { continue }
                do {
                    try workspace.write(index == targets.count - 1 ? streams.out : "", to: path, append: target.append)
                } catch let error as ShellError {
                    streams.error += "\(target.name): \(error.message)\n"
                    streams.status = 1
                }
            }
            if !targets.isEmpty { streams.out = "" }
            return streams
        } catch let error as ShellError {
            return .failure("shell: \(error.message)", status: error.status)
        } catch {
            return .failure("shell: stopped", status: 130)
        }
    }

    private func lookup(_ name: String) -> String {
        switch name {
        case "?": String(status)
        case "PWD": current.text
        case "HOME": variables[name] ?? "/"
        default: variables[name] ?? ""
        }
    }

    private func value(of word: ShellWord) -> String {
        var result = ""
        for part in word.parts {
            switch part {
            case .text(let text, _): result += text
            case .variable(let name, _): result += lookup(name)
            }
            if result.utf8.count > Self.maximumVariable { break }
        }
        return result
    }

    private func expand(_ word: ShellWord) throws -> [String] {
        var fields: [(text: String, pattern: String, isGlob: Bool)] = []
        var field: (text: String, pattern: String, isGlob: Bool)?

        func add(_ text: String, quoted: Bool) throws {
            var next = field ?? ("", "", false)
            next.text += text
            guard next.text.utf8.count <= Self.maximumVariable else { throw ShellError("argument too long") }
            for character in text {
                if quoted || !"*?".contains(character) {
                    if "*?[]\\".contains(character) { next.pattern.append("\\") }
                } else {
                    next.isGlob = true
                }
                next.pattern.append(character)
            }
            field = next
        }
        func end() {
            if let done = field { fields.append(done) }
            field = nil
        }

        for (index, part) in word.parts.enumerated() {
            switch part {
            case .text(var text, let quoted):
                if index == 0, !quoted, text == "~" || text.hasPrefix("~/") { text = "/" + text.dropFirst(2) }
                try add(text, quoted: quoted)
            case .variable(let name, let quoted):
                let value = lookup(name)
                if quoted {
                    try add(value, quoted: true)
                    continue
                }
                if value.first?.isWhitespace == true { end() }
                for (position, piece) in value.split(whereSeparator: \.isWhitespace).enumerated() {
                    if position > 0 { end() }
                    try add(String(piece), quoted: false)
                }
                if value.last?.isWhitespace == true { end() }
            }
        }
        end()
        return try fields.flatMap { field -> [String] in
            guard field.isGlob else { return [field.text] }
            let matches = try glob(field.pattern)
            return matches.isEmpty ? [field.text] : matches
        }
    }

    private func glob(_ pattern: String) throws -> [String] {
        let absolute = pattern.hasPrefix("/")
        var found: [(path: ShellPath, shown: String)] = [(absolute ? .root : current, absolute ? "/" : "")]
        for component in pattern.split(separator: "/").map(String.init) {
            var next: [(ShellPath, String)] = []
            for (path, shown) in found {
                try check()
                let prefix = shown.isEmpty || shown.hasSuffix("/") ? shown : shown + "/"
                if component == "." || component == ".." {
                    next.append((try workspace.path(component, from: path), prefix + component))
                    continue
                }
                let names = (try? workspace.node(path)) == .directory ? (try? workspace.list(path)) ?? [] : []
                for name in names where fnmatch(component, name, FNM_PERIOD) == 0 {
                    next.append((path.appending(name), prefix + name))
                }
            }
            found = Array(next.prefix(1_000))
        }
        return found.map(\.shown).filter { !$0.isEmpty }.sorted()
    }
}

nonisolated struct ShellStop: Error {}
