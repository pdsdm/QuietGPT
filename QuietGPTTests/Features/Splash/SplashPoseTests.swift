import Testing
@testable import QuietGPT

struct SplashPoseTests {
    @Test func theLockClosesOnceAndStaysClosed() {
        let poses = stride(from: 0.0, through: SplashPose.length, by: 1.0 / 60).map { ($0, SplashPose(at: $0)) }

        #expect(poses.first?.1.open == 1)
        #expect(zip(poses, poses.dropFirst()).allSatisfy { $0.1.open >= $1.1.open })
        #expect(poses.filter { $0.0 >= SplashPose.closed }.allSatisfy { $0.1.open == 0 })
        #expect(poses.last?.1.name == 1)
    }

    @Test func theLockOpensFromWhereTheSplashLeavesIt() {
        let end = SplashPose(at: SplashPose.lockedLength)
        let start = UnlockPose(at: 0)
        let poses = stride(from: 0.0, through: UnlockPose.length, by: 1.0 / 60).map(UnlockPose.init)

        #expect(start.open == end.open)
        #expect(abs(start.turn - end.turn) < 0.0001)
        #expect(zip(poses, poses.dropFirst()).allSatisfy { abs($0.open - $1.open) < 0.2 })
        #expect(abs((poses.last?.open ?? 0) - 1) < 0.05)
    }
}
