import Foundation

@MainActor
public final class UIApplication {
    public enum State {
        case active
        case inactive
        case background
    }

    public static let shared = UIApplication()
    public let applicationState = State.active

    public nonisolated static let willEnterForegroundNotification = Notification.Name("bench.foreground")
    public nonisolated static let didEnterBackgroundNotification = Notification.Name("bench.background")
    public nonisolated static let didReceiveMemoryWarningNotification = Notification.Name("bench.memory")
}
