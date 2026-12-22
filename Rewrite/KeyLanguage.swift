import Foundation

enum KeyLanguage: String, CaseIterable {
    case english
    case spanish
    case catalan

    var extraKey: String? {
        switch self {
        case .english: nil
        case .spanish: "ñ"
        case .catalan: "ç"
        }
    }

    var letterRows: [[String]] {
        ["qwertyuiop", "asdfghjkl" + (extraKey ?? ""), "zxcvbnm"].map { $0.map(String.init) }
    }

    var identifier: String {
        switch self {
        case .english: "en-US"
        case .spanish: "es-ES"
        case .catalan: "ca-ES"
        }
    }

    var tag: String {
        switch self {
        case .english: "EN"
        case .spanish: "ES"
        case .catalan: "CA"
        }
    }

    var spaceTitle: String {
        switch self {
        case .english: "space"
        case .spanish: "espacio"
        case .catalan: "espai"
        }
    }

    var returnTitle: String {
        switch self {
        case .english: "return"
        case .spanish: "intro"
        case .catalan: "retorn"
        }
    }

    var currency: String { self == .english ? "$" : "€" }

    var otherCurrency: String { self == .english ? "€" : "$" }

    var textCodes: [String] {
        switch self {
        case .english: ["en"]
        case .spanish: ["es"]
        case .catalan: ["ca", "es"]
        }
    }
}

extension KeyboardLanguage {
    func resolved(preferred: [String] = Locale.preferredLanguages) -> KeyLanguage {
        switch self {
        case .english: return .english
        case .spanish: return .spanish
        case .catalan: return .catalan
        case .automatic:
            switch preferred.first.flatMap({ Locale(identifier: $0).language.languageCode?.identifier }) {
            case "es": return .spanish
            case "ca": return .catalan
            default: return .english
            }
        }
    }
}
