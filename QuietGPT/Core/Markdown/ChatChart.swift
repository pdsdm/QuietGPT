import Foundation

nonisolated struct ChatChart: Equatable {
    enum Kind: String, Equatable {
        case bar
        case line
        case pie
    }

    struct Series: Equatable, Identifiable {
        let name: String
        let values: [Double]

        var id: String { name }
    }

    let type: Kind
    let title: String
    let unit: String?
    let labels: [String]
    let series: [Series]
    let note: String?

    static func parse(_ text: String) -> Self? {
        guard text.utf8.count <= 12_000,
              let wire = try? JSONDecoder().decode(Wire.self, from: Data(text.utf8)),
              let type = kind(wire.type),
              let resolved = resolvedSeries(wire)
        else { return nil }
        let chart = Self(type: type, title: wire.title, unit: wire.unit, labels: wire.labels, series: resolved, note: wire.note)
        guard valid(chart.title, max: 120),
              labelCounts(for: type).contains(chart.labels.count),
              chart.labels.allSatisfy({ valid($0, max: 40) }),
              Set(chart.labels).count == chart.labels.count,
              seriesCounts(for: type).contains(chart.series.count),
              Set(chart.series.map(\.name)).count == chart.series.count,
              chart.series.allSatisfy({ series in
                  valid(series.name, max: 60) &&
                  series.values.count == chart.labels.count &&
                  series.values.allSatisfy { $0.isFinite && abs($0) <= 1e15 }
              }),
              type != .pie || pieValues(chart.series.flatMap(\.values)),
              (chart.unit?.count ?? 0) <= 32,
              (chart.note?.count ?? 0) <= 240
        else { return nil }
        return chart
    }

    static func withoutBrokenBlocks(_ answer: String) -> String {
        var result = answer
        var start = result.startIndex
        while let open = result.range(of: "```chart", range: start..<result.endIndex) {
            let close = result.range(of: "```", range: open.upperBound..<result.endIndex)
            let body = String(result[open.upperBound..<(close?.lowerBound ?? result.endIndex)])
            if close != nil, parse(body) != nil {
                start = close?.upperBound ?? result.endIndex
                continue
            }
            let offset = result.distance(from: result.startIndex, to: open.lowerBound)
            result.removeSubrange(open.lowerBound..<(close?.upperBound ?? result.endIndex))
            start = result.index(result.startIndex, offsetBy: offset)
        }
        return result.replacingOccurrences(of: #"\n{3,}"#, with: "\n\n", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func block(fromTableIn answer: String) -> String? {
        let tables = MarkdownBlocks.parse(answer).filter { $0.kind == .table }
        guard tables.count == 1, let rows = tables.first?.text.components(separatedBy: "\n"), rows.count >= 4, MarkdownBlocks.isDivider(rows[1]) else { return nil }
        let header = MarkdownBlocks.cells(rows[0]).map(plain)
        let body = rows.dropFirst(2).map { MarkdownBlocks.cells($0).map(plain) }
        guard header.count == 2, body.allSatisfy({ $0.count == 2 }) else { return nil }
        let labels = body.map { $0[0] }
        let values = body.compactMap { number($0[1]) }
        guard values.count == labels.count else { return nil }
        let years = labels.allSatisfy { $0.count == 4 && Int($0) != nil }
        let chart: [String: Any] = [
            "type": years && labels.count > 2 ? "line" : "bar",
            "title": header[1],
            "labels": labels,
            "series": [["name": header[1], "values": values] as [String: Any]],
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: chart, options: [.sortedKeys, .withoutEscapingSlashes]) else { return nil }
        let text = String(decoding: data, as: UTF8.self)
        return parse(text) == nil ? nil : "```chart\n\(text)\n```"
    }

    private static func plain(_ cell: String) -> String {
        cell.replacingOccurrences(of: "**", with: "").trimmingCharacters(in: .whitespaces)
    }

    static func number(_ cell: String) -> Double? {
        let text = String(cell.filter { !$0.isWhitespace && $0 != "\u{202F}" && $0 != "\u{00A0}" })
        if text.range(of: #"^-?\d{1,3}([.,]\d{3})+$"#, options: .regularExpression) != nil {
            let separators = Set(text.filter { $0 == "." || $0 == "," })
            guard separators.count == 1 else { return nil }
            return Double(text.filter { $0 != "." && $0 != "," })
        }
        guard text.range(of: #"^-?\d+([.,]\d+)?$"#, options: .regularExpression) != nil else { return nil }
        return Double(text.replacingOccurrences(of: ",", with: "."))
    }

    private static func valid(_ text: String, max: Int) -> Bool {
        text.count <= max && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private static func kind(_ text: String) -> Kind? {
        switch text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "bar", "column": .bar
        case "line", "area": .line
        case "pie": .pie
        default: nil
        }
    }

    private static func labelCounts(for kind: Kind) -> ClosedRange<Int> {
        switch kind {
        case .bar: 1...24
        case .line: 2...80
        case .pie: 2...8
        }
    }

    private static func seriesCounts(for kind: Kind) -> ClosedRange<Int> {
        kind == .pie ? 1...1 : 1...4
    }

    private static func pieValues(_ values: [Double]) -> Bool {
        values.allSatisfy { $0 >= 0 } && values.reduce(0, +) > 0
    }

    private static func resolvedSeries(_ wire: Wire) -> [Series]? {
        let entries: [Wire.Entry]
        if let series = wire.series ?? wire.data {
            entries = series
        } else if let values = wire.values {
            entries = [Wire.Entry(name: nil, values: values)]
        } else {
            return nil
        }
        var result: [Series] = []
        for entry in entries {
            let given = (entry.name ?? entry.category)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let name = given.isEmpty ? (entries.count == 1 ? wire.title : "") : given
            let values = entry.values.compactMap(numberValue)
            guard values.count == entry.values.count else { return nil }
            result.append(Series(name: name, values: values))
        }
        return result
    }

    private static func numberValue(_ cell: WireCell) -> Double? {
        switch cell {
        case .number(let value): value
        case .text(let text): parseNumber(text)
        }
    }

    private static func parseNumber(_ text: String) -> Double? {
        var digits = text.filter { !$0.isWhitespace }
        let commas = digits.filter { $0 == "," }.count
        if let lastComma = digits.lastIndex(of: ","), let lastDot = digits.lastIndex(of: ".") {
            digits = lastComma > lastDot
                ? digits.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: ".")
                : digits.replacingOccurrences(of: ",", with: "")
        } else if commas == 1 {
            digits = digits.replacingOccurrences(of: ",", with: ".")
        } else {
            digits = digits.replacingOccurrences(of: ",", with: "")
        }
        guard let value = Double(digits), value.isFinite else { return nil }
        return value
    }
}

private nonisolated struct Wire: Decodable {
    struct Entry: Decodable {
        let name: String?
        var category: String?
        let values: [WireCell]
    }

    let type: String
    let title: String
    let unit: String?
    let labels: [String]
    let series: [Entry]?
    let data: [Entry]?
    let values: [WireCell]?
    let note: String?
}

private nonisolated enum WireCell: Decodable {
    case number(Double)
    case text(String)

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let number = try? container.decode(Double.self) {
            self = .number(number)
        } else {
            self = .text(try container.decode(String.self))
        }
    }
}
