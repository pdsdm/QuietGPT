import Foundation

nonisolated enum EventAlerts {
    static let timed = [0, -600, -1800, -3600, -86_400]
    static let allDay = [32_400, -54_000, -572_400]
    static let timedDefault = -600
    static let allDayDefault = -54_000

    static func offsets(allDay isAllDay: Bool) -> [Int] {
        isAllDay ? allDay : timed
    }

    static func changes(existing: [Int], wasAllDay: Bool, selected: Set<Int>) -> (remove: Set<Int>, add: [Int]) {
        let listed = Set(existing).intersection(offsets(allDay: wasAllDay))
        return (listed.subtracting(selected), selected.subtracting(existing).sorted())
    }
}

nonisolated struct EventDraft: Equatable, Sendable {
    var title: String
    var allDay: Bool
    var start: Date
    var end: Date
    var firstDay: Date
    var lastDay: Date
    var color: Int
    var timedAlerts: Set<Int>
    var allDayAlerts: Set<Int>

    init(title: String, allDay: Bool, start: Date, end: Date, color: Int, alerts: [Int]?, calendar: Calendar) {
        self.title = title
        self.allDay = allDay
        self.color = color
        let end = max(start, end)
        let first = calendar.startOfDay(for: start)
        let last = calendar.startOfDay(for: end > start ? end.addingTimeInterval(-1) : start)
        firstDay = first
        lastDay = last
        if allDay {
            self.start = CalendarLayout.date(on: first, minutes: 9 * 60, calendar: calendar)
            self.end = CalendarLayout.date(on: last, minutes: 10 * 60, calendar: calendar)
        } else {
            self.start = start
            self.end = end
        }
        let found = alerts.map { Set($0).intersection(EventAlerts.offsets(allDay: allDay)) }
        timedAlerts = allDay ? [EventAlerts.timedDefault] : found ?? [EventAlerts.timedDefault]
        allDayAlerts = allDay ? found ?? [EventAlerts.allDayDefault] : [EventAlerts.allDayDefault]
    }

    var alerts: Set<Int> {
        get { allDay ? allDayAlerts : timedAlerts }
        set {
            if allDay {
                allDayAlerts = newValue
            } else {
                timedAlerts = newValue
            }
        }
    }

    var duration: TimeInterval {
        end.timeIntervalSince(start)
    }

    var minutes: Int {
        Int((duration / 60).rounded())
    }

    mutating func shift(minutes: Int, calendar: Calendar) {
        let length = duration
        let day = calendar.startOfDay(for: start)
        let latest = max(start, CalendarLayout.date(on: day, minutes: 23 * 60 + 45, calendar: calendar))
        start = min(latest, max(day, start.addingTimeInterval(Double(minutes) * 60)))
        end = start.addingTimeInterval(length)
    }

    mutating func setDuration(minutes: Int) {
        end = start.addingTimeInterval(Double(minutes) * 60)
    }

    func datesDiffer(from other: EventDraft) -> Bool {
        if allDay != other.allDay { return true }
        if allDay { return firstDay != other.firstDay || lastDay != other.lastDay }
        return start != other.start || end != other.end
    }
}
