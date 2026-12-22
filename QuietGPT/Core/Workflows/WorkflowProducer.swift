import Foundation

nonisolated enum WorkflowError: LocalizedError {
    case noNews

    var errorDescription: String? {
        String(localized: "Could not read the news. Check your connection and try again.")
    }
}

struct WorkflowProducer {
    var fetch: @Sendable (URLRequest) async throws -> (Data, URLResponse) = { try await ToolHTTP.load($0) }
    var search = NewsSearch.automatic
    var data: any PhoneData = LivePhoneData.shared
    var now: () -> Date = { .now }
    var calendar = Calendar.current
    var language = WorkflowProducer.userLanguage

    static var userLanguage: String {
        Locale.preferredLanguages.first.flatMap { Locale(identifier: $0).language.languageCode?.identifier } ?? "en"
    }

    func result(for workflow: Workflow) async throws -> WorkflowResult {
        let text: String
        switch workflow.kind {
        case .news: text = try await news(workflow)
        case .myDay: text = await day()
        case .custom: throw WorkflowError.noNews
        }
        return WorkflowResult(date: now(), text: text)
    }

    private func news(_ workflow: Workflow) async throws -> String {
        let tool = NewsFeedTool(count: workflow.count, language: language, search: search, fetch: fetch)
        let context = ToolContext(now: now(), calendar: calendar, data: data)
        guard case .proposal(_, let apply) = await tool.step(["query": workflow.topic], context: context) else { throw WorkflowError.noNews }
        let result = await apply()
        guard let answer = result.answer, !result.sources.isEmpty else { throw WorkflowError.noNews }
        return CoreMLTextEngine.answerWithSources(answer, sources: result.sources)
    }

    private func day() async -> String {
        let today = calendar.startOfDay(for: now())
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) ?? today
        var parts = ["### \(String(localized: "Events"))"]
        if await data.allow(.calendar) {
            let lines = await data.events(from: today, to: tomorrow).map(line)
            parts.append(lines.isEmpty ? String(localized: "No events today.") : lines.joined(separator: "\n"))
        } else {
            parts.append(String(localized: "QuietGPT has no access to your calendar. You can allow it in Settings."))
        }
        parts.append("### \(String(localized: "Reminders"))")
        if await data.allow(.reminders) {
            let due = await data.reminders()
                .filter { reminder in reminder.due.map { $0 < tomorrow } ?? false }
                .sorted { ($0.due ?? today) < ($1.due ?? today) }
            let lines = due.map { line($0, today: today) }
            parts.append(lines.isEmpty ? String(localized: "No reminders for today.") : lines.joined(separator: "\n"))
        } else {
            parts.append(String(localized: "QuietGPT has no access to your reminders. You can allow it in Settings."))
        }
        return parts.joined(separator: "\n\n")
    }

    private func line(_ event: PhoneEvent) -> String {
        let title = event.title.isEmpty ? String(localized: "No title") : clean(event.title)
        let time = event.allDay
            ? String(localized: "All day")
            : "\(PhoneToolText.shownTime(event.start, calendar: calendar)) – \(PhoneToolText.shownTime(event.end, calendar: calendar))"
        return "- **\(time)** \(title)"
    }

    private func line(_ reminder: PhoneReminder, today: Date) -> String {
        let title = clean(reminder.title)
        guard let due = reminder.due else { return "- \(title)" }
        if due < today { return "- \(title) · \(String(localized: "overdue"))" }
        return reminder.hasTime ? "- **\(PhoneToolText.shownTime(due, calendar: calendar))** \(title)" : "- \(title)"
    }

    private func clean(_ title: String) -> String {
        NewsFeedTool.plain(title.components(separatedBy: .newlines).joined(separator: " "))
    }
}
