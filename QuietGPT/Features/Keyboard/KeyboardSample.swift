import Foundation

enum KeyboardSample {
    static var raw: String { String(localized: "hey!! can u send me the file by tomorow pls") }

    static func result(for style: RewriteStyle, rules: [String]) -> String? {
        guard let index = RewriteStyle.builtIn.firstIndex(where: { $0.id == style.id && $0.prompt == style.prompt }) else { return nil }
        return apply(style.usesRules ? rules : [], to: results[index])
    }

    static func apply(_ rules: [String], to text: String) -> String {
        var result = text
        let presets = rules.compactMap(RulePreset.matching)
        if presets.contains(.noEmoji) {
            result = String(result.filter { !$0.unicodeScalars.contains { $0.properties.isEmojiPresentation } })
                .replacing(/\ {2,}/, with: " ")
                .trimmingCharacters(in: .whitespaces)
        }
        if presets.contains(.noExclamation) {
            result = result.replacingOccurrences(of: "¡", with: "").replacingOccurrences(of: "!", with: ".")
        }
        return result
    }

    private static var results: [String] {
        [
            String(localized: "Hi! Could you send me the file by tomorrow, please? 😊 Thank you so much."),
            String(localized: "Can you send the file by tomorrow?"),
            String(localized: "Hi! I hope all is well. Can you please send me the file by tomorrow, when you have a moment?"),
            String(localized: "Could you please send me the file by tomorrow? Thank you."),
            String(localized: "Hey! Can you send me the file by tomorrow, please?"),
            "Hey! Can you send me the file by tomorrow, please?",
            "¡Hola! ¿Me puedes enviar el archivo mañana, por favor?"
        ]
    }
}

enum RulePreset: CaseIterable, Identifiable {
    case noEmoji
    case noExclamation
    case shortSentences
    case noSlang
    case sayThanks
    case britishSpelling

    var id: Self { self }

    var rule: String {
        switch self {
        case .noEmoji: "Do not use emoji."
        case .noExclamation: "Do not use exclamation marks."
        case .shortSentences: "Use short sentences."
        case .noSlang: "Do not use slang."
        case .sayThanks: "Say thank you at the end."
        case .britishSpelling: "Use British spelling."
        }
    }

    var title: String {
        switch self {
        case .noEmoji: String(localized: "No emoji")
        case .noExclamation: String(localized: "No exclamation marks")
        case .shortSentences: String(localized: "Short sentences")
        case .noSlang: String(localized: "No slang")
        case .sayThanks: String(localized: "Say thanks")
        case .britishSpelling: String(localized: "British spelling")
        }
    }

    var symbol: String {
        switch self {
        case .noEmoji: "face.smiling"
        case .noExclamation: "exclamationmark"
        case .shortSentences: "text.alignleft"
        case .noSlang: "bubble.left"
        case .sayThanks: "heart"
        case .britishSpelling: "globe"
        }
    }

    var before: String {
        switch self {
        case .noEmoji: String(localized: "Thanks 😊")
        case .noExclamation: String(localized: "Hi Ana!")
        case .shortSentences: String(localized: "I think we could")
        case .noSlang: "gonna"
        case .sayThanks: String(localized: "Send it.")
        case .britishSpelling: "color"
        }
    }

    var after: String {
        switch self {
        case .noEmoji: String(localized: "Thanks")
        case .noExclamation: String(localized: "Hi Ana.")
        case .shortSentences: String(localized: "We can")
        case .noSlang: "going to"
        case .sayThanks: String(localized: "Send it. Thank you.")
        case .britishSpelling: "colour"
        }
    }

    static func matching(_ text: String) -> RulePreset? {
        allCases.first { $0.rule.caseInsensitiveCompare(text) == .orderedSame }
    }
}
