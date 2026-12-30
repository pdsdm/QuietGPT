import CryptoKit
import Foundation
import os
import UIKit

@MainActor
final class CoreMLTextEngine: TextEngine {
    nonisolated private static let logger = Logger(subsystem: "QuietGPT", category: "coreml")
    nonisolated static var bundleName: String {
        #if DEBUG
        if let name = UserDefaults.standard.string(forKey: "QuietGPTBundle"), !name.isEmpty {
            return name
        }
        #endif
        return "lfm3-lut8-step-app"
    }

    nonisolated static var storeFolder: URL {
        URL.applicationSupportDirectory.appending(path: "Weights", directoryHint: .isDirectory)
    }

    nonisolated static var folder: URL {
        if let embedded = Bundle.main.url(forResource: bundleName, withExtension: nil) {
            return embedded
        }
        return storeFolder.appending(path: bundleName, directoryHint: .isDirectory)
    }

    nonisolated static var compiledFolder: URL {
        let manifest = (try? Data(contentsOf: folder.appending(path: "manifest.json"))) ?? Data()
        let stamp = SHA256.hash(data: manifest).prefix(6).map { String(format: "%02x", $0) }.joined()
        return storeFolder.appending(path: "\(bundleName)-compiled-\(stamp)", directoryHint: .isDirectory)
    }

    nonisolated static func removeOldCompiled() {
        let current = compiledFolder.lastPathComponent
        let names = (try? FileManager.default.contentsOfDirectory(atPath: storeFolder.path)) ?? []
        for name in names where name.hasPrefix("lfm3-") && name.contains("-compiled-") && name != current {
            try? FileManager.default.removeItem(at: storeFolder.appending(path: name, directoryHint: .isDirectory))
            logger.notice("Removed old compiled parts: \(name, privacy: .public)")
        }
    }

    nonisolated static var isInstalled: Bool {
        FileManager.default.fileExists(atPath: folder.appending(path: "manifest.json").path)
    }

    nonisolated private static let shared = CoreMLCore(folder: folder, compiledFolder: compiledFolder)
    nonisolated private static let loaded = OSAllocatedUnfairLock(initialState: false)

    nonisolated private static var setupMarker: URL {
        compiledFolder.appending(path: "ready")
    }

    nonisolated private static func markLoaded() {
        loaded.withLock { $0 = true }
        if !FileManager.default.fileExists(atPath: setupMarker.path) {
            FileManager.default.createFile(atPath: setupMarker.path, contents: Data())
        }
    }

    private let core = CoreMLTextEngine.shared
    private var running: OSAllocatedUnfairLock<Bool>?
    private var observers: [NSObjectProtocol] = []
    private var leaving: Task<Void, Never>?
    private var leavingTask = UIBackgroundTaskIdentifier.invalid
    private static let grace = Duration.seconds(20)

    init() {
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.stay()
                self?.prepare()
            }
        })
        for name in [UIApplication.didReceiveMemoryWarningNotification, UIApplication.didEnterBackgroundNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] notification in
                MainActor.assumeIsolated {
                    if notification.name == UIApplication.didEnterBackgroundNotification {
                        self?.releaseSoon()
                    } else {
                        self?.release(because: "memory warning", cancelling: false)
                    }
                }
            })
        }
    }

    var isAvailable: Bool {
        Self.isInstalled
    }

    var supportsThinking: Bool {
        true
    }

    var supportsTools: Bool {
        true
    }

    var readiness: TextReadiness {
        if Self.loaded.withLock({ $0 }) { return .ready }
        return FileManager.default.fileExists(atPath: Self.setupMarker.path) ? .loading : .setup
    }

    var unavailableReply: String {
        "QuietGPT is getting ready on this iPhone. Try again soon. Your chats stay on this device."
    }

    func prepare() {
        guard isAvailable else { return }
        let core = core
        core.queue.async {
            guard !core.isLoaded else { return }
            Self.removeOldCompiled()
            let started = Date()
            do {
                try core.warm(prefix: LFMPrompt.stem(thinking: false))
                try core.warm(prefix: LFMPrompt.stem(thinking: true))
                core.prewarm()
                Self.markLoaded()
                let seconds = Date().timeIntervalSince(started)
                Self.logger.notice("Core ML parts loaded in \(seconds, format: .fixed(precision: 2), privacy: .public) s")
            } catch {
                Self.logger.error("Core ML load failed: \(String(describing: error), privacy: .public)")
            }
        }
    }

    func forget(_ conversationID: UUID) {
        let core = core
        core.queue.async { core.forget(conversationID) }
    }

    func forgetAll() {
        let core = core
        core.queue.async { core.forgetAll() }
    }

    func reply(to prompt: String, in conversationID: UUID, history: [ChatTurn], options: TextOptions) -> AsyncThrowingStream<String, Error> {
        if let deep = options.deep {
            return deepReply(deep, options: options)
        }
        if !options.tools.isEmpty {
            return toolReply(to: prompt, history: history, options: options)
        }
        let core = core
        let thinking = options.thinking
        let onThought = options.onThought
        let system = LFMPrompt.addingLocalDocuments(options.localDocuments, to: LFMPrompt.chatSystem(prompt: prompt, thinking: thinking, charts: !options.readsOneFile && !SearchIntent.asksCareer(prompt)), oneFile: options.readsOneFile)
        let full = { (dropped: Int) in LFMPrompt.text(system: system, history: Array(history.dropFirst(dropped)), prompt: prompt, thinking: thinking) }
        let next = LFMPrompt.next(prompt: prompt, thinking: thinking)
        let maxTokens = thinking ? LFMPrompt.detailedTokens : LFMPrompt.replyTokens
        let turns = history.count
        let documents = options.readsOneFile ? "" : options.localDocuments
        let cancelled = OSAllocatedUnfairLock(initialState: false)
        running = cancelled
        return AsyncThrowingStream { continuation in
            core.queue.async {
                do {
                    var raw = ""
                    var shown = ""
                    var shownThought = ""
                    var sampler = CoreMLSampler()
                    let metrics = try core.generate(
                        conversation: conversationID,
                        turns: turns,
                        prefix: LFMPrompt.prefix(system: system),
                        full: full,
                        next: next,
                        maxTokens: maxTokens,
                        thinkBudget: thinking ? LFMPrompt.thinkBudget : 0,
                        sampler: &sampler,
                        isCancelled: { cancelled.withLock { $0 } }
                    ) { text in
                        raw = text
                        if thinking, let onThought {
                            let thought = LFMPrompt.thought(text)
                            if thought != shownThought {
                                shownThought = thought
                                onThought(thought)
                            }
                        }
                        let part = LFMPrompt.clean(text, thinking: thinking, final: false, prompt: prompt)
                        let clean = documents.isEmpty ? part : AnswerCharts.marked(part)
                        if !clean.isEmpty, clean != shown {
                            shown = clean
                            continuation.yield(clean)
                        }
                    }
                    Self.markLoaded()
                    let whole = LFMPrompt.clean(raw, thinking: thinking, final: true, prompt: prompt)
                    let final = documents.isEmpty ? whole : AnswerCharts.finished(whole, documents: documents)
                    if final != shown {
                        continuation.yield(final)
                    }
                    Self.logger.notice("Core ML metrics: \(metrics.summary, privacy: .public)")
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
                core.adapt()
            }
            continuation.onTermination = { _ in
                cancelled.withLock { $0 = true }
            }
        }
    }

    private func deepReply(_ request: DeepRequest, options: TextOptions) -> AsyncThrowingStream<String, Error> {
        let core = core
        let conversation = UUID()
        let stopped = OSAllocatedUnfairLock(initialState: false)
        let onTool = options.onTool
        let started: @Sendable (OSAllocatedUnfairLock<Bool>) async -> Void = { [weak self] lock in
            await self?.begin(lock)
        }
        let pass: DeepWriter.Pass = { work, progress in
            let cancelled = OSAllocatedUnfairLock(initialState: false)
            let looped = OSAllocatedUnfairLock(initialState: false)
            await started(cancelled)
            try Task.checkCancellation()
            let raw: String
            do {
                raw = try await Self.write(work, core: core, conversation: conversation, isCancelled: { stopped.withLock { $0 } || cancelled.withLock { $0 } || looped.withLock { $0 } }) { text in
                    if text.count % 5 == 0, DeepText.loops(text) { looped.withLock { $0 = true } }
                    progress(text)
                }
            } catch {
                try Task.checkCancellation()
                guard cancelled.withLock({ $0 }) else { throw error }
                throw DeepError.paused
            }
            try Task.checkCancellation()
            if cancelled.withLock({ $0 }) { throw DeepError.paused }
            return raw
        }
        let writer = DeepWriter(research: options.research ?? .live(services: request.searches ? SearchService.all : []), now: options.now ?? .now, calendar: .current, pass: pass, onStep: { onTool?($0) })
        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let text = try await writer.answer(request) { continuation.yield($0) }
                    continuation.yield(text)
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in
                stopped.withLock { $0 = true }
                task.cancel()
            }
        }
    }

    private func begin(_ lock: OSAllocatedUnfairLock<Bool>) async {
        while UIApplication.shared.applicationState == .background, !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(400))
        }
        running = lock
    }

    nonisolated private static func write(_ work: DeepPass, core: CoreMLCore, conversation: UUID, isCancelled: @escaping @Sendable () -> Bool, yield: @escaping @Sendable (String) -> Void) async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            core.queue.async {
                do {
                    var raw = ""
                    var sampler = CoreMLSampler()
                    sampler.penalty = work.exact ? 1 : DeepPrompt.penalty
                    if work.exact { sampler.temperature = 0 }
                    let metrics = try core.generate(
                        conversation: conversation,
                        turns: 0,
                        prefix: LFMPrompt.prefix(system: work.system),
                        full: { _ in LFMPrompt.text(system: work.system, history: [], prompt: work.prompt, thinking: false) },
                        next: "",
                        maxTokens: work.maxTokens,
                        contextLimit: deepContext,
                        sampler: &sampler,
                        isCancelled: isCancelled
                    ) { text in
                        raw = text
                        yield(text)
                    }
                    markLoaded()
                    core.forget(conversation)
                    logger.notice("Core ML long answer pass: \(metrics.summary, privacy: .public)")
                    continuation.resume(returning: raw)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    nonisolated static let deepContext = 4096
    static let toolRounds = 6
    static let toolCalls = 10
    static let toolContext = 4096
    static let toolHistoryCharacters = 6000

    static func historyLimit(for tools: [any AssistantTool]) -> Int {
        let extra = tools.filter { $0.tier > .helper }.map(\.schemaLine.count).reduce(0, +)
        return max(2000, toolHistoryCharacters - extra)
    }

    static func toolHistory(_ history: [ChatTurn], limit: Int = toolHistoryCharacters) -> [ChatTurn] {
        var kept: [ChatTurn] = []
        var characters = 0
        for turn in history.reversed() {
            characters += turn.text.count
            guard characters <= limit else { break }
            kept.insert(turn, at: 0)
        }
        if kept.first?.role == .assistant {
            kept.removeFirst()
        }
        return kept
    }

    private func toolReply(to prompt: String, history: [ChatTurn], options: TextOptions) -> AsyncThrowingStream<String, Error> {
        let core = core
        let tools = options.tools
        let onThought = options.onThought
        let onTool = options.onTool
        let confirm = options.confirm
        let context = ToolContext(now: options.now ?? .now, calendar: .current, data: options.data ?? LivePhoneData.shared)
        let direct = options.directSearch.flatMap { query in
            tools.contains { WebSearchTool.searchNames.contains($0.name) } ? String(query.trimmingCharacters(in: .whitespacesAndNewlines).prefix(400)) : nil
        }
        let system = LFMPrompt.addingLocalDocuments(options.localDocuments, to: LFMPrompt.toolSystem(tools: direct == nil ? tools : tools.filter { !WebSearchTool.searchNames.contains($0.name) }, prompt: prompt, now: context.now, calendar: context.calendar, searched: direct != nil))
        let recent = Self.toolHistory(history, limit: Self.historyLimit(for: tools))
        let maxTokens = tools.contains { $0.tier == .internet } ? LFMPrompt.detailedTokens : LFMPrompt.thinkingTokens
        let cancelled = OSAllocatedUnfairLock(initialState: false)
        running = cancelled
        return AsyncThrowingStream { continuation in
            let task = Task {
                let loop = UUID()
                var full = LFMPrompt.text(system: system, history: recent, prompt: prompt, thinking: true)
                var next = ""
                var thoughts: [String] = []
                var shown = ""
                var used = 0
                var acted = false
                var sources: [URL] = []
                var final: String?
                let callable = direct == nil ? tools : tools.filter { !WebSearchTool.searchNames.contains($0.name) }
                var searchTools = direct == nil ? [] : WebSearchTool.searchNames.compactMap { name in tools.first { $0.name == name } }
                let facts = direct.flatMap { WikipediaSearchTool.asksFacts($0) ? tools.first { $0.name == WikipediaSearchTool.toolName } : nil }
                if let facts { searchTools.insert(facts, at: 0) }
                var searched: String?
                var chart: String?
                var ready: (text: String, sources: [URL])?
                var found = false
                for (index, tool) in searchTools.enumerated() {
                    guard let direct else { break }
                    let query = [NewsFeedTool.toolName, WikipediaSearchTool.toolName].contains(tool.name) ? direct : WebSearchTool.query(for: direct, now: context.now)
                    let result: ToolResult
                    switch await tool.step(WebSearchTool.arguments(query: query, for: tool.parameters), context: context) {
                    case .result(let value): result = value
                    case .proposal(_, let apply): result = await apply()
                    }
                    if facts != nil, index == 0, !result.exact { continue }
                    onTool?(ToolActivity(tool: tool.name, summary: result.summary, ok: result.ok))
                    used = 1
                    searched = result.text
                    chart = result.chart
                    if let answer = result.answer { ready = (answer, result.sources) }
                    guard result.ok else { continue }
                    if result.answer == nil { ready = nil }
                    found = true
                    sources = result.sources
                    if sources.isEmpty { sources = Array(DeepText.sources(in: result.text).map(\.url).prefix(3)) }
                    if sources.isEmpty { sources = Array(WebSearchTool.links(in: result.text).prefix(3)) }
                    break
                }
                if let ready {
                    continuation.yield(Self.answerWithSources(ready.text, sources: ready.sources))
                    continuation.finish()
                    return
                }
                if let searched {
                    full = LFMPrompt.text(system: system, history: recent, prompt: LFMPrompt.webPrompt(prompt, results: searched), thinking: true)
                }
                do {
                    for round in 0..<Self.toolRounds {
                        let earlier = thoughts.filter { !$0.isEmpty }
                        let raw = try await Self.round(core: core, conversation: loop, round: round, system: system, full: full, next: next, maxTokens: maxTokens, cancelled: cancelled) { text in
                            if let onThought {
                                let thought = LFMPrompt.thought(text)
                                onThought((earlier + [thought]).filter { !$0.isEmpty }.joined(separator: "\n\n"))
                            }
                            let visible = LFMPrompt.clean(LFMPrompt.beforeToolCall(text), thinking: true, final: false, prompt: prompt)
                            if !visible.isEmpty, visible != shown {
                                shown = visible
                                continuation.yield(visible)
                            }
                        }
                        try Task.checkCancellation()
                        thoughts.append(LFMPrompt.thought(raw))
                        let calls = LFMPrompt.toolCalls(in: raw)
                        guard !calls.isEmpty else {
                            final = LFMPrompt.clean(raw, thinking: true, final: true, prompt: prompt)
                            break
                        }
                        let outcome = await Self.runCalls(calls, tools: callable, context: context, used: &used, confirm: confirm, onTool: onTool)
                        if outcome.acted { acted = true }
                        for url in outcome.sources where !sources.contains(url) {
                            sources.append(url)
                        }
                        if outcome.declinedInternet {
                            final = tools.contains { $0 is MCPTool }
                                ? String(localized: "Connected tool cancelled.")
                                : String(localized: "Web search cancelled.")
                            break
                        }
                        let results = direct != nil && callable.isEmpty ? calls.map { _ in "Do not call tools. Write the answer now from the web results." } : outcome.results
                        next = LFMPrompt.toolResults(results, thinking: true)
                        full += raw + next
                    }
                } catch TextEngineError.tooLong {
                    final = String(localized: "This needs more steps than I can take in one reply. Try a shorter request.")
                } catch {
                    continuation.finish(throwing: error)
                    return
                }
                let answer = final ?? String(localized: "I could not finish this in a few steps. Try a simpler request.")
                let guarded = ToolGuard.checked(answer, acted: acted)
                let checked = found && final != nil ? SourceCheck(sources: searched ?? "", question: prompt, now: context.now, calendar: context.calendar).checked(ChatChart.withoutBrokenBlocks(guarded)) : guarded
                continuation.yield(Self.answerWithSources(direct == nil ? checked : Self.adding(chart, to: checked), sources: sources, results: searched ?? ""))
                continuation.finish()
            }
            continuation.onTermination = { _ in
                cancelled.withLock { $0 = true }
                task.cancel()
            }
        }
    }

    static let cancelledText = "The user tapped Cancel. Nothing changed. Do not try again. Tell the user that nothing changed."
    static let noConfirmText = "Changes need the user's OK, and this chat can't ask for it. Nothing changed."

    static func runCalls(_ calls: [LFMToolCall], tools: [any AssistantTool], context: ToolContext, used: inout Int, confirm: (@Sendable ([ToolProposal]) async -> Bool)?, onTool: (@Sendable (ToolActivity) -> Void)?) async -> (results: [String], acted: Bool, sources: [URL], declinedInternet: Bool) {
        var results = [String](repeating: "", count: calls.count)
        var waiting: [(index: Int, tier: ToolTier, proposal: ToolProposal, apply: @Sendable () async -> ToolResult)] = []
        var acted = false
        var sources: [URL] = []
        var declinedInternet = false
        for (index, call) in calls.enumerated() {
            guard used < toolCalls else {
                results[index] = "Tool limit reached. Do not call more tools. Reply to the user now."
                continue
            }
            used += 1
            guard let tool = tools.first(where: { $0.name == call.name }) else {
                results[index] = "There is no tool named \(call.name)."
                continue
            }
            switch await tool.step(call.arguments, context: context) {
            case .result(let result):
                onTool?(ToolActivity(tool: call.name, summary: result.summary, ok: result.ok))
                results[index] = result.text
                sources += result.sources
            case .proposal(let proposal, let apply):
                waiting.append((index, tool.tier, proposal, apply))
            }
        }
        guard !waiting.isEmpty else { return (results, false, sources, false) }
        let allowed = await confirm?(waiting.map(\.proposal)) ?? false
        for item in waiting {
            guard allowed, !Task.isCancelled else {
                onTool?(ToolActivity(tool: item.proposal.tool, summary: String(localized: "Cancelled: \(item.proposal.lines.first ?? item.proposal.title)"), ok: false))
                results[item.index] = confirm == nil ? noConfirmText : cancelledText
                if item.tier == .internet { declinedInternet = true }
                continue
            }
            let result = await item.apply()
            if result.performedAction || (result.ok && item.tier != .internet) { acted = true }
            onTool?(ToolActivity(tool: item.proposal.tool, summary: result.summary, ok: result.ok))
            results[item.index] = result.text
            sources += result.sources
        }
        return (results, acted, sources, declinedInternet)
    }

    static func adding(_ chart: String?, to answer: String) -> String {
        let answer = ChatChart.withoutBrokenBlocks(answer)
        guard !answer.contains("```chart"), let chart = chart ?? ChatChart.block(fromTableIn: answer) else { return answer }
        return answer + "\n\n" + chart
    }

    nonisolated static func linkDestination(_ url: URL) -> String {
        url.absoluteString.replacingOccurrences(of: "(", with: "%28").replacingOccurrences(of: ")", with: "%29")
    }

    static func answerWithSources(_ answer: String, sources: [URL], results: String = "") -> String {
        let titles = Dictionary(DeepText.sources(in: results).map { ($0.url, $0.title) }, uniquingKeysWith: { first, _ in first })
        let links = sources.compactMap { url -> String? in
            let destination = linkDestination(url)
            return answer.contains("](\(destination))") ? nil : titles[url].map { "- [\(NewsFeedTool.plain(NewsFeedTool.shortened($0, limit: 80)))](\(destination)) · \(url.host() ?? "")" } ?? "- [\(url.host() ?? destination)](\(destination))"
        }
        guard !links.isEmpty else { return answer }
        return [answer, "### \(String(localized: "Sources"))", links.joined(separator: "\n")]
            .filter { !$0.isEmpty }.joined(separator: "\n\n")
    }

    nonisolated private static func round(core: CoreMLCore, conversation: UUID, round: Int, system: String, full: String, next: String, maxTokens: Int, cancelled: OSAllocatedUnfairLock<Bool>, yield: @escaping @Sendable (String) -> Void) async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            core.queue.async {
                do {
                    var raw = ""
                    var sampler = CoreMLSampler()
                    let metrics = try core.generate(
                        conversation: conversation,
                        turns: round * 2,
                        prefix: LFMPrompt.prefix(system: system),
                        full: { _ in full },
                        next: next,
                        maxTokens: maxTokens,
                        thinkBudget: LFMPrompt.thinkBudget,
                        contextLimit: toolContext,
                        sampler: &sampler,
                        isCancelled: { cancelled.withLock { $0 } }
                    ) { text in
                        raw = text
                        yield(text)
                    }
                    markLoaded()
                    logger.notice("Core ML tool round \(round + 1): \(metrics.summary, privacy: .public)")
                    continuation.resume(returning: raw)
                } catch {
                    continuation.resume(throwing: error)
                }
                core.adapt()
            }
        }
    }

    #if DEBUG
    func evalUnload() {
        release(because: "eval", cancelling: false)
    }

    func loaded() async -> Bool {
        guard isAvailable else { return false }
        let core = core
        return await withCheckedContinuation { continuation in
            core.queue.async {
                do {
                    try core.warm(prefix: LFMPrompt.stem(thinking: false))
                    try core.warm(prefix: LFMPrompt.stem(thinking: true))
                    core.prewarm()
                    continuation.resume(returning: true)
                } catch {
                    continuation.resume(returning: false)
                }
            }
        }
    }

    func complete(system: String, history: [ChatTurn], prompt: String, seed: UInt64? = nil, thinking: Bool = false, tune: @escaping (inout CoreMLSampler) -> Void = { _ in }) async throws -> (String, EngineMetrics) {
        let core = core
        let full = { (dropped: Int) in LFMPrompt.text(system: system, history: Array(history.dropFirst(dropped)), prompt: prompt, thinking: thinking) }
        let turns = history.count
        return try await withCheckedThrowingContinuation { continuation in
            core.queue.async {
                do {
                    var raw = ""
                    var sampler = seed.map { CoreMLSampler(seed: $0) } ?? CoreMLSampler()
                    tune(&sampler)
                    let metrics = try core.generate(conversation: UUID(), turns: turns, prefix: LFMPrompt.prefix(system: system), full: full, next: "", maxTokens: thinking ? LFMPrompt.thinkingTokens : LFMPrompt.replyTokens, thinkBudget: thinking ? LFMPrompt.thinkBudget : 0, sampler: &sampler, isCancelled: { false }) { raw = $0 }
                    continuation.resume(returning: (raw, metrics))
                } catch {
                    continuation.resume(throwing: error)
                }
                core.adapt()
            }
        }
    }

    func warmAll() async -> Bool {
        guard await loaded() else { return false }
        for _ in 0..<900 {
            let names = (try? FileManager.default.contentsOfDirectory(atPath: Self.compiledFolder.path)) ?? []
            if names.contains(where: { $0.hasPrefix("warm-") }) { return true }
            try? await Task.sleep(for: .seconds(1))
        }
        return false
    }

    func toolRound(conversation: UUID, round: Int, system: String, full: String, next: String, thinking: Bool, deadline: Date, tune: @escaping (inout CoreMLSampler) -> Void = { _ in }) async throws -> (String, EngineMetrics) {
        let core = core
        return try await withCheckedThrowingContinuation { continuation in
            core.queue.async {
                do {
                    var raw = ""
                    var sampler = CoreMLSampler()
                    tune(&sampler)
                    let metrics = try core.generate(conversation: conversation, turns: round * 2, prefix: LFMPrompt.prefix(system: system), full: { _ in full }, next: next, maxTokens: thinking ? LFMPrompt.thinkingTokens : LFMPrompt.replyTokens, thinkBudget: thinking ? LFMPrompt.thinkBudget : 0, sampler: &sampler, isCancelled: { Date() > deadline }) { raw = $0 }
                    continuation.resume(returning: (raw, metrics))
                } catch {
                    continuation.resume(throwing: error)
                }
                core.adapt()
            }
        }
    }
    #endif

    private func releaseSoon() {
        running?.withLock { $0 = true }
        stay()
        leavingTask = UIApplication.shared.beginBackgroundTask { [weak self] in
            MainActor.assumeIsolated { self?.leave() }
        }
        leaving = Task { [weak self] in
            try? await Task.sleep(for: Self.grace)
            guard !Task.isCancelled else { return }
            self?.leave()
        }
    }

    private func leave() {
        leaving?.cancel()
        leaving = nil
        release(because: "background", cancelling: true)
        let core = core
        let task = leavingTask
        leavingTask = .invalid
        core.queue.async {
            Task { @MainActor in
                if task != .invalid { UIApplication.shared.endBackgroundTask(task) }
            }
        }
    }

    private func stay() {
        leaving?.cancel()
        leaving = nil
        if leavingTask != .invalid {
            UIApplication.shared.endBackgroundTask(leavingTask)
            leavingTask = .invalid
        }
    }

    private func release(because reason: String, cancelling: Bool) {
        if cancelling {
            running?.withLock { $0 = true }
        }
        let core = core
        core.queue.async {
            guard core.isLoaded else { return }
            core.unload()
            Self.loaded.withLock { $0 = false }
            Self.logger.notice("Core ML parts unloaded: \(reason, privacy: .public)")
        }
    }
}
