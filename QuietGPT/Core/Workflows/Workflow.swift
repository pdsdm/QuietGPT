import Foundation

nonisolated struct Workflow: Codable, Identifiable, Equatable, Sendable {
    enum Kind: String, Codable, Sendable, CaseIterable {
        case news
        case myDay
        case custom
    }

    static let countRange = 3...NewsFeedTool.maximumCount
    static let everyDay: Set<Int> = [1, 2, 3, 4, 5, 6, 7]
    static let workingDays: Set<Int> = [2, 3, 4, 5, 6]

    var id = UUID()
    var name = ""
    var kind = Kind.news
    var prompt: String?
    var topic = ""
    var count = NewsFeedTool.defaultCount
    var weekdays = Workflow.everyDay
    var hour = 8
    var minute = 0
    var enabled = false
    var lastRun: Date?

    static var blank: Workflow {
        Workflow(kind: .custom, enabled: true)
    }

    var isComplete: Bool {
        !weekdays.isEmpty && (kind != .custom || !(prompt ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    var fallbackName: String {
        if kind == .myDay { return String(localized: "My day") }
        if kind == .custom {
            let question = prompt?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return question.isEmpty ? String(localized: "My workflow") : NewsFeedTool.shortened(question.components(separatedBy: .newlines)[0], limit: 32)
        }
        let subject = topic.trimmingCharacters(in: .whitespacesAndNewlines)
        return subject.isEmpty ? String(localized: "News") : subject
    }

    var request: String {
        if kind == .custom { return prompt ?? "" }
        if kind == .myDay { return String(localized: "What does my day look like?") }
        let subject = topic.trimmingCharacters(in: .whitespacesAndNewlines)
        return subject.isEmpty
            ? String(localized: "Give me the top \(count) news")
            : String(localized: "Give me the top \(count) news about \(subject)")
    }

    func nextRun(after date: Date, calendar: Calendar) -> Date? {
        weekdays.compactMap { weekday in
            calendar.nextDate(after: date, matching: DateComponents(hour: hour, minute: minute, weekday: weekday), matchingPolicy: .nextTime, repeatedTimePolicy: .first)
        }.min()
    }

    func scheduleText(calendar: Calendar = .current, locale: Locale = .current) -> String {
        let time = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: .now) ?? .now
        var style = Date.FormatStyle(date: .omitted, time: .shortened).locale(locale)
        style.timeZone = calendar.timeZone
        let days: String
        if weekdays == Self.everyDay {
            days = String(localized: "Every day")
        } else if weekdays == Self.workingDays {
            days = String(localized: "Weekdays")
        } else if weekdays == [1, 7] {
            days = String(localized: "Weekends")
        } else {
            days = Self.ordered(calendar).filter(weekdays.contains).map { calendar.shortStandaloneWeekdaySymbols[$0 - 1] }.formatted(.list(type: .and, width: .narrow).locale(locale))
        }
        return "\(days), \(time.formatted(style))"
    }

    static func ordered(_ calendar: Calendar) -> [Int] {
        (0..<7).map { (calendar.firstWeekday - 1 + $0) % 7 + 1 }
    }
}

nonisolated struct WorkflowResult: Codable, Equatable, Sendable {
    static let freshFor: TimeInterval = 3 * 3600

    let date: Date
    let text: String

    func isFresh(now: Date, calendar: Calendar) -> Bool {
        calendar.isDate(date, inSameDayAs: now) && (0...Self.freshFor).contains(now.timeIntervalSince(date))
    }
}
