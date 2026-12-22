import AlarmKit
import Contacts
import EventKit
import Foundation
import SwiftUI

nonisolated struct QuietAlarmData: AlarmMetadata {}

nonisolated final class LivePhoneData: PhoneData, @unchecked Sendable {
    static let events = EKEventStore()
    static let shared = LivePhoneData()

    private let store = LivePhoneData.events
    private let contactStore = CNContactStore()

    enum Status: Equatable {
        case allowed
        case denied
        case notAsked
    }

    static func status(_ access: PhoneAccess) -> Status {
        switch access {
        case .calendar, .reminders:
            switch EKEventStore.authorizationStatus(for: access == .calendar ? .event : .reminder) {
            case .fullAccess: return .allowed
            case .notDetermined: return .notAsked
            default: return .denied
            }
        case .contacts:
            switch CNContactStore.authorizationStatus(for: .contacts) {
            case .authorized, .limited: return .allowed
            case .notDetermined: return .notAsked
            default: return .denied
            }
        case .alarms:
            switch AlarmManager.shared.authorizationState {
            case .authorized: return .allowed
            case .notDetermined: return .notAsked
            default: return .denied
            }
        }
    }

    func allow(_ access: PhoneAccess) async -> Bool {
        await AccessSwitches.allows(access) { await ask(access) }
    }

    func ask(_ access: PhoneAccess) async -> Bool {
        switch access {
        case .calendar:
            switch EKEventStore.authorizationStatus(for: .event) {
            case .fullAccess: return true
            case .notDetermined: return (try? await store.requestFullAccessToEvents()) ?? false
            default: return false
            }
        case .reminders:
            switch EKEventStore.authorizationStatus(for: .reminder) {
            case .fullAccess: return true
            case .notDetermined: return (try? await store.requestFullAccessToReminders()) ?? false
            default: return false
            }
        case .contacts:
            switch CNContactStore.authorizationStatus(for: .contacts) {
            case .authorized, .limited: return true
            case .notDetermined: return (try? await contactStore.requestAccess(for: .contacts)) ?? false
            default: return false
            }
        case .alarms:
            switch AlarmManager.shared.authorizationState {
            case .authorized: return true
            case .notDetermined: return (try? await AlarmManager.shared.requestAuthorization()) == .authorized
            default: return false
            }
        }
    }

    func events(from start: Date, to end: Date) async -> [PhoneEvent] {
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: nil)
        return store.events(matching: predicate).compactMap(Self.event).sorted { $0.start < $1.start }
    }

    func addEvent(title: String, start: Date, end: Date) async throws -> PhoneEvent {
        let event = EKEvent(eventStore: store)
        event.title = title
        event.startDate = start
        event.endDate = end
        guard let target = store.defaultCalendarForNewEvents else { throw PhoneDataError.failed }
        event.calendar = target
        try store.save(event, span: .thisEvent, commit: true)
        return Self.event(event) ?? PhoneEvent(id: event.calendarItemIdentifier, title: title, start: start, end: end)
    }

    func moveEvent(_ event: PhoneEvent, start: Date, end: Date) async throws {
        let found = try find(event)
        found.startDate = start
        found.endDate = end
        try store.save(found, span: .thisEvent, commit: true)
    }

    func deleteEvent(_ event: PhoneEvent) async throws {
        try store.remove(try find(event), span: .thisEvent, commit: true)
    }

    func reminders() async -> [PhoneReminder] {
        let predicate = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)
        let found: [EKReminder] = await withCheckedContinuation { continuation in
            store.fetchReminders(matching: predicate) { reminders in
                nonisolated(unsafe) let reminders = reminders ?? []
                continuation.resume(returning: reminders)
            }
        }
        return found.map { reminder in
            let components = reminder.dueDateComponents
            let due = components.flatMap { Calendar.current.date(from: $0) }
            return PhoneReminder(id: reminder.calendarItemIdentifier, title: reminder.title ?? "", due: due, hasTime: components?.hour != nil)
        }
    }

    func addReminder(title: String, due: Date?, hasTime: Bool) async throws {
        let reminder = EKReminder(eventStore: store)
        reminder.title = title
        guard let target = store.defaultCalendarForNewReminders() else { throw PhoneDataError.failed }
        reminder.calendar = target
        if let due {
            let fields: Set<Calendar.Component> = hasTime ? [.year, .month, .day, .hour, .minute] : [.year, .month, .day]
            reminder.dueDateComponents = Calendar.current.dateComponents(fields, from: due)
            if hasTime {
                reminder.addAlarm(EKAlarm(absoluteDate: due))
            }
        }
        try store.save(reminder, commit: true)
    }

    func completeReminder(_ reminder: PhoneReminder) async throws {
        guard let found = store.calendarItem(withIdentifier: reminder.id) as? EKReminder else { throw PhoneDataError.missing }
        found.isCompleted = true
        try store.save(found, commit: true)
    }

    func contacts(named name: String) async -> [PhoneContact] {
        let keys = [CNContactFormatter.descriptorForRequiredKeys(for: .fullName), CNContactPhoneNumbersKey as CNKeyDescriptor]
        let predicate = CNContact.predicateForContacts(matchingName: name)
        let found = (try? contactStore.unifiedContacts(matching: predicate, keysToFetch: keys)) ?? []
        return found.compactMap { contact in
            guard let full = CNContactFormatter.string(from: contact, style: .fullName), !full.isEmpty else { return nil }
            return PhoneContact(name: full, phones: contact.phoneNumbers.map(\.value.stringValue))
        }
    }

    func addAlarm(at date: Date, label: String) async throws {
        let title = label.isEmpty ? String(localized: "Alarm") : label
        let stop = AlarmButton(text: "Stop", textColor: .white, systemImageName: "stop.fill")
        let alert = AlarmPresentation.Alert(title: LocalizedStringResource(stringLiteral: title), stopButton: stop)
        let attributes = AlarmAttributes<QuietAlarmData>(presentation: AlarmPresentation(alert: alert), tintColor: .orange)
        _ = try await AlarmManager.shared.schedule(id: UUID(), configuration: .alarm(schedule: .fixed(date), attributes: attributes))
    }

    private func find(_ event: PhoneEvent) throws -> EKEvent {
        let identifier = String(event.id.split(separator: "|").first ?? "")
        let predicate = store.predicateForEvents(withStart: event.start.addingTimeInterval(-1), end: event.end.addingTimeInterval(1), calendars: nil)
        guard let found = store.events(matching: predicate).first(where: { $0.calendarItemIdentifier == identifier && $0.startDate == event.start }) else {
            throw PhoneDataError.missing
        }
        return found
    }

    private static func event(_ event: EKEvent) -> PhoneEvent? {
        guard let start = event.startDate, let end = event.endDate else { return nil }
        let title = event.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return PhoneEvent(id: event.calendarItemIdentifier + "|" + String(start.timeIntervalSince1970), title: title, start: start, end: max(end, start), allDay: event.isAllDay)
    }
}
