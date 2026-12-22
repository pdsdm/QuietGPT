import Testing
@testable import QuietGPT

struct LockTimerTests {
    private let start = ContinuousClock.Instant.now

    @Test(arguments: [
        (LockDelay.immediately, 0, true),
        (LockDelay.oneMinute, 59, false),
        (LockDelay.oneMinute, 60, true),
        (LockDelay.fifteenMinutes, 899, false),
        (LockDelay.fifteenMinutes, 900, true),
    ])
    func locksOnceTheTimeHasPassed(_ delay: LockDelay, _ seconds: Int, _ locks: Bool) {
        var timer = LockTimer()
        timer.leave(at: start)
        let locked = timer.comeBack(at: start.advanced(by: .seconds(seconds)), delay: delay)
        #expect(locked == locks)
        #expect(!timer.isPending)
    }

    @Test func keepsTheFirstTimeItLeft() {
        var timer = LockTimer()
        timer.leave(at: start)
        timer.leave(at: start.advanced(by: .seconds(50)))
        let locked = timer.comeBack(at: start.advanced(by: .seconds(70)), delay: .oneMinute)
        #expect(locked)
    }

    @Test func doesNothingWithoutLeaving() {
        var timer = LockTimer()
        let locked = timer.comeBack(at: start, delay: .immediately)
        #expect(!locked)
    }

    @Test func cyclesThroughTheDelays() {
        #expect(LockDelay.immediately.next == .oneMinute)
        #expect(LockDelay.oneMinute.next == .fifteenMinutes)
        #expect(LockDelay.fifteenMinutes.next == .immediately)
    }
}
