import SwiftUI

struct Palette {
    let background: Color
    let surface: Color
    let line: Color
    let text: Color
    let text2: Color
    let blue: Color
    let danger: Color

    static let dark = Palette(
        background: Color(hex: 0x000000),
        surface: Color(hex: 0x161616),
        line: Color(hex: 0x2A2A2A),
        text: Color(hex: 0xFFFFFF),
        text2: Color(hex: 0xA3A3A3),
        blue: Color(hex: 0x3D9BFF),
        danger: Color(hex: 0xFF8A80)
    )

    static let light = Palette(
        background: Color(hex: 0xFFFFFF),
        surface: Color(hex: 0xEFEFEF),
        line: Color(hex: 0xE2E2E2),
        text: Color(hex: 0x0A0A0A),
        text2: Color(hex: 0x5C5C5C),
        blue: Color(hex: 0x0062D1),
        danger: Color(hex: 0xC8372D)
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
