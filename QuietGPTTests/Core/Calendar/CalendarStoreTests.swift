#if targetEnvironment(simulator)
import EventKit
import Foundation
import Testing
@testable import QuietGPT

@MainActor
@Suite(.serialized, .enabled(if: EKEventStore.authorizationStatus(for: .event) == .fullAccess))
struct CalendarStoreTests {
    private let calendar = Calendar.current

    private func time(_ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2031, month: 3, day: day, hour: hour, minute: minute))!
    }

    private func stored(_ store: CalendarStore, _ title: String) -> [EKEvent] {
        let predicate = store.store.predicateForEvents(withStart: time(1), end: time(30), calendars: nil)
        return store.store.events(matching: predicate).filter { $0.title == title }
    }

    private func clear(_ store: CalendarStore, _ title: String) {
        while let event = stored(store, title).first {
            guard (try? store.store.remove(event, span: .futureEvents, commit: true)) != nil else { return }
        }
    }

    private func draft(of event: EKEvent, in store: CalendarStore) -> EventDraft {
        EventDraft(title: event.title, allDay: event.isAllDay, start: event.startDate, end: event.endDate, color: store.color(of: event), alerts: (event.alarms ?? []).map { Int($0.relativeOffset) }, calendar: calendar)
    }

    @Test func savingKeepsWhatTheSheetCannotShow() throws {
        let store = CalendarStore()
        let title = "QuietGPT test keep"
        clear(store, title)
        defer { clear(store, title) }

        let event = EKEvent(eventStore: store.store)
        event.calendar = store.store.defaultCalendarForNewEvents
        event.title = title
        event.notes = "Bring the form"
        event.location = "Room 4"
        event.startDate = time(5, 10)
        event.endDate = time(5, 10, 47)
        event.addAlarm(EKAlarm(relativeOffset: -600))
        event.addAlarm(EKAlarm(relativeOffset: -900))
        try store.store.save(event, span: .thisEvent, commit: true)

        let original = draft(of: event, in: store)
        var changed = original
        changed.shift(minutes: 15, calendar: calendar)
        changed.alerts = [-3600]
        changed.color = 5
        try store.save(changed, original: original, to: event, span: .thisEvent)

        let saved = try #require(stored(store, title).first)
        #expect(saved.notes == "Bring the form")
        #expect(saved.location == "Room 4")
        #expect(saved.startDate == time(5, 10, 15))
        #expect(saved.endDate == time(5, 11, 2))
        #expect(Set((saved.alarms ?? []).map { Int($0.relativeOffset) }) == [-3600, -900])
        #expect(store.color(of: saved) == 5)
    }

    @Test func aNewAllDayEventIsWritten() throws {
        let store = CalendarStore()
        let title = "QuietGPT test all day"
        clear(store, title)
        defer { clear(store, title) }

        var new = EventDraft(title: title, allDay: false, start: time(8, 10), end: time(8, 11), color: 3, alerts: nil, calendar: calendar)
        new.allDay = true
        try store.save(new, original: new, to: nil, span: .thisEvent)

        let saved = try #require(stored(store, title).first)
        #expect(saved.isAllDay)
        #expect(calendar.isDate(saved.startDate, inSameDayAs: time(8)))
        #expect(calendar.isDate(saved.endDate, inSameDayAs: time(8)))
        #expect((saved.alarms ?? []).map { Int($0.relativeOffset) } == [EventAlerts.allDayDefault])
        #expect(store.color(of: saved) == 3)
    }

    @Test func oneOccurrenceOfASeriesCanChangeAlone() throws {
        let store = CalendarStore()
        let title = "QuietGPT test series"
        clear(store, title)
        defer { clear(store, title) }

        let event = EKEvent(eventStore: store.store)
        event.calendar = store.store.defaultCalendarForNewEvents
        event.title = title
        event.startDate = time(10, 9)
        event.endDate = time(10, 10)
        event.addRecurrenceRule(EKRecurrenceRule(recurrenceWith: .daily, interval: 1, end: EKRecurrenceEnd(occurrenceCount: 3)))
        try store.store.save(event, span: .futureEvents, commit: true)

        let second = try #require(stored(store, title).first { $0.startDate == time(11, 9) })
        #expect(store.repeats(second))
        let original = draft(of: second, in: store)
        var changed = original
        changed.shift(minutes: 60, calendar: calendar)
        try store.save(changed, original: original, to: second, span: .thisEvent)

        #expect(stored(store, title).map(\.startDate).sorted() == [time(10, 9), time(11, 10), time(12, 9)])

        let last = try #require(stored(store, title).first { $0.startDate == time(12, 9) })
        try store.remove(last, span: .futureEvents)
        #expect(stored(store, title).count == 2)
    }
}
#endif
