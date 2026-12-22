import QuartzCore

@MainActor
final class DisplayFrames: NSObject {
    private let steps: AsyncStream<Double>
    private let continuation: AsyncStream<Double>.Continuation
    private var link: CADisplayLink?
    private var last: CFTimeInterval?

    private override init() {
        (steps, continuation) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(1))
        super.init()
        let link = CADisplayLink(target: self, selector: #selector(tick))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    static func play(from start: Double = 0, to end: Double, update: (Double) -> Void) async {
        let frames = DisplayFrames()
        defer { frames.stop() }
        var elapsed = start
        for await step in frames.steps {
            elapsed += min(step, 1.0 / 30)
            update(min(elapsed, end))
            if elapsed >= end { return }
        }
    }

    @objc private func tick(_ link: CADisplayLink) {
        continuation.yield(last.map { link.timestamp - $0 } ?? 0)
        last = link.timestamp
    }

    private func stop() {
        link?.invalidate()
        link = nil
        continuation.finish()
    }
}
