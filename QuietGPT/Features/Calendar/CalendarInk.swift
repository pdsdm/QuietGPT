import SwiftUI

struct CalendarInk: View {
    let color: Color
    let origin: CGPoint
    let width: CGFloat
    let fold: Double
    let live: Bool

    @Environment(\.palette) private var palette
    @Environment(\.colorScheme) private var scheme

    static func strength(_ scheme: ColorScheme) -> Double {
        scheme == .light ? 0.20 : 0.32
    }

    var body: some View {
        let base = palette.background.mix(with: color, by: Self.strength(scheme))
        MetalTime(paused: !live) { time in
            Rectangle()
                .fill(.white)
                .colorEffect(ShaderLibrary.metalInk(
                    .float2(origin), .float(width), .float(time * 0.63), .float(scheme == .light ? 1 : 0),
                    .float(fold), .color(color), .color(base)
                ))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct EventFill: View {
    enum Look {
        case ink
        case still
        case plain
        case past
    }

    let color: Color
    let look: Look
    let origin: CGPoint
    let width: CGFloat
    let fold: Double

    @Environment(\.palette) private var palette
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        switch look {
        case .ink:
            CalendarInk(color: color, origin: origin, width: width, fold: fold, live: true)
        case .still:
            CalendarInk(color: color, origin: origin, width: width, fold: fold, live: false)
        case .plain:
            palette.background.mix(with: color, by: CalendarInk.strength(scheme))
        case .past:
            palette.background.mix(with: color, by: scheme == .light ? 0.13 : 0.22)
        }
    }
}

struct InkWindow: Equatable {
    static let step: CGFloat = 200
    static let most = 40

    var top: CGFloat
    var height: CGFloat

    func shows(_ y: CGFloat, _ length: CGFloat) -> Bool {
        y + length > top - Self.step && y < top + height + Self.step * 2
    }

    func onScreen(_ y: CGFloat, _ length: CGFloat) -> Bool {
        y + length > top && y < top + height + Self.step
    }
}

@Observable
final class ScrollSync {
    var hour: CGFloat?
}

struct SyncedScroll<Content: View>: View {
    let sync: ScrollSync?
    let current: Bool
    let content: (InkWindow) -> Content

    @State private var position: ScrollPosition
    @State private var window: InkWindow
    @State private var offset = Offset()

    private final class Offset {
        var y: CGFloat = 0
        var byHand = false
    }

    private let hourHeight: CGFloat
    private let start: CGFloat

    init(sync: ScrollSync?, current: Bool, hourHeight: CGFloat, start: CGFloat, @ViewBuilder content: @escaping (InkWindow) -> Content) {
        self.sync = sync
        self.current = current
        self.content = content
        self.hourHeight = hourHeight
        self.start = max(0, start)
        let y = max(0, sync?.hour ?? start) * hourHeight
        _position = State(initialValue: ScrollPosition(y: y))
        _window = State(initialValue: InkWindow(top: (y / InkWindow.step).rounded(.down) * InkWindow.step, height: 700))
    }

    var body: some View {
        ScrollView {
            content(window)
        }
        .scrollPosition($position)
        .scrollIndicators(.hidden)
        .onScrollGeometryChange(for: CGFloat.self) { geometry in
            geometry.contentOffset.y + geometry.contentInsets.top
        } action: { _, y in
            offset.y = y
        }
        .onScrollGeometryChange(for: InkWindow.self) { geometry in
            InkWindow(top: ((geometry.contentOffset.y + geometry.contentInsets.top) / InkWindow.step).rounded(.down) * InkWindow.step, height: geometry.containerSize.height)
        } action: { _, value in
            window = value
        }
        .onScrollPhaseChange { _, phase in
            switch phase {
            case .tracking, .interacting:
                offset.byHand = true
            case .idle:
                if offset.byHand, current { sync?.hour = offset.y / hourHeight }
                offset.byHand = false
            default:
                break
            }
        }
        .onChange(of: sync?.hour) { _, hour in
            if !current, let hour { position.scrollTo(y: hour * hourHeight) }
        }
        .onChange(of: hourHeight) { _, height in
            position.scrollTo(y: (sync?.hour ?? start) * height)
        }
        .onAppear {
            position.scrollTo(y: (sync?.hour ?? start) * hourHeight)
            if current, sync?.hour == nil { sync?.hour = start }
        }
    }
}
