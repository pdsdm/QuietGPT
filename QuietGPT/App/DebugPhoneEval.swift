#if DEBUG
import AlarmKit
import Foundation
import os

enum DebugPhoneEval {
    struct Spec: Decodable {
        struct Event: Decodable {
            let date: String
            let time: String
            let minutes: Int
            let title: String
        }

        struct Reminder: Decodable {
            let title: String
            let date: String?
            let time: String?
        }

        struct Contact: Decodable {
            let name: String
            let phone: String
        }

        struct Task: Decodable {
            let id: String
            let lang: String
            let text: String
            let cancel: Bool?
        }

        let now: String
        let live: Bool?
        let events: [Event]
        let reminders: [Reminder]
        let contacts: [Contact]
        let tasks: [Task]
    }

    private struct Record: Encodable {
        let id: String
        let lang: String
        let reply: String
        let total_s: Double
        let asked: Int
        let proposals: [String]
        let steps: [String]
        let tools: [String]
        let events: [String]
        let reminders: [String]
        let completed: [String]
        let deleted: [String]
        let alarms: [String]
        let error: String?
    }

    private static let logger = Logger(subsystem: "QuietGPT", category: "eval")

    static func date(_ day: String, _ time: String?, calendar: Calendar) -> Date? {
        guard let base = ToolText.date(day, calendar: calendar) else { return nil }
        guard let time else { return base }
        return PhoneToolText.at(base, time, calendar: calendar)
    }

    static func data(_ spec: Spec, calendar: Calendar) -> MockPhoneData {
        var state = MockPhoneData.State()
        state.events = spec.events.compactMap { event in
            guard let start = date(event.date, event.time, calendar: calendar) else { return nil }
            return PhoneEvent(id: UUID().uuidString, title: event.title, start: start, end: start.addingTimeInterval(Double(event.minutes) * 60))
        }
        state.reminders = spec.reminders.map { reminder in
            PhoneReminder(id: UUID().uuidString, title: reminder.title, due: reminder.date.flatMap { date($0, reminder.time, calendar: calendar) }, hasTime: reminder.time != nil)
        }
        state.contacts = spec.contacts.map { PhoneContact(name: $0.name, phones: [$0.phone]) }
        return MockPhoneData(state)
    }

    private struct LiveRecord: Encodable {
        let id: String
        let reply: String
        let total_s: Double
        let proposals: [String]
        let allowed: [Bool]
        let steps: [String]
        let found: [String]
        let alarms: Int
        let error: String?
    }

    static let liveMark = "QuietGPT test"

    static func runLive(engine: CoreMLTextEngine, spec: Spec, output: URL) async {
        let calendar = Calendar.current
        let live = LivePhoneData.shared
        let before = Set(((try? AlarmManager.shared.alarms) ?? []).map(\.id))
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.withoutEscapingSlashes, .sortedKeys]
        var lines = Data()
        for (index, task) in spec.tasks.enumerated() {
            let asked = OSAllocatedUnfairLock(initialState: [(String, Bool)]())
            let steps = OSAllocatedUnfairLock(initialState: [String]())
            var options = TextOptions(thinking: true, tools: ToolRouter.tools(for: task.text))
            options.data = live
            options.confirm = { proposals in
                let safe = proposals.allSatisfy { $0.lines.contains { $0.contains(liveMark) } }
                asked.withLock { $0.append((proposals.map { ([$0.title] + $0.lines).joined(separator: " | ") }.joined(separator: " || "), safe)) }
                return safe
            }
            options.onTool = { activity in steps.withLock { $0.append("\(activity.tool)\(activity.ok ? "" : " (failed)"): \(activity.summary)") } }
            let started = Date()
            var reply = ""
            var failure: String?
            do {
                for try await text in engine.reply(to: task.text, in: UUID(), history: [], options: options) {
                    reply = text
                }
            } catch {
                failure = String(describing: error)
            }
            let today = calendar.startOfDay(for: .now)
            let end = calendar.date(byAdding: .day, value: 3, to: today) ?? today
            let found = await live.events(from: today, to: end).filter { $0.title.contains(liveMark) }.map { PhoneToolText.line($0, calendar: calendar) }
            let alarms = ((try? AlarmManager.shared.alarms) ?? []).filter { !before.contains($0.id) }.count
            let record = LiveRecord(id: task.id, reply: reply, total_s: Date().timeIntervalSince(started), proposals: asked.withLock { $0.map(\.0) }, allowed: asked.withLock { $0.map(\.1) }, steps: steps.withLock { $0 }, found: found, alarms: alarms, error: failure)
            if let line = try? encoder.encode(record) {
                lines.append(line)
                lines.append(Data("\n".utf8))
                try? lines.write(to: output)
            }
            logger.notice("Live eval \(index + 1)/\(spec.tasks.count) \(task.id, privacy: .public)")
        }
        for alarm in (try? AlarmManager.shared.alarms) ?? [] where !before.contains(alarm.id) {
            try? AlarmManager.shared.cancel(id: alarm.id)
        }
    }

    static func run(engine: CoreMLTextEngine, spec: Spec, output: URL) async {
        if spec.live == true {
            await runLive(engine: engine, spec: spec, output: output)
            return
        }
        let calendar = Calendar.current
        let parts = spec.now.split(separator: " ").map(String.init)
        guard let now = date(parts[0], parts.count > 1 ? parts[1] : nil, calendar: calendar) else {
            logger.error("Phone eval: bad now")
            return
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.withoutEscapingSlashes, .sortedKeys]
        var lines = Data()
        for (index, task) in spec.tasks.enumerated() {
            let data = data(spec, calendar: calendar)
            let asked = OSAllocatedUnfairLock(initialState: [String]())
            let steps = OSAllocatedUnfairLock(initialState: [String]())
            let tools = ToolRouter.tools(for: task.text)
            var options = TextOptions(thinking: true, tools: tools)
            options.data = data
            options.now = now
            let allow = task.cancel != true
            options.confirm = { proposals in
                asked.withLock { $0.append(proposals.map { ([$0.title] + $0.lines).joined(separator: " | ") }.joined(separator: " || ")) }
                return allow
            }
            options.onTool = { activity in steps.withLock { $0.append("\(activity.tool)\(activity.ok ? "" : " (failed)"): \(activity.summary)") } }
            let started = Date()
            var reply = ""
            var failure: String?
            do {
                for try await text in engine.reply(to: task.text, in: UUID(), history: [], options: options) {
                    reply = text
                }
            } catch {
                failure = String(describing: error)
            }
            let state = data.state.withLock { $0 }
            let record = Record(
                id: task.id,
                lang: task.lang,
                reply: reply,
                total_s: Date().timeIntervalSince(started),
                asked: asked.withLock { $0.count },
                proposals: asked.withLock { $0 },
                steps: steps.withLock { $0 },
                tools: tools.map(\.name),
                events: state.events.sorted { $0.start < $1.start }.map { PhoneToolText.line($0, calendar: calendar) },
                reminders: state.reminders.map { PhoneToolText.line($0, calendar: calendar) },
                completed: state.completed,
                deleted: state.deleted,
                alarms: state.alarms.map { "\(ToolText.label($0.0, calendar: calendar)) \(PhoneToolText.time($0.0, calendar: calendar)) \($0.1)" },
                error: failure
            )
            if let line = try? encoder.encode(record) {
                lines.append(line)
                lines.append(Data("\n".utf8))
                try? lines.write(to: output)
            }
            logger.notice("Phone eval \(index + 1)/\(spec.tasks.count) \(task.id, privacy: .public) \(Date().timeIntervalSince(started), privacy: .public) s")
        }
    }
}
#endif
