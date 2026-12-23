import Foundation

public struct UIBackgroundTaskIdentifier: Equatable, Sendable {
    public static let invalid = UIBackgroundTaskIdentifier()
}

@MainActor
public final class UIApplication {
    public enum State {
        case active
        case inactive
        case background
    }

    public static let shared = UIApplication()
    public let applicationState = State.active

    public func beginBackgroundTask(expirationHandler: (@MainActor @Sendable () -> Void)? = nil) -> UIBackgroundTaskIdentifier { .invalid }
    public func endBackgroundTask(_ identifier: UIBackgroundTaskIdentifier) {}

    public nonisolated static let willEnterForegroundNotification = Notification.Name("bench.foreground")
    public nonisolated static let didEnterBackgroundNotification = Notification.Name("bench.background")
    public nonisolated static let didReceiveMemoryWarningNotification = Notification.Name("bench.memory")
}
