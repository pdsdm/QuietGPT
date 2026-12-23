import AppKit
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

@MainActor
public final class UITextChecker {
    public static var availableLanguages: [String] { NSSpellChecker.shared.availableLanguages }

    public init() {}

    public func rangeOfMisspelledWord(in text: String, range: NSRange, startingAt start: Int, wrap: Bool, language: String) -> NSRange {
        NSSpellChecker.shared.checkSpelling(of: text, startingAt: start, language: language, wrap: wrap, inSpellDocumentWithTag: 0, wordCount: nil)
    }

    public func guesses(forWordRange range: NSRange, in text: String, language: String) -> [String]? {
        NSSpellChecker.shared.guesses(forWordRange: range, in: text, language: language, inSpellDocumentWithTag: 0)
    }
}
