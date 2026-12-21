import Foundation
import os
import Testing
@testable import QuietGPT

struct PhoneToolsTests {
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Madrid")!
        return calendar
    }()

    private static func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 11, day: day, hour: hour, minute: minute))!
    }

    private static func event(_ title: String, _ day: Int, _ hour: Int, minutes: Int = 60) -> PhoneEvent {
        PhoneEvent(id: UUID().uuidString, title: title, start: at(day, hour), end: at(day, hour).addingTimeInterval(Double(minutes) * 60))
    }

    private func data() -> MockPhoneData {
        var state = MockPhoneData.State()
        state.events = [
            Self.event("Dentist", 13, 16),
            Self.event("Team call", 13, 12, minutes: 30),
            Self.event("Padel with Marc", 14, 10, minutes: 90),
            Self.event("Padel class", 16, 19),
        ]
        state.reminders = [
            PhoneReminder(id: "r1", title: "Buy milk", due: Self.at(13, 18)),
            PhoneReminder(id: "r2", title: "Call the bank", due: nil),
        ]
        state.contacts = [
            PhoneContact(name: "Marc Soler", phones: ["600 111 222"]),
            PhoneContact(name: "Marc Vidal", phones: ["600 333 444"]),
            PhoneContact(name: "Ana Puig", phones: ["600 777 888"]),
        ]
        return MockPhoneData(state)
    }

    private func context(_ data: MockPhoneData) -> ToolContext {
        ToolContext(now: Self.at(13, 10), calendar: Self.calendar, data: data)
    }

    private func result(_ tool: any AssistantTool, _ arguments: [String: String], _ data: MockPhoneData) async -> ToolResult? {
        if case .result(let result) = await tool.step(arguments, context: context(data)) { return result }
        return nil
    }

    private func proposal(_ tool: any AssistantTool, _ arguments: [String: String], _ data: MockPhoneData) async -> (ToolProposal, @Sendable () async -> ToolResult)? {
        if case .proposal(let proposal, let apply) = await tool.step(arguments, context: context(data)) { return (proposal, apply) }
        return nil
    }

    @Test func listsEventsOnADayAndARange() async {
        let data = data()
        let day = await result(CalendarListTool(), ["date": "2026-11-13"], data)
        #expect(day?.text == "Friday 2026-11-13, 12:00 to 12:30: Team call\nFriday 2026-11-13, 16:00 to 17:00: Dentist")
        let range = await result(CalendarListTool(), ["date": "2026-11-13", "end_date": "2026-11-16"], data)
        #expect(range?.text.split(separator: "\n").count == 4)
        let empty = await result(CalendarListTool(), ["date": "tomorrow", "end_date": ""], data)
        #expect(empty?.text == "Saturday 2026-11-14, 10:00 to 11:30: Padel with Marc")
        let none = await result(CalendarListTool(), ["date": "2026-11-20"], data)
        #expect(none?.text == "No events on Friday 2026-11-20.")
    }

    @Test func findsFreeSlotsAfterNow() async {
        let slots = await result(FreeSlotsTool(), ["date": "2026-11-13", "after": "09:00", "before": "18:00", "minutes": "60"], data())
        #expect(slots?.text == "Friday 2026-11-13:\nFree from 10:00 to 12:00\nFree from 12:30 to 16:00\nFree from 17:00 to 18:00")
    }

    @Test func findsEventsByWords() async {
        let found = await result(FindEventTool(), ["text": "padel"], data())
        #expect(found?.text == "Saturday 2026-11-14, 10:00 to 11:30: Padel with Marc\nMonday 2026-11-16, 19:00 to 20:00: Padel class")
        let none = await result(FindEventTool(), ["text": "yoga"], data())
        #expect(none?.text == "No event matches.")
        let elsewhere = await result(FindEventTool(), ["text": "dentist", "date": "2026-11-20"], data())
        #expect(elsewhere?.text == "No match on Friday 2026-11-20. Matches on other days:\nFriday 2026-11-13, 16:00 to 17:00: Dentist")
    }

    @Test func createWaitsForApply() async {
        let data = data()
        guard let (proposal, apply) = await proposal(CreateEventTool(), ["title": "Lunch with Ana", "date": "2026-11-13", "time": "12:15", "minutes": "60"], data) else {
            Issue.record("No proposal")
            return
        }
        #expect(proposal.lines.first == "Lunch with Ana")
        #expect(proposal.lines.count == 3)
        #expect(data.state.withLock { $0.events.count } == 4)
        let done = await apply()
        #expect(done.ok)
        #expect(done.text == "Done: event added. Friday 2026-11-13, 12:15 to 13:15: Lunch with Ana")
        #expect(data.state.withLock { $0.events.count } == 5)
    }

    @Test func createNeedsATime() async {
        let missing = await result(CreateEventTool(), ["title": "Gym", "date": "2026-11-13"], data())
        #expect(missing?.ok == false)
    }

    @Test func moveKeepsTheLength() async {
        let data = data()
        guard let (_, apply) = await proposal(MoveEventTool(), ["title": "dentist", "new_date": "2026-11-17", "new_time": "09:30"], data) else {
            Issue.record("No proposal")
            return
        }
        let done = await apply()
        #expect(done.text == "Done: event moved. Now Tuesday 2026-11-17, 09:30 to 10:30: Dentist")
    }

    @Test func twoMatchesAskTheUser() async {
        let data = data()
        let delete = await result(DeleteEventTool(), ["title": "padel"], data)
        #expect(delete?.ok == false)
        #expect(delete?.text.hasSuffix("More than one event matches. Ask the user which one they mean, as a question, and do not act yet.") == true)
        let contacts = await result(ContactsFindTool(), ["name": "Marc"], data)
        #expect(contacts?.text == "Marc Soler, 600 111 222\nMarc Vidal, 600 333 444\nMore than one contact matches. Ask the user which one, and do not act yet.")
        let exact = await result(FindEventTool(), ["text": "padel class event"], data)
        #expect(exact?.text == "Monday 2026-11-16, 19:00 to 20:00: Padel class")
        let one = await result(ContactsFindTool(), ["name": "marc sol"], data)
        #expect(one?.text == "Marc Soler, 600 111 222")
    }

    @Test func deleteRemovesTheEvent() async {
        let data = data()
        guard let (proposal, apply) = await proposal(DeleteEventTool(), ["title": "padel", "date": "2026-11-16"], data) else {
            Issue.record("No proposal")
            return
        }
        #expect(proposal.lines.first == "Padel class")
        _ = await apply()
        #expect(data.state.withLock { $0.deleted } == ["Padel class"])
    }

    @Test func remindersListAddAndComplete() async {
        let data = data()
        let list = await result(RemindersListTool(), [:], data)
        #expect(list?.text == "Buy milk, due Friday 2026-11-13 18:00\nCall the bank, no date")
        guard let (_, add) = await proposal(ReminderCreateTool(), ["text": "Water the plants", "time": "09:00"], data) else {
            Issue.record("No proposal")
            return
        }
        #expect(await add().text == "Done: reminder added. Water the plants, due Saturday 2026-11-14 09:00")
        guard let (_, complete) = await proposal(ReminderCompleteTool(), ["text": "milk"], data) else {
            Issue.record("No proposal")
            return
        }
        _ = await complete()
        #expect(data.state.withLock { $0.completed } == ["Buy milk"])
    }

    @Test func alarmUsesTheNextTime() async {
        let data = data()
        guard let (_, apply) = await proposal(AlarmTool(), ["time": "07:00"], data) else {
            Issue.record("No proposal")
            return
        }
        #expect(await apply().text == "Done: alarm set for Saturday 2026-11-14 07:00.")
        guard let (_, timer) = await proposal(TimerTool(), ["minutes": "25"], data) else {
            Issue.record("No proposal")
            return
        }
        #expect(await timer().text == "Done: timer set for 25 minutes. It rings at 10:25.")
        #expect(data.state.withLock { $0.alarms.count } == 2)
    }

    @Test func deniedAccessSaysHowToAllow() async {
        var state = MockPhoneData.State()
        state.denied = [.calendar]
        let denied = await result(CalendarListTool(), ["date": "2026-11-13"], MockPhoneData(state))
        #expect(denied?.ok == false)
        #expect(denied?.text.contains("Settings") == true)
    }

    @Test func oneCardForAllChangesInARound() async {
        let data = data()
        let asked = OSAllocatedUnfairLock(initialState: [Int]())
        let calls = [
            LFMToolCall(name: "calendar_create_event", arguments: ["title": "Gym", "date": "2026-11-14", "time": "08:00"]),
            LFMToolCall(name: "reminders_create", arguments: ["text": "Bring towel", "date": "2026-11-14", "time": "07:30"]),
            LFMToolCall(name: "calendar_list_events", arguments: ["date": "2026-11-14"]),
        ]
        let tools = PhoneTools.calendarRead + PhoneTools.calendarChange + PhoneTools.reminders
        var used = 0
        let allowed = await CoreMLTextEngine.runCalls(calls, tools: tools, context: context(data), used: &used, confirm: { proposals in
            asked.withLock { $0.append(proposals.count) }
            return true
        }, onTool: nil)
        #expect(asked.withLock { $0 } == [2])
        #expect(allowed.acted)
        #expect(allowed.results[0].hasPrefix("Done: event added."))
        #expect(allowed.results[1].hasPrefix("Done: reminder added."))
        #expect(allowed.results[2] == "Saturday 2026-11-14, 10:00 to 11:30: Padel with Marc")

        let cancelled = await CoreMLTextEngine.runCalls(Array(calls.prefix(1)), tools: tools, context: context(data), used: &used, confirm: { _ in false }, onTool: nil)
        #expect(!cancelled.acted)
        #expect(cancelled.results == [CoreMLTextEngine.cancelledText])

        let nobody = await CoreMLTextEngine.runCalls(Array(calls.prefix(1)), tools: tools, context: context(data), used: &used, confirm: nil, onTool: nil)
        #expect(nobody.results == [CoreMLTextEngine.noConfirmText])
        #expect(data.state.withLock { $0.events.filter { $0.title == "Gym" }.count } == 1)
    }
}
