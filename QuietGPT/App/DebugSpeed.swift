#if DEBUG
import Foundation
import SwiftData
import UIKit
import os

enum DebugSpeed {
    private struct Item: Decodable {
        let id: String
        let text: String
        var follows: Bool?
        var search: Bool?
    }

    private struct Plan: Decodable {
        let label: String
        let items: [Item]
        var thinks: Bool?
        var pauseSeconds: Double?
        var warm: Bool?
        var coolSeconds: Double?
    }

    private struct Record: Encodable {
        let id: String
        let visible: Double?
        let text: Double?
        let total: Double
        let characters: Int
        let thought: Int
        let tools: [String]
        let engine: [String]
        let thermal: String
        let lowPower: Bool
        let reply: String
        let thoughtText: String
    }

    private static let logger = Logger(subsystem: "QuietGPT", category: "speed")
    private static let planURL = URL.documentsDirectory.appending(path: "speed.json")

    static var isPlanned: Bool {
        FileManager.default.fileExists(atPath: planURL.path)
    }

    static func run() async {
        guard let data = try? Data(contentsOf: planURL), let plan = try? JSONDecoder().decode(Plan.self, from: data) else {
            logger.error("Speed plan invalid")
            return
        }
        try? FileManager.default.removeItem(at: planURL)
        UIApplication.shared.isIdleTimerDisabled = true
        defer { UIApplication.shared.isIdleTimerDisabled = false }
        let schema = Schema([Conversation.self, Message.self])
        guard let container = try? ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)) else { return }
        let core = CoreMLTextEngine()
        guard await core.loaded() else {
            logger.error("Speed test stopped: the engine did not load")
            return
        }
        if plan.warm == true { _ = await core.warmAll() }
        let coolEnd = ContinuousClock.now + .seconds(plan.coolSeconds ?? 0)
        while ContinuousClock.now < coolEnd {
            try? await Task.sleep(for: .seconds(5))
        }
        let controller = ChatController()
        let saved = UserDefaults.standard.object(forKey: "chat.thinks")
        if let thinks = plan.thinks { controller.thinks = thinks }
        defer { UserDefaults.standard.set(saved, forKey: "chat.thinks") }
        controller.attach(ModelContext(container))
        let output = URL.documentsDirectory.appending(path: "speed-\(plan.label).jsonl")
        var lines = Data()
        for item in plan.items {
            if item.follows != true { controller.startNew() }
            EngineMetrics.log.withLock { $0 = [] }
            let start = ContinuousClock.now
            var visible: Double?
            var text: Double?
            controller.send(item.text, searchWeb: item.search ?? false)
            while controller.isResponding {
                let now = start.duration(to: .now).seconds
                if text == nil, !controller.streamingText.isEmpty { text = now }
                if visible == nil, !controller.streamingText.isEmpty || !controller.streamingThought.isEmpty { visible = now }
                if !controller.proposals.isEmpty { controller.answer(false) }
                if now > 400 { controller.stop() }
                try? await Task.sleep(for: .milliseconds(10))
            }
            let total = start.duration(to: .now).seconds
            let message = controller.conversation?.orderedMessages.last
            let record = Record(
                id: item.id,
                visible: visible,
                text: text ?? total,
                total: total,
                characters: message?.text.count ?? 0,
                thought: message?.thought?.count ?? 0,
                tools: message?.tools.map(\.summary) ?? [],
                engine: EngineMetrics.log.withLock { $0 },
                thermal: EngineMetrics.thermal(),
                lowPower: ProcessInfo.processInfo.isLowPowerModeEnabled,
                reply: message?.text ?? "",
                thoughtText: message?.thought ?? ""
            )
            if let line = try? JSONEncoder().encode(record) {
                lines.append(line)
                lines.append(Data("\n".utf8))
                try? lines.write(to: output)
            }
            logger.notice("Speed \(item.id, privacy: .public): text \(text ?? total, format: .fixed(precision: 2), privacy: .public) s, total \(total, format: .fixed(precision: 2), privacy: .public) s")
            try? await Task.sleep(for: .seconds(plan.pauseSeconds ?? 2))
        }
        try? Data("done".utf8).write(to: URL.documentsDirectory.appending(path: "speed-\(plan.label)-done.txt"))
        logger.notice("Speed done")
    }
}
#endif
