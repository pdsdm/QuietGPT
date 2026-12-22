import Foundation
import SwiftUI
import Testing
@testable import QuietGPT

struct KeyLanguageTests {
    @Test func eachLanguageHasItsKeys() {
        #expect(KeyLanguage.english.letterRows[1].joined() == "asdfghjkl")
        #expect(KeyLanguage.spanish.letterRows[1].joined() == "asdfghjklñ")
        #expect(KeyLanguage.catalan.letterRows[1].joined() == "asdfghjklç")
        for language in KeyLanguage.allCases {
            #expect(language.letterRows[0].joined() == "qwertyuiop")
            #expect(language.letterRows[2].joined() == "zxcvbnm")
        }
    }

    @Test func eachLanguageHasItsWords() {
        #expect(KeyLanguage.allCases.map(\.spaceTitle) == ["space", "espacio", "espai"])
        #expect(KeyLanguage.allCases.map(\.returnTitle) == ["return", "intro", "retorn"])
        #expect(KeyLanguage.allCases.map(\.identifier) == ["en-US", "es-ES", "ca-ES"])
        #expect(KeyLanguage.allCases.map(\.tag) == ["EN", "ES", "CA"])
        #expect(KeyLanguage.allCases.map(\.currency) == ["$", "€", "€"])
        #expect(KeyLanguage.catalan.textCodes == ["ca", "es"])
    }

    @Test func automaticFollowsTheIPhone() {
        #expect(KeyboardLanguage.automatic.resolved(preferred: ["es-ES", "en-US"]) == .spanish)
        #expect(KeyboardLanguage.automatic.resolved(preferred: ["ca-ES", "es-ES"]) == .catalan)
        #expect(KeyboardLanguage.automatic.resolved(preferred: ["et-EE"]) == .english)
        #expect(KeyboardLanguage.automatic.resolved(preferred: []) == .english)
    }

    @Test func aChosenLanguageIgnoresTheIPhone() {
        #expect(KeyboardLanguage.english.resolved(preferred: ["es-ES"]) == .english)
        #expect(KeyboardLanguage.spanish.resolved(preferred: ["en-US"]) == .spanish)
        #expect(KeyboardLanguage.catalan.resolved(preferred: ["en-US"]) == .catalan)
    }

    @Test func unknownLanguageKeepsTheOtherOptions() throws {
        let data = Data(#"{"autoCapitalize":false,"language":"klingon","topRow":["ask"]}"#.utf8)
        let options = try JSONDecoder().decode(KeyboardOptions.self, from: data)

        #expect(options.language == .automatic)
        #expect(!options.autoCapitalize)
        #expect(options.topRow == ["ask"])
    }

    @Test func savesCatalan() throws {
        var options = KeyboardOptions()
        options.language = .catalan

        let decoded = try JSONDecoder().decode(KeyboardOptions.self, from: JSONEncoder().encode(options))

        #expect(decoded.language == .catalan)
    }

    @Test func drawsChipsAndTiles() {
        for scheme in [ColorScheme.dark, .light] {
            let view = VStack {
                HStack {
                    KeyChip(title: "Kinder", active: true)
                    KeyChip(title: "Shorter")
                }
                StyleTile(title: "Fix", symbol: "pencil")
                    .frame(width: 88)
            }
            .environment(\.colorScheme, scheme)
            let image = ImageRenderer(content: view).uiImage

            #expect(image != nil)
            #expect((image?.size.height ?? 0) >= 32 + StyleTile<FlatInk>.height)
        }
    }
}
