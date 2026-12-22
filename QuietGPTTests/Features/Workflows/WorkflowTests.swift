import Foundation
import os
import SwiftData
import Testing
import UserNotifications
@testable import QuietGPT

@MainActor
private final class AlertsSpy: WorkflowAlerts {
    var requests: [UNNotificationRequest]?

    func authorize() async -> Bool { true }
    func isDenied() async -> Bool { false }
    func replace(with requests: [UNNotificationRequest]) { self.requests = requests }
}

@MainActor
struct WorkflowTests {
    private static var madrid: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Madrid")!
        return calendar
    }

    private static func date(_ month: Int, _ day: Int, _ hour: Int = 12, _ minute: Int = 0, year: Int = 2026) -> Date {
        madrid.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    private static func store() -> WorkflowStore {
        WorkflowStore(folder: .temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory))
    }

    nonisolated private static let feed: @Sendable (URLRequest) async throws -> (Data, URLResponse) = { request in
        let items = (1...12).map { "<item><title>Item \($0)</title><link>https://news.test/\(request.url!.absoluteString.count)-\($0)</link><pubDate>Mon, 21 Dec 2026 08:00:00 GMT</pubDate></item>" }
        return (Data("<rss><channel>\(items.joined())</channel></rss>".utf8), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    }

    nonisolated private static let offline: @Sendable (URLRequest) async throws -> (Data, URLResponse) = { _ in
        throw URLError(.notConnectedToInternet)
    }

    private static func producer(fetch: @escaping @Sendable (URLRequest) async throws -> (Data, URLResponse) = feed, data: any PhoneData = MockPhoneData(), now: Date? = nil) -> WorkflowProducer {
        let now = now ?? date(12, 22, 7, 45)
        return WorkflowProducer(fetch: fetch, data: data, now: { now }, calendar: madrid, language: "en")
    }

    private func wait(_ runner: WorkflowRunner) async {
        while case .running = runner.state {
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    @Test func theNextRunIsTheNextSelectedWeekday() {
        let workflow = Workflow(weekdays: Workflow.workingDays, hour: 8, minute: 0)
        #expect(workflow.nextRun(after: Self.date(12, 22, 7), calendar: Self.madrid) == Self.date(12, 22, 8))
        #expect(workflow.nextRun(after: Self.date(12, 22, 8), calendar: Self.madrid) == Self.date(12, 23, 8))
        #expect(workflow.nextRun(after: Self.date(12, 25, 9), calendar: Self.madrid) == Self.date(12, 28, 8))
        #expect(Workflow(weekdays: []).nextRun(after: Self.date(12, 22), calendar: Self.madrid) == nil)
    }

    @Test func theNextRunFollowsDaylightSavingTime() {
        let early = Workflow(weekdays: [1], hour: 2, minute: 30)
        let skipped = early.nextRun(after: Self.date(3, 27, year: 2027), calendar: Self.madrid)
        #expect(skipped == Self.date(3, 28, 3, 0, year: 2027))

        let first = early.nextRun(after: Self.date(10, 24), calendar: Self.madrid)!
        let second = early.nextRun(after: first, calendar: Self.madrid)!
        #expect(Self.madrid.component(.day, from: first) == 25)
        #expect(Self.madrid.component(.day, from: second) == 1)

        let morning = Workflow(weekdays: Workflow.everyDay, hour: 8, minute: 0)
        let after = morning.nextRun(after: Self.date(3, 27, 9, year: 2027), calendar: Self.madrid)!
        #expect(after.timeIntervalSince(Self.date(3, 27, 8, year: 2027)) == 23 * 3600)
    }

    @Test func eachSelectedWeekdayGetsOnePrivateRepeatingNotification() throws {
        let news = Workflow(name: "Tech", weekdays: [2, 3], hour: 8, minute: 15, enabled: true)
        let day = Workflow(name: "My day", kind: .myDay, weekdays: [1], enabled: true)
        let off = Workflow(name: "Off", enabled: false)
        let requests = WorkflowSchedule.requests(for: [news, day, off])

        #expect(requests.count == 3)
        let trigger = try #require(requests.first?.trigger as? UNCalendarNotificationTrigger)
        #expect(trigger.repeats)
        #expect(trigger.dateComponents == DateComponents(hour: 8, minute: 15, weekday: 2))
        #expect(requests.map(\.content.title) == ["Tech", "Tech", "My day"])
        #expect(requests.last?.content.body == "Tap to see your day.")
        #expect(WorkflowNotificationDelegate.workflowID(in: requests[0].content.userInfo) == news.id)
    }

    @Test func theRefreshStartsBeforeTheNextNewsRun() {
        let news = Workflow(hour: 8, minute: 0, enabled: true)
        let day = Workflow(kind: .myDay, hour: 7, minute: 0, enabled: true)
        let calendar = Self.madrid
        let none: (UUID) -> WorkflowResult? = { _ in nil }

        #expect(WorkflowSchedule.refreshDate(for: [news, day], results: none, now: Self.date(12, 22, 6), calendar: calendar) == Self.date(12, 22, 7, 30))
        #expect(WorkflowSchedule.refreshDate(for: [news], results: none, now: Self.date(12, 22, 7, 50), calendar: calendar) == Self.date(12, 22, 7, 50))
        let saved = WorkflowResult(date: Self.date(12, 22, 7, 30), text: "")
        #expect(WorkflowSchedule.refreshDate(for: [news], results: { _ in saved }, now: Self.date(12, 22, 7, 40), calendar: calendar) == Self.date(12, 23, 7, 30))
        #expect(WorkflowSchedule.refreshDate(for: [day], results: none, now: Self.date(12, 22, 6), calendar: calendar) == nil)
    }

    @Test func aSavedResultIsFreshForThreeHoursOfTheSameDay() {
        let result = WorkflowResult(date: Self.date(12, 22, 7), text: "news")
        #expect(result.isFresh(now: Self.date(12, 22, 8), calendar: Self.madrid))
        #expect(!result.isFresh(now: Self.date(12, 22, 11), calendar: Self.madrid))
        #expect(!result.isFresh(now: Self.date(12, 22, 6), calendar: Self.madrid))
        #expect(!WorkflowResult(date: Self.date(12, 22, 23), text: "").isFresh(now: Self.date(12, 23, 0, 30), calendar: Self.madrid))
    }

    @Test func workflowsStayOnDiskOutsideBackups() throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        let store = WorkflowStore(folder: folder)
        var workflow = Workflow(name: "Tech", topic: "technology", count: 10)
        try store.save(workflow)
        try store.save(WorkflowResult(date: .now, text: "saved"), for: workflow.id)

        let reopened = WorkflowStore(folder: folder)
        #expect(reopened.workflows == [workflow])
        #expect(reopened.result(for: workflow.id)?.text == "saved")
        var values = folder
        values.removeAllCachedResourceValues()
        #expect(try values.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)

        workflow.name = "Renamed"
        try reopened.save(workflow)
        #expect(reopened.result(for: workflow.id) != nil)
        workflow.topic = "science"
        try reopened.save(workflow)
        #expect(reopened.result(for: workflow.id) == nil)
        try reopened.remove(workflow.id)
        #expect(WorkflowStore(folder: folder).workflows.isEmpty)
    }

    @Test func deleteAllRemovesWorkflowsResultsAndNotifications() throws {
        let store = Self.store()
        let workflow = Workflow(name: "Tech", enabled: true)
        try store.save(workflow)
        try store.save(WorkflowResult(date: .now, text: "saved"), for: workflow.id)
        let alerts = AlertsSpy()

        Workflows.deleteAll(store: store, alerts: alerts)

        #expect(store.workflows.isEmpty)
        #expect(store.result(for: workflow.id) == nil)
        #expect(alerts.requests?.isEmpty == true)
    }

    @Test func newsHasTheChosenNumberOfItemsAndTheirSources() async throws {
        let text = try await Self.producer().result(for: Workflow(topic: "", count: 10)).text
        #expect(text.components(separatedBy: "**[Item").count - 1 == 10)
        #expect(text.components(separatedBy: "](https://news.test/").count - 1 == 10)
        #expect(!text.contains("### Sources"))
    }

    @Test func newsWithoutNetworkFails() async {
        await #expect(throws: WorkflowError.self) {
            try await Self.producer(fetch: Self.offline).result(for: Workflow())
        }
    }

    @Test func myDayShowsTodaysEventsAndDueReminders() async throws {
        let data = MockPhoneData(.init(
            events: [
                PhoneEvent(id: "1", title: "Dentist", start: Self.date(12, 22, 10), end: Self.date(12, 22, 11)),
                PhoneEvent(id: "2", title: "Tomorrow", start: Self.date(12, 23, 10), end: Self.date(12, 23, 11)),
            ],
            reminders: [
                PhoneReminder(id: "3", title: "Buy milk", due: Self.date(12, 22, 18)),
                PhoneReminder(id: "4", title: "Old bill", due: Self.date(12, 20)),
                PhoneReminder(id: "5", title: "Later", due: Self.date(12, 30)),
                PhoneReminder(id: "6", title: "Someday", due: nil),
            ]
        ))
        let text = try await Self.producer(data: data).result(for: Workflow(kind: .myDay)).text

        #expect(text.contains("Dentist"))
        #expect(text.contains("Buy milk"))
        #expect(text.contains("Old bill · overdue"))
        for absent in ["Tomorrow", "Later", "Someday"] {
            #expect(!text.contains(absent))
        }
    }

    @Test func myDaySaysWhenThereIsNoAccess() async throws {
        let data = MockPhoneData(.init(denied: [.calendar, .reminders]))
        let text = try await Self.producer(data: data).result(for: Workflow(kind: .myDay)).text
        #expect(text.contains("no access to your calendar"))
        #expect(text.contains("no access to your reminders"))
    }

    @Test func theBackgroundRefreshSavesOnlyNewsThatIsDue() async throws {
        let store = Self.store()
        let due = Workflow(hour: 8, minute: 0, enabled: true)
        let later = Workflow(hour: 20, minute: 0, enabled: true)
        let day = Workflow(kind: .myDay, hour: 8, minute: 0, enabled: true)
        for workflow in [due, later, day] { try store.save(workflow) }

        await WorkflowSchedule.refresh(store, producer: Self.producer())

        #expect(store.result(for: due.id) != nil)
        #expect(store.result(for: later.id) == nil)
        #expect(store.result(for: day.id) == nil)
    }

    @Test func aFreshSavedResultOpensWithoutTheNetwork() async throws {
        let store = Self.store()
        let workflow = Workflow(name: "Tech")
        try store.save(workflow)
        try store.save(WorkflowResult(date: Self.date(12, 22, 7), text: "saved"), for: workflow.id)
        let runner = WorkflowRunner(store: store, producer: Self.producer(fetch: Self.offline))
        var delivered: [String] = []

        runner.start(.init(id: workflow.id)) { delivered.append($1) }

        #expect(delivered == ["saved"])
        #expect(runner.state == .idle)
        #expect(store.workflow(workflow.id)?.lastRun != nil)
    }

    @Test func aRunWithoutNetworkShowsAnErrorThatCanRetry() async throws {
        let store = Self.store()
        let workflow = Workflow(name: "Tech")
        try store.save(workflow)
        try store.save(WorkflowResult(date: Self.date(12, 22, 7), text: "saved"), for: workflow.id)
        let online = OSAllocatedUnfairLock(initialState: false)
        let runner = WorkflowRunner(store: store, producer: Self.producer(fetch: { request in
            guard online.withLock({ $0 }) else { throw URLError(.notConnectedToInternet) }
            return try await Self.feed(request)
        }))
        var delivered: [String] = []

        runner.start(.init(id: workflow.id, useSaved: false)) { delivered.append($1) }
        await wait(runner)
        guard case .failed = runner.state else {
            Issue.record("No error")
            return
        }
        #expect(delivered.isEmpty)

        online.withLock { $0 = true }
        runner.retry()
        await wait(runner)
        #expect(delivered.first?.contains("Item 1") == true)
        #expect(runner.state == .idle)
    }

    @Test func aTappedNotificationWaitsUntilTheAppIsUnlocked() {
        let handoff = WorkflowHandoff()
        let request = WorkflowHandoff.Request(id: UUID())
        handoff.submit(request)

        #expect(handoff.take(unlocked: false) == nil)
        #expect(handoff.pending == request)
        #expect(handoff.take(unlocked: true) == request)
        #expect(handoff.take(unlocked: true) == nil)
    }

    @Test func theResultOpensAsAChatThatCanContinue() throws {
        let container = try ModelContainer(for: Conversation.self, Message.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let controller = ChatController()
        controller.attach(ModelContext(container))

        controller.show("Give me the top 10 news", answer: "Here they are", titled: "Tech")

        #expect(controller.conversation?.title == "Tech")
        #expect(controller.conversation?.orderedMessages.map(\.text) == ["Give me the top 10 news", "Here they are"])
        #expect(controller.conversation?.orderedMessages.map(\.role) == [.user, .assistant])
        #expect(!controller.isResponding)
    }

    @Test(arguments: ["Give me the top 10 news about technology", "Dame las 10 noticias principales sobre tecnología", "Dame las 5 noticias principales"])
    func theRequestOfANewsWorkflowAlsoWorksInTheChat(prompt: String) {
        #expect(NewsFeedTool.requestsHeadlines(prompt))
    }

    @Test func anOwnRequestIsSentToTheChat() async throws {
        let store = Self.store()
        var workflow = Workflow.blank
        #expect(!workflow.isComplete)
        workflow.prompt = "Weather in Barcelona today"
        #expect(workflow.isComplete)
        workflow.name = workflow.fallbackName
        try store.save(workflow)
        let runner = WorkflowRunner(store: store, producer: Self.producer(fetch: Self.offline))
        var asked: [String] = []

        runner.start(.init(id: workflow.id), ask: { asked.append($0.request) }) { _, _ in Issue.record("Delivered") }

        #expect(asked == ["Weather in Barcelona today"])
        #expect(runner.state == .idle)
        #expect(store.workflow(workflow.id)?.lastRun != nil)
        #expect(WorkflowSchedule.requests(for: [workflow]).first?.content.body == "Tap to get your answer.")
    }

    @Test func workflowsSavedByTheOldVersionStillOpen() throws {
        let old = #"{"id":"7D3C1F0A-0000-4000-8000-000000000001","name":"Tech","kind":"news","topic":"technology","count":10,"weekdays":[2],"hour":8,"minute":0,"enabled":true}"#
        #expect(try JSONDecoder().decode(Workflow.self, from: Data(old.utf8)).name == "Tech")
    }

    @Test func anOwnRequestStartsANamedChat() async throws {
        let container = try ModelContainer(for: Conversation.self, Message.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let controller = ChatController()
        controller.attach(ModelContext(container))
        controller.simulateReplies(with: "Sunny and dry")
        controller.send("First question")
        let first = controller.conversation

        controller.start("Weather in Barcelona today", titled: "Weather")
        #expect(controller.conversation !== first)
        #expect(controller.conversation?.title == "Weather")
        while controller.isResponding { try? await Task.sleep(for: .milliseconds(10)) }
        #expect(controller.conversation?.orderedMessages.map(\.text) == ["Weather in Barcelona today", "Sunny and dry"])
    }
}
