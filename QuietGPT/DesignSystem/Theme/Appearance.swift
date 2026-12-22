import SwiftUI

enum Appearance: String, CaseIterable, Identifiable {
    case dark
    case light
    case system

    static let key = "appearance"

    var id: String { rawValue }

    var scheme: ColorScheme? {
        switch self {
        case .dark: .dark
        case .light: .light
        case .system: nil
        }
    }

    var title: String {
        switch self {
        case .dark: String(localized: "Dark")
        case .light: String(localized: "Light")
        case .system: String(localized: "Automatic")
        }
    }
}
