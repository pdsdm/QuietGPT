import Foundation
import Testing
@testable import QuietGPT

struct EventDraftTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Madrid")!
        calendar.firstWeekday = 2
        return calendar
    }()

    private func time(_ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    private func draft(_ start: Date, _ end: Date, allDay: Bool = false, alerts: [Int]? = nil) -> EventDraft {
        EventDraft(title: "Run", allDay: allDay, start: start, end: end, color: 0, alerts: alerts, calendar: calendar)
    }

    @Test func movingKeepsTheExactDuration() {
        var event = draft(time(22, 17, 30), time(22, 18, 17))
        event.shift(minutes: 15, calendar: calendar)
        #expect(event.start == time(22, 17, 45))
        #expect(event.minutes == 47)

        var long = draft(time(22, 10), time(24, 9))
        long.shift(minutes: -15, calendar: calendar)
        #expect(long.start == time(22, 9, 45))
        #expect(long.end == time(24, 8, 45))
    }

    @Test func movingStaysOnTheSameDay() {
        var late = draft(time(22, 23, 40), time(23, 0, 40))
        late.shift(minutes: 15, calendar: calendar)
        #expect(late.start == time(22, 23, 45))

        var early = draft(time(22, 0, 5), time(22, 1, 5))
        early.shift(minutes: -15, calendar: calendar)
        #expect(early.start == time(22))
    }

    @Test func allDayEventsKeepTheirDays() {
        let event = draft(time(22), time(24, 23, 59), allDay: true)
        #expect(event.firstDay == time(22))
        #expect(event.lastDay == time(24))
        #expect(event.start == time(22, 9))
        #expect(event.end == time(24, 10))
        #expect(draft(time(22, 22), time(23)).lastDay == time(22))
    }

    @Test func aChangeOfAllDayOrTimeIsADateChange() {
        let original = draft(time(22, 10), time(22, 11))
        var changed = original
        changed.title = "Walk"
        #expect(!changed.datesDiffer(from: original))
        changed.setDuration(minutes: 90)
        #expect(changed.datesDiffer(from: original))
        changed = original
        changed.allDay = true
        #expect(changed.datesDiffer(from: original))
    }

    @Test func eachModeKeepsItsOwnAlerts() {
        var event = draft(time(22, 10), time(22, 11), alerts: [-3600, -123])
        #expect(event.alerts == [-3600])
        event.allDay = true
        #expect(event.alerts == [EventAlerts.allDayDefault])
        event.allDay = false
        #expect(event.alerts == [-3600])
        #expect(draft(time(22), time(22), allDay: true, alerts: []).alerts.isEmpty)
        #expect(draft(time(22, 10), time(22, 11)).alerts == [EventAlerts.timedDefault])
    }

    @Test func alertOffsetsMatchTheChoices() {
        #expect(EventAlerts.timed == [0, -600, -1800, -3600, -86_400])
        #expect(EventAlerts.allDay == [9 * 3600, -15 * 3600, -7 * 86_400 + 9 * 3600])
    }

    @Test func unlistedAlertsAreNeverRemoved() {
        let changes = EventAlerts.changes(existing: [-600, -123, -900], wasAllDay: false, selected: [-1800])
        #expect(changes.remove == [-600])
        #expect(changes.add == [-1800])

        let same = EventAlerts.changes(existing: [-600, -123], wasAllDay: false, selected: [-600])
        #expect(same.remove.isEmpty)
        #expect(same.add.isEmpty)
    }
}
