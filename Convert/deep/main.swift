import Foundation
import llama
import OSLog

struct Row: Encodable {
    var id: String
    var turn: Int
    var turns: Int
    var prompt: String
    var kind: String
    var language: String
    var mode: String
    var route: String
    var searches: [String]
    var tools: [String]
    var text: String
    var thought: String
    var failure: String?
    var seconds: Double
    var tokens: Int
    var newPromptTokens: Int
    var prefillSeconds: Double
    var decodeSeconds: Double
}

struct Question: Decodable {
    var id: String
    var turns: [String]
    var kinds: [String]
    var language: String
}

struct Trial: Codable {
    var id: String
    var system: String
    var prompt: String
    var maxTokens: Int
    var temperature: Float?
    var penalty: Float?
    var penaltyWindow: Int?
    var seed: UInt64?
}

struct TrialRow: Encodable {
    var trial: Trial
    var text: String
    var tokens: Int
    var promptTokens: Int
    var prefillSeconds: Double
    var newTokens: Int
    var decodeSeconds: Double
}

func option(_ name: String) -> String? {
    let arguments = CommandLine.arguments
    guard let index = arguments.firstIndex(of: "--" + name), arguments.indices.contains(index + 1) else { return nil }
    return arguments[index + 1]
}

func lines<Item: Decodable>(_ path: String, as type: Item.Type) throws -> [Item] {
    try String(contentsOfFile: path, encoding: .utf8).split(separator: "\n").map { try JSONDecoder().decode(type, from: Data($0.utf8)) }
}

func append<Item: Encodable>(_ item: Item, to path: String) throws {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    let handle: FileHandle
    if !FileManager.default.fileExists(atPath: path) { FileManager.default.createFile(atPath: path, contents: nil) }
    handle = try FileHandle(forWritingTo: URL(fileURLWithPath: path))
    try handle.seekToEnd()
    try handle.write(contentsOf: encoder.encode(item) + Data("\n".utf8))
    try handle.close()
}

func say(_ text: String) {
    FileHandle.standardError.write(Data((text + "\n").utf8))
}

func engineUsage(since start: Date) -> PassUsage {
    var usage = PassUsage()
    guard let store = try? OSLogStore(scope: .currentProcessIdentifier),
          let entries = try? store.getEntries(at: store.position(date: start), matching: NSPredicate(format: "subsystem == 'QuietGPT' AND category == 'coreml'")) else { return usage }
    func number(_ pattern: String, _ text: String) -> Double {
        guard let match = text.range(of: pattern, options: .regularExpression) else { return 0 }
        return Double(text[match].filter { $0.isNumber || $0 == "." }) ?? 0
    }
    for entry in entries where entry.date >= start && entry.composedMessage.contains("decode ") {
        let text = entry.composedMessage
        let generated = number(#"decode \d+"#, text)
        let rate = number(#"at [\d.]+"#, text)
        usage.tokens += Int(generated)
        usage.promptTokens += Int(number(#"prompt \d+"#, text))
        usage.newTokens += Int(number(#"prompt \d+"#, text) - number(#"reused \d+"#, text))
        usage.prefillSeconds += number(#"prefill [\d.]+"#, text)
        usage.decodeSeconds += rate > 0 ? generated / rate : 0
        usage.passes += 1
    }
    return usage
}

func markdown(_ question: Question, rows: [Row]) -> String {
    var text = "# \(question.id)\n"
    for row in rows {
        text += "\n## Turn \(row.turn): \(row.prompt)\n\n"
        text += "_\(row.route) · \(row.kind) · \(row.text.split(whereSeparator: \.isWhitespace).count) words · \(String(format: "%.1f", row.seconds)) s · \(row.tokens) tokens · tools: \(row.tools.joined(separator: "; "))_\n\n"
        text += row.text + "\n"
    }
    return text
}

func runConversations(_ mode: String) async throws {
    let input = option("input") ?? "questions.jsonl"
    let output = option("output") ?? "out"
    let only = option("only").map { Set($0.split(separator: ",").map(String.init)) }
    var settings = PassSettings()
    if mode != "deep" { settings.penalty = 1.1 }
    if let value = option("temperature").flatMap(Float.init) { settings.temperature = value }
    if let value = option("penalty").flatMap(Float.init) { settings.penalty = value }
    if let value = option("window").flatMap(Int.init) { settings.penaltyWindow = value }
    if mode == "deep", !DeepBench.available { say("DeepWriter is missing: long turns fail") }
    try FileManager.default.createDirectory(atPath: output, withIntermediateDirectories: true)
    let results = output + "/results.jsonl"
    try? FileManager.default.removeItem(atPath: results)
    let runner = PassRunner()
    for question in try lines(input, as: Question.self) where only?.contains(question.id) ?? true {
        var history: [ChatTurn] = []
        var rows: [Row] = []
        let chat = BaselineChat()
        chat.offline = CommandLine.arguments.contains("--offline")
        for (index, prompt) in question.turns.enumerated() {
            let started = Date()
            let request = mode == "deep" ? DeepIntent.request(prompt, history: history, autoSearch: true) : nil
            var row = Row(id: question.id, turn: index + 1, turns: question.turns.count, prompt: prompt, kind: question.kinds[index], language: question.language, mode: mode, route: "", searches: [], tools: [], text: "", thought: "", seconds: 0, tokens: 0, newPromptTokens: 0, prefillSeconds: 0, decodeSeconds: 0)
            var usage = PassUsage()
            if let request {
                let before = runner.usage
                row.route = "deep \(request.kind)"
                row.searches = [request.question]
                do {
                    let answer = try await DeepBench.answer(request, runner: runner, settings: settings, now: started)
                    row.text = answer.text
                    row.tools = answer.tools.map(\.summary)
                } catch {
                    row.failure = String(describing: error)
                }
                let after = runner.usage
                usage.tokens = after.tokens - before.tokens
                usage.newTokens = after.newTokens - before.newTokens
                usage.prefillSeconds = after.prefillSeconds - before.prefillSeconds
                usage.decodeSeconds = after.decodeSeconds - before.decodeSeconds
            } else {
                let answer = await chat.answer(prompt, history: history)
                row.route = answer.route
                row.searches = answer.searches
                row.tools = answer.tools.map { ($0.ok ? "" : "failed: ") + $0.summary }
                row.text = answer.text
                row.thought = answer.thought
                row.failure = answer.failure
                usage = engineUsage(since: started)
            }
            row.seconds = Date().timeIntervalSince(started)
            row.tokens = usage.tokens
            row.newPromptTokens = usage.newTokens
            row.prefillSeconds = usage.prefillSeconds
            row.decodeSeconds = usage.decodeSeconds
            rows.append(row)
            try append(row, to: results)
            history += [ChatTurn(role: .user, text: prompt), ChatTurn(role: .assistant, text: row.text)]
            say(String(format: "%@ %d/%d %@ %d words %.1f s", question.id, index + 1, question.turns.count, row.route, row.text.split(whereSeparator: \.isWhitespace).count, row.seconds))
        }
        try markdown(question, rows: rows).write(toFile: output + "/\(question.id).md", atomically: true, encoding: .utf8)
    }
}

func runTrials() async throws {
    guard let input = option("input"), let output = option("output") else { return say("trial needs --input and --output") }
    let runner = PassRunner()
    for trial in try lines(input, as: Trial.self) {
        var settings = PassSettings()
        settings.temperature = trial.temperature ?? settings.temperature
        settings.penalty = trial.penalty ?? settings.penalty
        settings.penaltyWindow = trial.penaltyWindow ?? settings.penaltyWindow
        settings.seed = trial.seed ?? settings.seed
        let result = try await runner.run(system: trial.system, prompt: trial.prompt, maxTokens: trial.maxTokens, settings: settings)
        let metrics = result.metrics
        try append(TrialRow(trial: trial, text: result.text, tokens: metrics.generatedTokens, promptTokens: metrics.promptTokens, prefillSeconds: metrics.prefillSeconds, newTokens: metrics.promptTokens - metrics.reusedTokens, decodeSeconds: metrics.decodeSeconds), to: output)
        say("\(trial.id): \(metrics.summary)")
    }
}

func runSources() async throws {
    guard let query = option("query"), let output = option("output") else { return say("sources needs --query and --output") }
    let topic = option("topic") ?? query
    let sources = await DeepBench.sources("web_search_exa", ["query": query, "objective": "Find detailed articles that explain this topic.", "numResults": "6"])
    let found = DeepText.passages(for: topic, question: query, in: sources, used: [], limit: Int(option("limit") ?? "") ?? 3500)
    try found.text.write(toFile: output, atomically: true, encoding: .utf8)
    say("\(sources.count) sources, \(found.text.count) characters, \(found.urls.map { $0.host() ?? "" }.joined(separator: " "))")
}

func showPrompts() throws {
    guard let input = option("input"), let output = option("output") else { return say("prompts needs --input and --output") }
    struct Section: Decodable {
        var id: String
        var question: String
        var title: String
        var others: [String]
        var language: String
        var material: String
    }
    for item in try lines(input, as: Section.self) {
        let system = DeepPrompt.system(language: item.language, now: .now, calendar: .current)
        let section = DeepPrompt.section(item.title, question: item.question, others: item.others, material: item.material, language: item.language)
        let outline = DeepPrompt.outline(item.question, material: String(item.material.prefix(2600)), language: item.language, count: 5, avoiding: [])
        let opening = DeepPrompt.opening(item.question, material: item.material, language: item.language)
        try append(Trial(id: "app-section|" + item.id, system: system, prompt: section, maxTokens: DeepPrompt.sectionTokens), to: output)
        try append(Trial(id: "app-outline|" + item.id, system: system, prompt: outline, maxTokens: DeepPrompt.outlineTokens), to: output)
        try append(Trial(id: "app-opening|" + item.id, system: system, prompt: opening, maxTokens: DeepPrompt.openingTokens), to: output)
    }
}

llama_log_set({ _, _, _ in }, nil)
setvbuf(stdout, nil, _IOLBF, 0)
do {
    switch CommandLine.arguments.dropFirst().first {
    case "baseline": try await runConversations("baseline")
    case "deep": try await runConversations("deep")
    case "trial": try await runTrials()
    case "sources": try await runSources()
    case "prompts": try showPrompts()
    default: say("usage: run.sh baseline|deep|trial|sources|prompts --input FILE --output PATH")
    }
} catch {
    say("error: \(error)")
    exit(1)
}
