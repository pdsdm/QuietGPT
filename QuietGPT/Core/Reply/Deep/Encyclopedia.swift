import Foundation

nonisolated struct Encyclopedia: Sendable {
    typealias Ask = @Sendable (_ system: String, _ prompt: String, _ maxTokens: Int) async -> String

    let fetch: @Sendable (URLRequest) async throws -> (Data, URLResponse)
    let ask: Ask

    func sources(for question: String, language: String) async -> [DeepSource] {
        let wiki = WikipediaSearchTool(fetch: fetch)
        for step in 0..<2 where !Task.isCancelled {
            let title = step == 0 ? Self.named(in: question, language: language) ?? Self.stated(in: question) : await subject(of: question, language: language)
            guard let title, let page = await wiki.page(titled: title, language: language), !WikipediaSearchTool.misses(question, in: [page]) else { continue }
            return [page]
        }
        return []
    }

    static func stated(in question: String) -> String? {
        let pattern = #"(?i)^\W*(?:(?:y|oye|dime|sabes)\s+)*(?:qu[eéè]\s+(?:es|son|era|eran|fue|fueron|significa)|qui[eé]n(?:es)?\s+(?:es|era|fue|fueron)|qui\s+(?:és|era|va ser|fou)|de\s+qu[eé]\s+(?:trata|va)|what\s+(?:is|are|was|were)|who\s+(?:is|was|were))\s+(.{2,60}?)[\s?!.]*$"#
        guard let expression = try? NSRegularExpression(pattern: pattern), let match = expression.firstMatch(in: question, range: NSRange(question.startIndex..., in: question)), let range = Range(match.range(at: 1), in: question) else { return nil }
        let text = withoutArticle(String(question[range]))
        return text.split(separator: " ").count <= 6 && !text.contains(":") ? text : nil
    }

    private func subject(of question: String, language: String) async -> String? {
        let name = DeepLanguage.name(language)
        let raw = await ask(
            "You find the subject of a question. You answer with one to four \(name) words and nothing else.",
            "\(question)\n\nWhat is the main subject of this question? Write only its name in \(name), as a noun, with correct spelling.",
            12
        )
        return Self.subject(raw, question: question)
    }

    static func subject(_ raw: String, question: String) -> String? {
        let first = raw.components(separatedBy: "</think>").first?.components(separatedBy: "\n").first { !$0.trimmingCharacters(in: .whitespaces).isEmpty } ?? ""
        let cut = first.split(whereSeparator: { "(/;,.?!:".contains($0) }).first.map(String.init) ?? ""
        let text = withoutArticle(cut.trimmingCharacters(in: CharacterSet(charactersIn: " *\"'“”«»¿¡_-")))
        guard text.count >= 2, text.split(separator: " ").count <= 6, text.contains(where: \.isLetter), shares(text, with: question) else { return nil }
        return text
    }

    static func shares(_ text: String, with question: String) -> Bool {
        let asked = roots(question)
        return roots(text).contains { root in asked.contains { $0 == root || (root.count >= 4 && Spelling.sound($0) == Spelling.sound(root)) } }
    }

    private static func roots(_ text: String) -> Set<String> {
        Set(DeepIntent.plain(text).split(separator: " ").filter { $0.count >= 3 && !small.contains(String($0)) }.map { String($0.prefix(5)) })
    }

    private static let small: Set<String> = ["que", "por", "los", "las", "del", "con", "una", "uno", "the", "and", "for", "what", "why", "how", "who", "como", "cual", "quien", "cuando", "donde", "para", "mas", "mundo", "world", "hay", "son", "fue", "amb", "els", "les", "dels", "did", "does", "was", "are"]

    private static func withoutArticle(_ text: String) -> String {
        text.replacingOccurrences(of: #"(?i)^(?:(?:el|la|los|las|un|una|els|les|the|an?)\s+|l['’])"#, with: "", options: .regularExpression)
    }

    private static let nouns: [String: [String: String]] = [
        "es": [
            "llueve": "Lluvia", "llover": "Lluvia", "nieva": "Nieve", "bostezamos": "Bostezo", "bostezar": "Bostezo", "ronronean": "Ronroneo", "ronronea": "Ronroneo", "sonamos": "Sueño", "dormimos": "Sueño", "dormir": "Sueño",
            "estornudamos": "Estornudo", "lloramos": "Llanto", "reimos": "Risa", "envejecemos": "Envejecimiento", "sudamos": "Sudoración", "mentir": "Mentira", "roncamos": "Ronquido", "mareas": "Marea",
        ],
        "ca": ["plou": "Pluja", "ploure": "Pluja", "neva": "Neu", "badallem": "Badall", "somiem": "Somni", "dormim": "Son", "dormir": "Son", "plorem": "Plor", "riem": "Riure", "envellim": "Envelliment"],
        "en": ["rain": "Rain", "snow": "Snow", "yawn": "Yawn", "purr": "Purr", "dream": "Dream", "sleep": "Sleep", "sneeze": "Sneeze", "cry": "Crying", "laugh": "Laughter", "age": "Ageing", "lie": "Lie"],
    ]

    static func named(in question: String, language: String) -> String? {
        let words = DeepIntent.plain(question).split(separator: " ").map(String.init)
        guard words.count <= 8 else { return nil }
        return words.lazy.compactMap { nouns[language]?[$0] }.first
    }

    static func answers(to question: String, in source: DeepSource) -> [String] {
        let named = roots(source.title)
        let words = DeepIntent.plain(question).split(separator: " ").map(String.init)
        guard let place = words.firstIndex(where: { $0.hasPrefix("cuant") || $0.hasPrefix("quant") || $0 == "many" }), words.indices.contains(place + 1) else { return [] }
        let counted = String(words[place + 1].prefix(5))
        guard counted.count >= 4, !named.contains(counted) else { return [] }
        let figure = #"\b(\d+|un|una|dos|tres|cuatro|cinco|seis|siete|ocho|nueve|diez|one|two|three|four|five|six|seven|eight|nine|ten|dues|quatre|cinc|sis|set|vuit|nou|deu)\b"#
        return DeepText.sentences(source.text).filter { sentence in
            let text = DeepIntent.plain(sentence)
            return text.count <= 500 && text.range(of: figure + #"( \w+)? "# + counted, options: .regularExpression) != nil
        }.prefix(3).map { $0 }
    }

    static func material(_ sources: [DeepSource], question: String, limit: Int) -> (text: String, urls: [URL]) {
        let share = limit / max(1, sources.count)
        let blocks = sources.map { source -> String in
            var opening = ""
            for line in source.text.components(separatedBy: "\n") where opening.count < share * 2 / 5 {
                opening += (opening.isEmpty ? "" : "\n") + line.prefix(700)
            }
            let rest = DeepSource(title: source.title, url: source.url, date: source.date, text: String(source.text.dropFirst(opening.count)))
            let found = rest.text.count < 80 ? "" : DeepText.passages(for: question, question: question, in: [rest], used: [], limit: max(300, share - opening.count), perSource: 6, prefersAmounts: false).text
            let body = found.components(separatedBy: "\n").dropFirst().joined(separator: "\n")
            let exact = answers(to: question, in: source).filter { !opening.contains($0) && !body.contains($0) }.joined(separator: "\n")
            return [source.title + ":", exact, opening, body].filter { !$0.isEmpty }.joined(separator: "\n")
        }
        return (ToolHTTP.untrustedText(blocks.joined(separator: "\n\n"), limit: limit + 900), sources.map(\.url))
    }
}
