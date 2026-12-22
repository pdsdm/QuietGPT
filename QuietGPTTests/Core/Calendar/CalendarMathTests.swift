import Foundation
import Testing
@testable import QuietGPT

struct CalendarMathTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Madrid")!
        calendar.firstWeekday = 2
        return calendar
    }()

    private func time(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 11, day: day, hour: hour, minute: minute))!
    }

    private func item(_ id: String, _ start: Date, _ end: Date, allDay: Bool = false) -> CalendarItem {
        CalendarItem(id: id, title: id, start: start, end: end, allDay: allDay)
    }

    @Test func weekStartsOnTheFirstWeekday() {
        #expect(CalendarMath.weekStart(for: time(26, 15), calendar: calendar) == time(23, 0))
        #expect(CalendarMath.weekStart(for: time(23, 0), calendar: calendar) == time(23, 0))
        #expect(CalendarMath.weekStart(for: time(29, 23), calendar: calendar) == time(23, 0))
    }

    @Test func busyTimeMergesOverlapsAndClipsToTheDay() {
        let items = [
            item("a", time(16, 9, 30), time(16, 10, 15)),
            item("b", time(16, 10), time(16, 11)),
            item("c", time(15, 23), time(16, 1)),
            item("d", time(16, 0), time(17, 0), allDay: true),
        ]

        #expect(CalendarMath.busy(items, on: time(16, 12), calendar: calendar) == [0...60, 570...660])
        #expect(CalendarMath.allDay(items, on: time(16, 12), calendar: calendar).map(\.id) == ["d"])
    }

    @Test func freeTimeKeepsGapsOfOneHourOrMore() {
        let items = [
            item("bank", time(16, 9, 30), time(16, 10, 15)),
            item("lunch", time(16, 13), time(16, 14)),
            item("padel", time(16, 18), time(16, 19, 30)),
            item("short", time(16, 20, 15), time(16, 21, 40)),
        ]

        #expect(CalendarMath.free(items, on: time(16, 0), calendar: calendar) == [480...570, 615...780, 840...1080])
        #expect(CalendarMath.free([], on: time(16, 0), calendar: calendar) == [480...1320])
    }

    private func places(_ items: [CalendarItem]) -> [String: [Int]] {
        Dictionary(uniqueKeysWithValues: CalendarMath.placed(items, title: 30).map { ($0.item.id, [$0.column, $0.columns, $0.depth]) })
    }

    @Test func aLaterEventGoesOnTop() {
        let placed = places([
            item("a", time(16, 9), time(16, 13)),
            item("b", time(16, 10), time(16, 12)),
            item("c", time(16, 11), time(16, 12)),
            item("d", time(16, 14), time(16, 15)),
        ])

        #expect(placed == ["a": [0, 1, 0], "b": [0, 1, 1], "c": [0, 1, 2], "d": [0, 1, 0]])
    }

    @Test func eventsThatWouldHideATitleGoSideBySide() {
        let placed = places([
            item("a", time(16, 9), time(16, 11)),
            item("b", time(16, 9, 15), time(16, 11)),
            item("c", time(16, 9, 30), time(16, 11)),
            item("d", time(16, 10, 30), time(16, 11)),
        ])

        #expect(placed == ["a": [0, 2, 0], "b": [1, 2, 0], "c": [0, 2, 1], "d": [0, 1, 2]])
    }

    @Test func noTitleIsHidden() {
        let title: CGFloat = 30
        for seed in 0..<200 {
            var value = UInt64(seed + 1)
            func next(_ limit: Int) -> Int {
                value = value &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
                return Int(value >> 33) % limit
            }
            let items = (0..<8).map { index in
                let start = time(16, 8).addingTimeInterval(Double(next(24) * 15 * 60))
                return item("\(index)", start, start.addingTimeInterval(Double((1 + next(12)) * 15 * 60)))
            }
            let placed = CalendarMath.placed(items, title: Int(title))
            let frames = placed.map { entry in
                let lane = CalendarMath.lane(entry, width: 300, gap: 4, inset: 18)
                return CGRect(x: lane.x, y: entry.item.start.timeIntervalSince(time(16, 0)) / 60, width: lane.width, height: max(title, entry.item.end.timeIntervalSince(entry.item.start) / 60))
            }
            for index in frames.indices {
                #expect(CalendarMath.room(for: index, in: frames) >= title)
            }
        }
    }

    @Test func formatsTimesAndLengths() {
        #expect(CalendarMath.clock(570) == "09:30")
        #expect(CalendarMath.length(45, locale: Locale(identifier: "en_US")) == "45 min")
        #expect(CalendarMath.length(120, locale: Locale(identifier: "en_US")) == "2 h")
        #expect(CalendarMath.length(150, locale: Locale(identifier: "en_US")) == "2.5 h")
    }
}
