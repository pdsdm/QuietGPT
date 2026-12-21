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
        return "lfm3-lut8-dyn-app"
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
        for name in names where name.hasPrefix(bundleName + "-compiled") && name != current {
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

    init() {
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.prepare() }
        })
        for name in [UIApplication.didReceiveMemoryWarningNotification, UIApplication.didEnterBackgroundNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] notification in
                MainActor.assumeIsolated {
                    if notification.name == UIApplication.didEnterBackgroundNotification {
                        self?.release(because: "background", cancelling: true)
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
                try core.warm(prefix: LFMPrompt.prefix())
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
        if !options.tools.isEmpty {
            return toolReply(to: prompt, history: history, options: options)
        }
        let core = core
        let thinking = options.thinking
        let onThought = options.onThought
        let full = { (dropped: Int) in LFMPrompt.text(history: Array(history.dropFirst(dropped)), prompt: prompt, thinking: thinking) }
        let next = LFMPrompt.next(prompt: prompt, thinking: thinking)
        let maxTokens = thinking ? LFMPrompt.thinkingTokens : LFMPrompt.replyTokens
        let turns = history.count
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
                        prefix: LFMPrompt.prefix(),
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
                        let clean = LFMPrompt.clean(text, thinking: thinking, final: false, prompt: prompt)
                        if !clean.isEmpty, clean != shown {
                            shown = clean
                            continuation.yield(clean)
                        }
                    }
                    Self.markLoaded()
                    let final = LFMPrompt.clean(raw, thinking: thinking, final: true, prompt: prompt)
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
        let system = LFMPrompt.toolSystem(tools: tools, prompt: prompt, now: context.now, calendar: context.calendar)
        let recent = Self.toolHistory(history, limit: Self.historyLimit(for: tools))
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
                var final: String?
                do {
                    for round in 0..<Self.toolRounds {
                        let earlier = thoughts.filter { !$0.isEmpty }
                        let raw = try await Self.round(core: core, conversation: loop, round: round, system: system, full: full, next: next, cancelled: cancelled) { text in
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
                        let outcome = await Self.runCalls(calls, tools: tools, context: context, used: &used, confirm: confirm, onTool: onTool)
                        if outcome.acted { acted = true }
                        let results = outcome.results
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
                continuation.yield(ToolGuard.checked(answer, acted: acted))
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

    static func runCalls(_ calls: [LFMToolCall], tools: [any AssistantTool], context: ToolContext, used: inout Int, confirm: (@Sendable ([ToolProposal]) async -> Bool)?, onTool: (@Sendable (ToolActivity) -> Void)?) async -> (results: [String], acted: Bool) {
        var results = [String](repeating: "", count: calls.count)
        var waiting: [(index: Int, proposal: ToolProposal, apply: @Sendable () async -> ToolResult)] = []
        var acted = false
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
            case .proposal(let proposal, let apply):
                waiting.append((index, proposal, apply))
            }
        }
        guard !waiting.isEmpty else { return (results, false) }
        let allowed = await confirm?(waiting.map(\.proposal)) ?? false
        for item in waiting {
            guard allowed else {
                onTool?(ToolActivity(tool: item.proposal.tool, summary: String(localized: "Cancelled: \(item.proposal.lines.first ?? item.proposal.title)"), ok: false))
                results[item.index] = confirm == nil ? noConfirmText : cancelledText
                continue
            }
            let result = await item.apply()
            if result.ok { acted = true }
            onTool?(ToolActivity(tool: item.proposal.tool, summary: result.summary, ok: result.ok))
            results[item.index] = result.text
        }
        return (results, acted)
    }

    nonisolated private static func round(core: CoreMLCore, conversation: UUID, round: Int, system: String, full: String, next: String, cancelled: OSAllocatedUnfairLock<Bool>, yield: @escaping @Sendable (String) -> Void) async throws -> String {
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
                        maxTokens: LFMPrompt.thinkingTokens,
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
                    try core.warm(prefix: LFMPrompt.prefix())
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
