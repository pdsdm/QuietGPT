import Foundation

nonisolated struct CalendarItem: Identifiable, Equatable, Sendable {
    let id: String
    let title: String
    let start: Date
    let end: Date
    let allDay: Bool
    var color = 0

    var identifier: String {
        String(id.prefix { $0 != "|" })
    }
}

nonisolated struct PlacedItem: Equatable, Sendable {
    let item: CalendarItem
    let column: Int
    let columns: Int
    var depth = 0
}

nonisolated enum CalendarMath {
    static let dayStart = 8 * 60
    static let dayEnd = 22 * 60
    static let shortestFree = 60

    static func weekStart(for date: Date, calendar: Calendar) -> Date {
        let day = calendar.startOfDay(for: date)
        let weekday = calendar.component(.weekday, from: day)
        let back = (weekday - calendar.firstWeekday + 7) % 7
        return calendar.date(byAdding: .day, value: -back, to: day) ?? day
    }

    static func timed(_ items: [CalendarItem], on day: Date, calendar: Calendar) -> [CalendarItem] {
        let start = calendar.startOfDay(for: day)
        guard let end = calendar.date(byAdding: .day, value: 1, to: start) else { return [] }
        return items.filter { !$0.allDay && $0.end > start && $0.start < end }.sorted { ($0.start, $0.end) < ($1.start, $1.end) }
    }

    static func allDay(_ items: [CalendarItem], on day: Date, calendar: Calendar) -> [CalendarItem] {
        let start = calendar.startOfDay(for: day)
        guard let end = calendar.date(byAdding: .day, value: 1, to: start) else { return [] }
        return items.filter { $0.allDay && $0.end > start && $0.start < end }
    }

    static func busy(_ items: [CalendarItem], on day: Date, calendar: Calendar) -> [ClosedRange<Int>] {
        let start = calendar.startOfDay(for: day)
        var ranges = timed(items, on: day, calendar: calendar).map { item -> ClosedRange<Int> in
            let from = max(0, Int(item.start.timeIntervalSince(start) / 60))
            let to = min(24 * 60, Int(item.end.timeIntervalSince(start) / 60))
            return from...max(from, to)
        }
        ranges.sort { $0.lowerBound < $1.lowerBound }
        var merged: [ClosedRange<Int>] = []
        for range in ranges {
            if let last = merged.last, range.lowerBound <= last.upperBound {
                merged[merged.count - 1] = last.lowerBound...max(last.upperBound, range.upperBound)
            } else {
                merged.append(range)
            }
        }
        return merged
    }

    static func free(_ items: [CalendarItem], on day: Date, calendar: Calendar) -> [ClosedRange<Int>] {
        var cursor = dayStart
        var slots: [ClosedRange<Int>] = []
        for range in busy(items, on: day, calendar: calendar) {
            if range.upperBound <= cursor { continue }
            if range.lowerBound >= dayEnd { break }
            if range.lowerBound - cursor >= shortestFree {
                slots.append(cursor...range.lowerBound)
            }
            cursor = max(cursor, range.upperBound)
        }
        if dayEnd - cursor >= shortestFree {
            slots.append(cursor...dayEnd)
        }
        return slots
    }

    static func placed(_ items: [CalendarItem], title: Int) -> [PlacedItem] {
        struct Spot {
            let item: CalendarItem
            let end: Date
            let group: Int
            let column: Int
            let depth: Int
        }
        let room = Double(title) * 60
        var spots: [Spot] = []
        var columns: [Int] = []
        for item in items.sorted(by: { ($0.start, $1.end) < ($1.start, $0.end) }) {
            let under = spots.filter { $0.end > item.start }
            let hides = { (spot: Spot) in item.start.timeIntervalSince(spot.item.start) < room }
            let group: Int
            var column = 0
            if let near = under.last(where: hides) {
                group = near.group
                while under.contains(where: { $0.group == group && $0.column == column && hides($0) }) {
                    column += 1
                }
                columns[group] = max(columns[group], column + 1)
            } else {
                group = columns.count
                columns.append(1)
            }
            let depth = under.filter { $0.group != group || $0.column == column }.map { $0.depth + 1 }.max() ?? 0
            spots.append(Spot(item: item, end: max(item.end, item.start.addingTimeInterval(room)), group: group, column: column, depth: depth))
        }
        return spots.map { PlacedItem(item: $0.item, column: $0.column, columns: columns[$0.group], depth: $0.depth) }
    }

    static func lane(_ entry: PlacedItem, width: CGFloat, gap: CGFloat, inset: CGFloat) -> (x: CGFloat, width: CGFloat) {
        let lane = (width - CGFloat(entry.columns - 1) * gap) / CGFloat(entry.columns)
        let shift = min(CGFloat(entry.depth) * inset, lane * 0.4)
        return (CGFloat(entry.column) * (lane + gap) + shift, max(0, lane - shift))
    }

    static func room(for index: Int, in frames: [CGRect]) -> CGFloat {
        let own = frames[index].insetBy(dx: 1, dy: 0)
        return frames[(index + 1)...].filter { $0.intersects(own) }.map { $0.minY - own.minY }.min() ?? own.height
    }

    static func clock(_ minutes: Int) -> String {
        String(format: "%02d:%02d", minutes / 60 % 24, minutes % 60)
    }

    static func length(_ minutes: Int, locale: Locale = .current) -> String {
        guard minutes >= 60 else { return "\(minutes) min" }
        let hours = (Double(minutes) / 60).formatted(.number.precision(.fractionLength(0...1)).locale(locale))
        return "\(hours) h"
    }
}
