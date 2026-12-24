import Foundation

nonisolated enum ShellJSON {
    enum Step: Equatable {
        case key(String)
        case index(Int)
        case each
    }

    enum Stage: Equatable {
        case path([(Step, Bool)])
        case keys, length

        static func == (left: Stage, right: Stage) -> Bool {
            switch (left, right) {
            case (.keys, .keys), (.length, .length): true
            case (.path(let a), .path(let b)): a.map(\.0) == b.map(\.0) && a.map(\.1) == b.map(\.1)
            default: false
            }
        }
    }

    private static let maximumValues = 20_000

    static func stages(_ filter: String) throws -> [Stage] {
        let invalid = ShellError("unsupported filter '\(filter.prefix(80))'. Use .a.b .[0] .[] keys length and |", status: 2)
        guard filter.count <= 500 else { throw invalid }
        var parts = [""]
        var quoted = false
        var escaped = false
        for character in filter {
            if character == "|", !quoted {
                parts.append("")
                continue
            }
            if character == "\"", !escaped { quoted.toggle() }
            escaped = character == "\\" && !escaped
            parts[parts.count - 1].append(character)
        }
        return try parts.map { part in
            let text = part.trimmingCharacters(in: .whitespacesAndNewlines)
            if text == "keys" { return .keys }
            if text == "length" { return .length }
            guard text.hasPrefix(".") else { throw invalid }
            var steps: [(Step, Bool)] = []
            var rest = Substring(text)
            func optional() -> Bool {
                guard rest.first == "?" else { return false }
                rest.removeFirst()
                return true
            }
            var first = true
            while !rest.isEmpty {
                var dotted = false
                if rest.first == "." {
                    rest.removeFirst()
                    dotted = true
                    if rest.isEmpty {
                        guard first else { throw invalid }
                        break
                    }
                }
                first = false
                if rest.first == "[" {
                    rest.removeFirst()
                    if rest.first == "\"" {
                        guard let close = rest.dropFirst().firstIndex(of: "\""), rest[rest.index(after: close)...].first == "]" else { throw invalid }
                        let key = String(rest[rest.index(after: rest.startIndex)..<close])
                        rest = rest[rest.index(close, offsetBy: 2)...]
                        steps.append((.key(key), optional()))
                    } else {
                        guard let close = rest.firstIndex(of: "]") else { throw invalid }
                        let inside = rest[..<close].trimmingCharacters(in: .whitespaces)
                        rest = rest[rest.index(after: close)...]
                        if inside.isEmpty {
                            steps.append((.each, optional()))
                        } else {
                            guard let number = Int(inside) else { throw invalid }
                            steps.append((.index(number), optional()))
                        }
                    }
                } else {
                    let key = rest.prefix { $0.isLetter || $0.isNumber || $0 == "_" }
                    guard dotted, !key.isEmpty, key.first?.isNumber == false else { throw invalid }
                    rest = rest.dropFirst(key.count)
                    steps.append((.key(String(key)), optional()))
                }
            }
            return .path(steps)
        }
    }

    static func apply(_ stages: [Stage], to root: Any) throws -> [Any] {
        var values: [Any] = [root]
        for stage in stages {
            switch stage {
            case .keys:
                values = try values.map { value in
                    if let object = value as? [String: Any] { return object.keys.sorted() }
                    if let array = value as? [Any] { return Array(array.indices) }
                    throw ShellError("\(kind(value)) has no keys", status: 5)
                }
            case .length:
                values = try values.map { value in
                    if value is NSNull { return 0 }
                    if let object = value as? [String: Any] { return object.count }
                    if let array = value as? [Any] { return array.count }
                    if let text = value as? String { return text.unicodeScalars.count }
                    guard let number = value as? NSNumber, !isBoolean(number) else { throw ShellError("\(kind(value)) has no length", status: 5) }
                    return NSNumber(value: abs(number.doubleValue))
                }
            case .path(let steps):
                for (step, optional) in steps {
                    var next: [Any] = []
                    for value in values {
                        try Task.checkCancellation()
                        switch step {
                        case .key(let key):
                            if let object = value as? [String: Any] {
                                next.append(object[key] ?? NSNull())
                            } else if value is NSNull {
                                next.append(NSNull())
                            } else if !optional {
                                throw ShellError("cannot index \(kind(value)) with \"\(key)\"", status: 5)
                            }
                        case .index(let index):
                            if let array = value as? [Any] {
                                let position = index < 0 ? array.count + index : index
                                next.append(array.indices.contains(position) ? array[position] : NSNull())
                            } else if value is NSNull {
                                next.append(NSNull())
                            } else if !optional {
                                throw ShellError("cannot index \(kind(value)) with a number", status: 5)
                            }
                        case .each:
                            if let array = value as? [Any] {
                                next += array
                            } else if let object = value as? [String: Any] {
                                next += object.keys.sorted().compactMap { object[$0] }
                            } else if !optional {
                                throw ShellError("cannot iterate over \(kind(value))", status: 5)
                            }
                        }
                        guard next.count <= maximumValues else { throw ShellError("too many results", status: 5) }
                    }
                    values = next
                }
            }
        }
        return values
    }

    private static func isBoolean(_ number: NSNumber) -> Bool {
        CFGetTypeID(number) == CFBooleanGetTypeID()
    }

    private static func kind(_ value: Any) -> String {
        switch value {
        case is NSNull: "null"
        case is String: "a string"
        case is [Any]: "an array"
        case is [String: Any]: "an object"
        case let number as NSNumber where isBoolean(number): "a boolean"
        default: "a number"
        }
    }

    static func write(_ value: Any, compact: Bool, limit: Int) throws -> String {
        var out = ""
        var size = 0

        func add(_ text: String) throws {
            size += text.utf8.count
            guard size <= limit else { throw ShellError("output too large", status: 5) }
            out += text
        }
        func visit(_ value: Any, depth: Int) throws {
            guard depth < 200 else { throw ShellError("the JSON is nested too deeply", status: 5) }
            let inner = compact ? "" : "\n" + String(repeating: "  ", count: depth + 1)
            let closing = compact ? "" : "\n" + String(repeating: "  ", count: depth)
            if let object = value as? [String: Any] {
                guard !object.isEmpty else { return try add("{}") }
                try add("{")
                for (index, key) in object.keys.sorted().enumerated() {
                    try add((index == 0 ? "" : ",") + inner + ToolJSON.string(key) + (compact ? ":" : ": "))
                    try visit(object[key] ?? NSNull(), depth: depth + 1)
                }
                try add(closing + "}")
            } else if let array = value as? [Any] {
                guard !array.isEmpty else { return try add("[]") }
                try add("[")
                for (index, item) in array.enumerated() {
                    try add((index == 0 ? "" : ",") + inner)
                    try visit(item, depth: depth + 1)
                }
                try add(closing + "]")
            } else if let text = value as? String {
                try add(ToolJSON.string(text))
            } else if let number = value as? NSNumber {
                if isBoolean(number) {
                    try add(number.boolValue ? "true" : "false")
                } else if CFNumberIsFloatType(number) {
                    let double = number.doubleValue
                    try add(double.rounded() == double && abs(double) < 1e15 ? String(Int64(double)) : String(double))
                } else {
                    try add(number.stringValue)
                }
            } else {
                try add("null")
            }
        }
        try visit(value, depth: 0)
        return out
    }
}

extension Shell {
    func query(_ arguments: [String], input: String?) throws -> ShellStreams {
        let parsed = try ShellArguments.parse(arguments, command: "jq", flags: "rc")
        guard let filter = parsed.operands.first else { throw ShellError("missing filter. Try 'jq --help'", status: 2) }
        guard parsed.operands.count <= 2 else { throw ShellError("only one file is supported", status: 2) }
        let stages = try ShellJSON.stages(filter)
        let found = try sources("jq", Array(parsed.operands.dropFirst()), input: input)
        guard found.errors.isEmpty, let text = found.items.first?.text else { return ShellStreams(error: found.errors, status: 2) }
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return ShellStreams() }
        guard text.utf8.count <= workspace.limits.pipeCharacters,
              let root = try? JSONSerialization.jsonObject(with: Data(text.utf8), options: [.fragmentsAllowed]) else {
            throw ShellError("the input is not valid JSON", status: 4)
        }
        var out: [String] = []
        var size = 0
        for value in try ShellJSON.apply(stages, to: root) {
            try check()
            let line = parsed.flags.contains("r") ? value as? String : nil
            let written = try line ?? ShellJSON.write(value, compact: parsed.flags.contains("c"), limit: workspace.limits.pipeCharacters - size)
            size += written.utf8.count + 1
            guard size <= workspace.limits.pipeCharacters else { throw ShellError("output too large", status: 5) }
            out.append(written)
        }
        return ShellStreams(out: ShellText.joined(out))
    }
}
