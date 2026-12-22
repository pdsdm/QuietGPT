import Foundation
import Testing
@testable import QuietGPT

struct CalendarLayoutTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Madrid")!
        calendar.firstWeekday = 2
        return calendar
    }()

    private func time(_ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute))!
    }

    @Test func monthGridHasWholeWeeks() {
        let december = CalendarLayout.monthGrid(for: time(12, 22), calendar: calendar)
        #expect(december.count == 35)
        #expect(december.first == time(11, 30))
        #expect(december.last == calendar.date(from: DateComponents(year: 2027, month: 1, day: 3)))

        #expect(CalendarLayout.monthGrid(for: time(8, 1), calendar: calendar).count == 42)

        let february = calendar.date(from: DateComponents(year: 2027, month: 2, day: 10))!
        #expect(CalendarLayout.monthGrid(for: february, calendar: calendar).count == 28)
    }

    @Test func monthGridFollowsTheFirstWeekday() {
        var sunday = calendar
        sunday.firstWeekday = 1
        #expect(CalendarLayout.monthGrid(for: time(12, 22), calendar: sunday).first == time(11, 29))
    }

    @Test func aNewMonthSelectsTodayOrTheFirstDay() {
        #expect(CalendarLayout.selection(inMonthOf: time(12, 1), today: time(12, 22, 16), calendar: calendar) == time(12, 22))
        #expect(CalendarLayout.selection(inMonthOf: time(11, 18), today: time(12, 22), calendar: calendar) == time(11, 1))
    }

    @Test func countsDaysAcrossTheClockChange() {
        #expect(CalendarLayout.days(from: time(10, 24), to: time(10, 26), calendar: calendar) == 2)
        #expect(CalendarLayout.minutes(of: time(10, 25, 9, 30), on: time(10, 25), calendar: calendar) == 570)
        #expect(CalendarLayout.minutes(of: time(10, 26, 1), on: time(10, 25), calendar: calendar) == 1440)
        #expect(CalendarLayout.minutes(of: time(10, 24, 23), on: time(10, 25), calendar: calendar) == 0)
    }

    @Test func aTapGivesTheHalfHourAboveIt() {
        #expect(CalendarLayout.slot(at: 0, hourHeight: 40) == 0)
        #expect(CalendarLayout.slot(at: 379, hourHeight: 40) == 9 * 60)
        #expect(CalendarLayout.slot(at: 381, hourHeight: 40) == 9 * 60 + 30)
        #expect(CalendarLayout.slot(at: 5000, hourHeight: 40) == 23 * 60 + 30)
        #expect(CalendarLayout.slot(at: -3, hourHeight: 40) == 0)
    }

    @Test func aNewEventStartsAtASensibleTime() {
        #expect(CalendarLayout.newStart(on: time(12, 22), now: time(12, 22, 15, 54), calendar: calendar) == time(12, 22, 16, 30))
        #expect(CalendarLayout.newStart(on: time(12, 22), now: time(12, 22, 6), calendar: calendar) == time(12, 22, 8))
        #expect(CalendarLayout.newStart(on: time(12, 22), now: time(12, 22, 23), calendar: calendar) == time(12, 22, 21))
        #expect(CalendarLayout.newStart(on: time(12, 24), now: time(12, 22, 15), calendar: calendar) == time(12, 24, 10))
    }
}
