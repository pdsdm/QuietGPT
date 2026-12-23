import Foundation

nonisolated struct SourceCheck {
    private var checksClaims = true
    private let sourceNumbers: Set<String>
    private let sourceValues: [Double]
    private let sourceAmounts: [Double]
    private let sourceCoefficients: Set<Double>
    private let sourceSentences: [(text: String, words: Set<String>)]

    private static let claims = [
        #"\b(primer|primera|primero|first|premier|premiere|erste|erster|erstes)\b"#,
        #"\boriginal"#,
        #"\b(record|records)\b"#,
        #"\b(unico|unica|only|unic|seul|seule|einzige|einziger)\b"#,
        #"\b(nunca|jamas|never|mai|jamais|niemals)\b"#,
    ]

    init(sources: String, question: String, now: Date = .now, calendar: Calendar = .current) {
        let today = calendar.dateComponents([.year, .month, .day], from: now)
        let known = sources + "\n" + question + "\n" + [today.year, today.month, today.day].compactMap { $0.map(String.init) }.joined(separator: "\n")
        let found = known.components(separatedBy: "\n---\n").flatMap { part in
            let comma = Separator.usesComma(part)
            return SourceNumber.all(in: part, comma: comma, language: comma ? "es" : "en", scales: SourceNumber.headerScales(in: part))
        }
        let plain = found.filter(\.isPlain)
        sourceNumbers = Set(plain.map(\.key))
        sourceValues = Set(plain.map(\.key)).compactMap(Double.init)
        sourceAmounts = Set(found.flatMap(\.amounts)).sorted()
        sourceCoefficients = Set(found.flatMap(\.coefficients))
        sourceSentences = Self.sentences(in: sources.replacingOccurrences(of: "\n", with: ". ")).map { ($0, Self.words(in: $0)) }
    }

    func withoutClaims() -> SourceCheck {
        var copy = self
        copy.checksClaims = false
        return copy
    }

    func checked(_ answer: String) -> String {
        var kept: [String] = []
        var fenced = false
        var removed = false
        let style = Style(answer)
        for line in answer.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") {
                fenced.toggle()
                kept.append(line)
                continue
            }
            if fenced || trimmed.isEmpty || trimmed.hasPrefix("#") {
                kept.append(line)
                continue
            }
            if trimmed.hasPrefix("|") {
                if supports(trimmed, style: style) { kept.append(line) } else { removed = true }
                continue
            }
            let marker = line.range(of: #"^\s*(?:[-*•]|\d+[.)]|>)\s+"#, options: .regularExpression).map { String(line[$0]) } ?? ""
            let body = String(line.dropFirst(marker.count))
            let sentences = Self.sentences(in: body)
            let good = sentences.compactMap { repaired($0, style: style) }
            if good != sentences { removed = true }
            if !good.isEmpty { kept.append(marker + good.joined(separator: " ")) }
        }
        guard removed else { return answer }
        let result = kept.joined(separator: "\n")
            .replacingOccurrences(of: #"\n{3,}"#, with: "\n\n", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let hasText = result.components(separatedBy: "\n").contains { line in
            !line.hasPrefix("#") && !line.hasPrefix("|") && line.contains(where: \.isLetter)
        }
        return hasText ? result : answer + "\n\n" + String(localized: "I could not confirm this in the sources.")
    }

    private func repaired(_ sentence: String, style: Style) -> String? {
        if supports(sentence, style: style) { return sentence }
        let short = sentence.replacingOccurrences(of: #"\s*\([^()]*\)"#, with: "", options: .regularExpression)
        if short != sentence, supports(short, style: style), Self.stands(short) { return short }
        var end = short.endIndex
        while let cut = short.range(of: #"[,;]\s"#, options: [.regularExpression, .backwards], range: short.startIndex..<end) {
            end = cut.lowerBound
            let start = String(short[..<end])
            if supports(start, style: style), Self.stands(start) { return start.hasSuffix(".") ? start : start + "." }
        }
        return nil
    }

    private static func stands(_ text: String) -> Bool {
        let first = ToolRouter.normalized(text).split(whereSeparator: { !$0.isLetter }).first.map(String.init) ?? ""
        let openers: Set<String> = ["aunque", "si", "cuando", "tras", "antes", "despues", "segun", "en", "on", "at", "while", "although", "if", "when", "after", "before", "in", "during", "durante"]
        return text.split(separator: " ").count >= 4 && !openers.contains(first) && text.components(separatedBy: "**").count % 2 == 1
    }

    private struct Style {
        let evidence: Bool?
        let language: String

        init(_ answer: String) {
            evidence = Separator.evidence(answer)
            language = WikipediaSearchTool.language(of: answer)
        }
    }

    func supports(_ text: String) -> Bool {
        supports(text, style: Style(text))
    }

    private func supports(_ text: String, style: Style) -> Bool {
        let numbers = SourceNumber.all(in: text, comma: style.evidence, language: style.language)
        let table = text.hasPrefix("|") || numbers.contains { !$0.isPlain }
        guard numbers.allSatisfy({ supports($0, loose: table) }) else { return false }
        let normal = ToolRouter.normalized(text).replacingOccurrences(of: #"[,;:]\s|[()]|\s(?:y|i|and|et|und)\s"#, with: "\u{0}", options: .regularExpression)
        let clauses = normal.components(separatedBy: "\u{0}")
        for claim in checksClaims ? Self.claims : [] {
            guard let clause = clauses.first(where: { $0.range(of: claim, options: .regularExpression) != nil }) else { continue }
            let words = Self.words(in: clause)
            let needed = Int((Double(words.count) * 0.7).rounded(.up))
            let found = sourceSentences.contains { source in
                ToolRouter.normalized(source.text).range(of: claim, options: .regularExpression) != nil && source.words.intersection(words).count >= needed
            }
            if !found { return false }
        }
        return true
    }

    private func hasAmount(_ value: Double, tolerance: Double) -> Bool {
        let low = value * (1 - tolerance), high = value * (1 + tolerance)
        var start = 0, end = sourceAmounts.count
        while start < end {
            let middle = (start + end) / 2
            if sourceAmounts[middle] < low { start = middle + 1 } else { end = middle }
        }
        return start < sourceAmounts.count && sourceAmounts[start] <= high
    }

    private func supports(_ number: SourceNumber, loose: Bool) -> Bool {
        if number.isPlain, sourceNumbers.contains(number.key) { return true }
        if number.amounts.contains(where: { hasAmount($0, tolerance: number.isPlain ? 1e-9 : 0.03) }) { return true }
        guard number.isPlain, let value = Double(number.key) else { return false }
        if loose, !sourceCoefficients.isDisjoint(with: number.coefficients) { return true }
        let large = sourceValues.filter { $0 >= 1000 && !(1000...2100).contains($0) }.prefix(60)
        for a in large {
            for b in large where a > b {
                if value == a - b { return true }
                if value < 1000, abs((a - b) / b * 100 - value) < 0.11 || abs((a - b) / a * 100 - value) < 0.11 { return true }
            }
        }
        return false
    }

    private static func sentences(in text: String) -> [String] {
        text.replacingOccurrences(of: #"(?<=[.!?])(\*{0,2})\s+(?=[*¿¡"«(]*\p{Lu})"#, with: "$1\u{0}", options: .regularExpression)
            .components(separatedBy: "\u{0}").filter { !$0.isEmpty }
    }

    private static func words(in text: String) -> Set<String> {
        Set(ToolRouter.normalized(text).split(whereSeparator: { !$0.isLetter }).filter { $0.count >= 5 }.map { String($0.prefix(6)) })
    }
}
