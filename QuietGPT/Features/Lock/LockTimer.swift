import Foundation

nonisolated enum LockDelay: Int, CaseIterable {
    case immediately = 0
    case oneMinute = 60
    case fifteenMinutes = 900

    var duration: Duration { .seconds(rawValue) }

    var next: LockDelay {
        let all = Self.allCases
        return all[((all.firstIndex(of: self) ?? 0) + 1) % all.count]
    }
}

nonisolated struct LockTimer {
    private(set) var leftAt: ContinuousClock.Instant?

    var isPending: Bool { leftAt != nil }

    mutating func leave(at now: ContinuousClock.Instant = .now) {
        if leftAt == nil {
            leftAt = now
        }
    }

    mutating func comeBack(at now: ContinuousClock.Instant = .now, delay: LockDelay) -> Bool {
        guard let leftAt else { return false }
        self.leftAt = nil
        return leftAt.duration(to: now) >= delay.duration
    }
}
