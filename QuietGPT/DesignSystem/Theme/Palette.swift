import SwiftUI

struct Palette {
    let background: Color
    let surface: Color
    let line: Color
    let text: Color
    let text2: Color
    let blue: Color
    let danger: Color
    let events: [Color]

    static let dark = Palette(
        background: Color(hex: 0x000000),
        surface: Color(hex: 0x161616),
        line: Color(hex: 0x2A2A2A),
        text: Color(hex: 0xFFFFFF),
        text2: Color(hex: 0xA3A3A3),
        blue: Color(hex: 0x3D9BFF),
        danger: Color(hex: 0xFF8A80),
        events: [0xFFFFFF, 0x3D9BFF, 0x5FD08A, 0xFFC24D, 0xFF8A80, 0xC29BFF].map { Color(hex: $0) }
    )

    static let light = Palette(
        background: Color(hex: 0xFFFFFF),
        surface: Color(hex: 0xEFEFEF),
        line: Color(hex: 0xE2E2E2),
        text: Color(hex: 0x0A0A0A),
        text2: Color(hex: 0x5C5C5C),
        blue: Color(hex: 0x0062D1),
        danger: Color(hex: 0xC8372D),
        events: [0x0A0A0A, 0x0062D1, 0x1B7F45, 0x955800, 0xC8372D, 0x7444C8].map { Color(hex: $0) }
    )

    static func forScheme(_ scheme: ColorScheme) -> Palette {
        scheme == .light ? .light : .dark
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: 1
        )
    }
}

extension EnvironmentValues {
    @Entry var palette: Palette = .dark
}
