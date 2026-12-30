#if DEBUG
import CoreML
import Foundation
import SwiftData
import UIKit

enum DebugMeaning {
    nonisolated private static let texts = [
        "cuánto pago de alquiler",
        "La renta mensual de la vivienda es de 850 euros, pagadera los cinco primeros días de cada mes.",
        "Quina és la data de finalització del contracte?",
        "You can cancel your booking without cost up to 48 hours before arrival, from your account page.",
    ]

    static var isPlanned: Bool { UserDefaults.standard.bool(forKey: "QuietGPTMeaningSpeed") }

    private static let questions = [
        "¿Cuánto pago de alquiler?",
        "¿Puedo tener un perro en el piso?",
        "Quant em va costar l'hotel de Lisboa?",
        "What time is my flight?",
        "¿Mi seguro cubre una tubería rota?",
        "¿Cuánto pagué de luz en noviembre?",
        "¿Cuánta fianza me tienen que devolver?",
        "¿Dónde trabajé en 2019?",
        "Where did I work in 2023?",
        "¿Dónde trabajo ahora?",
        "¿Dónde viví en 2019?",
        "¿Dónde trabajó Einstein en 1905?",
        "Hola, ¿qué tal?",
        "Escribe dos frases sobre el mar",
    ]

    static var chats: Bool { UserDefaults.standard.bool(forKey: "QuietGPTMeaningChat") }

    static func chat() async {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: folder) }
        let schema = Schema([Conversation.self, Message.self])
        guard let container = try? ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)) else { return }
        UIApplication.shared.isIdleTimerDisabled = true
        defer { UIApplication.shared.isIdleTimerDisabled = false }
        let library = LocalLibrary(folder: folder, meaning: MeaningIndex(engine: .shared))
        DebugFiles.fill(library)
        await library.sync()
        print("QUIETGPT MEANING library \(library.files.count) files, low power \(ProcessInfo.processInfo.isLowPowerModeEnabled), thermal \(EngineMetrics.thermal())")
        guard await CoreMLTextEngine().loaded() else {
            print("QUIETGPT MEANING no chat engine")
            return
        }
        let controller = ChatController(library: library)
        controller.attach(ModelContext(container))
        let asked = UserDefaults.standard.string(forKey: "QuietGPTMeaningAsk")?.components(separatedBy: "|") ?? questions
        for question in asked {
            controller.startNew()
            let start = ContinuousClock.now
            controller.send(question)
            while controller.isResponding {
                if !controller.proposals.isEmpty { controller.answer(false) }
                try? await Task.sleep(for: .milliseconds(50))
            }
            let took = start.duration(to: .now).milliseconds
            let reply = controller.conversation?.orderedMessages.last
            let ended = ContinuousClock.now
            while reply?.place != nil, reply?.place?.marks == nil, ended.duration(to: .now) < .seconds(2) {
                try? await Task.sleep(for: .milliseconds(5))
            }
            let waited = ended.duration(to: .now).milliseconds
            var source = "none"
            var marked: [String] = []
            if let place = reply?.place, let file = library.files.first(where: { $0.id == place.fileID }) {
                source = "\(file.name) p. \(place.page + 1)"
                let pages = await PageStore.shared.pages(of: file, original: library.original(file))
                marked = (place.marks ?? []).map { (pages[$0.page] as NSString).substring(with: $0.range).replacingOccurrences(of: "\n", with: " ") }
            }
            print("QUIETGPT MEANING chat [\(question)] \(Int(took)) ms, marks after \(Int(waited)) ms, source \(source), tools \(reply?.tools.map(\.summary) ?? [])\n\(reply?.text ?? "")\nMARKED \(marked)\nQUIETGPT MEANING end")
        }
        print("QUIETGPT MEANING done")
    }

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
