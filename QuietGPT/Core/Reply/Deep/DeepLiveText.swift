import Foundation
import os

nonisolated final class DeepLiveText: Sendable {
    private struct State {
        var attempt = 0
        var isRight = false
        var shownAttempt: Int?
        var longest = 0
    }

    private let language: String
    private let yield: @Sendable (String) -> Void
    private let state = OSAllocatedUnfairLock(initialState: State())

    init(language: String, yield: @escaping @Sendable (String) -> Void) {
        self.language = language
        self.yield = yield
    }

    func begin(attempt: Int) {
        state.withLock {
            $0.attempt = attempt
            $0.isRight = false
        }
    }

    func show(_ text: String) {
        guard !text.isEmpty else { return }
        let isShown = state.withLock { state in
            if let shown = state.shownAttempt, shown != state.attempt { return false }
            if !state.isRight {
                guard TextLanguage.letters(in: text) >= TextLanguage.settledLetters, !TextLanguage.differs(text, from: language) else { return false }
                state.isRight = true
            }
            guard text.count >= state.longest else { return false }
            state.shownAttempt = state.attempt
            state.longest = text.count
            return true
        }
        if isShown { yield(text) }
    }
}
