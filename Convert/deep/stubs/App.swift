import Foundation

enum MessageRole: String, Codable {
    case user
    case assistant
}

nonisolated enum LivePhoneData {
    static let shared = MockPhoneData()
}

enum StyleStore {
    enum Language {
        case automatic
        case spanish
        case english
        case catalan
    }

    struct Options {
        var language = Language.automatic
    }

    static let options = Options()
}
