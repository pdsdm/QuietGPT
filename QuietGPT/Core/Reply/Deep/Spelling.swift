import Foundation
import UIKit

nonisolated enum Spelling {
    private static let slang = [
        "ke": "que", "k": "que", "q": "que", "qe": "que", "xq": "por qué", "pq": "por qué", "xk": "por qué", "porke": "por qué", "komo": "cómo", "kien": "quién", "kienes": "quiénes",
        "kual": "cuál", "kuando": "cuándo", "kuanto": "cuánto", "kuanta": "cuánta", "kuantos": "cuántos", "kuantas": "cuántas", "cuanta": "cuánta", "donde": "dónde", "tb": "también", "xfa": "por favor",
    ]

    private static let vocabulary: [String: String] = Dictionary(uniqueKeysWithValues: [
        "gente", "vive", "viven", "vivir", "población", "habitantes", "gráfico", "gráfica", "evolución", "inflación", "desempleo", "paro", "salario", "vivienda", "alquiler", "precio", "energía", "emisiones",
        "temperatura", "esperanza", "vida", "muertes", "nacimientos", "natalidad", "turistas", "deuda", "pobreza", "diferencia", "significa", "funciona", "funcionan", "historia", "noticias", "guerra", "inventó",
        "descubrió", "escribió", "murió", "nació", "ganó", "pintó", "fotosíntesis", "célula", "vacuna", "vacunas", "virus", "bacteria", "huesos", "corazón", "cerebro", "sangre", "animales", "planeta", "planetas",
        "hacer", "hace", "hizo", "hay", "había", "conviene", "comprar", "ciudad", "país", "países", "gobierno", "presidente", "economía", "filosofía", "naturaleza", "volcán", "volcanes", "terremoto", "lluvia", "cielo",
    ].map { (DeepIntent.plain($0), $0) })

    static func isSlang(_ prompt: String) -> Bool {
        prompt.matches(of: /\p{L}+/).contains { ["ke", "k", "xq", "xk", "porke", "komo", "kien", "kienes", "kual", "kuando", "kuanto", "kuanta", "kuantos", "kuantas"].contains(String($0.output).lowercased()) }
    }

    static func corrected(_ prompt: String) -> String {
        let words = prompt.matches(of: /\p{L}+/)
        let known = Set(words.map { DeepIntent.plain(String($0.output)) })
        let isSpanish = !known.isDisjoint(with: ["de", "la", "el", "los", "las", "en", "es", "un", "una", "y", "por", "se", "tiene", "tienen", "cuantos", "cuantas", "quien", "como", "donde", "ke", "k", "xq", "komo", "kien", "cuanta", "cuanto", "porque"])
        guard isSpanish, prompt.count <= 200 else { return prompt }
        var text = prompt
        for match in words.reversed() {
            let word = DeepIntent.plain(String(match.output))
            let isFirst = match.range.lowerBound == words.first?.range.lowerBound
            let replacement = slang[word] ?? (word == "porque" && isFirst ? "por qué" : vocabulary[word] == nil ? sounds(like: word) : nil)
            guard let replacement = replacement ?? vocabulary[word], replacement != match.output.lowercased() else { continue }
            text.replaceSubrange(match.range, with: match.output.first?.isUppercase == true ? replacement.prefix(1).uppercased() + replacement.dropFirst() : replacement)
        }
        return text
    }

    static func isRough(_ prompt: String) -> Bool {
        let fixed = corrected(prompt)
        return isSlang(prompt) || DeepIntent.plain(fixed) != DeepIntent.plain(prompt)
    }

    @MainActor static func checked(_ text: String, language: String) -> String {
        guard let code = UITextChecker.availableLanguages.first(where: { $0.hasPrefix(language) }) else { return text }
        let checker = UITextChecker()
        var result = text
        for match in text.matches(of: /\p{L}{4,}/).reversed() where match.output.first?.isLowercase == true {
            let word = String(match.output)
            let range = NSRange(location: 0, length: word.utf16.count)
            guard checker.rangeOfMisspelledWord(in: word, range: range, startingAt: 0, wrap: false, language: code).location != NSNotFound,
                  let guess = (checker.guesses(forWordRange: range, in: word, language: code) ?? []).first(where: { sound(DeepIntent.plain($0)) == sound(DeepIntent.plain(word)) }) else { continue }
            result.replaceSubrange(match.range, with: guess)
        }
        return result
    }

    private static let countries: [String: String] = Dictionary(Locale.Region.isoRegions.compactMap { region in
        guard region.identifier.count == 2, let name = Locale(identifier: "es").localizedString(forRegionCode: region.identifier), !name.contains(" "), name.count >= 4 else { return nil }
        return (DeepIntent.plain(name), name)
    }, uniquingKeysWith: { first, _ in first })

    private static func sounds(like word: String) -> String? {
        guard word.count >= 4 else { return nil }
        let sound = sound(word)
        guard countries[word] == nil else { return nil }
        let near = vocabulary.filter { Self.sound($0.key) == sound }
        if near.count == 1 { return near.first?.value }
        let places = countries.filter { Self.sound($0.key) == sound }
        return near.isEmpty && places.count == 1 ? places.first?.value : nil
    }

    static func sound(_ word: String) -> String {
        var text = word
        for (pattern, value) in [
            ("ch", "x"), ("qu(?=[ei])", "k"), ("c(?=[ei])", "s"), ("c", "k"), ("z", "s"), ("g(?=[ei])", "j"), ("v", "b"), ("ll", "y"), ("h", ""), ("n(?=[bp])", "m"), ("(.)\\1+", "$1"),
        ] {
            text = text.replacingOccurrences(of: pattern, with: value, options: .regularExpression)
        }
        return text
    }
}
