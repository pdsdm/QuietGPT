import Foundation
import os

nonisolated enum PhoneAccess: String, Sendable, CaseIterable {
    case calendar
    case reminders
    case contacts
    case alarms
}

nonisolated struct PhoneEvent: Sendable, Equatable {
    let id: String
    let title: String
    let start: Date
    let end: Date
    var allDay = false
}

nonisolated struct PhoneReminder: Sendable, Equatable {
    let id: String
    let title: String
    let due: Date?
    var hasTime = true
}

nonisolated struct PhoneContact: Sendable, Equatable {
    let name: String
    let phones: [String]
}

nonisolated enum PhoneDataError: Error, Equatable {
    case denied
    case missing
    case failed
}

nonisolated protocol PhoneData: Sendable {
    func allow(_ access: PhoneAccess) async -> Bool
    func events(from start: Date, to end: Date) async -> [PhoneEvent]
    func addEvent(title: String, start: Date, end: Date) async throws -> PhoneEvent
    func moveEvent(_ event: PhoneEvent, start: Date, end: Date) async throws
    func deleteEvent(_ event: PhoneEvent) async throws
    func reminders() async -> [PhoneReminder]
    func addReminder(title: String, due: Date?, hasTime: Bool) async throws
    func completeReminder(_ reminder: PhoneReminder) async throws
    func contacts(named name: String) async -> [PhoneContact]
    func addAlarm(at date: Date, label: String) async throws
}

nonisolated final class MockPhoneData: PhoneData {
    struct State: Sendable {
        var events: [PhoneEvent] = []
        var reminders: [PhoneReminder] = []
        var contacts: [PhoneContact] = []
        var alarms: [(Date, String)] = []
        var denied: Set<PhoneAccess> = []
        var completed: [String] = []
        var deleted: [String] = []
    }

    let state: OSAllocatedUnfairLock<State>

    init(_ state: State = State()) {
        self.state = OSAllocatedUnfairLock(initialState: state)
    }

    func allow(_ access: PhoneAccess) async -> Bool {
        !state.withLock { $0.denied.contains(access) }
    }

    func events(from start: Date, to end: Date) async -> [PhoneEvent] {
        state.withLock { $0.events }.filter { $0.end > start && $0.start < end }.sorted { $0.start < $1.start }
    }

    func addEvent(title: String, start: Date, end: Date) async throws -> PhoneEvent {
        let event = PhoneEvent(id: UUID().uuidString, title: title, start: start, end: end)
        state.withLock { $0.events.append(event) }
        return event
    }

    func moveEvent(_ event: PhoneEvent, start: Date, end: Date) async throws {
        try state.withLock { state in
            guard let index = state.events.firstIndex(where: { $0.id == event.id }) else { throw PhoneDataError.missing }
            state.events[index] = PhoneEvent(id: event.id, title: event.title, start: start, end: end, allDay: event.allDay)
        }
    }

    func deleteEvent(_ event: PhoneEvent) async throws {
        try state.withLock { state in
            guard state.events.contains(where: { $0.id == event.id }) else { throw PhoneDataError.missing }
            state.events.removeAll { $0.id == event.id }
            state.deleted.append(event.title)
        }
    }

    func reminders() async -> [PhoneReminder] {
        state.withLock { $0.reminders }
    }

    func addReminder(title: String, due: Date?, hasTime: Bool) async throws {
        state.withLock { $0.reminders.append(PhoneReminder(id: UUID().uuidString, title: title, due: due, hasTime: hasTime)) }
    }

    func completeReminder(_ reminder: PhoneReminder) async throws {
        try state.withLock { state in
            guard state.reminders.contains(where: { $0.id == reminder.id }) else { throw PhoneDataError.missing }
            state.reminders.removeAll { $0.id == reminder.id }
            state.completed.append(reminder.title)
        }
    }

    func contacts(named name: String) async -> [PhoneContact] {
        state.withLock { $0.contacts }.filter { PhoneText.matches(name, $0.name) }
    }

    func addAlarm(at date: Date, label: String) async throws {
        state.withLock { $0.alarms.append((date, label)) }
    }
}

nonisolated enum PhoneText {
    static func words(_ text: String) -> [String] {
        ToolText.fold(text).split(separator: " ").map(String.init).filter { $0.count >= 3 }
    }

    static func matches(_ query: String, _ name: String) -> Bool {
        let folded = ToolText.fold(name)
        let parts = ToolText.fold(query).split(separator: " ").map(String.init)
        guard !parts.isEmpty else { return false }
        let tokens = folded.split(separator: " ").map(String.init)
        return parts.allSatisfy { part in tokens.contains { $0.hasPrefix(part) } }
    }

    static func best<Item>(_ query: String, in items: [Item], title: (Item) -> String) -> [Item] {
        let wanted = words(query)
        let scored = items.map { item in
            let folded = ToolText.fold(title(item))
            return (item, wanted.filter { folded.contains($0) }.count)
        }
        let top = scored.map(\.1).max() ?? 0
        return top == 0 ? [] : scored.filter { $0.1 == top }.map(\.0)
    }

    static func titleMatches(_ query: String, _ title: String) -> Bool {
        let wanted = words(query)
        let folded = ToolText.fold(title)
        return !wanted.isEmpty && wanted.contains { folded.contains($0) }
    }
}
