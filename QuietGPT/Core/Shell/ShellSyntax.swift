import Foundation

nonisolated struct ShellError: Error, Equatable, Sendable {
    let message: String
    var status: Int32 = 1

    init(_ message: String, status: Int32 = 1) {
        self.message = message
        self.status = status
    }

    static func syntax(_ message: String) -> Self { Self("syntax error: \(message)", status: 2) }
}

nonisolated struct ShellWord: Equatable, Sendable {
    enum Part: Equatable, Sendable {
        case text(String, quoted: Bool)
        case variable(String, quoted: Bool)
    }

    var parts: [Part] = []

    var literal: String? {
        var result = ""
        for part in parts {
            guard case .text(let value, _) = part else { return nil }
            result += value
        }
        return result
    }

    var hasVariable: Bool {
        parts.contains { part in
            if case .variable = part { return true }
            return false
        }
    }

    var isDynamic: Bool {
        hasVariable || parts.contains { part in
            guard case .text(let value, false) = part else { return false }
            return value.contains { $0 == "*" || $0 == "?" }
        }
    }

    var assignment: (name: String, value: ShellWord)? {
        guard case .text(let head, false) = parts.first, let equals = head.firstIndex(of: "=") else { return nil }
        let name = String(head[..<equals])
        guard ShellSyntax.isName(name) else { return nil }
        let rest = String(head[head.index(after: equals)...])
        let value = (rest.isEmpty ? [] : [Part.text(rest, quoted: false)]) + parts.dropFirst()
        return (name, ShellWord(parts: value))
    }
}

nonisolated struct ShellRedirect: Equatable, Sendable {
    let append: Bool
    let target: ShellWord
}

nonisolated struct ShellCommandNode: Equatable, Sendable {
    var assignments: [(name: String, value: ShellWord)] = []
    var words: [ShellWord] = []
    var redirects: [ShellRedirect] = []

    var isEmpty: Bool { assignments.isEmpty && words.isEmpty && redirects.isEmpty }

    static func == (left: Self, right: Self) -> Bool {
        left.words == right.words && left.redirects == right.redirects
            && left.assignments.map(\.name) == right.assignments.map(\.name) && left.assignments.map(\.value) == right.assignments.map(\.value)
    }
}

nonisolated enum ShellJoin: Equatable, Sendable {
    case always, ifSucceeded, ifFailed
}

nonisolated struct ShellPipeline: Equatable, Sendable {
    let join: ShellJoin
    let commands: [ShellCommandNode]
}

nonisolated enum ShellToken: Equatable, Sendable {
    case word(ShellWord)
    case operation(String)
}

nonisolated enum ShellSyntax {
    static let maximumCharacters = 4_000
    private static let loopWords: Set<String> = ["for", "while", "until", "do", "done", "select"]
    private static let blockWords: Set<String> = ["if", "then", "else", "elif", "fi", "case", "esac", "function"]

    static func isName(_ text: String) -> Bool {
        guard let first = text.first, first.isASCII, first.isLetter || first == "_" else { return false }
        return text.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_") }
    }

    static func tokens(_ line: String) throws -> [ShellToken] {
        guard line.count <= maximumCharacters else { throw ShellError.syntax("the command line is too long") }
        let characters = Array(line)
        var index = 0
        var tokens: [ShellToken] = []
        var word: ShellWord?

        func peek(_ offset: Int = 0) -> Character? {
            index + offset < characters.count ? characters[index + offset] : nil
        }
        func add(_ text: String, quoted: Bool) {
            var current = word ?? ShellWord()
            if case .text(let last, let lastQuoted) = current.parts.last, lastQuoted == quoted {
                current.parts[current.parts.count - 1] = .text(last + text, quoted: quoted)
            } else {
                current.parts.append(.text(text, quoted: quoted))
            }
            word = current
        }
        func finish() {
            if let current = word { tokens.append(.word(current)) }
            word = nil
        }
        func variable(quoted: Bool) throws {
            index += 1
            guard let next = peek() else { return add("$", quoted: quoted) }
            if next == "(" { throw ShellError.syntax("command substitution $( ) is not supported") }
            var name = ""
            if next == "{" {
                index += 1
                while let character = peek(), character != "}" {
                    name.append(character)
                    index += 1
                }
                guard peek() == "}", isName(name) || name == "?" else { throw ShellError.syntax("only simple variables such as ${NAME} are supported") }
                index += 1
            } else if next == "?" {
                name = "?"
                index += 1
            } else if next.isASCII, next.isLetter || next == "_" {
                while let character = peek(), character.isASCII, character.isLetter || character.isNumber || character == "_" {
                    name.append(character)
                    index += 1
                }
            } else if next.isNumber || "@*#!$-".contains(next) {
                throw ShellError.syntax("the variable $\(next) is not supported")
            } else {
                return add("$", quoted: quoted)
            }
            var current = word ?? ShellWord()
            current.parts.append(.variable(name, quoted: quoted))
            word = current
        }

        while let character = peek() {
            switch character {
            case " ", "\t", "\r":
                finish()
                index += 1
            case "\n":
                finish()
                tokens.append(.operation("\n"))
                index += 1
            case "#" where word == nil:
                while let next = peek(), next != "\n" { index += 1 }
            case "\\":
                if let next = peek(1) {
                    if next != "\n" { add(String(next), quoted: true) }
                    index += 2
                } else {
                    throw ShellError.syntax("a backslash at the end of the line")
                }
            case "'":
                index += 1
                var text = ""
                while let next = peek(), next != "'" {
                    text.append(next)
                    index += 1
                }
                guard peek() == "'" else { throw ShellError.syntax("unterminated single quote") }
                index += 1
                add(text, quoted: true)
            case "\"":
                index += 1
                add("", quoted: true)
                while let next = peek(), next != "\"" {
                    if next == "\\", let following = peek(1), "\"\\$`\n".contains(following) {
                        if following != "\n" { add(String(following), quoted: true) }
                        index += 2
                    } else if next == "$" {
                        try variable(quoted: true)
                    } else if next == "`" {
                        throw ShellError.syntax("command substitution with backquotes is not supported")
                    } else {
                        add(String(next), quoted: true)
                        index += 1
                    }
                }
                guard peek() == "\"" else { throw ShellError.syntax("unterminated double quote") }
                index += 1
            case "$":
                try variable(quoted: false)
            case "`":
                throw ShellError.syntax("command substitution with backquotes is not supported")
            case "|":
                finish()
                if peek(1) == "&" { throw ShellError.syntax("|& is not supported") }
                let double = peek(1) == "|"
                tokens.append(.operation(double ? "||" : "|"))
                index += double ? 2 : 1
            case "&":
                finish()
                guard peek(1) == "&" else {
                    throw ShellError.syntax(peek(1) == ">" ? "&> is not supported" : "background jobs with & are not supported")
                }
                tokens.append(.operation("&&"))
                index += 2
            case ";":
                finish()
                tokens.append(.operation(";"))
                index += 1
            case ">":
                if let current = word?.literal, !current.isEmpty, current.allSatisfy(\.isNumber), case .text(_, false) = word?.parts.first {
                    throw ShellError.syntax("\(current)> is not supported, only > and >>")
                }
                finish()
                if peek(1) == "&" { throw ShellError.syntax(">& is not supported") }
                let double = peek(1) == ">"
                tokens.append(.operation(double ? ">>" : ">"))
                index += double ? 2 : 1
            case "<":
                throw ShellError.syntax("input redirection with < is not supported, use a pipe")
            case "(", ")":
                throw ShellError.syntax("subshells and functions with ( ) are not supported")
            default:
                add(String(character), quoted: false)
                index += 1
            }
        }
        finish()
        return tokens
    }

    static func parse(_ line: String) throws -> [ShellPipeline] {
        var pipelines: [ShellPipeline] = []
        var commands: [ShellCommandNode] = []
        var command = ShellCommandNode()
        var join = ShellJoin.always
        var redirect: Bool?
        var needsCommand = false

        func endCommand(before token: String) throws {
            guard !command.isEmpty else { throw ShellError.syntax("unexpected \(token)") }
            commands.append(command)
            command = ShellCommandNode()
        }

        for token in try tokens(line) {
            switch token {
            case .word(let word):
                if let append = redirect {
                    command.redirects.append(ShellRedirect(append: append, target: word))
                    redirect = nil
                } else if command.words.isEmpty, let assignment = word.assignment {
                    command.assignments.append(assignment)
                } else {
                    if command.words.isEmpty, case .text(let name, false) = word.parts.first, word.parts.count == 1 {
                        if loopWords.contains(name) { throw ShellError.syntax("loops are not supported (\(name))") }
                        if blockWords.contains(name) { throw ShellError.syntax("\(name) blocks are not supported") }
                        if name == "{" || name == "}" { throw ShellError.syntax("command groups with { } are not supported") }
                    }
                    command.words.append(word)
                }
                needsCommand = false
            case .operation(let operation):
                guard redirect == nil else { throw ShellError.syntax("a file name is missing after >") }
                switch operation {
                case ">", ">>":
                    redirect = operation == ">>"
                case "|":
                    try endCommand(before: "|")
                    needsCommand = true
                case "\n" where needsCommand || (command.isEmpty && commands.isEmpty):
                    continue
                default:
                    try endCommand(before: operation == "\n" ? "new line" : operation)
                    pipelines.append(ShellPipeline(join: join, commands: commands))
                    commands = []
                    join = operation == "&&" ? .ifSucceeded : operation == "||" ? .ifFailed : .always
                    needsCommand = operation == "&&" || operation == "||"
                }
            }
        }
        guard redirect == nil else { throw ShellError.syntax("a file name is missing after >") }
        guard !needsCommand else { throw ShellError.syntax("a command is missing at the end of the line") }
        if !command.isEmpty { commands.append(command) }
        if !commands.isEmpty { pipelines.append(ShellPipeline(join: join, commands: commands)) }
        return pipelines
    }
}
