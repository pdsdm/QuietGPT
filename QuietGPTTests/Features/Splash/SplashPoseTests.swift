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

    @Test func theLockScreenLeavesTheLockClosedAndStill() {
        let pose = SplashPose(at: SplashPose.settled)

        #expect(pose.open == 0)
        #expect(abs(pose.drop) < 0.0001)
        #expect(abs(pose.turn + 0.42) < 0.0001)
        #expect(pose.turn == SplashPose(at: SplashPose.length).turn)
    }
}
