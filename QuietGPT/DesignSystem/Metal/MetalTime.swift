import SwiftUI

struct MetalTime<Content: View>: View {
    var interval: Double? = 1.0 / 30
    var paused = false
    @ViewBuilder let content: (_ time: Double) -> Content

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    private static var epoch: Date { MetalEpoch.start }

    var body: some View {
        TimelineView(.animation(minimumInterval: interval, paused: paused || reduceMotion || scenePhase == .background)) { context in
            content(reduceMotion ? 4 : context.date.timeIntervalSince(Self.epoch))
        }
    }
}

enum MetalEpoch {
    static let start = Date.now
}

struct Spring1 {
    var x: Double
    var to: Double
    var v = 0.0
    var response: Double
    var damping: Double

    init(_ x: Double, response: Double, damping: Double) {
        self.x = x
        to = x
        self.response = response
        self.damping = damping
    }

    var settled: Bool { abs(x - to) < 0.0005 && abs(v) < 0.005 }

    mutating func step(_ dt: Double) {
        let w = 2 * Double.pi / response
        let h = dt / 4
        for _ in 0..<4 {
            v += (-w * w * (x - to) - 2 * damping * w * v) * h
            x += v * h
        }
    }

    mutating func stopAtTarget(from previous: Double) {
        guard previous != to, (previous - to) * (x - to) <= 0 else { return }
        x = to
        v = 0
    }
}

func smooth(_ a: Double, _ b: Double, _ t: Double) -> Double {
    let x = min(1, max(0, (t - a) / (b - a)))
    return x * x * (3 - 2 * x)
}

struct MetalBar: View {
    enum Kind: Float {
        case capsule = 2
        case handle = 3
        case progress = 5
    }

    enum Wave {
        case none
        case ripple(progress: Double, from: Double)
        case roll(Double)
        case flow(phase: Double, amount: Double)

        var values: (Float, Float, Float, Float) {
            switch self {
            case .none: (0, 0, 0, 0)
            case .ripple(let progress, let from): (1, Float(progress), 1, Float(from))
            case .roll(let progress): (11, Float(progress), 0, 0)
            case .flow(let phase, let amount): (12, Float(phase), 0, Float(amount))
            }
        }
    }

    let kind: Kind
    var time: Double
    var position = 0.0
    var half = 0.75
    var thickness = 0.84
    var stretch = 0.0
    var bright = 0.0
    var wave = Wave.none

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let m = wave.values
        let second = kind == .capsule ? 0.94 : 0
        let third = kind == .capsule ? 1 : half
        Rectangle()
            .fill(.white)
            .visualEffect { [kind, time, position, thickness, stretch, bright, scheme] content, proxy in
                content.colorEffect(ShaderLibrary.metalBar(
                    .float2(proxy.size),
                    .float(time * 0.45),
                    .float(scheme == .light ? 1 : 0),
                    .float(kind.rawValue),
                    .float4(position, second, third, bright),
                    .float3(0, stretch, thickness),
                    .float4(m.0, m.1, m.2, m.3)
                ))
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

struct MetalSea: View {
    var busy = false
    var edge = 1.2

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        MetalTime { time in
            SeaSurface(time: time * 0.55, busy: busy ? 1 : 0, edge: edge, light: scheme == .light)
                .animation(.easeInOut(duration: 1.4), value: busy)
                .animation(.easeInOut(duration: 0.9), value: edge)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct SeaSurface: View, Animatable {
    var time: Double
    var busy: Double
    var edge: Double
    let light: Bool

    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(busy, edge) }
        set {
            busy = newValue.first
            edge = newValue.second
        }
    }

    var body: some View {
        let amount = (light ? 0.135 : 0.20) * (1 + 0.25 * busy)
        Rectangle()
            .fill(.white)
            .visualEffect { [time, edge, light] content, proxy in
                content.colorEffect(ShaderLibrary.metalSea(
                    .float2(proxy.size), .float(time), .float(light ? 1 : 0), .float(amount), .float(edge)
                ))
            }
    }
}
