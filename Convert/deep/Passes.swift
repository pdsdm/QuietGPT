import Foundation

nonisolated struct PassSettings: Codable, Sendable {
    var temperature: Float = 0.1
    var penalty: Float = 1.05
    var penaltyWindow = 64
    var seed: UInt64 = 7
}

nonisolated struct PassUsage: Sendable {
    var tokens = 0
    var promptTokens = 0
    var newTokens = 0
    var prefillSeconds = 0.0
    var decodeSeconds = 0.0
    var passes = 0

    mutating func add(_ metrics: EngineMetrics) {
        tokens += metrics.generatedTokens
        promptTokens += metrics.promptTokens
        newTokens += metrics.promptTokens - metrics.reusedTokens
        prefillSeconds += metrics.prefillSeconds
        decodeSeconds += metrics.decodeSeconds
        passes += 1
    }
}

nonisolated final class PassRunner: @unchecked Sendable {
    let core: CoreMLCore
    private let lock = NSLock()
    private var used = PassUsage()

    init() {
        core = CoreMLCore(folder: CoreMLTextEngine.folder, compiledFolder: CoreMLTextEngine.compiledFolder)
    }

    var usage: PassUsage { lock.withLock { used } }

    func run(system: String, prompt: String, maxTokens: Int, settings: PassSettings, stopsLoops: Bool = false, yield: @escaping @Sendable (String) -> Void = { _ in }) async throws -> (text: String, metrics: EngineMetrics) {
        try await withCheckedThrowingContinuation { continuation in
            core.queue.async { [self] in
                do {
                    var raw = ""
                    var looped = false
                    var sampler = CoreMLSampler(seed: settings.seed)
                    sampler.temperature = settings.temperature
                    sampler.penalty = settings.penalty
                    sampler.penaltyWindow = settings.penaltyWindow
                    let metrics = try core.generate(
                        conversation: UUID(),
                        turns: 0,
                        prefix: LFMPrompt.prefix(system: system),
                        full: { _ in LFMPrompt.text(system: system, history: [], prompt: prompt, thinking: false) },
                        next: "",
                        maxTokens: maxTokens,
                        contextLimit: 4096,
                        sampler: &sampler,
                        isCancelled: { looped }
                    ) { text in
                        raw = text
                        if stopsLoops, text.count % 5 == 0, DeepText.loops(text) { looped = true }
                        yield(text)
                    }
                    lock.withLock { used.add(metrics) }
                    continuation.resume(returning: (raw, metrics))
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }
}
