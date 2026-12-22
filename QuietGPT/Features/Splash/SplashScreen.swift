import QuartzCore
import SwiftUI

struct SplashScreen: View {
    static let shortDuration: Duration = .seconds(0.6)

    var leaving = false
    var finished: () -> Void = {}

    @Environment(\.palette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var elapsed = 0.0

    var body: some View {
        let pose = SplashPose(at: reduceMotion ? SplashPose.length : elapsed)
        ZStack {
            palette.background.ignoresSafeArea()
            VStack(spacing: 12) {
                MetalLock(finish: .ascii, open: pose.open, turn: pose.turn)
                    .frame(width: 320, height: 320)
                    .offset(y: pose.drop)
                MetalTitle()
                    .frame(height: 74)
                    .padding(.horizontal, 48)
                    .opacity(pose.name)
                    .blur(radius: (1 - pose.name) * 8)
            }
            .opacity(leaving ? 0 : 1)
            .scaleEffect(leaving ? 1.03 : 1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(BrandFont.name)
        .task {
            if reduceMotion {
                try? await Task.sleep(for: Self.shortDuration)
            } else {
                async let lock: Void = MetalLock.prepare(.ascii)
                async let title: Void = MetalTitle.prepare()
                _ = await (lock, title)
                await play()
            }
            if !Task.isCancelled { finished() }
        }
    }

    private func play() async {
        let frames = DisplayFrames()
        defer { frames.stop() }
        for await step in frames.steps {
            let next = elapsed + min(step, 1.0 / 30)
            if elapsed < SplashPose.closed, next >= SplashPose.closed { Haptics.arrive() }
            elapsed = next
            if next >= SplashPose.length { return }
        }
    }
}

nonisolated struct SplashPose: Equatable {
    static let closed = 1.0
    static let length = 2.4

    let open: Double
    let turn: Double
    let drop: Double
    let name: Double

    init(at time: Double) {
        let swing = Self.ease((time - 0.3) / 0.45)
        let fall = min(1, max(0, (time - 0.75) / (Self.closed - 0.75)))
        open = (1 - 0.28 * swing) * (1 - fall * fall)
        turn = -0.8 + 0.38 * Self.ease(time / 0.9)
        let after = max(0, time - Self.closed)
        drop = after > 0 ? 7 * sin(min(1, after / 0.26) * .pi) : 0
        name = Self.ease((time - 1.1) / 0.6)
    }

    private static func ease(_ value: Double) -> Double {
        let x = min(1, max(0, value))
        return x * x * (3 - 2 * x)
    }
}

@MainActor
private final class DisplayFrames: NSObject {
    let steps: AsyncStream<Double>
    private let continuation: AsyncStream<Double>.Continuation
    private var link: CADisplayLink?
    private var last: CFTimeInterval?

    override init() {
        (steps, continuation) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(1))
        super.init()
        let link = CADisplayLink(target: self, selector: #selector(tick))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    @objc private func tick(_ link: CADisplayLink) {
        continuation.yield(last.map { link.timestamp - $0 } ?? 0)
        last = link.timestamp
    }

    func stop() {
        link?.invalidate()
        link = nil
        continuation.finish()
    }
}

#Preview {
    SplashScreen()
}
