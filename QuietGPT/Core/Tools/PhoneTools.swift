import Foundation

nonisolated enum PhoneToolText {
    static let ambiguous = "More than one matches. Ask the user which one, and do not act yet."
    static let listLimit = 25

    static func time(_ date: Date, calendar: Calendar) -> String {
        let c = calendar.dateComponents([.hour, .minute], from: date)
        return ToolText.clock((c.hour ?? 0) * 60 + (c.minute ?? 0))
    }

    static func line(_ event: PhoneEvent, calendar: Calendar) -> String {
        let title = event.title.isEmpty ? "(no title)" : event.title
        if event.allDay {
            return "\(ToolText.label(event.start, calendar: calendar)), all day: \(title)"
        }
        return "\(ToolText.label(event.start, calendar: calendar)), \(time(event.start, calendar: calendar)) to \(time(event.end, calendar: calendar)): \(title)"
    }

    static func line(_ reminder: PhoneReminder, calendar: Calendar) -> String {
        guard let due = reminder.due else { return "\(reminder.title), no date" }
        let when = reminder.hasTime ? "\(ToolText.label(due, calendar: calendar)) \(time(due, calendar: calendar))" : ToolText.label(due, calendar: calendar)
        return "\(reminder.title), due \(when)"
    }

    static func capped(_ lines: [String]) -> String {
        guard lines.count > listLimit else { return lines.joined(separator: "\n") }
        return (lines.prefix(listLimit) + ["And \(lines.count - listLimit) more."]).joined(separator: "\n")
    }

    static func denied(_ access: PhoneAccess) -> ToolResult {
        let name: String
        switch access {
        case .calendar: name = "calendar"
        case .reminders: name = "reminders"
        case .contacts: name = "contacts"
        case .alarms: name = "alarms"
        }
        return ToolResult(text: "QuietGPT has no access to the \(name). Tell the user to allow it in Settings, QuietGPT.", summary: "No access to \(name)", ok: false)
    }

    static func day(_ text: String?, context: ToolContext) -> Date? {
        guard let text, !text.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        return ToolText.resolve(text, now: context.now, calendar: context.calendar).map { context.calendar.startOfDay(for: $0) }
    }

    static func at(_ day: Date, _ time: String?, calendar: Calendar) -> Date? {
        guard let time, let minutes = ToolText.minutes(time) else { return nil }
        return calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: day)
    }

    static func shown(_ date: Date, calendar: Calendar) -> String {
        var style = Date.FormatStyle(date: .complete, time: .omitted)
        style.timeZone = calendar.timeZone
        return date.formatted(style.year(.omitted))
    }

    static func shownTime(_ date: Date, calendar: Calendar) -> String {
        var style = Date.FormatStyle(date: .omitted, time: .shortened)
        style.timeZone = calendar.timeZone
        return date.formatted(style)
    }

    static func shownSpan(_ start: Date, _ end: Date, calendar: Calendar) -> String {
        "\(shown(start, calendar: calendar)), \(shownTime(start, calendar: calendar)) – \(shownTime(end, calendar: calendar))"
    }

    static func matching(_ text: String, on day: Date?, context: ToolContext) async -> [PhoneEvent] {
        let calendar = context.calendar
        let today = calendar.startOfDay(for: context.now)
        let start = day ?? calendar.date(byAdding: .day, value: -7, to: today) ?? today
        let end = calendar.date(byAdding: .day, value: day == nil ? 120 : 1, to: day ?? today) ?? today
        return await context.data.events(from: start, to: end).filter { PhoneText.titleMatches(text, $0.title) }
    }

    static func choose(_ events: [PhoneEvent], text: String, context: ToolContext) -> Result<PhoneEvent, ToolResult> {
        if events.isEmpty {
            return .failure(ToolResult(text: "No event matches \"\(text)\".", summary: "No event matches \(text)", ok: false))
        }
        if events.count > 1 {
            let lines = events.prefix(8).map { line($0, calendar: context.calendar) }
            return .failure(ToolResult(text: lines.joined(separator: "\n") + "\nMore than one event matches. Ask the user which one they mean, as a question, and do not act yet.", summary: "\(events.count) events match \(text)", ok: false))
        }
        return .success(events[0])
    }
}

extension ToolResult: Error {}

nonisolated struct CalendarListTool: AssistantTool {
    let name = "calendar_list_events"
    let description = "List the calendar events on one day, or on all days from date to end_date."
    let parameters = [
        ToolParameter(name: "date", type: "string", description: "First day as YYYY-MM-DD"),
        ToolParameter(name: "end_date", type: "string", description: "Last day as YYYY-MM-DD. Leave out for one day", required: false),
    ]
    let tier = ToolTier.read

    func step(_ arguments: [String: String], context: ToolContext) async -> ToolStep {
        guard await context.data.allow(.calendar) else { return .result(PhoneToolText.denied(.calendar)) }
        let calendar = context.calendar
        guard let first = PhoneToolText.day(arguments["date"], context: context) else {
            return .result(ToolResult(text: "Use the date as YYYY-MM-DD.", summary: "No date", ok: false))
        }
        let last = PhoneToolText.day(arguments["end_date"], context: context).map { max($0, first) } ?? first
        let capped = min(last, calendar.date(byAdding: .day, value: 31, to: first) ?? last)
        let end = calendar.date(byAdding: .day, value: 1, to: capped) ?? capped
        let label = first == capped ? ToolText.label(first, calendar: calendar) : "\(ToolText.label(first, calendar: calendar)) to \(ToolText.label(capped, calendar: calendar))"
        let events = await context.data.events(from: first, to: end)
        guard !events.isEmpty else { return .result(ToolResult(text: "No events on \(label).", summary: "\(label): no events")) }
        let text = PhoneToolText.capped(events.map { PhoneToolText.line($0, calendar: calendar) })
        return .result(ToolResult(text: text, summary: "\(label): \(events.count) \(events.count == 1 ? "event" : "events")"))
    }
}

nonisolated struct FreeSlotsTool: AssistantTool {
    let name = "calendar_free_slots"
    let description = "List the free times on one day between two times."
    let parameters = [
        ToolParameter(name: "date", type: "string", description: "Day as YYYY-MM-DD"),
        ToolParameter(name: "after", type: "string", description: "Earliest time as HH:MM"),
        ToolParameter(name: "before", type: "string", description: "Latest time as HH:MM"),
        ToolParameter(name: "minutes", type: "integer", description: "Shortest free time in minutes"),
    ]
    let tier = ToolTier.read

    func step(_ arguments: [String: String], context: ToolContext) async -> ToolStep {
        guard await context.data.allow(.calendar) else { return .result(PhoneToolText.denied(.calendar)) }
        let calendar = context.calendar
        guard let day = PhoneToolText.day(arguments["date"], context: context) else {
            return .result(ToolResult(text: "Use date YYYY-MM-DD, times HH:MM and minutes as a number", summary: "No date", ok: false))
        }
        let earliest = ToolText.minutes(arguments["after"] ?? "") ?? 8 * 60
        let latest = ToolText.minutes(arguments["before"] ?? "") ?? 21 * 60
        let need = max(ToolText.integer(arguments["minutes"]) ?? 30, 5)
        var cursor = earliest
        if calendar.isDate(day, inSameDayAs: context.now) {
            let c = calendar.dateComponents([.hour, .minute], from: context.now)
            cursor = max(cursor, (c.hour ?? 0) * 60 + (c.minute ?? 0))
        }
        let end = calendar.date(byAdding: .day, value: 1, to: day) ?? day
        let busy = await context.data.events(from: day, to: end).filter { !$0.allDay }.map { event -> (Int, Int) in
            let start = calendar.isDate(event.start, inSameDayAs: day) ? Int(event.start.timeIntervalSince(day) / 60) : 0
            let stop = calendar.isDate(event.end, inSameDayAs: day) ? Int(event.end.timeIntervalSince(day) / 60) : 24 * 60
            return (start, stop)
        }.sorted { $0.0 < $1.0 }
        var lines: [String] = []
        for (start, stop) in busy {
            if stop <= cursor || start >= latest { continue }
            if start - cursor >= need { lines.append("Free from \(ToolText.clock(cursor)) to \(ToolText.clock(start))") }
            cursor = max(cursor, stop)
        }
        if latest - cursor >= need { lines.append("Free from \(ToolText.clock(cursor)) to \(ToolText.clock(latest))") }
        let label = ToolText.label(day, calendar: calendar)
        guard !lines.isEmpty else { return .result(ToolResult(text: "No free time in that range on \(label).", summary: "\(label): no free time")) }
        return .result(ToolResult(text: "\(label):\n" + lines.joined(separator: "\n"), summary: "\(label): \(lines.count) free \(lines.count == 1 ? "time" : "times")"))
    }
}

nonisolated struct FindEventTool: AssistantTool {
    let name = "calendar_find_event"
    let description = "Find calendar events by words in the title, for example dentist or padel. Returns the day and the time of each match."
    let parameters = [
        ToolParameter(name: "text", type: "string", description: "Words in the title"),
        ToolParameter(name: "date", type: "string", description: "Day as YYYY-MM-DD. Leave out to search all days", required: false),
    ]
    let tier = ToolTier.read

    func step(_ arguments: [String: String], context: ToolContext) async -> ToolStep {
        guard await context.data.allow(.calendar) else { return .result(PhoneToolText.denied(.calendar)) }
        let text = arguments["text"] ?? ""
        let day = PhoneToolText.day(arguments["date"], context: context)
        var found = await PhoneToolText.matching(text, on: day, context: context)
        var note = ""
        if found.isEmpty, let day {
            found = await PhoneToolText.matching(text, on: nil, context: context)
            note = found.isEmpty ? "" : "No match on \(ToolText.label(day, calendar: context.calendar)). Matches on other days:\n"
        }
        guard !found.isEmpty else { return .result(ToolResult(text: "No event matches.", summary: "No event matches \(text)")) }
        let lines = found.prefix(10).map { PhoneToolText.line($0, calendar: context.calendar) }
        return .result(ToolResult(text: note + lines.joined(separator: "\n"), summary: "\(text): \(found.count) found"))
    }
}

nonisolated struct CreateEventTool: AssistantTool {
    let name = "calendar_create_event"
    let description = "Create a calendar event."
    let parameters = [
        ToolParameter(name: "title", type: "string", description: "Short title"),
        ToolParameter(name: "date", type: "string", description: "Day as YYYY-MM-DD"),
        ToolParameter(name: "time", type: "string", description: "Start time as HH:MM, 24 hours"),
        ToolParameter(name: "minutes", type: "integer", description: "Length in minutes", required: false),
    ]
    let tier = ToolTier.change

    func step(_ arguments: [String: String], context: ToolContext) async -> ToolStep {
        let calendar = context.calendar
        let title = (arguments["title"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return .result(ToolResult(text: "Give the event a title.", summary: "No title", ok: false)) }
        guard let day = PhoneToolText.day(arguments["date"], context: context), let start = PhoneToolText.at(day, arguments["time"], calendar: calendar) else {
            return .result(ToolResult(text: "Use date YYYY-MM-DD and time HH:MM. If the user gave no time, ask for it.", summary: "No date or time", ok: false))
        }
        let minutes = min(max(ToolText.integer(arguments["minutes"]) ?? 60, 5), 24 * 60)
        let end = start.addingTimeInterval(Double(minutes) * 60)
        guard await context.data.allow(.calendar) else { return .result(PhoneToolText.denied(.calendar)) }
        let overlaps = await context.data.events(from: start, to: end).filter { !$0.allDay }
        var lines = [title, PhoneToolText.shownSpan(start, end, calendar: calendar)]
        lines += overlaps.prefix(2).map { String(localized: "Overlaps with \($0.title)") }
        let proposal = ToolProposal(tool: name, title: String(localized: "Add event"), lines: lines)
        let data = context.data
        return .proposal(proposal) {
            do {
                let event = try await data.addEvent(title: title, start: start, end: end)
                let line = PhoneToolText.line(event, calendar: calendar)
                return ToolResult(text: "Done: event added. \(line)", summary: "Added \(line)")
            } catch {
                return ToolResult(text: "The event could not be saved. Nothing changed.", summary: "Could not add \(title)", ok: false)
            }
        }
    }
}

nonisolated struct MoveEventTool: AssistantTool {
    let name = "calendar_move_event"
    let description = "Move a calendar event to a new day or time. It keeps the same length, and the same time when new_time is left out."
    let parameters = [
        ToolParameter(name: "title", type: "string", description: "Words in the event title"),
        ToolParameter(name: "date", type: "string", description: "Day of the event now as YYYY-MM-DD", required: false),
        ToolParameter(name: "new_date", type: "string", description: "New day as YYYY-MM-DD. Leave out to keep the day", required: false),
        ToolParameter(name: "new_time", type: "string", description: "New start time as HH:MM. Leave out to keep the same time", required: false),
    ]
    let tier = ToolTier.change

    func step(_ arguments: [String: String], context: ToolContext) async -> ToolStep {
        guard await context.data.allow(.calendar) else { return .result(PhoneToolText.denied(.calendar)) }
        let calendar = context.calendar
        let text = arguments["title"] ?? ""
        let found = await PhoneToolText.matching(text, on: PhoneToolText.day(arguments["date"], context: context), context: context)
        let event: PhoneEvent
        switch PhoneToolText.choose(found, text: text, context: context) {
        case .failure(let result): return .result(result)
        case .success(let match): event = match
        }
        let newDay = PhoneToolText.day(arguments["new_date"], context: context) ?? calendar.startOfDay(for: event.start)
        let newTime = arguments["new_time"].flatMap { ToolText.minutes($0) != nil ? $0 : nil } ?? PhoneToolText.time(event.start, calendar: calendar)
        guard arguments["new_date"] != nil || arguments["new_time"] != nil, let start = PhoneToolText.at(newDay, newTime, calendar: calendar) else {
            return .result(ToolResult(text: "Give new_date or new_time. If the user gave neither, ask.", summary: "No new time", ok: false))
        }
        let end = start.addingTimeInterval(event.end.timeIntervalSince(event.start))
        let proposal = ToolProposal(tool: name, title: String(localized: "Move event"), lines: [
            event.title,
            String(localized: "From \(PhoneToolText.shownSpan(event.start, event.end, calendar: calendar))"),
            String(localized: "To \(PhoneToolText.shownSpan(start, end, calendar: calendar))"),
        ])
        let data = context.data
        return .proposal(proposal) {
            do {
                try await data.moveEvent(event, start: start, end: end)
                let moved = PhoneEvent(id: event.id, title: event.title, start: start, end: end)
                let line = PhoneToolText.line(moved, calendar: calendar)
                return ToolResult(text: "Done: event moved. Now \(line)", summary: "Moved to \(line)")
            } catch {
                return ToolResult(text: "The event could not be moved. Nothing changed.", summary: "Could not move \(event.title)", ok: false)
            }
        }
    }
}

nonisolated struct DeleteEventTool: AssistantTool {
    let name = "calendar_delete_event"
    let description = "Delete or cancel a calendar event."
    let parameters = [
        ToolParameter(name: "title", type: "string", description: "Words in the event title"),
        ToolParameter(name: "date", type: "string", description: "Day of the event as YYYY-MM-DD", required: false),
    ]
    let tier = ToolTier.change

    func step(_ arguments: [String: String], context: ToolContext) async -> ToolStep {
        guard await context.data.allow(.calendar) else { return .result(PhoneToolText.denied(.calendar)) }
        let calendar = context.calendar
        let text = arguments["title"] ?? ""
        let found = await PhoneToolText.matching(text, on: PhoneToolText.day(arguments["date"], context: context), context: context)
        let event: PhoneEvent
        switch PhoneToolText.choose(found, text: text, context: context) {
        case .failure(let result): return .result(result)
        case .success(let match): event = match
        }
        let proposal = ToolProposal(tool: name, title: String(localized: "Delete event"), lines: [event.title, PhoneToolText.shownSpan(event.start, event.end, calendar: calendar)])
        let data = context.data
        return .proposal(proposal) {
            do {
                try await data.deleteEvent(event)
                let line = PhoneToolText.line(event, calendar: calendar)
                return ToolResult(text: "Done: event deleted. \(line)", summary: "Deleted \(line)")
            } catch {
                return ToolResult(text: "The event could not be deleted. Nothing changed.", summary: "Could not delete \(event.title)", ok: false)
            }
        }
    }
}

nonisolated struct RemindersListTool: AssistantTool {
    let name = "reminders_list"
    let description = "List the open reminders, with the due day and time."
    let parameters: [ToolParameter] = []
    let tier = ToolTier.read

    func step(_ arguments: [String: String], context: ToolContext) async -> ToolStep {
        guard await context.data.allow(.reminders) else { return .result(PhoneToolText.denied(.reminders)) }
        let open = await context.data.reminders().sorted { ($0.due ?? .distantFuture) < ($1.due ?? .distantFuture) }
        guard !open.isEmpty else { return .result(ToolResult(text: "No open reminders.", summary: "No open reminders")) }
        let text = PhoneToolText.capped(open.map { PhoneToolText.line($0, calendar: context.calendar) })
        return .result(ToolResult(text: text, summary: "\(open.count) open \(open.count == 1 ? "reminder" : "reminders")"))
    }
}

nonisolated struct ReminderCreateTool: AssistantTool {
    let name = "reminders_create"
    let description = "Create a reminder."
    let parameters = [
        ToolParameter(name: "text", type: "string", description: "What to remember"),
        ToolParameter(name: "date", type: "string", description: "Day as YYYY-MM-DD", required: false),
        ToolParameter(name: "time", type: "string", description: "Time as HH:MM, 24 hours", required: false),
    ]
    let tier = ToolTier.change

    func step(_ arguments: [String: String], context: ToolContext) async -> ToolStep {
        let calendar = context.calendar
        let title = (arguments["text"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return .result(ToolResult(text: "Say what to remember.", summary: "No text", ok: false)) }
        let hasTime = arguments["time"].flatMap(ToolText.minutes) != nil
        var day = PhoneToolText.day(arguments["date"], context: context)
        if day == nil, hasTime {
            let today = calendar.startOfDay(for: context.now)
            let todayTime = PhoneToolText.at(today, arguments["time"], calendar: calendar) ?? today
            day = todayTime > context.now ? today : calendar.date(byAdding: .day, value: 1, to: today)
        }
        let due = day.map { hasTime ? PhoneToolText.at($0, arguments["time"], calendar: calendar) ?? $0 : $0 }
        guard await context.data.allow(.reminders) else { return .result(PhoneToolText.denied(.reminders)) }
        var lines = [title]
        if let due {
            lines.append(hasTime ? "\(PhoneToolText.shown(due, calendar: calendar)), \(PhoneToolText.shownTime(due, calendar: calendar))" : PhoneToolText.shown(due, calendar: calendar))
        } else {
            lines.append(String(localized: "No date"))
        }
        let proposal = ToolProposal(tool: name, title: String(localized: "Add reminder"), lines: lines)
        let data = context.data
        return .proposal(proposal) {
            do {
                try await data.addReminder(title: title, due: due, hasTime: hasTime)
                let line = PhoneToolText.line(PhoneReminder(id: "", title: title, due: due, hasTime: hasTime), calendar: calendar)
                return ToolResult(text: "Done: reminder added. \(line)", summary: "Added \(line)")
            } catch {
                return ToolResult(text: "The reminder could not be saved. Nothing changed.", summary: "Could not add \(title)", ok: false)
            }
        }
    }
}

nonisolated struct ReminderCompleteTool: AssistantTool {
    let name = "reminders_complete"
    let description = "Mark an open reminder as done."
    let parameters = [ToolParameter(name: "text", type: "string", description: "Words in the reminder")]
    let tier = ToolTier.change

    func step(_ arguments: [String: String], context: ToolContext) async -> ToolStep {
        guard await context.data.allow(.reminders) else { return .result(PhoneToolText.denied(.reminders)) }
        let calendar = context.calendar
        let text = arguments["text"] ?? ""
        let found = await context.data.reminders().filter { PhoneText.titleMatches(text, $0.title) }
        guard let reminder = found.first else {
            return .result(ToolResult(text: "No open reminder matches \"\(text)\".", summary: "No reminder matches \(text)", ok: false))
        }
        guard found.count == 1 else {
            let lines = found.prefix(8).map { PhoneToolText.line($0, calendar: calendar) }
            return .result(ToolResult(text: lines.joined(separator: "\n") + "\nMore than one reminder matches. Ask the user which one, and do not act yet.", summary: "\(found.count) reminders match \(text)", ok: false))
        }
        let proposal = ToolProposal(tool: name, title: String(localized: "Complete reminder"), lines: [reminder.title])
        let data = context.data
        return .proposal(proposal) {
            do {
                try await data.completeReminder(reminder)
                return ToolResult(text: "Done: reminder \"\(reminder.title)\" marked as done.", summary: "Done: \(reminder.title)")
            } catch {
                return ToolResult(text: "The reminder could not be changed. Nothing changed.", summary: "Could not complete \(reminder.title)", ok: false)
            }
        }
    }
}

nonisolated struct ContactsFindTool: AssistantTool {
    let name = "contacts_find"
    let description = "Find contacts by name. Returns the names and phone numbers that match."
    let parameters = [ToolParameter(name: "name", type: "string", description: "Name or part of a name")]
    let tier = ToolTier.read

    func step(_ arguments: [String: String], context: ToolContext) async -> ToolStep {
        guard await context.data.allow(.contacts) else { return .result(PhoneToolText.denied(.contacts)) }
        let name = (arguments["name"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return .result(ToolResult(text: "Give a name.", summary: "No name", ok: false)) }
        let found = await context.data.contacts(named: name)
        guard !found.isEmpty else { return .result(ToolResult(text: "No contact matches.", summary: "No contact matches \(name)")) }
        let lines = found.prefix(8).map { contact in contact.phones.isEmpty ? contact.name : "\(contact.name), \(contact.phones.prefix(2).joined(separator: ", "))" }
        if found.count > 1 {
            return .result(ToolResult(text: lines.joined(separator: "\n") + "\nMore than one contact matches. Ask the user which one, and do not act yet.", summary: "\(name): \(found.count) contacts"))
        }
        return .result(ToolResult(text: lines.joined(separator: "\n"), summary: found[0].name))
    }
}

nonisolated struct AlarmTool: AssistantTool {
    let name = "alarm_set"
    let description = "Set an alarm at a time."
    let parameters = [
        ToolParameter(name: "time", type: "string", description: "Time as HH:MM, 24 hours"),
        ToolParameter(name: "date", type: "string", description: "Day as YYYY-MM-DD. Leave out for the next time it comes", required: false),
        ToolParameter(name: "label", type: "string", description: "Short label", required: false),
    ]
    let tier = ToolTier.change

    func step(_ arguments: [String: String], context: ToolContext) async -> ToolStep {
        let calendar = context.calendar
        let today = calendar.startOfDay(for: context.now)
        guard let first = PhoneToolText.at(PhoneToolText.day(arguments["date"], context: context) ?? today, arguments["time"], calendar: calendar) else {
            return .result(ToolResult(text: "Use time as HH:MM. If the user gave no time, ask for it.", summary: "No time", ok: false))
        }
        let date = first > context.now || arguments["date"] != nil ? first : calendar.date(byAdding: .day, value: 1, to: first) ?? first
        guard date > context.now else { return .result(ToolResult(text: "That time has passed. Ask the user for a new time.", summary: "Time has passed", ok: false)) }
        let label = (arguments["label"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard await context.data.allow(.alarms) else { return .result(PhoneToolText.denied(.alarms)) }
        var lines = ["\(PhoneToolText.shown(date, calendar: calendar)), \(PhoneToolText.shownTime(date, calendar: calendar))"]
        if !label.isEmpty { lines.insert(label, at: 0) }
        let proposal = ToolProposal(tool: name, title: String(localized: "Set alarm"), lines: lines)
        let data = context.data
        return .proposal(proposal) {
            do {
                try await data.addAlarm(at: date, label: label)
                let when = "\(ToolText.label(date, calendar: calendar)) \(PhoneToolText.time(date, calendar: calendar))"
                return ToolResult(text: "Done: alarm set for \(when).", summary: "Alarm \(when)")
            } catch {
                return ToolResult(text: "The alarm could not be set. Nothing changed.", summary: "Could not set alarm", ok: false)
            }
        }
    }
}

nonisolated struct TimerTool: AssistantTool {
    let name = "timer_start"
    let description = "Start a countdown timer."
    let parameters = [
        ToolParameter(name: "minutes", type: "integer", description: "Length in minutes"),
        ToolParameter(name: "label", type: "string", description: "Short label", required: false),
    ]
    let tier = ToolTier.change

    func step(_ arguments: [String: String], context: ToolContext) async -> ToolStep {
        let calendar = context.calendar
        guard let minutes = ToolText.integer(arguments["minutes"]), (1...1440).contains(minutes) else {
            return .result(ToolResult(text: "Use minutes as a number from 1 to 1440.", summary: "No length", ok: false))
        }
        let date = context.now.addingTimeInterval(Double(minutes) * 60)
        let label = (arguments["label"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard await context.data.allow(.alarms) else { return .result(PhoneToolText.denied(.alarms)) }
        var lines = [String(localized: "\(minutes) min, rings at \(PhoneToolText.shownTime(date, calendar: calendar))")]
        if !label.isEmpty { lines.insert(label, at: 0) }
        let proposal = ToolProposal(tool: name, title: String(localized: "Start timer"), lines: lines)
        let data = context.data
        return .proposal(proposal) {
            do {
                try await data.addAlarm(at: date, label: label.isEmpty ? String(localized: "Timer") : label)
                return ToolResult(text: "Done: timer set for \(minutes) minutes. It rings at \(PhoneToolText.time(date, calendar: calendar)).", summary: "Timer \(minutes) min")
            } catch {
                return ToolResult(text: "The timer could not be set. Nothing changed.", summary: "Could not set timer", ok: false)
            }
        }
    }
}

nonisolated enum PhoneTools {
    static let calendarRead: [any AssistantTool] = [CalendarListTool(), FreeSlotsTool(), FindEventTool()]
    static let calendarChange: [any AssistantTool] = [CreateEventTool(), MoveEventTool(), DeleteEventTool()]
    static let reminders: [any AssistantTool] = [RemindersListTool(), ReminderCreateTool(), ReminderCompleteTool()]
    static let contacts: [any AssistantTool] = [ContactsFindTool()]
    static let alarms: [any AssistantTool] = [AlarmTool(), TimerTool()]
}
