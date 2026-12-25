#if DEBUG
import CoreML
import Foundation

enum DebugMeaning {
    nonisolated private static let texts = [
        "cuánto pago de alquiler",
        "La renta mensual de la vivienda es de 850 euros, pagadera los cinco primeros días de cada mes.",
        "Quina és la data de finalització del contracte?",
        "You can cancel your booking without cost up to 48 hours before arrival, from your account page.",
    ]

    static var isPlanned: Bool { UserDefaults.standard.bool(forKey: "QuietGPTMeaningSpeed") }

    nonisolated static func run() async {
        guard let folder = Bundle.main.url(forResource: "granite-embed-app", withExtension: nil) else {
            print("QUIETGPT MEANING: no bundle")
            return
        }
        let engine = MeaningEngine(folder: folder)
        let clock = ContinuousClock()
        let first = await clock.measure { _ = await engine.vectors(for: "hola", kind: .question) }
        print("QUIETGPT MEANING first \(first.milliseconds) ms, low power \(ProcessInfo.processInfo.isLowPowerModeEnabled), thermal \(EngineMetrics.thermal())")
        for text in texts {
            let vector = await engine.vectors(for: text, kind: .passage).first ?? []
            print("QUIETGPT MEANING vector " + vector.map { String(format: "%.4f", $0) }.joined(separator: ","))
        }
        var times: [Double] = []
        for index in 0..<1000 {
            times.append(await clock.measure { _ = await engine.vectors(for: "\(index). " + texts[1] + " " + texts[3], kind: .passage) }.milliseconds)
        }
        times.sort()
        print("QUIETGPT MEANING 1000 passages in \(times.reduce(0, +)) ms, median \(times[500]) ms, p95 \(times[950]) ms, memory \(EngineMetrics.memory().0) MB")
        let configuration = MLModelConfiguration()
        configuration.computeUnits = .cpuAndNeuralEngine
        if let plan = try? await MLComputePlan.load(contentsOf: folder.appending(path: "Encoder.mlmodelc"), configuration: configuration), case .program(let program) = plan.modelStructure, let main = program.functions["main"] {
            var neural = 0
            var other = 0
            for operation in main.block.operations {
                guard let usage = plan.deviceUsage(for: operation) else { continue }
                if case .neuralEngine = usage.preferred { neural += 1 } else { other += 1 }
            }
            print("QUIETGPT MEANING plan: \(neural) on the Neural Engine, \(other) elsewhere")
        }
        print("QUIETGPT MEANING done")
    }
}

private extension Duration {
    nonisolated var milliseconds: Double { Double(components.seconds) * 1000 + Double(components.attoseconds) / 1e15 }
}
#endif
