import Foundation

public enum UIApplication {
    public static let willEnterForegroundNotification = Notification.Name("bench.foreground")
    public static let didEnterBackgroundNotification = Notification.Name("bench.background")
    public static let didReceiveMemoryWarningNotification = Notification.Name("bench.memory")
}
