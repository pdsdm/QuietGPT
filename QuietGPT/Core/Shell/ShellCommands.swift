import Foundation

nonisolated struct ShellCommandInfo: Sendable {
    let name: String
    let usage: String
    let summary: String
}

nonisolated enum ShellCatalog {
    static let all: [ShellCommandInfo] = [
        .init(name: "help", usage: "help [command]", summary: "List the commands"),
        .init(name: "echo", usage: "echo [-n] [text...]", summary: "Print text"),
        .init(name: "pwd", usage: "pwd", summary: "Print the current folder"),
        .init(name: "cd", usage: "cd [folder]", summary: "Change the current folder"),
        .init(name: "ls", usage: "ls [-l] [-a] [-1] [path...]", summary: "List files"),
        .init(name: "cat", usage: "cat [-n] [file...]", summary: "Print files"),
        .init(name: "head", usage: "head [-n lines] [file...]", summary: "Print the first lines"),
        .init(name: "tail", usage: "tail [-n lines|+line] [file...]", summary: "Print the last lines"),
        .init(name: "grep", usage: "grep [-i] [-v] [-n] [-c] [-E] pattern [file...]", summary: "Find lines that match"),
        .init(name: "sort", usage: "sort [-r] [-n] [-u] [file...]", summary: "Sort lines"),
        .init(name: "uniq", usage: "uniq [-c] [file]", summary: "Remove repeated lines that are next to each other"),
        .init(name: "wc", usage: "wc [-l] [-w] [-c] [file...]", summary: "Count lines, words and bytes"),
        .init(name: "cut", usage: "cut (-f list [-d delimiter] | -c list) [file...]", summary: "Keep parts of each line"),
        .init(name: "tr", usage: "tr [-d] set1 [set2]", summary: "Replace or delete characters"),
        .init(name: "sed", usage: "sed [-E] 's/old/new/[g]' [file...]", summary: "Replace text in each line"),
        .init(name: "find", usage: "find [folder...] [-name pattern] [-iname pattern] [-type f|d]", summary: "Find files by name"),
        .init(name: "mkdir", usage: "mkdir [-p] folder...", summary: "Create folders"),
        .init(name: "touch", usage: "touch file...", summary: "Create empty files"),
        .init(name: "cp", usage: "cp [-r] source... target", summary: "Copy files"),
        .init(name: "mv", usage: "mv source... target", summary: "Move or rename files"),
        .init(name: "rm", usage: "rm [-r] [-f] path...", summary: "Delete files"),
        .init(name: "date", usage: "date [-u] [-I] [+format]", summary: "Print the date and time"),
        .init(name: "calc", usage: "calc expression", summary: "Calculate with + - * / and parentheses"),
        .init(name: "jq", usage: "jq [-r] [-c] filter [file]", summary: "Read JSON: .a.b .[0] .[] keys length |"),
        .init(name: "curl", usage: "curl [-s] [-L] [-X GET|POST] [-H header] [-d data] url", summary: "Get or post over HTTPS"),
        .init(name: "mcp", usage: "mcp list | search words | tools server | call server tool key=value... | add url", summary: "Use connected servers"),
        .init(name: "history", usage: "history [-c]", summary: "List earlier command lines"),
        .init(name: "clear", usage: "clear", summary: "Clear the screen"),
    ]

    static let names = all.map(\.name)

    static func info(_ name: String) -> ShellCommandInfo? {
        all.first { $0.name == name }
    }

    static func help(_ name: String) -> String? {
        info(name).map { "usage: \($0.usage)\n\($0.summary)\n" }
    }

    static var overview: String {
        all.map { "\($0.name.padding(toLength: 9, withPad: " ", startingAt: 0))\($0.summary)" }.joined(separator: "\n")
            + "\n\nUse 'command --help' for details. Your files are in /files (read only).\nYou can use quotes, | ; && || > >> and variables such as X=1; echo $X.\n"
    }
}

nonisolated struct ShellArguments: Sendable {
    var flags: Set<Character> = []
    var values: [Character: [String]] = [:]
    var operands: [String] = []

    static func parse(_ arguments: [String], command: String, flags: String = "", valued: String = "") throws -> Self {
        var parsed = Self()
        var index = 0
        while index < arguments.count {
            let argument = arguments[index]
            index += 1
            if argument == "--" {
                parsed.operands += arguments[index...]
                break
            }
            guard argument.hasPrefix("-"), argument.count > 1 else {
                parsed.operands.append(argument)
                continue
            }
            var rest = argument.dropFirst()
            while let flag = rest.first {
                rest = rest.dropFirst()
                if flags.contains(flag) {
                    parsed.flags.insert(flag)
                } else if valued.contains(flag) {
                    if rest.isEmpty {
                        guard index < arguments.count else { throw ShellError("\(command): option -\(flag) needs a value", status: 2) }
                        parsed.values[flag, default: []].append(arguments[index])
                        index += 1
                    } else {
                        parsed.values[flag, default: []].append(String(rest))
                    }
                    break
                } else {
                    throw ShellError("\(command): invalid option '\(argument)'. Try '\(command) --help'", status: 2)
                }
            }
        }
        return parsed
    }
}

nonisolated enum ShellText {
    static func lines(_ text: String) -> [String] {
        guard !text.isEmpty else { return [] }
        var lines = text.components(separatedBy: "\n")
        if lines.last == "" { lines.removeLast() }
        return lines
    }

    static func joined(_ lines: [String]) -> String {
        lines.isEmpty ? "" : lines.joined(separator: "\n") + "\n"
    }
}

extension Shell {
    func invoke(_ name: String, _ arguments: [String], input: String?) async -> ShellStreams {
        guard ShellCatalog.info(name) != nil else { return .failure("\(name): command not found", status: 127) }
        if arguments.first == "--help", let help = ShellCatalog.help(name) { return ShellStreams(out: help) }
        do {
            switch name {
            case "help": return try help(arguments)
            case "echo": return echo(arguments)
            case "pwd": return ShellStreams(out: current.text + "\n")
            case "cd": return try changeDirectory(arguments)
            case "ls": return try list(arguments)
            case "cat": return try concatenate(arguments, input: input)
            case "head": return try slice(arguments, input: input, fromEnd: false)
            case "tail": return try slice(arguments, input: input, fromEnd: true)
            case "grep": return try grep(arguments, input: input)
            case "sort": return try sortLines(arguments, input: input)
            case "uniq": return try uniq(arguments, input: input)
            case "wc": return try count(arguments, input: input)
            case "cut": return try cut(arguments, input: input)
            case "tr": return try translate(arguments, input: input)
            case "sed": return try substitute(arguments, input: input)
            case "find": return try find(arguments)
            case "mkdir": return try makeDirectories(arguments)
            case "touch": return try touch(arguments)
            case "cp": return try transfer(arguments, move: false)
            case "mv": return try transfer(arguments, move: true)
            case "rm": return try remove(arguments)
            case "date": return try date(arguments)
            case "calc": return try calculate(arguments, input: input)
            case "jq": return try query(arguments, input: input)
            case "curl": return try await curl(arguments, input: input)
            case "mcp": return try await mcp(arguments)
            case "history": return try showHistory(arguments)
            case "clear": return ShellStreams(clears: true)
            default: return .failure("\(name): command not found", status: 127)
            }
        } catch let error as ShellError {
            return .failure(error.message.hasPrefix("\(name):") ? error.message : "\(name): \(error.message)", status: error.status)
        } catch is CancellationError {
            return .failure("\(name): stopped", status: 130)
        } catch is ShellStop {
            return .failure("\(name): stopped", status: 130)
        } catch {
            return .failure("\(name): \(error.localizedDescription)")
        }
    }

    func requireWrites() throws {
        guard permissions.writes else { throw ShellError("Permission denied, this run cannot change files", status: 126) }
    }

    func resolve(_ operand: String) throws -> ShellPath {
        do {
            return try workspace.path(operand, from: current)
        } catch let error as ShellError {
            throw ShellError("\(operand): \(error.message)")
        }
    }

    func reading<Value>(_ operand: String, _ body: (ShellPath) throws -> Value) throws -> Value {
        let path = try resolve(operand)
        do {
            return try body(path)
        } catch let error as ShellError {
            throw ShellError("\(operand): \(error.message)", status: error.status)
        }
    }

    func sources(_ command: String, _ operands: [String], input: String?) throws -> (items: [(name: String, text: String)], errors: String) {
        guard !operands.isEmpty else { return ([("", input ?? "")], "") }
        var items: [(String, String)] = []
        var errors = ""
        var total = 0
        for operand in operands {
            try check()
            if operand == "-" {
                items.append(("-", input ?? ""))
                continue
            }
            do {
                let text = try reading(operand) { try workspace.read($0) }
                total += text.utf8.count
                guard total <= workspace.limits.pipeCharacters else { throw ShellError("\(operand): too much input") }
                items.append((operand, text))
            } catch let error as ShellError {
                errors += "\(command): \(error.message)\n"
            }
        }
        return (items, errors)
    }

    private func help(_ arguments: [String]) throws -> ShellStreams {
        guard let name = arguments.first else { return ShellStreams(out: ShellCatalog.overview) }
        guard let help = ShellCatalog.help(name) else { throw ShellError("no help for '\(name)'") }
        return ShellStreams(out: help)
    }

    private func echo(_ arguments: [String]) -> ShellStreams {
        var words = arguments[...]
        var newline = true
        while words.first == "-n" {
            newline = false
            words = words.dropFirst()
        }
        return ShellStreams(out: words.joined(separator: " ") + (newline ? "\n" : ""))
    }

    private func changeDirectory(_ arguments: [String]) throws -> ShellStreams {
        guard arguments.count <= 1 else { throw ShellError("too many arguments", status: 2) }
        let operand = arguments.first ?? "/"
        let path = try resolve(operand)
        switch try reading(operand, { try workspace.node($0) }) {
        case .directory: current = path
        case .file: throw ShellError("\(operand): Not a directory")
        case .missing: throw ShellError("\(operand): No such file or directory")
        }
        return ShellStreams()
    }

    private func list(_ arguments: [String]) throws -> ShellStreams {
        let parsed = try ShellArguments.parse(arguments, command: "ls", flags: "la1")
        let long = parsed.flags.contains("l")
        let operands = parsed.operands.isEmpty ? ["."] : parsed.operands
        var out = ""
        var errors = ""

        func line(_ path: ShellPath, name: String) -> String {
            let node = (try? workspace.node(path)) ?? .missing
            var shown = name
            var size = 0
            var date: Date?
            if case .directory = node { shown += "/" }
            if case .file(let bytes, let modified) = node { (size, date) = (bytes, modified) }
            guard long else { return shown }
            let kind = node == .directory ? "d" : path.isInFiles ? "r" : "-"
            let day = date.map { " " + ShellDate.format($0, "%Y-%m-%d %H:%M", calendar: .current) } ?? ""
            let digits = String(size)
            return "\(kind) \(String(repeating: " ", count: max(0, 7 - digits.count)))\(digits)\(day) \(shown)"
        }

        for operand in operands {
            try check()
            do {
                let path = try resolve(operand)
                switch try reading(operand, { try workspace.node($0) }) {
                case .missing:
                    throw ShellError("\(operand): No such file or directory")
                case .file:
                    out += line(path, name: operand) + "\n"
                case .directory:
                    if operands.count > 1 { out += (out.isEmpty ? "" : "\n") + "\(operand):\n" }
                    let names = try reading(operand) { try workspace.list($0) }.filter { parsed.flags.contains("a") || !$0.hasPrefix(".") }
                    out += ShellText.joined(try names.map { name in
                        try check()
                        return line(path.appending(name), name: name)
                    })
                }
            } catch let error as ShellError {
                errors += "ls: \(error.message)\n"
            }
        }
        return ShellStreams(out: out, error: errors, status: errors.isEmpty ? 0 : 1)
    }

    private func concatenate(_ arguments: [String], input: String?) throws -> ShellStreams {
        let parsed = try ShellArguments.parse(arguments, command: "cat", flags: "n")
        let found = try sources("cat", parsed.operands, input: input)
        var out = found.items.map(\.text).joined()
        if parsed.flags.contains("n") {
            out = ShellText.joined(ShellText.lines(out).enumerated().map { "\($0.offset + 1)\t\($0.element)" })
        }
        return ShellStreams(out: out, error: found.errors, status: found.errors.isEmpty ? 0 : 1)
    }

    private func slice(_ arguments: [String], input: String?, fromEnd: Bool) throws -> ShellStreams {
        let command = fromEnd ? "tail" : "head"
        let expanded = arguments.map { argument in
            argument.count > 1 && argument.hasPrefix("-") && argument.dropFirst().allSatisfy(\.isNumber) ? "-n" + argument.dropFirst() : argument
        }
        let parsed = try ShellArguments.parse(expanded, command: command, valued: "n")
        let text = parsed.values["n"]?.last ?? "10"
        let fromLine = fromEnd && text.hasPrefix("+")
        guard let count = Int(fromLine ? String(text.dropFirst()) : text), count >= 0 else {
            throw ShellError("invalid number of lines: '\(text)'", status: 2)
        }
        let found = try sources(command, parsed.operands, input: input)
        var out = ""
        for (index, item) in found.items.enumerated() {
            if found.items.count > 1 { out += (index == 0 ? "" : "\n") + "==> \(item.name) <==\n" }
            let lines = ShellText.lines(item.text)
            let kept = fromLine ? Array(lines.dropFirst(max(0, count - 1))) : fromEnd ? Array(lines.suffix(count)) : Array(lines.prefix(count))
            out += ShellText.joined(kept)
        }
        return ShellStreams(out: out, error: found.errors, status: found.errors.isEmpty ? 0 : 1)
    }

    private func find(_ arguments: [String]) throws -> ShellStreams {
        var starts: [String] = []
        var pattern: String?
        var ignoresCase = false
        var type: String?
        var index = 0
        while index < arguments.count {
            let argument = arguments[index]
            if ["-name", "-iname", "-type"].contains(argument) {
                guard index + 1 < arguments.count else { throw ShellError("\(argument) needs a value", status: 2) }
                if argument == "-type" {
                    type = arguments[index + 1]
                    guard type == "f" || type == "d" else { throw ShellError("-type takes f or d", status: 2) }
                } else {
                    pattern = arguments[index + 1]
                    ignoresCase = argument == "-iname"
                }
                index += 2
            } else if argument.hasPrefix("-") {
                throw ShellError("'\(argument)' is not supported. Try 'find --help'", status: 2)
            } else {
                guard pattern == nil, type == nil else { throw ShellError("folders must come before -name and -type", status: 2) }
                starts.append(argument)
                index += 1
            }
        }
        var out: [String] = []
        var errors = ""
        var stack: [(path: ShellPath, shown: String)] = []
        for operand in (starts.isEmpty ? ["."] : starts) {
            do {
                let path = try resolve(operand)
                guard try reading(operand, { try workspace.node($0) }) != .missing else { throw ShellError("\(operand): No such file or directory") }
                stack = [(path, operand)]
            } catch let error as ShellError {
                errors += "find: \(error.message)\n"
                continue
            }
            while let item = stack.popLast(), out.count < 10_000 {
                try check()
                let node = (try? workspace.node(item.path)) ?? .missing
                let name = item.shown == "." ? "." : item.path.name
                let matchesName = pattern.map { fnmatch($0, name, ignoresCase ? FNM_CASEFOLD : 0) == 0 } ?? true
                let matchesType = type.map { $0 == "d" ? node == .directory : node != .directory } ?? true
                if matchesName, matchesType { out.append(item.shown) }
                guard node == .directory else { continue }
                let prefix = item.shown.hasSuffix("/") ? item.shown : item.shown + "/"
                for child in ((try? workspace.list(item.path)) ?? []).reversed() {
                    stack.append((item.path.appending(child), prefix + child))
                }
            }
        }
        return ShellStreams(out: ShellText.joined(out), error: errors, status: errors.isEmpty ? 0 : 1)
    }

    private func each(_ command: String, _ operands: [String], _ body: (ShellPath) throws -> Void) throws -> ShellStreams {
        guard !operands.isEmpty else { throw ShellError("missing operand. Try '\(command) --help'", status: 2) }
        var errors = ""
        for operand in operands {
            try check()
            do {
                try reading(operand) { try body($0) }
            } catch let error as ShellError {
                errors += "\(command): \(error.message)\n"
            }
        }
        return ShellStreams(error: errors, status: errors.isEmpty ? 0 : 1)
    }

    private func makeDirectories(_ arguments: [String]) throws -> ShellStreams {
        let parsed = try ShellArguments.parse(arguments, command: "mkdir", flags: "p")
        try requireWrites()
        return try each("mkdir", parsed.operands) { try workspace.makeDirectory($0, parents: parsed.flags.contains("p")) }
    }

    private func touch(_ arguments: [String]) throws -> ShellStreams {
        let parsed = try ShellArguments.parse(arguments, command: "touch")
        try requireWrites()
        return try each("touch", parsed.operands) { path in
            switch try workspace.node(path) {
            case .missing: try workspace.write("", to: path)
            case .file where !path.isInFiles:
                try FileManager.default.setAttributes([.modificationDate: services.now()], ofItemAtPath: workspace.url(path).path(percentEncoded: false))
            case .directory where !path.isInFiles: break
            default: throw ShellError("Read-only file system")
            }
        }
    }

    private func transfer(_ arguments: [String], move: Bool) throws -> ShellStreams {
        let command = move ? "mv" : "cp"
        let parsed = try ShellArguments.parse(arguments, command: command, flags: move ? "f" : "rRf")
        try requireWrites()
        guard parsed.operands.count >= 2, let last = parsed.operands.last else { throw ShellError("missing operand. Try '\(command) --help'", status: 2) }
        let target = try resolve(last)
        let operands = Array(parsed.operands.dropLast())
        if operands.count > 1, try reading(last, { try workspace.node($0) }) != .directory {
            throw ShellError("\(last): Not a directory")
        }
        return try each(command, operands) { source in
            if move {
                try workspace.move(source, to: target)
            } else {
                try workspace.copy(source, to: target, recursive: parsed.flags.contains("r") || parsed.flags.contains("R"))
            }
        }
    }

    private func remove(_ arguments: [String]) throws -> ShellStreams {
        let parsed = try ShellArguments.parse(arguments, command: "rm", flags: "rRf")
        try requireWrites()
        let force = parsed.flags.contains("f")
        if force, parsed.operands.isEmpty { return ShellStreams() }
        return try each("rm", parsed.operands) { path in
            do {
                try workspace.remove(path, recursive: parsed.flags.contains("r") || parsed.flags.contains("R"))
            } catch let error as ShellError where force && error.message == "No such file or directory" {
                return
            }
        }
    }

    private func date(_ arguments: [String]) throws -> ShellStreams {
        var calendar = Calendar.current
        var format = "%a %d %b %Y %H:%M:%S %Z"
        for argument in arguments {
            if argument == "-u" {
                calendar.timeZone = .gmt
            } else if argument == "-I" {
                format = "%F"
            } else if argument.hasPrefix("+") {
                format = String(argument.dropFirst())
            } else {
                throw ShellError("invalid argument '\(argument)'. Try 'date --help'", status: 2)
            }
        }
        return ShellStreams(out: ShellDate.format(services.now(), format, calendar: calendar) + "\n")
    }

    private func calculate(_ arguments: [String], input: String?) throws -> ShellStreams {
        let expression = (arguments.isEmpty ? input ?? "" : arguments.joined(separator: " ")).trimmingCharacters(in: .whitespacesAndNewlines)
        guard expression.count <= 500 else { throw ShellError("the expression is too long") }
        guard !expression.isEmpty, let value = Arithmetic.evaluate(expression), value.isFinite else {
            throw ShellError("not a sum: use numbers, + - * / and parentheses")
        }
        return ShellStreams(out: ToolText.number(value) + "\n")
    }

    private func showHistory(_ arguments: [String]) throws -> ShellStreams {
        let parsed = try ShellArguments.parse(arguments, command: "history", flags: "c")
        if parsed.flags.contains("c") {
            try requireWrites()
            history?.clear()
            return ShellStreams()
        }
        let lines = history?.lines() ?? []
        return ShellStreams(out: ShellText.joined(lines.enumerated().map { "\($0.offset + 1)  \($0.element)" }))
    }
}

nonisolated enum ShellDate {
    private static let patterns: [Character: String] = [
        "Y": "yyyy", "y": "yy", "m": "MM", "d": "dd", "H": "HH", "M": "mm", "S": "ss", "A": "EEEE", "a": "EEE",
        "B": "MMMM", "b": "MMM", "j": "DDD", "F": "yyyy-MM-dd", "T": "HH:mm:ss", "R": "HH:mm", "Z": "zzz", "z": "xx",
    ]

    static func format(_ date: Date, _ format: String, calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        var result = ""
        var rest = format.prefix(200)[...]
        while let character = rest.popFirst() {
            guard character == "%", let code = rest.popFirst() else {
                result.append(character)
                continue
            }
            if let pattern = patterns[code] {
                formatter.dateFormat = pattern
                result += formatter.string(from: date)
            } else if code == "s" {
                result += String(Int(date.timeIntervalSince1970))
            } else if code == "%" {
                result += "%"
            } else {
                result += "%\(code)"
            }
        }
        return result
    }
}
