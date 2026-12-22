import Foundation

enum KeyboardText {
    private(set) static var bundle = Bundle.main

    static func use(_ language: KeyLanguage) {
        let path = language.textCodes.lazy.compactMap { Bundle.main.path(forResource: $0, ofType: "lproj") }.first
        bundle = path.flatMap(Bundle.init(path:)) ?? .main
        Rewriter.bundle = bundle
    }

    static func string(_ key: String.LocalizationValue) -> String {
        String(localized: key, bundle: bundle)
    }
}
