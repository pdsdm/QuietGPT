import Foundation

nonisolated enum YearSpans {
    struct Span: Equatable {
        let years: ClosedRange<Int>
        let text: String
        var continues = false
    }

    private static let longest = 60
    private static let known = 1900...2100
    private static let year = #"(?<![\d.,])((?:19|20)\d\d)(?![\d]|[.,]\d)"#
    private static let month = #"(?:(?:\p{L}{3,10}\.?|\d{1,2}[./]?)\s*(?:de |del |of )?){0,3}"#
    private static let today = #"(?:now|present|today|current|date|actualidad|actualitat|presente?|present|actual|actualment|actualmente|hoy|avui|ahora|ara|heute|jetzt|aujourd.hui)\b"#
    private static let closed = try? NSRegularExpression(
        pattern: year + #"\s*(?:[-–—/]|\b(?:to|until|till|through|and|a|al|hasta|y|fins al?|i|bis|au|à)\b)\s*(?:(?:the |el |la |l.)?"# + month + #"((?:19|20)\d\d)(?![\d]|[.,]\d)|(\d\d)(?![\d./-])|(?:the |la |l.|el )?("# + today + "))",
        options: .caseInsensitive
    )
    private static let open = try? NSRegularExpression(
        pattern: #"\b(?:since|desde|des de|des del|depuis|seit)\s+(?:the |el |la |l.)?"# + month + year,
        options: .caseInsensitive
    )

    static func asked(in question: String) -> [Int] {
        question.split { !$0.isLetter && !$0.isNumber }.compactMap { $0.count == 4 ? Int($0) : nil }.filter(known.contains)
    }

    static func spans(in text: String, now: Int = Calendar(identifier: .gregorian).component(.year, from: .now)) -> [Span] {
        let whole = text as NSString
        let range = NSRange(location: 0, length: whole.length)
        var found: [(range: NSRange, span: Span)] = []
        func add(_ match: NSTextCheckingResult, from start: Int, to end: Int, continues: Bool) {
            guard start <= end, end - start <= longest else { return }
            found.append((match.range, Span(years: start...end, text: whole.substring(with: match.range).trimmingCharacters(in: .whitespacesAndNewlines), continues: continues)))
        }
        func number(_ match: NSTextCheckingResult, _ group: Int) -> Int? {
            match.range(at: group).location == NSNotFound ? nil : Int(whole.substring(with: match.range(at: group)))
        }
        for match in closed?.matches(in: text, range: range) ?? [] {
            guard let start = number(match, 1) else { continue }
            let end = number(match, 2) ?? number(match, 3).map { start / 100 * 100 + $0 } ?? now
            add(match, from: start, to: end, continues: match.range(at: 4).location != NSNotFound)
        }
        for match in open?.matches(in: text, range: range) ?? [] {
            guard let start = number(match, 1), !found.contains(where: { NSIntersectionRange($0.range, match.range).length > 0 }) else { continue }
            add(match, from: start, to: now, continues: true)
        }
        return found.sorted { $0.range.location < $1.range.location }.map(\.span)
    }

    static func covered(_ years: [Int], in text: String) -> Set<String> {
        guard !years.isEmpty else { return [] }
        let spans = spans(in: text)
        return Set(years.filter { year in spans.contains { $0.years.contains(year) } }.map(String.init))
    }

    static func notes(for years: [Int], in lines: [String]) -> [String] {
        years.flatMap { year in
            lines.compactMap { line in
                spans(in: line).contains { $0.years.contains(year) && $0.years.count > 1 && $0.years.lowerBound != year && ($0.continues || $0.years.upperBound != year) }
                    ? "The year \(year) is in this period: \(line.trimmingCharacters(in: .whitespaces).prefix(160))" : nil
            }
        }
    }

    static func current(in lines: [String]) -> [String] {
        lines.compactMap { line in
            spans(in: line).contains(where: \.continues) ? "This period continues today: \(line.trimmingCharacters(in: .whitespaces).prefix(160))" : nil
        }
    }
}
