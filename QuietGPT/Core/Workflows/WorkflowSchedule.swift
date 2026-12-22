import BackgroundTasks
import Foundation
import UserNotifications

@MainActor
protocol WorkflowAlerts {
    func authorize() async -> Bool
    func isDenied() async -> Bool
    func replace(with requests: [UNNotificationRequest])
}

nonisolated struct SystemAlerts: WorkflowAlerts {
    func authorize() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    func isDenied() async -> Bool {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .denied
    }

    func replace(with requests: [UNNotificationRequest]) {
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        if requests.isEmpty { center.removeAllDeliveredNotifications() }
        for request in requests {
            center.add(request, withCompletionHandler: nil)
        }
    }
}

enum WorkflowSchedule {
    static let userInfoKey = "workflow"
    static let lead: TimeInterval = 30 * 60
    private static let lateness: TimeInterval = 3600

    static var taskIdentifier: String {
        "\(Bundle.main.bundleIdentifier ?? "quietgpt").workflows.refresh"
    }

    private static func body(of kind: Workflow.Kind) -> String {
        switch kind {
        case .news: String(localized: "Tap to read your news.")
        case .myDay: String(localized: "Tap to see your day.")
        case .custom: String(localized: "Tap to get your answer.")
        }
    }

    static func requests(for workflows: [Workflow]) -> [UNNotificationRequest] {
        workflows.filter(\.enabled).flatMap { workflow in
            workflow.weekdays.sorted().map { weekday in
                let content = UNMutableNotificationContent()
                content.title = workflow.name
                content.body = body(of: workflow.kind)
                content.sound = .default
                content.userInfo = [userInfoKey: workflow.id.uuidString]
                let trigger = UNCalendarNotificationTrigger(dateMatching: DateComponents(hour: workflow.hour, minute: workflow.minute, weekday: weekday), repeats: true)
                return UNNotificationRequest(identifier: "workflow.\(workflow.id.uuidString).\(weekday)", content: content, trigger: trigger)
            }
        }
    }

    static func refreshDate(for workflows: [Workflow], results: (UUID) -> WorkflowResult?, now: Date, calendar: Calendar) -> Date? {
        workflows.filter { $0.enabled && $0.kind == .news }.compactMap { workflow -> Date? in
            guard var run = workflow.nextRun(after: now, calendar: calendar) else { return nil }
            if let result = results(workflow.id), result.isFresh(now: run, calendar: calendar) {
                run = workflow.nextRun(after: run, calendar: calendar) ?? run
            }
            return max(now, run.addingTimeInterval(-lead))
        }.min()
    }

    static func isDue(_ workflow: Workflow, now: Date, calendar: Calendar) -> Bool {
        guard workflow.enabled, workflow.kind == .news,
              let run = workflow.nextRun(after: now.addingTimeInterval(-lateness), calendar: calendar)
        else { return false }
        return run.timeIntervalSince(now) <= WorkflowResult.freshFor
    }

    static func sync(_ store: WorkflowStore? = nil, alerts: any WorkflowAlerts = SystemAlerts()) {
        let store = store ?? .shared
        store.load()
        alerts.replace(with: requests(for: store.workflows))
        submitRefresh(store)
    }

    static func submitRefresh(_ store: WorkflowStore? = nil) {
        let store = store ?? .shared
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: taskIdentifier)
        guard let date = refreshDate(for: store.workflows, results: store.result, now: .now, calendar: .current) else { return }
        let request = BGAppRefreshTaskRequest(identifier: taskIdentifier)
        request.earliestBeginDate = date
        try? BGTaskScheduler.shared.submit(request)
    }

    static func refresh(_ store: WorkflowStore? = nil, producer: WorkflowProducer? = nil) async {
        let store = store ?? .shared
        let producer = producer ?? WorkflowProducer()
        store.load()
        for workflow in store.workflows where isDue(workflow, now: producer.now(), calendar: producer.calendar) {
            if let saved = store.result(for: workflow.id), saved.isFresh(now: producer.now(), calendar: producer.calendar) { continue }
            guard let result = try? await producer.result(for: workflow), !Task.isCancelled else { continue }
            try? store.save(result, for: workflow.id)
        }
        submitRefresh(store)
    }
}
