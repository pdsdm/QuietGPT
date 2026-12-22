import EventKit
import Foundation
import Observation

@MainActor
@Observable
final class CalendarStore {
    enum Access: Equatable {
        case unknown
        case full
        case writeOnly
        case denied
    }

    let store = LivePhoneData.events
    private(set) var access: Access = .unknown
    private var days: [Date: [CalendarItem]] = [:]
    private(set) var range: DateInterval?
    private var observer: NSObjectProtocol?
    private let calendar = Calendar.current

    private static let reach = 100
    private static let margin = 60

    init() {
        refreshAccess()
        observer = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.reload()
            }
        }
    }

    func refreshAccess() {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: access = .full
        case .writeOnly: access = .writeOnly
        case .notDetermined: access = .unknown
        default: access = .denied
        }
    }

    func requestAccess() async {
        _ = try? await store.requestFullAccessToEvents()
        refreshAccess()
    }

    func items(on day: Date) -> [CalendarItem] {
        days[calendar.startOfDay(for: day)] ?? []
    }

    func show(_ date: Date) {
        if let range, range.contains(CalendarLayout.adding(days: -Self.margin, to: date, calendar: calendar)), range.contains(CalendarLayout.adding(days: Self.margin, to: date, calendar: calendar)) { return }
        let day = calendar.startOfDay(for: date)
        load(DateInterval(start: CalendarLayout.adding(days: -Self.reach, to: day, calendar: calendar), end: CalendarLayout.adding(days: Self.reach, to: day, calendar: calendar)))
    }

    func reload() {
        guard let range else { return }
        load(range)
    }

    private func load(_ interval: DateInterval) {
        guard access == .full else { return }
        range = interval
        let choices = EventColors.all()
        let predicate = store.predicateForEvents(withStart: interval.start, end: interval.end, calendars: nil)
        var found: [Date: [CalendarItem]] = [:]
        for event in store.events(matching: predicate) {
            guard let start = event.startDate, let end = event.endDate else { continue }
            let title = event.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let item = CalendarItem(id: event.calendarItemIdentifier + "|" + String(start.timeIntervalSince1970), title: title, start: start, end: max(end, start), allDay: event.isAllDay, color: color(of: event, choices: choices))
            var day = max(calendar.startOfDay(for: start), interval.start)
            repeat {
                found[day, default: []].append(item)
                day = CalendarLayout.adding(days: 1, to: day, calendar: calendar)
            } while day < item.end && day < interval.end
        }
        days = found
    }

    func color(of event: EKEvent, choices: [String: Int] = EventColors.all()) -> Int {
        if let start = event.startDate, let chosen = EventColors.choice(for: event.calendarItemIdentifier, start: start, in: choices) {
            return chosen
        }
        guard let source = event.calendar?.cgColor, let space = CGColorSpace(name: CGColorSpace.sRGB), let parts = source.converted(to: space, intent: .defaultIntent, options: nil)?.components, parts.count >= 3 else { return 0 }
        return EventColors.nearest(red: parts[0], green: parts[1], blue: parts[2])
    }

    func event(for item: CalendarItem) -> EKEvent? {
        let identifier = item.identifier
        let predicate = store.predicateForEvents(withStart: item.start.addingTimeInterval(-1), end: item.end.addingTimeInterval(1), calendars: nil)
        return store.events(matching: predicate).first { $0.calendarItemIdentifier == identifier && $0.startDate == item.start }
    }

    func editable(_ event: EKEvent) -> Bool {
        guard event.calendar?.allowsContentModifications == true else { return false }
        guard let organizer = event.organizer else { return true }
        return organizer.isCurrentUser
    }

    func repeats(_ event: EKEvent) -> Bool {
        event.hasRecurrenceRules || event.isDetached
    }

    func save(_ draft: EventDraft, original: EventDraft, to event: EKEvent?, span: EKSpan) throws {
        let isNew = event == nil
        let target = event ?? EKEvent(eventStore: store)
        let title = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
        var changed = isNew
        if isNew {
            guard let home = store.defaultCalendarForNewEvents else { throw CocoaError(.featureUnsupported) }
            target.calendar = home
            target.title = title.isEmpty ? String(localized: "New event") : title
        } else if draft.title != original.title {
            target.title = title
            changed = true
        }
        if isNew || draft.datesDiffer(from: original) {
            target.isAllDay = draft.allDay
            target.startDate = draft.allDay ? draft.firstDay : draft.start
            target.endDate = draft.allDay ? draft.lastDay : draft.end
            changed = true
        }
        if isNew || draft.allDay != original.allDay || draft.alerts != original.alerts {
            apply(draft, original: original, to: target, isNew: isNew)
            changed = true
        }
        let repeating = !isNew && repeats(target)
        let occurrence = target.startDate
        if changed {
            do {
                try store.save(target, span: span, commit: true)
            } catch {
                if !isNew { target.reset() }
                throw error
            }
        }
        if isNew || draft.color != original.color {
            EventColors.save(draft.color, for: target.calendarItemIdentifier, occurrence: repeating && span == .thisEvent && changed ? occurrence : nil)
        }
        reload()
    }

    func unsaved(_ draft: EventDraft) -> EKEvent {
        let event = EKEvent(eventStore: store)
        event.calendar = store.defaultCalendarForNewEvents
        event.title = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
        event.isAllDay = draft.allDay
        event.startDate = draft.allDay ? draft.firstDay : draft.start
        event.endDate = draft.allDay ? draft.lastDay : draft.end
        draft.alerts.sorted().forEach { event.addAlarm(EKAlarm(relativeOffset: TimeInterval($0))) }
        return event
    }

    func added(_ event: EKEvent, color: Int) {
        if color != 0 {
            EventColors.save(color, for: event.calendarItemIdentifier, occurrence: nil)
        }
        reload()
    }

    func remove(_ event: EKEvent, span: EKSpan) throws {
        try store.remove(event, span: span, commit: true)
        reload()
    }

    private func apply(_ draft: EventDraft, original: EventDraft, to event: EKEvent, isNew: Bool) {
        let relative = (event.alarms ?? []).filter { $0.absoluteDate == nil && $0.proximity == .none }
        if isNew {
            relative.forEach(event.removeAlarm)
            draft.alerts.sorted().forEach { event.addAlarm(EKAlarm(relativeOffset: TimeInterval($0))) }
            return
        }
        let changes = EventAlerts.changes(existing: relative.map { Int($0.relativeOffset.rounded()) }, wasAllDay: original.allDay, selected: draft.alerts)
        relative.filter { changes.remove.contains(Int($0.relativeOffset.rounded())) }.forEach(event.removeAlarm)
        changes.add.forEach { event.addAlarm(EKAlarm(relativeOffset: TimeInterval($0))) }
    }
}
