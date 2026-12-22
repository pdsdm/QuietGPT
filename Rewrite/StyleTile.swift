import SwiftUI

struct StyleTile<Fill: View>: View {
    static var height: CGFloat { 54 }

    let title: String
    let symbol: String
    var active = false
    var writing = false
    var ink: Color?
    @ViewBuilder var fill: Fill

    @Environment(\.colorScheme) private var scheme

    private var style: KeyStyle { .current(scheme) }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: 18, style: .continuous)
    }

    var body: some View {
        VStack(spacing: 5) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .medium))
                .frame(height: 17)
                .accessibilityHidden(true)
            HStack(spacing: 3) {
                Text(title)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                if writing {
                    Caret(color: active ? ink ?? Color(style.background) : Color(style.text), height: 13)
                }
            }
            .font(BrandFont.font(size: 13, weight: .medium))
        }
        .foregroundStyle(active ? ink ?? Color(style.background) : Color(style.text))
        .shadow(color: .black.opacity(active && ink != nil ? 0.9 : 0), radius: 3)
        .padding(.horizontal, 4)
        .frame(maxWidth: .infinity)
        .frame(height: Self.height)
        .background {
            if active {
                fill.clipShape(shape)
            } else {
                shape.fill(KeyboardInk.touch)
            }
        }
        .overlay {
            if !active {
                shape.strokeBorder(KeyboardInk.outline(scheme), lineWidth: 1.5)
            }
        }
    }
}

extension StyleTile where Fill == FlatInk {
    init(title: String, symbol: String, active: Bool = false, writing: Bool = false) {
        self.init(title: title, symbol: symbol, active: active, writing: writing) { FlatInk() }
    }
}

extension RewriteStyle {
    func symbol(isPerson: Bool = false) -> String {
        isPerson ? "person" : Self.symbols[id] ?? "pencil"
    }

    private static let symbols: [UUID: String] = {
        let names = ["heart", "arrow.down.right.and.arrow.up.left", "arrow.up.left.and.arrow.down.right", "briefcase", "text.badge.checkmark", "globe", "globe"]
        return Dictionary(uniqueKeysWithValues: zip(builtIn.map(\.id), names))
    }()
}

struct Caret: View {
    var color: Color
    var height: CGFloat = 17

    var body: some View {
        Capsule()
            .fill(color)
            .frame(width: 2, height: height)
            .phaseAnimator([1.0, 0.1]) { content, phase in
                content.opacity(phase)
            } animation: { _ in
                .easeInOut(duration: 0.5)
            }
    }
}
