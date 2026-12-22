import SwiftUI

final class TabMetal {
    private var left = Spring1(0, response: 0.3, damping: 0.7)
    private var right = Spring1(0, response: 0.3, damping: 0.7)
    private var last: Double?
    private var phase = 0.0
    private var amount = 0.0
    private(set) var settled = false

    struct Shape {
        var position = 0.0
        var half = 0.0
        var stretch = 0.0
        var phase = 0.0
        var amount = 0.0
    }

    func place(at value: Double) {
        left.x = value
        left.to = value
        right.x = value
        right.to = value
    }

    func step(time: Double, to target: Double, count: Int, aspect: Double) -> Shape {
        let dt = min(0.05, max(0, time - (last ?? time)))
        last = time
        if left.to != target {
            let forward = target > (left.x + right.x) / 2
            (right.response, right.damping) = forward ? (0.24, 0.95) : (0.5, 0.9)
            (left.response, left.damping) = forward ? (0.5, 0.9) : (0.24, 0.95)
            left.to = target
            right.to = target
        }
        let l0 = left.x, r0 = right.x
        left.step(dt)
        right.step(dt)
        left.stopAtTarget(from: l0)
        right.stopAtTarget(from: r0)
        settled = left.settled && right.settled
        let cell = aspect * 2 / Double(count)
        let edge = 0.14
        let body = 1 - edge
        let halfCell = cell / 2 - edge
        func center(_ index: Double) -> Double { -aspect + cell * (index + 0.5) }
        let low = max(-aspect + edge, center(left.x) - halfCell)
        let high = min(aspect - edge, center(right.x) + halfCell)
        let half = max(0.02, min(max(0.02, halfCell - body), (high - low) / 2 - body))
        let limit = max(0, aspect - edge - half - body)
        let middle = min(limit, max(-limit, (low + high) / 2))
        let speed = dt > 0 ? ((left.x - l0) + (right.x - r0)) / 2 / max(dt, 0.004) : 0
        amount = max(amount * exp(-dt * 2.6), min(1, abs(speed) * 0.22))
        phase += dt * (5 + amount * 9) * (speed < -0.05 ? -1 : 1)
        let room = 2 * (aspect - 1 - half)
        return Shape(position: room > 0.001 ? (middle + aspect - 1 - half) / room : 0, half: half, stretch: min(1, max(0, (right.x - left.x) * 0.9)), phase: phase, amount: amount)
    }
}

struct MetalTrack: View {
    let target: Double
    let count: Int

    @State private var metal = TabMetal()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            let aspect = proxy.size.width / max(1, proxy.size.height)
            MetalTime(interval: nil) { time in
                let shape = drawn(time: time, aspect: aspect)
                MetalBar(kind: .handle, time: time, position: shape.position, half: shape.half, thickness: 0.86, stretch: shape.stretch, wave: .flow(phase: shape.phase, amount: shape.amount))
                    .modifier(SoftMetal())
            }
        }
    }

    private func drawn(time: Double, aspect: Double) -> TabMetal.Shape {
        if reduceMotion { metal.place(at: target) }
        return metal.step(time: time, to: target, count: count, aspect: aspect)
    }
}

struct MetalTabBar: View {
    struct Item: Identifiable {
        let id: AppTab
        let title: LocalizedStringKey
        let symbol: String
    }

    @Binding var selection: AppTab
    @Binding var compact: Bool

    static let height: CGFloat = 64

    static let items = [
        Item(id: .chat, title: "Chat", symbol: "bubble.left"),
        Item(id: .calendar, title: "Calendar", symbol: "calendar"),
        Item(id: .files, title: "Files", symbol: "folder"),
        Item(id: .keyboard, title: "Keyboard", symbol: "keyboard"),
        Item(id: .settings, title: "Settings", symbol: "gearshape"),
    ]

    @Environment(\.palette) private var palette
    @State private var drag: Double?

    private var index: Int {
        Self.items.firstIndex { $0.id == selection } ?? 0
    }

    var body: some View {
        HStack(spacing: 0) {
            ZStack {
                if compact { small } else { full }
            }
            .frame(maxWidth: compact ? Self.height : .infinity)
            .frame(height: Self.height)
            .background(palette.background, in: .capsule)
            .overlay { Capsule().strokeBorder(palette.line, lineWidth: 1) }
            .clipShape(.capsule)
            Spacer(minLength: 0)
        }
        .animation(Motion.soft, value: compact)
    }

    private var small: some View {
        Button {
            Haptics.press()
            compact = false
        } label: {
            ZStack {
                MetalTime { time in
                    MetalBar(kind: .capsule, time: time)
                        .modifier(SoftMetal())
                }
                Image(systemName: Self.items[index].symbol)
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(palette.text)
            }
            .contentShape(.capsule)
        }
        .buttonStyle(PressableStyle(scale: 0.9))
        .accessibilityLabel("Show the tab bar")
        .transition(.opacity)
    }

    private var full: some View {
        GeometryReader { proxy in
            let current = drag.map { Int($0.rounded()) } ?? index
            ZStack {
                MetalTrack(target: drag ?? Double(index), count: Self.items.count)
                HStack(spacing: 0) {
                    ForEach(Array(Self.items.enumerated()), id: \.element.id) { position, item in
                        Button {
                            selection = item.id
                        } label: {
                            cell(item, lit: position == current)
                        }
                        .buttonStyle(PressableStyle(scale: 0.88))
                        .accessibilityAddTraits(item.id == selection ? .isSelected : [])
                    }
                }
            }
            .simultaneousGesture(
                DragGesture(minimumDistance: 8)
                    .onChanged { touch in
                        let next = min(Double(Self.items.count - 1), max(0, touch.location.x / proxy.size.width * Double(Self.items.count) - 0.5))
                        if let drag, drag.rounded() != next.rounded() { Haptics.tick() }
                        drag = next
                    }
                    .onEnded { _ in
                        if let drag { selection = Self.items[Int(drag.rounded())].id }
                        drag = nil
                    }
            )
        }
        .transition(.opacity)
    }

    private func cell(_ item: Item, lit: Bool) -> some View {
        VStack(spacing: 3) {
            Image(systemName: item.symbol)
                .font(.system(size: 19, weight: .medium))
                .frame(height: 22)
            Text(item.title)
                .font(BrandFont.font(size: 11, weight: .medium))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .foregroundStyle(palette.text2)
        .opacity(lit ? 0 : 1)
        .overlay {
            VStack(spacing: 3) {
                Image(systemName: item.symbol)
                    .font(.system(size: 19, weight: .medium))
                    .frame(height: 22)
                Text(item.title)
                    .font(BrandFont.font(size: 11, weight: .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .foregroundStyle(palette.text)
            .opacity(lit ? 1 : 0)
        }
        .animation(.easeOut(duration: 0.2), value: lit)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(.rect)
    }
}

struct SoftMetal: ViewModifier {
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        content.colorEffect(ShaderLibrary.metalSoft(.float(scheme == .light ? 1 : 0)))
    }
}

struct OnMetal: ViewModifier {
    func body(content: Content) -> some View {
        content
            .foregroundStyle(.white)
            .shadow(color: .black, radius: 1.5)
            .shadow(color: .black.opacity(0.9), radius: 3)
            .shadow(color: .black.opacity(0.7), radius: 6)
    }
}

struct MetalPicker<Value: Hashable>: View {
    let options: [(value: Value, title: String)]
    var symbols: [String] = []
    @Binding var selection: Value

    @Environment(\.palette) private var palette

    private var index: Int {
        options.firstIndex { $0.value == selection } ?? 0
    }

    var body: some View {
        ZStack {
            MetalTrack(target: Double(index), count: options.count)
            HStack(spacing: 0) {
                ForEach(Array(options.enumerated()), id: \.offset) { position, option in
                    Button {
                        Haptics.tick()
                        selection = option.value
                    } label: {
                        HStack(spacing: 7) {
                            if symbols.indices.contains(position) {
                                Image(systemName: symbols[position])
                                    .font(.system(size: 15, weight: .medium))
                                    .accessibilityHidden(true)
                            }
                            Text(option.title)
                        }
                        .foregroundStyle(position == index ? palette.text : palette.text2)
                        .animation(.easeOut(duration: 0.2), value: index)
                        .font(BrandFont.font(.callout, weight: .medium))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(position == index ? .isSelected : [])
                }
            }
        }
        .frame(height: 48)
        .background(palette.background, in: .capsule)
        .overlay { Capsule().strokeBorder(palette.line, lineWidth: 1.5) }
    }
}

private struct TabBarScroll: ViewModifier {
    @Environment(\.tabBarCompact) private var compact

    func body(content: Content) -> some View {
        content.onScrollGeometryChange(for: CGFloat.self) { geometry in
            let bottom = geometry.contentSize.height + geometry.contentInsets.bottom - geometry.containerSize.height
            return min(max(0, geometry.contentOffset.y + geometry.contentInsets.top), max(0, bottom))
        } action: { old, new in
            guard let compact else { return }
            if new < 24 {
                if compact.wrappedValue { compact.wrappedValue = false }
            } else if new - old > 6, new > 90 {
                if !compact.wrappedValue { compact.wrappedValue = true }
            } else if new - old < -10 {
                if compact.wrappedValue { compact.wrappedValue = false }
            }
        }
    }
}

extension EnvironmentValues {
    @Entry var tabBarCompact: Binding<Bool>?
    @Entry var hidesTabBar: Binding<Bool>?
}

extension View {
    func shrinksTabBar() -> some View {
        modifier(TabBarScroll())
    }
}
