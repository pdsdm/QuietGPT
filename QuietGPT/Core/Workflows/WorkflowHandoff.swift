import Foundation
import Observation
import UserNotifications

@MainActor
@Observable
final class WorkflowHandoff {
    struct Request: Equatable {
        let id: UUID
        var useSaved = true
    }

    static let shared = WorkflowHandoff()

    private(set) var pending: Request?

    func submit(_ request: Request) {
        pending = request
    }

    func take(unlocked: Bool) -> Request? {
        guard unlocked, let request = pending else { return nil }
        pending = nil
        return request
    }

    func clear() {
        pending = nil
    }
}

nonisolated final class WorkflowNotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    static let shared = WorkflowNotificationDelegate()

    static func workflowID(in userInfo: [AnyHashable: Any]) -> UUID? {
        (userInfo["workflow"] as? String).flatMap(UUID.init(uuidString:))
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification, withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list, .sound])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler completionHandler: @escaping () -> Void) {
        let id = response.actionIdentifier == UNNotificationDefaultActionIdentifier ? Self.workflowID(in: response.notification.request.content.userInfo) : nil
        nonisolated(unsafe) let done = completionHandler
        Task { @MainActor in
            if let id { WorkflowHandoff.shared.submit(WorkflowHandoff.Request(id: id)) }
            done()
        }
    }
}
