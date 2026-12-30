import Foundation

nonisolated enum AnswerCharts {
    private struct Table {
        let lines: Range<Int>
        let rows: [[String]]
        var listed = false
    }

    private static let chartJSON = try! NSRegularExpression(pattern: #"```(?:json|chart)?[ \t]*\n(?=\s*\{\s*"type"\s*:\s*"(?:bar|column|line|area|pie)")"#)
    private static let note = try! NSRegularExpression(pattern: #",\s*"note"\s*:\s*"[^"\n]*""#)
    private static let ordered = try! NSRegularExpression(pattern: #"^((jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec|ene|abr|ago|set|dic|gen|mai|des)\p{L}*\.?( \d{4})?|(19|20)\d\d|(q|t|w|week|semana|setmana|month|mes|day|dia) ?\d{1,2}( \d{4})?)$"#, options: .caseInsensitive)
    private static let counted = try! NSRegularExpression(pattern: #"^(week|semana|setmana|month|mes|day|dia|year|ano|any)\b"#, options: .caseInsensitive)

    static func marked(_ answer: String) -> String {
        chartJSON.stringByReplacingMatches(in: answer, range: NSRange(answer.startIndex..., in: answer), withTemplate: "```chart\n")
    }

    static func finished(_ answer: String, documents: String) -> String {
        let source = marked(answer)
        let known = numbers(in: documents)
        var chart: ChatChart?
        var kept: [String] = []
        var lines = source.components(separatedBy: "\n")
        while let start = lines.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == "```chart" }) {
            let end = lines[(start + 1)...].firstIndex { $0.trimmingCharacters(in: .whitespaces) == "```" } ?? lines.endIndex
            let body = lines[(start + 1)..<end].joined(separator: "\n")
            let plain = note.stringByReplacingMatches(in: body, range: NSRange(body.startIndex..., in: body), withTemplate: "")
            lines.removeSubrange(start..<min(end + 1, lines.endIndex))
            guard chart == nil, let found = ChatChart.parse(plain), holds(found, known) else { continue }
            chart = found
            kept = ["```chart", plain, "```"]
            lines.insert("\u{0}", at: start)
        }
        let tables = tables(in: lines)
        if let chart {
            let place = lines.firstIndex(of: "\u{0}") ?? lines.endIndex
            let values = Set(chart.series.flatMap(\.values))
            let twin = tables.first { Set($0.rows.dropFirst().flatMap { $0.dropFirst().compactMap(number) }).isSuperset(of: values) }
            lines.replaceSubrange(place...place, with: kept)
            if chart.type == .bar, let twin { lines.removeSubrange(moved(twin.lines, after: place, by: kept.count - 1)) }
        } else if let table = tables.count == 1 ? tables.first : tables.isEmpty ? list(in: lines) : nil {
            let title = title(above: table.lines.lowerBound, in: lines)
            if let (block, found) = block(from: table.rows, titled: title?.text ?? (table.listed ? heading(above: table.lines.lowerBound, in: lines) : nil)), holds(found, known) {
                let rows = Array(lines[table.lines])
                lines.replaceSubrange(table.lines, with: [block])
                if let title, title.text == found.title { lines.remove(at: title.line) }
                if found.type == .line { lines += [""] + rows }
            }
        }
        return lines.joined(separator: "\n").replacingOccurrences(of: #"\n{3,}"#, with: "\n\n", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func moved(_ range: Range<Int>, after place: Int, by count: Int) -> Range<Int> {
        range.lowerBound > place ? range.lowerBound + count..<range.upperBound + count : range
    }

    private static func tables(in lines: [String]) -> [Table] {
        var tables: [Table] = []
        var start: Int?
        for index in 0...lines.count {
            let inside = index < lines.count && lines[index].trimmingCharacters(in: .whitespaces).hasPrefix("|")
            if inside {
                start = start ?? index
            } else if let first = start {
                start = nil
                let rows = lines[first..<index].filter { !MarkdownBlocks.isDivider($0) }.map { MarkdownBlocks.cells($0).map(plain) }
                if rows.count > 2, rows[0].count > 1, rows.allSatisfy({ $0.count == rows[0].count }) { tables.append(Table(lines: first..<index, rows: rows)) }
            }
        }
        return tables
    }

    private static func list(in lines: [String]) -> Table? {
        var start: Int?
        for index in 0...lines.count {
            let item = index < lines.count ? lines[index].wholeMatch(of: /\s*[-*•] ([^:]{1,40}):\**\s*([^:]{1,24})/) : nil
            if let item, number(plain(String(item.2))) != nil {
                start = start ?? index
            } else if let first = start {
                start = nil
                guard index - first > 3 else { continue }
                let rows = lines[first..<index].compactMap { $0.wholeMatch(of: /\s*[-*•] ([^:]{1,40}):\**\s*([^:]{1,24})/).map { [plain(String($0.1)), plain(String($0.2))] } }
                let units = Set(rows.map { unit(of: $0[1]) })
                guard units.count == 1 else { continue }
                return Table(lines: first..<index, rows: [["", ""]] + rows, listed: true)
            }
        }
        return nil
    }

    private static func heading(above line: Int, in lines: [String]) -> String? {
        guard let text = lines[..<line].last(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) else { return nil }
        let words = plain(text).trimmingCharacters(in: CharacterSet(charactersIn: ":. "))
        let last = words.components(separatedBy: ", ").last ?? words
        let short = last.replacingOccurrences(of: #" (were|was|are|is|fueron|eran|son|es|van ser|són)$"#, with: "", options: .regularExpression)
        return short.isEmpty || short.count > 90 ? nil : short.prefix(1).uppercased() + short.dropFirst()
    }

    private static func unit(of cell: String) -> String? {
        cell.firstMatch(of: /(€|\$|£|km|kg|kWh|h|min)$/).map { String($0.1) } ?? cell.firstMatch(of: /^(€|\$|£)/).map { String($0.1) }
    }

    private static func block(from rows: [[String]], titled title: String?) -> (String, ChatChart)? {
        let titles = rows[0].map(split)
        let shared = Set(titles.dropFirst().map(\.unit))
        let header = shared.count == 1 ? titles.enumerated().map { $0.offset == 0 ? rows[0][0] : $0.element.name } : rows[0]
        let body = rows.dropFirst().filter { $0[0].range(of: #"^total"#, options: [.regularExpression, .caseInsensitive]) == nil }
        guard body.count > 1 else { return nil }
        let labels = body.map { $0[0] }
        let columns = header.indices.dropFirst().compactMap { index -> (name: String, values: [Double], share: Bool)? in
            let values = body.compactMap { number($0[index]) }
            guard values.count == body.count else { return nil }
            return (header[index], values, header[index].contains("%") || body.allSatisfy { $0[index].hasSuffix("%") })
        }
        let amounts = columns.filter { !$0.share }
        let timed = labels.allSatisfy { matches(ordered, $0) } || (matches(counted, header[0]) && labels.allSatisfy { Int($0) != nil })
        var type = "bar"
        var names = timed && labels.count > 6 && labels.allSatisfy { $0.allSatisfy(\.isLetter) } ? labels.map { String($0.prefix(3)) } : labels
        var series: [(String, [Double])] = []
        var heading = title
        var unit = shared.count == 1 ? shared.first ?? nil : nil
        if amounts.count > 1, columns.count == header.count - 1, columns.count == amounts.count, header.dropFirst().allSatisfy({ matches(ordered, $0) }) {
            names = Array(header.dropFirst())
            series = body.indices.map { row in (body[row][0], amounts.map { $0.values[row - body.startIndex] }) }
        } else if amounts.count > 1, timed {
            series = amounts.map { ($0.name, $0.values) }
        } else if let amount = amounts.first ?? columns.first, amounts.count < 2, columns.count == header.count - 1 {
            let parts = split(amount.name)
            unit = unit ?? parts.unit ?? body[body.startIndex].dropFirst().compactMap(Self.unit).first
            heading = title ?? parts.name
            series = [(parts.name.isEmpty ? heading ?? "" : parts.name, amount.values)]
            let whole = columns.first { $0.share }.map { $0.values.reduce(0, +) } ?? 0
            if (98...102).contains(whole), labels.count <= 8 {
                type = "pie"
            } else if timed, labels.count > 2 {
                type = "line"
            }
        }
        guard !series.isEmpty, let heading else { return nil }
        var chart: [String: Any] = ["type": type, "title": String(heading.prefix(120)), "labels": names, "series": series.map { ["name": $0.0, "values": $0.1] as [String: Any] }]
        if let unit { chart["unit"] = unit }
        guard let data = try? JSONSerialization.data(withJSONObject: chart, options: [.sortedKeys, .withoutEscapingSlashes]) else { return nil }
        let text = String(decoding: data, as: UTF8.self)
        return ChatChart.parse(text).map { ("```chart\n\(text)\n```", $0) }
    }

    private static func title(above line: Int, in lines: [String]) -> (text: String, line: Int)? {
        guard let index = lines[..<line].lastIndex(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) else { return nil }
        let text = lines[index].trimmingCharacters(in: .whitespaces)
        guard text.hasPrefix("**") && text.trimmingCharacters(in: CharacterSet(charactersIn: ": ")).hasSuffix("**") || text.hasPrefix("#"), text.count <= 90 else { return nil }
        let words = plain(text).trimmingCharacters(in: CharacterSet(charactersIn: "#: "))
        return words.isEmpty ? nil : (words, index)
    }

    private static func split(_ header: String) -> (name: String, unit: String?) {
        guard let match = header.firstMatch(of: /^(.+?)\s*\(([^()]{1,24})\)$/) else { return (header, nil) }
        return (String(match.1), String(match.2))
    }

    private static func plain(_ cell: String) -> String {
        cell.replacingOccurrences(of: "*", with: "").trimmingCharacters(in: .whitespaces)
    }

    private static func number(_ cell: String) -> Double? {
        ChatChart.number(cell.replacingOccurrences(of: #"^[€$£]\s*|\s*(€|\$|£|%|km|kg|kWh|h|min)$"#, with: "", options: .regularExpression))
    }

    private static func matches(_ expression: NSRegularExpression, _ text: String) -> Bool {
        let folded = text.folding(options: .diacriticInsensitive, locale: nil)
        return expression.firstMatch(in: folded, range: NSRange(folded.startIndex..., in: folded)) != nil
    }

    private static func numbers(in text: String) -> Set<Double> {
        Set(text.matches(of: /\d+(?:[.,]\d+)*/).compactMap { ChatChart.number(String($0.0)) })
    }

    private static func holds(_ chart: ChatChart, _ known: Set<Double>) -> Bool {
        chart.series.flatMap(\.values).allSatisfy(known.contains)
    }
}
