import Foundation

nonisolated enum CalendarLayout {
    static func days(from start: Date, to end: Date, calendar: Calendar) -> Int {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: start), to: calendar.startOfDay(for: end)).day ?? 0
    }

    static func adding(days: Int, to date: Date, calendar: Calendar) -> Date {
        calendar.date(byAdding: .day, value: days, to: date) ?? date
    }

    static func monthStart(for date: Date, calendar: Calendar) -> Date {
        calendar.date(from: calendar.dateComponents([.year, .month], from: date)) ?? calendar.startOfDay(for: date)
    }

    static func months(from start: Date, to end: Date, calendar: Calendar) -> Int {
        calendar.dateComponents([.month], from: monthStart(for: start, calendar: calendar), to: monthStart(for: end, calendar: calendar)).month ?? 0
    }

    static func monthGrid(for date: Date, calendar: Calendar) -> [Date] {
        let first = monthStart(for: date, calendar: calendar)
        let start = CalendarMath.weekStart(for: first, calendar: calendar)
        let lead = days(from: start, to: first, calendar: calendar)
        let length = calendar.range(of: .day, in: .month, for: first)?.count ?? 30
        let rows = (lead + length + 6) / 7
        return (0..<rows * 7).map { adding(days: $0, to: start, calendar: calendar) }
    }

    static func selection(inMonthOf date: Date, today: Date, calendar: Calendar) -> Date {
        calendar.isDate(date, equalTo: today, toGranularity: .month) ? calendar.startOfDay(for: today) : monthStart(for: date, calendar: calendar)
    }

    static func minutes(of date: Date, on day: Date, calendar: Calendar) -> Int {
        let start = calendar.startOfDay(for: day)
        guard date > start else { return 0 }
        guard calendar.isDate(date, inSameDayAs: start) else { return 24 * 60 }
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }

    static func date(on day: Date, minutes: Int, calendar: Calendar) -> Date {
        calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: day) ?? calendar.startOfDay(for: day).addingTimeInterval(Double(minutes) * 60)
    }

    static func slot(at y: Double, hourHeight: Double) -> Int {
        guard hourHeight > 0 else { return 0 }
        return min(23 * 60 + 30, max(0, Int((y / hourHeight * 2).rounded(.down)) * 30))
    }

    static func newStart(on day: Date, now: Date, calendar: Calendar) -> Date {
        guard calendar.isDate(day, inSameDayAs: now) else { return date(on: day, minutes: 10 * 60, calendar: calendar) }
        let next = (minutes(of: now, on: day, calendar: calendar) + 30 + 29) / 30 * 30
        return date(on: day, minutes: min(21 * 60, max(8 * 60, next)), calendar: calendar)
    }
}
