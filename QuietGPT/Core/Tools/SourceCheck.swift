import Foundation

nonisolated struct SourceCheck {
    private let sourceNumbers: Set<String>
    private let sourceValues: [Double]
    private let sourceSentences: [(text: String, words: Set<String>)]

    private static let numberPattern = #"\d{1,3}(?:[ \u00A0\u202F\u2009.,]\d{3})+(?!\d)|\d+(?:[.,]\d+)?"#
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
        let numbers = Self.numbers(in: known).map(\.key)
        sourceNumbers = Set(numbers)
        sourceValues = Set(numbers).compactMap(Double.init)
        sourceSentences = Self.sentences(in: sources.replacingOccurrences(of: "\n", with: ". ")).map { ($0, Self.words(in: $0)) }
    }

    func checked(_ answer: String) -> String {
        var kept: [String] = []
        var fenced = false
        var removed = false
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
                if supports(trimmed) { kept.append(line) } else { removed = true }
                continue
            }
            let marker = line.range(of: #"^\s*(?:[-*•]|\d+[.)]|>)\s+"#, options: .regularExpression).map { String(line[$0]) } ?? ""
            let body = String(line.dropFirst(marker.count))
            let sentences = Self.sentences(in: body)
            let good = sentences.compactMap(repaired)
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

    private func repaired(_ sentence: String) -> String? {
        if supports(sentence) { return sentence }
        let short = sentence.replacingOccurrences(of: #"\s*\([^()]*\)"#, with: "", options: .regularExpression)
        if short != sentence, supports(short), Self.stands(short) { return short }
        var end = short.endIndex
        while let cut = short.range(of: #"[,;]\s"#, options: [.regularExpression, .backwards], range: short.startIndex..<end) {
            end = cut.lowerBound
            let start = String(short[..<end])
            if supports(start), Self.stands(start) { return start + "." }
        }
        return nil
    }

    private static func stands(_ text: String) -> Bool {
        let first = ToolRouter.normalized(text).split(whereSeparator: { !$0.isLetter }).first.map(String.init) ?? ""
        let openers: Set<String> = ["aunque", "si", "cuando", "tras", "antes", "despues", "segun", "en", "while", "although", "if", "when", "after", "before", "in", "during", "durante"]
        return text.split(separator: " ").count >= 4 && !openers.contains(first) && text.components(separatedBy: "**").count % 2 == 1
    }

    func supports(_ text: String) -> Bool {
        let numbers = Self.numbers(in: text)
        guard numbers.allSatisfy({ supports($0) }) else { return false }
        let normal = ToolRouter.normalized(text).replacingOccurrences(of: #"[,;:]\s|[()]|\s(?:y|i|and|et|und)\s"#, with: "\u{0}", options: .regularExpression)
        let clauses = normal.components(separatedBy: "\u{0}")
        for claim in Self.claims {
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

    private func supports(_ number: (key: String, scale: Double)) -> Bool {
        if number.scale == 1, sourceNumbers.contains(number.key) { return true }
        guard let value = Double(number.key) else { return false }
        if number.scale > 1 {
            let full = value * number.scale
            return sourceNumbers.contains(number.key) || sourceValues.contains { abs($0 - full) <= full * 0.03 }
        }
        let large = sourceValues.filter { $0 >= 1000 && !(1000...2100).contains($0) }.prefix(60)
        for a in large {
            for b in large where a > b {
                if value == a - b { return true }
                if value < 1000, abs((a - b) / b * 100 - value) < 0.11 || abs((a - b) / a * 100 - value) < 0.11 { return true }
            }
        }
        return false
    }

    static func numbers(in text: String) -> [(key: String, scale: Double)] {
        guard let regex = try? NSRegularExpression(pattern: numberPattern) else { return [] }
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { match in
            guard let range = Range(match.range, in: text) else { return nil }
            var key = String(text[range])
            if key.range(of: #"^\d{1,3}(?:[^\d]\d{3})+$"#, options: .regularExpression) != nil {
                key.removeAll { !$0.isNumber }
            } else {
                key = key.replacingOccurrences(of: ",", with: ".")
            }
            let after = ToolRouter.normalized(String(text[range.upperBound...].prefix(14)))
            let scale: Double = after.range(of: #"^[\s*]*mil+i?on"#, options: .regularExpression) != nil ? 1_000_000 : 1
            return (key, scale)
        }
    }

    private static func sentences(in text: String) -> [String] {
        text.replacingOccurrences(of: #"(?<=[.!?])(\*{0,2})\s+(?=[*¿¡"«(]*\p{Lu})"#, with: "$1\u{0}", options: .regularExpression)
            .components(separatedBy: "\u{0}").filter { !$0.isEmpty }
    }

    private static func words(in text: String) -> Set<String> {
        Set(ToolRouter.normalized(text).split(whereSeparator: { !$0.isLetter }).filter { $0.count >= 5 }.map { String($0.prefix(6)) })
    }
}
