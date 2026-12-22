import SwiftUI

struct PressableStyle: ButtonStyle {
    var scale: CGFloat = 0.94

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(Motion.quick, value: configuration.isPressed)
    }
}

struct ShrinkButton: View {
    let title: LocalizedStringKey
    let action: () -> Void

    @Environment(\.palette) private var palette
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var closed = false

    init(_ title: LocalizedStringKey, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    var body: some View {
        Button(action: press) {
            ZStack {
                Capsule()
                    .fill(palette.text)
                    .frame(maxWidth: closed ? 54 : .infinity)
                Text(title)
                    .font(QuietGPTFont.headline)
                    .opacity(closed ? 0 : 1)
                Image(systemName: "checkmark")
                    .font(.system(size: 19, weight: .semibold))
                    .scaleEffect(closed ? 1 : 0.3)
                    .opacity(closed ? 1 : 0)
            }
            .foregroundStyle(palette.background)
            .frame(maxWidth: .infinity)
            .frame(height: 54)
            .contentShape(.capsule)
        }
        .buttonStyle(PressableStyle(scale: 0.97))
        .opacity(isEnabled ? 1 : 0.4)
        .allowsHitTesting(!closed)
    }

    private func press() {
        guard !closed else { return }
        guard !reduceMotion else {
            action()
            return
        }
        withAnimation(.easeInOut(duration: 0.3)) { closed = true }
        Task {
            try? await Task.sleep(for: .milliseconds(430))
            action()
            try? await Task.sleep(for: .milliseconds(260))
            withAnimation(.easeInOut(duration: 0.3)) { closed = false }
        }
    }
}

struct LiquidButton: View {
    let title: LocalizedStringKey
    let action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pressed: (at: Date, from: Double)?

    init(_ title: LocalizedStringKey, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    var body: some View {
        GeometryReader { proxy in
            let aspect = proxy.size.width / max(1, proxy.size.height)
            ZStack {
                MetalTime(interval: nil) { time in
                    MetalBar(kind: .capsule, time: time, wave: wave)
                }
                Text(title)
                    .font(BrandFont.font(.body, weight: .semibold))
                    .modifier(OnMetal())
            }
            .contentShape(.capsule)
            .onTapGesture { point in
                press(from: (point.x / proxy.size.width * 2 - 1) * aspect)
            }
        }
        .frame(height: 64)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { action() }
    }

    private var wave: MetalBar.Wave {
        guard let pressed else { return .none }
        let progress = Date.now.timeIntervalSince(pressed.at) / 0.9
        return progress < 1 ? .ripple(progress: progress, from: pressed.from) : .none
    }

    private func press(from point: Double) {
        Haptics.press()
        guard !reduceMotion else {
            action()
            return
        }
        pressed = (.now, point)
        Task {
            try? await Task.sleep(for: .milliseconds(480))
            action()
        }
    }
}

struct AsciiButton: View {
    let title: LocalizedStringKey
    let action: () -> Void

    @Environment(\.palette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pressed: (at: Date, point: CGPoint)?

    private static let cell = CGSize(width: 4.7, height: 7.4)

    init(_ title: LocalizedStringKey, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    var body: some View {
        MetalTime(interval: 1.0 / 24) { time in
            Canvas { context, size in
                draw(&context, size: size, time: time)
            }
        }
        .overlay {
            Text(title)
                .font(QuietGPTFont.headline)
                .foregroundStyle(palette.text)
        }
        .frame(height: 64)
        .contentShape(.capsule)
        .onTapGesture { point in
            pressed = reduceMotion ? nil : (.now, point)
            Haptics.press()
            action()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { action() }
    }

    private func draw(_ context: inout GraphicsContext, size: CGSize, time: Double) {
        let glyphs = AsciiGlyphs.ramp.map { glyph in
            context.resolve(Text(String(glyph)).font(.system(size: 8, weight: .medium, design: .monospaced)).foregroundStyle(palette.text))
        }
        let radius = size.height / 2 - 1
        let wave = pressed.map { Date.now.timeIntervalSince($0.at) / 1.1 }
        for row in 0..<Int(size.height / Self.cell.height + 1) {
            for column in 0..<Int(size.width / Self.cell.width + 1) {
                let x = (Double(column) + 0.5) * Self.cell.width
                let y = (Double(row) + 0.5) * Self.cell.height
                let end = min(size.width - radius - 1, max(radius + 1, x))
                let dx = (x - end) / radius, dy = (y - size.height / 2) / radius
                let q = dx * dx + dy * dy
                guard q <= 0.98 else { continue }
                let z = (1 - q).squareRoot()
                let light = min(1, max(0, -dx * 0.35 - dy * 0.72 + z * 0.35))
                let rim = pow(1 - z, 1.25)
                let sweep = (x - size.width / 2 + (y - size.height / 2) * 0.9 - sin(time * 0.7) * size.width * 0.55) / 26
                let glow = exp(-sweep * sweep)
                var level = 0.10 + rim * (0.35 + 1.1 * light) + glow * (0.12 + 0.4 * rim)
                if let pressed, let wave, wave < 1 {
                    let distance = wave * size.width * 1.2 - hypot(x - pressed.point.x, y - pressed.point.y)
                    level += 0.8 * exp(-pow((distance - 14) / 16, 2)) + 0.35 * exp(-pow((distance - 60) / 12, 2))
                }
                let gap = max((abs(x - size.width / 2) - 92) / 16, (abs(y - size.height / 2) - 9) / 7)
                level *= smooth(0, 1, gap)
                guard level >= 0.07 else { continue }
                level = min(1, level)
                context.opacity = 0.25 + 0.75 * level
                context.draw(glyphs[min(glyphs.count - 1, 1 + Int(level * Double(glyphs.count - 2)))], at: CGPoint(x: x, y: y))
            }
        }
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.palette) private var palette
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(QuietGPTFont.headline)
            .foregroundStyle(palette.background)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(palette.text, in: .capsule)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(isEnabled ? 1 : 0.4)
            .animation(Motion.quick, value: configuration.isPressed)
    }
}

struct QuietButtonStyle: ButtonStyle {
    var color: Color?

    @Environment(\.palette) private var palette

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(QuietGPTFont.callout)
            .foregroundStyle(color ?? palette.text2)
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(.capsule)
            .opacity(configuration.isPressed ? 0.15 : 1)
            .animation(configuration.isPressed ? .easeIn(duration: 0.12) : .easeOut(duration: 0.6), value: configuration.isPressed)
    }
}

struct CircleIconButtonStyle: ButtonStyle {
    var filled = false

    @Environment(\.palette) private var palette

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 19, weight: .regular))
            .foregroundStyle(palette.text)
            .frame(width: 44, height: 44)
            .background(filled ? palette.surface : .clear, in: .circle)
            .contentShape(.circle)
            .scaleEffect(configuration.isPressed ? 0.88 : 1)
            .animation(Motion.quick, value: configuration.isPressed)
    }
}
