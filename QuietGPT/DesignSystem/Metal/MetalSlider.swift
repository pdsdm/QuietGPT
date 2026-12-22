import SwiftUI

struct MetalSlider: View {
    let title: String
    let done: String
    @Binding var value: Double
    var height: CGFloat = 64
    var holds: Duration = .milliseconds(850)
    var danger = false
    let action: () -> Void

    @Environment(\.palette) private var palette
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var arrived = false
    @State private var finishing = false
    @State private var origin: Double?
    @State private var notch = 0
    @State private var flash = 0.0

    private static let half = 0.72
    private static let notches = [0.35, 0.55, 0.72, 0.85]

    var body: some View {
        GeometryReader { proxy in
            let radius = proxy.size.height / 2
            let travel = max(1, proxy.size.width - 2 * radius * (1 + Self.half))
            ZStack {
                Capsule()
                    .fill(scheme == .light ? palette.surface : Color(hex: 0x101010))
                    .overlay {
                        Capsule()
                            .strokeBorder(.black.opacity(scheme == .light ? 0.16 : 0.9), lineWidth: 5)
                            .blur(radius: 5)
                            .offset(y: 2)
                            .clipShape(.capsule)
                    }
                label(inset: radius * 2 * (0.5 + Self.half))
                SlideMetal(value: value, bright: flash, half: Self.half)
            }
            .contentShape(.capsule)
            .gesture(drag(travel: travel, handle: radius * 2 * (1 + Self.half)))
        }
        .frame(height: height)
        .scaleEffect(arrived || reduceMotion ? 1 : 1 - 0.035 * smooth(0.3, 1, value))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(arrived ? done : title)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { finish() }
        .onDisappear {
            if !finishing { value = 0 }
        }
    }

    private func label(inset: CGFloat) -> some View {
        ZStack {
            if arrived {
                ScrambleText(final: done, active: true)
                    .foregroundStyle(palette.text)
            } else {
                Text(title)
                    .foregroundStyle(danger ? palette.danger : palette.text)
                    .opacity(max(0, 1 - value * 2.1))
                    .padding(.leading, inset)
                    .padding(.trailing, 14)
            }
        }
        .font(QuietGPTFont.headline)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity)
        .padding(.trailing, arrived ? inset * 1.2 : 0)
    }

    private func drag(travel: CGFloat, handle: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { touch in
                guard !finishing else { return }
                if origin == nil {
                    guard touch.startLocation.x <= handle + 24 else { return }
                    origin = value
                    notch = 0
                    Haptics.grab()
                }
                guard let origin else { return }
                let next = min(1, max(0, origin + touch.translation.width / travel))
                value = next
                let passed = Self.notches.filter { next >= $0 }.count
                if passed > notch { Haptics.pull(next) }
                notch = passed
                if next > 0.92 { finish() }
            }
            .onEnded { _ in
                guard origin != nil, !finishing else { return }
                origin = nil
                if value > 0.78 {
                    finish()
                } else {
                    withAnimation(.easeOut(duration: 0.26)) { value = 0 }
                }
            }
    }

    private func finish() {
        guard !finishing else { return }
        finishing = true
        origin = nil
        withAnimation(.easeIn(duration: max(0.08, (1 - value) * 0.42))) {
            value = 1
        } completion: {
            Haptics.arrive()
            flash = 0.4
            withAnimation(Motion.release) { arrived = true }
            withAnimation(.easeOut(duration: 0.5)) { flash = 0 }
            Task {
                try? await Task.sleep(for: holds)
                action()
            }
        }
    }
}

private struct SlideMetal: View, Animatable {
    var value: Double
    var bright: Double
    let half: Double

    nonisolated var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(value, bright) }
        set {
            value = newValue.first
            bright = newValue.second
        }
    }

    var body: some View {
        MetalTime { time in
            MetalBar(kind: .handle, time: time, position: value, half: half, bright: bright, wave: .roll(value))
        }
    }
}

struct MetalToggleStyle: ToggleStyle {
    @Environment(\.palette) private var palette
    @Environment(\.colorScheme) private var scheme
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 12) {
            configuration.label
                .frame(maxWidth: .infinity, alignment: .leading)
            Button {
                Haptics.click()
                withAnimation(.linear(duration: 0.09)) { configuration.isOn.toggle() }
            } label: {
                ToggleMetal(value: configuration.isOn ? 1 : 0)
                    .frame(width: 54, height: 32)
                    .background(configuration.isOn ? palette.text : .clear, in: .capsule)
                    .overlay { Capsule().strokeBorder(palette.line, lineWidth: 1.5).opacity(configuration.isOn ? 0 : 1) }
                    .frame(minHeight: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
        .opacity(isEnabled ? 1 : 0.4)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isToggle)
        .accessibilityValue(configuration.isOn ? "On" : "Off")
    }
}

private struct ToggleMetal: View, Animatable {
    var value: Double

    nonisolated var animatableData: Double {
        get { value }
        set { value = newValue }
    }

    var body: some View {
        MetalBar(kind: .handle, time: 3, position: value, half: 0.3, thickness: 0.8, bright: 1)
    }
}

struct MetalProgress: View {
    let value: Double

    @Environment(\.palette) private var palette

    var body: some View {
        MetalTime { time in
            MetalBar(kind: .progress, time: time, position: value)
        }
        .background(palette.surface, in: .capsule)
        .accessibilityElement()
        .accessibilityValue(value.formatted(.percent.precision(.fractionLength(0))))
    }
}
