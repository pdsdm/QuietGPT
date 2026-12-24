import Foundation

nonisolated enum ShellRegex {
    static func icu(_ pattern: String, extended: Bool) -> String {
        guard !extended else { return pattern }
        let special = "+?|(){}"
        var result = ""
        var inSet = false
        var characters = Array(pattern)[...]
        while let character = characters.popFirst() {
            if inSet {
                result.append(character)
                if character == "\\" { result.append("\\") }
                if character == "[", characters.first == ":" {
                    while let next = characters.popFirst() {
                        result.append(next)
                        if next == "]" { break }
                    }
                } else if character == "]" {
                    inSet = false
                }
                continue
            }
            if character == "[" {
                inSet = true
                result.append(character)
                if characters.first == "^" { result.append(characters.removeFirst()) }
                if characters.first == "]" {
                    characters.removeFirst()
                    result += "\\]"
                }
            } else if character == "\\", let next = characters.popFirst() {
                if !special.contains(next) { result.append("\\") }
                result.append(next)
            } else {
                if special.contains(character) { result.append("\\") }
                result.append(character)
            }
        }
        return result
    }

    static func make(_ pattern: String, extended: Bool, ignoresCase: Bool) throws -> NSRegularExpression {
        guard pattern.count <= 500, let regex = try? NSRegularExpression(pattern: icu(pattern, extended: extended), options: ignoresCase ? [.caseInsensitive] : []) else {
            throw ShellError("invalid pattern '\(pattern.prefix(60))'", status: 2)
        }
        return regex
    }
}

extension Shell {
    func matches(_ regex: NSRegularExpression, in line: String, firstOnly: Bool) throws -> [NSTextCheckingResult] {
        var found: [NSTextCheckingResult] = []
        var stopped = false
        regex.enumerateMatches(in: line, options: [.reportProgress], range: NSRange(line.startIndex..., in: line)) { match, _, stop in
            if Task.isCancelled || ContinuousClock.now >= deadline {
                stopped = true
                stop.pointee = true
            } else if let match {
                found.append(match)
                if firstOnly || found.count >= 100_000 { stop.pointee = true }
            }
        }
        if stopped { throw ShellStop() }
        return found
    }

    func grep(_ arguments: [String], input: String?) throws -> ShellStreams {
        let parsed = try ShellArguments.parse(arguments, command: "grep", flags: "ivncE", valued: "e")
        var operands = parsed.operands
        guard let pattern = parsed.values["e"]?.last ?? (operands.isEmpty ? nil : operands.removeFirst()) else {
            throw ShellError("missing pattern. Try 'grep --help'", status: 2)
        }
        let regex = try ShellRegex.make(pattern, extended: parsed.flags.contains("E"), ignoresCase: parsed.flags.contains("i"))
        let found = try sources("grep", operands, input: input)
        var out: [String] = []
        var matched = false
        for item in found.items {
            let prefix = operands.count > 1 ? "\(item.name):" : ""
            var total = 0
            for (index, line) in ShellText.lines(item.text).enumerated() {
                try check()
                guard try matches(regex, in: line, firstOnly: true).isEmpty == parsed.flags.contains("v") else { continue }
                total += 1
                if !parsed.flags.contains("c") {
                    out.append(prefix + (parsed.flags.contains("n") ? "\(index + 1):" : "") + line)
                }
            }
            if total > 0 { matched = true }
            if parsed.flags.contains("c") { out.append(prefix + String(total)) }
        }
        return ShellStreams(out: ShellText.joined(out), error: found.errors, status: found.errors.isEmpty ? (matched ? 0 : 1) : 2)
    }

    func sortLines(_ arguments: [String], input: String?) throws -> ShellStreams {
        let parsed = try ShellArguments.parse(arguments, command: "sort", flags: "rnu")
        let found = try sources("sort", parsed.operands, input: input)
        var lines = found.items.flatMap { ShellText.lines($0.text) }
        if parsed.flags.contains("n") {
            func number(_ line: String) -> Double {
                let text = line.drop { $0 == " " || $0 == "\t" }
                let digits = text.prefix { $0.isNumber || $0 == "." || $0 == "-" }
                return Double(digits) ?? 0
            }
            var keyed = lines.map { (number: number($0), line: $0) }
            keyed.sort { $0.number != $1.number ? $0.number < $1.number : $0.line < $1.line }
            if parsed.flags.contains("u") {
                var seen: Set<Double> = []
                keyed = keyed.filter { seen.insert($0.number).inserted }
            }
            lines = keyed.map(\.line)
        } else {
            lines.sort()
            if parsed.flags.contains("u") {
                var seen: Set<String> = []
                lines = lines.filter { seen.insert($0).inserted }
            }
        }
        if parsed.flags.contains("r") { lines.reverse() }
        try check()
        return ShellStreams(out: ShellText.joined(lines), error: found.errors, status: found.errors.isEmpty ? 0 : 2)
    }

    func uniq(_ arguments: [String], input: String?) throws -> ShellStreams {
        let parsed = try ShellArguments.parse(arguments, command: "uniq", flags: "c")
        guard parsed.operands.count <= 1 else { throw ShellError("too many files", status: 2) }
        let found = try sources("uniq", parsed.operands, input: input)
        var groups: [(line: String, count: Int)] = []
        for line in found.items.flatMap({ ShellText.lines($0.text) }) {
            if groups.last?.line == line {
                groups[groups.count - 1].count += 1
            } else {
                groups.append((line, 1))
            }
        }
        let out = groups.map { group in
            guard parsed.flags.contains("c") else { return group.line }
            let count = String(group.count)
            return String(repeating: " ", count: max(0, 4 - count.count)) + count + " " + group.line
        }
        return ShellStreams(out: ShellText.joined(out), error: found.errors, status: found.errors.isEmpty ? 0 : 1)
    }

    func count(_ arguments: [String], input: String?) throws -> ShellStreams {
        let parsed = try ShellArguments.parse(arguments, command: "wc", flags: "lwcm")
        let found = try sources("wc", parsed.operands, input: input)
        let chosen: [Character] = parsed.flags.isEmpty ? ["l", "w", "c"] : ["l", "w", "m", "c"].filter { parsed.flags.contains($0) }
        var rows: [(counts: [Int], name: String)] = found.items.map { item in
            let counts = chosen.map { flag -> Int in
                switch flag {
                case "l": item.text.utf8.reduce(0) { $0 + ($1 == 10 ? 1 : 0) }
                case "w": item.text.split(whereSeparator: \.isWhitespace).count
                case "m": item.text.unicodeScalars.count
                default: item.text.utf8.count
                }
            }
            return (counts, item.name)
        }
        if rows.count > 1 {
            rows.append((chosen.indices.map { index in rows.reduce(0) { $0 + $1.counts[index] } }, "total"))
        }
        let out = rows.map { row in
            (row.counts.map(String.init) + (row.name.isEmpty ? [] : [row.name])).joined(separator: " ")
        }
        return ShellStreams(out: ShellText.joined(out), error: found.errors, status: found.errors.isEmpty ? 0 : 1)
    }

    private func ranges(_ list: String) throws -> [ClosedRange<Int>] {
        try list.split(separator: ",", omittingEmptySubsequences: false).map { item in
            let ends = item.split(separator: "-", omittingEmptySubsequences: false).map(String.init)
            let start = ends.first.flatMap { $0.isEmpty ? 1 : Int($0) }
            let end = ends.last.flatMap { $0.isEmpty ? Int.max : Int($0) }
            guard ends.count <= 2, item != "-", !item.isEmpty, let start, let end, start >= 1, end >= start else {
                throw ShellError("invalid list '\(list)'", status: 2)
            }
            return start...end
        }
    }

    func cut(_ arguments: [String], input: String?) throws -> ShellStreams {
        let parsed = try ShellArguments.parse(arguments, command: "cut", flags: "s", valued: "dfc")
        let fields = parsed.values["f"]?.last
        let characters = parsed.values["c"]?.last
        guard (fields == nil) != (characters == nil), let list = fields ?? characters else { throw ShellError("use -f or -c", status: 2) }
        let delimiter = parsed.values["d"]?.last ?? "\t"
        guard delimiter.count == 1 else { throw ShellError("the delimiter must be one character", status: 2) }
        let wanted = try ranges(list)
        func keep(_ index: Int) -> Bool { wanted.contains { $0.contains(index + 1) } }
        let found = try sources("cut", parsed.operands, input: input)
        let out = try found.items.flatMap { ShellText.lines($0.text) }.compactMap { line -> String? in
            try check()
            guard fields != nil else { return String(line.enumerated().filter { keep($0.offset) }.map(\.element)) }
            let parts = line.components(separatedBy: delimiter)
            guard parts.count > 1 else { return parsed.flags.contains("s") ? nil : line }
            return parts.enumerated().filter { keep($0.offset) }.map(\.element).joined(separator: delimiter)
        }
        return ShellStreams(out: ShellText.joined(out), error: found.errors, status: found.errors.isEmpty ? 0 : 1)
    }

    private func characterSet(_ text: String) throws -> [Unicode.Scalar] {
        let classes: [String: String] = [
            "[:upper:]": "A-Z", "[:lower:]": "a-z", "[:digit:]": "0-9", "[:alpha:]": "A-Za-z", "[:alnum:]": "A-Za-z0-9", "[:space:]": " \\t\\n\\r",
        ]
        var expanded = text
        for (name, value) in classes { expanded = expanded.replacingOccurrences(of: name, with: value) }
        guard !expanded.contains("[:") else { throw ShellError("unknown character class", status: 2) }
        var scalars: [(value: Unicode.Scalar, escaped: Bool)] = []
        var rest = Array(expanded.unicodeScalars)[...]
        while let scalar = rest.popFirst() {
            guard scalar == "\\", let next = rest.popFirst() else {
                scalars.append((scalar, false))
                continue
            }
            scalars.append((next == "n" ? "\n" : next == "t" ? "\t" : next == "r" ? "\r" : next, true))
        }
        var result: [Unicode.Scalar] = []
        var index = 0
        while index < scalars.count {
            if index + 2 < scalars.count, scalars[index + 1].value == "-", !scalars[index + 1].escaped {
                let start = scalars[index].value.value
                let end = scalars[index + 2].value.value
                guard start <= end, end - start < 1_000 else { throw ShellError("invalid range", status: 2) }
                result += (start...end).compactMap(Unicode.Scalar.init)
                index += 3
            } else {
                result.append(scalars[index].value)
                index += 1
            }
            guard result.count <= 4_000 else { throw ShellError("the set is too long", status: 2) }
        }
        return result
    }

    func translate(_ arguments: [String], input: String?) throws -> ShellStreams {
        let parsed = try ShellArguments.parse(arguments, command: "tr", flags: "d")
        let deletes = parsed.flags.contains("d")
        guard parsed.operands.count == (deletes ? 1 : 2) else { throw ShellError("wrong number of sets. Try 'tr --help'", status: 2) }
        let from = try characterSet(parsed.operands[0])
        var out = String.UnicodeScalarView()
        if deletes {
            let removed = Set(from)
            out.append(contentsOf: (input ?? "").unicodeScalars.filter { !removed.contains($0) })
        } else {
            let to = try characterSet(parsed.operands[1])
            guard let last = to.last else { throw ShellError("the second set is empty", status: 2) }
            var map: [Unicode.Scalar: Unicode.Scalar] = [:]
            for (index, scalar) in from.enumerated() { map[scalar] = index < to.count ? to[index] : last }
            out.append(contentsOf: (input ?? "").unicodeScalars.map { map[$0] ?? $0 })
        }
        return ShellStreams(out: String(out))
    }

    func substitute(_ arguments: [String], input: String?) throws -> ShellStreams {
        let parsed = try ShellArguments.parse(arguments, command: "sed", flags: "E")
        guard let script = parsed.operands.first else { throw ShellError("missing script. Try 'sed --help'", status: 2) }
        let unsupported = ShellError("only s/old/new/ and s/old/new/g are supported", status: 2)
        let characters = Array(script)
        guard characters.count >= 4, characters[0] == "s", !characters[1].isLetter, !characters[1].isNumber, characters[1] != "\\", characters[1] != "\n" else { throw unsupported }
        let delimiter = characters[1]
        var parts = [""]
        var index = 2
        while index < characters.count {
            let character = characters[index]
            if character == "\\", index + 1 < characters.count {
                let next = characters[index + 1]
                parts[parts.count - 1] += next == delimiter ? String(next) : "\\\(next)"
                index += 2
                continue
            }
            if character == delimiter, parts.count < 3 {
                parts.append("")
            } else {
                parts[parts.count - 1].append(character)
            }
            index += 1
        }
        guard parts.count == 3, !parts[0].isEmpty, parts[2] == "" || parts[2] == "g" else { throw unsupported }
        let regex = try ShellRegex.make(parts[0], extended: parsed.flags.contains("E"), ignoresCase: false)
        var template = ""
        var rest = Array(parts[1])[...]
        while let character = rest.popFirst() {
            if character == "&" {
                template += "$0"
            } else if character == "\\", let next = rest.popFirst() {
                if let group = next.wholeNumberValue {
                    guard group <= regex.numberOfCaptureGroups else { throw ShellError("invalid reference \\\(group)", status: 2) }
                    template += "$\(group)"
                } else {
                    template += NSRegularExpression.escapedTemplate(for: next == "n" ? "\n" : next == "t" ? "\t" : String(next))
                }
            } else {
                template += NSRegularExpression.escapedTemplate(for: String(character))
            }
        }
        let found = try sources("sed", Array(parsed.operands.dropFirst()), input: input)
        var size = 0
        let out = try found.items.flatMap { ShellText.lines($0.text) }.map { line -> String in
            try check()
            let hits = try matches(regex, in: line, firstOnly: parts[2] != "g")
            var result = ""
            var end = line.startIndex
            for hit in hits {
                guard let range = Range(hit.range, in: line), range.lowerBound >= end else { continue }
                result += line[end..<range.lowerBound]
                result += regex.replacementString(for: hit, in: line, offset: 0, template: template)
                end = range.upperBound
                guard result.utf8.count + size <= workspace.limits.pipeCharacters else { throw ShellError("output too large") }
            }
            result += line[end...]
            size += result.utf8.count
            guard size <= workspace.limits.pipeCharacters else { throw ShellError("output too large") }
            return result
        }
        return ShellStreams(out: ShellText.joined(out), error: found.errors, status: found.errors.isEmpty ? 0 : 2)
    }
}
