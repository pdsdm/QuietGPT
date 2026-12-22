import SwiftUI

enum KeyboardInk {
    static let touch = Color.black.opacity(0.011)

    static func outline(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(white: 117 / 255) : .black.opacity(0.13)
    }
}

struct KeyChip<Fill: View>: View {
    let title: String
    var active = false
    var height: CGFloat = 32
    var ink: Color?
    @ViewBuilder var fill: Fill

    @Environment(\.colorScheme) private var scheme

    private var style: KeyStyle { .current(scheme) }

    var body: some View {
        Text(title)
            .font(BrandFont.font(size: 15, weight: .medium))
            .foregroundStyle(active ? ink ?? Color(style.background) : Color(style.text))
            .shadow(color: .black.opacity(active && ink != nil ? 0.9 : 0), radius: 3)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 14)
            .frame(height: height)
            .background {
                if active {
                    fill.clipShape(.capsule)
                } else {
                    Capsule().fill(KeyboardInk.touch)
                }
            }
            .overlay {
                if !active {
                    Capsule().strokeBorder(KeyboardInk.outline(scheme), lineWidth: 1.5)
                }
            }
    }
}

extension KeyChip where Fill == FlatInk {
    init(title: String, active: Bool = false, height: CGFloat = 32) {
        self.init(title: title, active: active, height: height) { FlatInk() }
    }
}

struct FlatInk: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Rectangle().fill(Color(KeyStyle.current(scheme).text))
    }
}
