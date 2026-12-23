import Foundation

nonisolated enum DeepPrompt {
    static let sectionTokens = 700
    static let reportTokens = 320
    static let penalty: Float = 1.05
    static let openingTokens = 260
    static let outlineTokens = 160
    static let passageLimit = 3600
    static let briefTokens = 420
    static let explainTokens = 560
    static let briefPassageLimit = 2600
    static let factTokens = 260

    static func system(language: String, now: Date, calendar: Calendar) -> String {
        """
        You are an expert journalist. You write clear, complete articles in \(DeepLanguage.name(language)) for a curious reader.
        Write only flowing paragraphs of three to five sentences. Never use lists, headings, tables or links.
        Explain what happens, why it happens and what it means, with the concrete names, dates and figures of the material.
        Start with the facts at once. Never mention the material, the article or yourself.
        \(dateLine(now, calendar: calendar))
        """
    }

    static func briefSystem(language: String, now: Date, calendar: Calendar) -> String {
        """
        You answer questions in \(DeepLanguage.name(language)) for a reader on a phone. You are brief and concrete, with names, dates and figures.
        Start with the answer at once. Never mention the material, the sources or yourself. Never write headings, tables or links.
        \(dateLine(now, calendar: calendar))
        """
    }

    static func brief(_ question: String, material: String, told: String, language: String) -> String {
        block(material) + """
        Question: \(question)\(known(told))

        Answer in \(DeepLanguage.name(language)) in this form.
        First, two short paragraphs of two or three sentences. The first paragraph answers the question directly. The second paragraph gives the main reason or the context. Give the newest figure first and say its year.
        Then, three bullets that start with "- ". Each bullet has a bold label of one to three words, a colon and one short sentence with a different fact, figure or date.
        Write nothing after the bullets.\(material.isEmpty ? "" : " Write only what the material says.")
        """
    }

    static func fact(_ question: String, material: String, language: String) -> String {
        block(material) + """
        Question: \(question)

        Answer in \(DeepLanguage.name(language)) in this form.
        First, one short sentence in bold with the exact answer.
        Then, two or three bullets that start with "- ". Each bullet has a bold label of one to three words, a colon and one short sentence with a useful fact about the answer.
        Write nothing after the bullets. \(material.isEmpty ? "Write only general knowledge that you are sure of." : "Write only what the material says. If the material does not have the answer, say that in one sentence.")
        """
    }

    static func chart(_ question: String, material: String, hasChart: Bool, language: String) -> String {
        block(material) + """
        Question: \(question)

        Answer in \(DeepLanguage.name(language)) in this form.
        First, one or two short sentences that answer the question with the newest figure and its year.
        Then, two or three bullets that start with "- ". Each bullet has a bold label of one to three words, a colon and one short sentence about how this figure changed or why.
        Write only about the question. Write nothing after the bullets. Write only what the material says.\(hasChart ? " The first lines of the material are the data of the chart that the reader sees. Use those figures first." : "")
        """
    }

    static func explain(_ question: String, material: String, told: String, language: String) -> String {
        let limits = material.isEmpty
            ? "Write only general knowledge that you are sure of. Never write percentages, statistics, recent years, studies, incidents, or names of companies, institutions, products or courses."
            : "Write only what the material says."
        return block(material) + """
        Question: \(question)\(known(told))

        Answer in \(DeepLanguage.name(language)) in this form.
        First, one sentence in bold with the direct answer.
        Then, one short paragraph of two or three sentences with the reason, in plain words.
        Then, four or five bullets that start with "- ". Each bullet has a bold label of one to four words, a colon and one or two short sentences with something useful and different for this reader.
        Write nothing after the bullets. \(limits)
        """
    }

    static func briefNews(_ question: String, material: String, told: String, language: String) -> String {
        block(material) + """
        Question: \(question)\(known(told))

        Answer in \(DeepLanguage.name(language)) in this form.
        First, one short paragraph of two or three sentences about the most important story: what happened, who, where and when.
        Then, one bullet that starts with "- " for each other story. Each bullet has a bold label of one to four words, a colon and one short sentence with what happened.
        Write nothing after the bullets. Write only what the material says.
        """
    }

    private static func known(_ told: String) -> String {
        told.isEmpty ? "" : "\nThe reader already read this: \(ToolHTTP.untrustedText(told.replacingOccurrences(of: "\n", with: " "), limit: 700))\nGive new facts that are not there."
    }

    private static func dateLine(_ now: Date, calendar: Calendar) -> String {
        let line = LFMPrompt.dateLine(now, calendar: calendar)
        return line.range(of: ". ").map { String(line[..<$0.lowerBound]) + "." } ?? line
    }

    static func opening(_ question: String, material: String, language: String) -> String {
        block(material) + """
        Question: \(question)

        Answer the question directly in one paragraph of about 90 words in \(DeepLanguage.name(language)). Give the most important fact first and then the main reason.
        """
    }

    static func outline(_ question: String, material: String, language: String, count: Int, avoiding covered: [String]) -> String {
        let known = covered.isEmpty ? "" : "\nThe reader already knows these parts, so choose other ones: \(covered.prefix(8).joined(separator: "; "))."
        return block(material) + """
        Question: \(question)\(known)

        Write exactly \(count) section titles in \(DeepLanguage.name(language)) for a complete article that answers the question. Each title has three to seven words and covers a different part, such as the causes, how it works, the effects or what comes next. No introduction and no conclusion. Write only the \(count) titles, one on each line, with a number. Write nothing after them.
        """
    }

    static func section(_ title: String, question: String, others: [String], material: String, language: String) -> String {
        let rest = others.isEmpty ? "" : "\nOther sections already explain: \(others.joined(separator: "; ")). Do not repeat them."
        return block(material) + """
        Article: \(question)
        Section to write now: \(title)\(rest)

        Write this section in \(DeepLanguage.name(language)): two short paragraphs, about 120 words in total. Stay on the topic of this section. Take every fact, name and figure from the material, and explain the reasons behind each one in full. End with a concrete fact, never with a summary.
        """
    }

    static func story(_ title: String, date: String, material: String, language: String) -> String {
        block(material) + """
        News story: \(title)\(date.isEmpty ? "" : "\nPublished on \(date). The event can be earlier than this date.")

        Tell this story in \(DeepLanguage.name(language)) in \(storySize(material).words). \(storySize(material).parts) Write only what the material says. Leave out what it does not say.
        """
    }

    static func deeper(_ title: String, material: String, language: String) -> String {
        block(material) + """
        News story: \(title)

        The reader already knows the basic facts of this story. Go deeper in \(DeepLanguage.name(language)) in \(storySize(material).words): the background, earlier events, the reasons, the reactions of the people involved, the consequences and what comes next. Write only what the material says. Leave out what it does not say.
        """
    }

    static func storySize(_ material: String) -> (words: String, parts: String, minimum: Int) {
        let first = "First, what happened, who is involved, where and when."
        return switch material.count {
        case ..<900: ("one short paragraph, about 60 words", first, 15)
        case ..<1700: ("two paragraphs, about 130 words", first + " Then, why it happened and the background.", 25)
        case ..<2600: ("three paragraphs, about 200 words", first + " Then, why it happened and the background. Last, the effects.", 45)
        default: ("four paragraphs, about 280 words", first + " Then, why it happened and the background. Then, the effects and what the people involved say. Last, what comes next.", 45)
        }
    }

    private static func block(_ material: String) -> String {
        material.isEmpty ? "" : "<material>\n\(material)\n</material>\n\n"
    }

    static func titles(in raw: String, count: Int, avoiding covered: [String], question: String) -> [String] {
        let text = LFMPrompt.answer(raw)
        var kept: [String] = []
        var known = covered.map(DeepText.stems)
        for line in text.components(separatedBy: "\n") {
            var title = line.trimmingCharacters(in: .whitespaces)
                .replacingOccurrences(of: #"^(?:[-*•#]+|\d{1,2}\s*[.):-])\s*"#, with: "", options: .regularExpression)
                .replacingOccurrences(of: #"[*_`"“”«»]+"#, with: "", options: .regularExpression)
            title = title.trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: ".:;,")))
            let words = title.split(separator: " ").count
            guard (2...12).contains(words), title.count <= 90, !isFrame(title) else { continue }
            let stems = DeepText.stems(title)
            guard !known.contains(where: { $0 == stems || DeepText.similar($0, stems) >= 0.8 }) else { continue }
            known.append(stems)
            kept.append(title.prefix(1).uppercased() + title.dropFirst())
            if kept.count == count { break }
        }
        return kept
    }

    private static func isFrame(_ title: String) -> Bool {
        ToolRouter.normalized(title).range(of: #"^(introduc|conclusi|resumen|resum\b|summary|sources|fuentes|fonts|einleitung|fazit|here (are|is)|aqui (tienes|estan)|article|articulo|question|pregunta)"#, options: .regularExpression) != nil
    }
}
