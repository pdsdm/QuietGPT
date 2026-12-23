import Foundation

nonisolated enum DeepCharts {
    static func charts(for question: String, language: String, sources: [DeepSource], fetch: @escaping @Sendable (URLRequest) async throws -> (Data, URLResponse) = { try await ToolHTTP.load($0) }) async -> [String] {
        let open = await WorldBank.charts(for: question, language: language, fetch: fetch)
        let used = open.isEmpty ? [] : Set(WorldBank.plan(for: question)?.indicators.map(\.code) ?? [])
        var found = open
        for source in sources where found.count < 3 {
            for chart in charts(inRaw: source.tables.isEmpty ? source.text : source.tables, title: source.title, host: source.host, date: source.date, question: question, language: language) where found.count < 3 {
                guard !found.contains(chart), used.isDisjoint(with: WorldBank.indicators(in: chart)) else { continue }
                found.append(chart)
            }
        }
        return Array(found.prefix(3))
    }

    static func charts(inRaw text: String, title: String, host: String, date: Date? = nil, question: String, language: String) -> [String] {
        guard text.utf8.count <= 400_000 else { return [] }
        let subject = subject(of: question)
        guard !subject.isEmpty else { return [] }
        let note = note(host: host, date: date, language: language)
        let decimalComma = Separator.usesComma(text)
        return SourceTable.all(in: text).compactMap { table in
            chart(table, title: title, note: note, subject: subject, question: question, decimalComma: decimalComma)
        }.reduce(into: []) { found, chart in
            if found.count < 2, !found.contains(chart) { found.append(chart) }
        }
    }

    static func facts(in blocks: [String]) -> String {
        blocks.compactMap { block -> String? in
            guard let chart = ChatChart.parse(block.replacingOccurrences(of: "```chart", with: "").replacingOccurrences(of: "```", with: "")) else { return nil }
            let step = max(1, Int((Double(chart.labels.count) / 7).rounded(.up)))
            let places = chart.labels.indices.filter { $0 % step == 0 || $0 == chart.labels.count - 1 }
            let lines = chart.series.map { series in
                let values = places.map { "\(chart.labels[$0]): \(series.values[$0].formatted(.number.grouping(.never).precision(.fractionLength(0...2)).locale(Locale(identifier: "en_US_POSIX"))))" }.joined(separator: "; ")
                let change = chart.type == .line && series.values.count > 1 ? (series.values[series.values.count - 1] > series.values[0] ? " It is higher at the end than at the start." : " It is lower at the end than at the start.") : ""
                return "\(series.name): \(values).\(change)"
            }
            return ([chart.title + (chart.unit.map { " (\($0))" } ?? "")] + lines).joined(separator: "\n")
        }.joined(separator: "\n")
    }

    static func table(_ block: String, language: String) -> String? {
        guard let chart = ChatChart.parse(block.replacingOccurrences(of: "```chart", with: "").replacingOccurrences(of: "```", with: "")) else { return nil }
        let step = max(1, Int((Double(chart.labels.count) / 12).rounded(.up)))
        var places = chart.labels.indices.filter { (chart.labels.count - 1 - $0) % step == 0 || $0 == 0 }
        if places.count > 2, (places[1] - places[0]) * 2 <= step { places.remove(at: 1) }
        let first = chart.type == .line ? ["es": "Año", "ca": "Any", "fr": "Année", "de": "Jahr"][language] ?? "Year" : " "
        let rows = places.map { place in
            "| " + ([chart.labels[place]] + chart.series.map { $0.values[place].formatted(.number.precision(.fractionLength(0...2)).locale(Locale(identifier: language))) }).joined(separator: " | ") + " |"
        }
        let unit = chart.unit.map { " (\($0))" } ?? ""
        return ["**\(chart.title)\(unit)**", ""].joined(separator: "\n") + "\n" + (["| " + ([first] + chart.series.map(\.name)).joined(separator: " | ") + " |", "|" + String(repeating: "---|", count: chart.series.count + 1)] + rows).joined(separator: "\n") + (chart.note.map { "\n\n*\($0)*" } ?? "")
    }

    static func block(type: String, title: String, unit: String?, labels: [String], series: [(name: String, values: [Double])], note: String?) -> String? {
        struct Item: Encodable {
            let name: String
            let values: [Double]
        }
        struct Chart: Encodable {
            let type: String
            let title: String
            let unit: String?
            let labels: [String]
            let series: [Item]
            let note: String?
        }
        let chart = Chart(type: type, title: title, unit: unit, labels: labels, series: series.map { Item(name: $0.name, values: $0.values) }, note: note)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(chart) else { return nil }
        let text = String(decoding: data, as: UTF8.self)
        return ChatChart.parse(text) == nil || text.contains("```") ? nil : "```chart\n\(text)\n```"
    }

    private static func chart(_ table: SourceTable, title: String, note: String, subject: Set<String>, question: String, decimalComma: Bool) -> String? {
        var rows = table.rows
        rows.removeAll { ["total", "totals", "totales", "sum", "suma"].contains(DeepIntent.plain($0.first ?? "")) }
        guard (3...80).contains(rows.count), let width = table.header?.count ?? rows.first?.count, (2...6).contains(width), rows.allSatisfy({ $0.count == width }) else { return nil }
        let labels = rows.map { $0[0] }
        guard Set(labels.map { $0.lowercased() }).count == labels.count, labels.allSatisfy(isLabel) else { return nil }
        let years = labels.compactMap(year)
        guard years.isEmpty || years.count == labels.count else { return nil }
        let isTime = !years.isEmpty
        guard !isTime || years == years.sorted() || years == years.sorted(by: >), isTime || rows.count <= 24 else { return nil }

        let columns = (1..<width).compactMap { index -> (name: String, unit: String, values: [Double])? in
            guard let column = SourceColumn(rows.map { $0[index] }, decimalComma: decimalComma) else { return nil }
            let head = table.header?[index] ?? ""
            let (name, headUnit) = split(head)
            guard column.unit.isEmpty || headUnit.isEmpty || column.unit == headUnit else { return nil }
            guard !["rank", "ranking", "position", "posicion", "puesto", "year", "ano", "any", "no", "id"].contains(DeepIntent.plain(name)) else { return nil }
            return (name, column.unit.isEmpty ? headUnit : column.unit, column.values)
        }
        let heading = table.heading
        let labelHead = table.header?.first ?? ""
        let matching = columns.filter { !subject.isDisjoint(with: DeepText.stems($0.name)) }
        guard let column = columns.count == 1 ? columns.first : (matching.count == 1 ? matching.first : nil) else { return nil }

        let generic = column.name.isEmpty || ["value", "valor", "values", "valores", "number", "numero", "amount", "cantidad", "total", "data", "datos", "percentage", "porcentaje"].contains(DeepIntent.plain(column.name))
        guard !generic || !heading.isEmpty else { return nil }
        let inside = DeepText.stems([heading, labelHead, column.name].joined(separator: " "))
        let topic = heading.isEmpty ? title : heading
        let around = inside.union(DeepText.stems(labels.joined(separator: " "))).union(DeepText.stems(title))
        guard !subject.isDisjoint(with: inside), subject.intersection(around).count * 3 >= subject.count * 2 else { return nil }
        let asked = WorldBank.places(in: question)
        let covered = Set(WorldBank.places(in: [heading, title, column.name].joined(separator: " ") + " " + labels.joined(separator: ". ")))
        guard asked.allSatisfy(covered.contains) else { return nil }

        let name = generic ? heading : column.name
        let full = generic || topic.isEmpty || DeepIntent.plain(topic).contains(DeepIntent.plain(name)) ? (generic ? heading : (topic.isEmpty ? name : topic)) : "\(topic): \(name)"
        let shown = full.count <= 120 ? full : name
        let reversed = isTime && years != years.sorted()
        return block(
            type: isTime ? "line" : "bar", title: shown, unit: column.unit.isEmpty ? nil : column.unit,
            labels: reversed ? labels.reversed() : labels,
            series: [(String(name.prefix(60)), reversed ? column.values.reversed() : column.values)], note: note
        )
    }

    private static let asking: Set<String> = Set(["what", "which", "when", "where", "does", "have", "with", "that", "this", "from", "about", "between", "their", "there", "explain", "compare", "comparison", "difference", "tell", "many", "much", "most", "more", "than", "write", "report", "article", "history", "evolution", "evolved", "changed", "change", "changes", "over", "time", "since", "years", "year", "last", "best", "main", "please", "give", "make", "chart", "graph", "data", "numbers", "were", "will", "been", "into", "deep", "detail", "analysis", "research",
        "como", "cual", "cuales", "cuando", "donde", "para", "porque", "sobre", "entre", "explica", "explicame", "compara", "comparacion", "diferencia", "diferencias", "cuentame", "hablame", "informe", "articulo", "historia", "evolucion", "evolucionado", "cambiado", "cambio", "desde", "hasta", "anos", "ultimos", "mejor", "mejores", "principales", "quiero", "haz", "hazme", "grafico", "grafica", "datos", "cifras", "tiene", "tienen", "fue", "eran", "estan", "este", "esta", "esto", "mas", "detalle", "analisis", "investiga", "paises", "countries", "country", "pais"].map { String($0.prefix(6)) })

    private static func subject(of question: String) -> Set<String> {
        DeepText.stems(question).subtracting(asking).filter { !$0.allSatisfy(\.isNumber) }
    }

    private static func year(_ text: String) -> Int? {
        guard text.count == 4, let value = Int(text), (1500...2100).contains(value) else { return nil }
        return value
    }

    private static func isLabel(_ text: String) -> Bool {
        guard (1...40).contains(text.count) else { return false }
        if year(text) != nil { return true }
        guard text.contains(where: \.isLetter), text.split(separator: " ").count <= 6 else { return false }
        return text.range(of: #"https?:|[|<>{}\[\]=*_`]|[.!?:;]$|\p{L}{2,}\. "#, options: .regularExpression) == nil
    }

    private static func split(_ head: String) -> (name: String, unit: String) {
        guard let match = head.wholeMatch(of: /(.+?)\s*[(\[]([^()\[\]]{1,32})[)\]]/) else { return (head, "") }
        return (String(match.1), String(match.2))
    }

    private static func note(host: String, date: Date?, language: String) -> String {
        let year = date.map { " (\(Calendar(identifier: .gregorian).component(.year, from: $0)))" } ?? ""
        let word = ["es": "Fuente:", "ca": "Font:", "fr": "Source :", "de": "Quelle:", "it": "Fonte:", "pt": "Fonte:"][language] ?? "Source:"
        return "\(word) \(host)\(year)"
    }
}

nonisolated enum Separator {
    static func usesComma(_ text: String) -> Bool {
        evidence(text) ?? (WikipediaSearchTool.language(of: String(text.prefix(1500))) != "en")
    }

    static func evidence(_ text: String) -> Bool? {
        let comma = count(#"(?<![\d.,])\d+,\d{1,2}(?![\d.,]*\d)|(?<![\d.,])\d{1,3}(?:\.\d{3}){2,}(?!\d)|(?<![\d.,])\d{1,3}(?:\.\d{3})+,\d+"#, text)
        let dot = count(#"(?<![\d.,])\d+\.\d{1,2}(?![\d.,]*\d)|(?<![\d.,])\d{1,3}(?:,\d{3}){2,}(?!\d)|(?<![\d.,])\d{1,3}(?:,\d{3})+\.\d+"#, text)
        if comma > dot * 3 { return true }
        if dot > comma * 3 { return false }
        return nil
    }

    private static func count(_ pattern: String, _ text: String) -> Int {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return 0 }
        return regex.numberOfMatches(in: text, range: NSRange(text.startIndex..., in: text))
    }
}

nonisolated struct SourceColumn {
    let values: [Double]
    let unit: String

    init?(_ cells: [String], decimalComma: Bool) {
        let parts = cells.compactMap { cell -> (String, String)? in
            let text = cell.replacingOccurrences(of: #"\[\w{1,3}\]|\*\*"#, with: "", options: .regularExpression).replacingOccurrences(of: "−", with: "-").trimmingCharacters(in: .whitespaces)
            guard let match = text.wholeMatch(of: /(US\$|[€$£¥])?\s*([-+]?\d[\d.,\u{00A0}\u{202F}\u{2009} ]*\d|[-+]?\d)\s*(%|[€$£¥°]|[\p{L}°\/][\p{L}\d°\/²³. ]{0,23})?/) else { return nil }
            return (String(match.2), [match.1.map(String.init), match.3.map(String.init)].compactMap { $0?.trimmingCharacters(in: .whitespaces) }.joined(separator: " "))
        }
        guard parts.count == cells.count, let unit = parts.first?.1, parts.allSatisfy({ $0.1 == unit }) else { return nil }
        let joined = parts.map(\.0).joined(separator: "\n")
        let comma = Separator.evidence(joined) ?? decimalComma
        let values = parts.compactMap { Self.number($0.0, comma: comma) }
        guard values.count == cells.count else { return nil }
        self.values = values
        self.unit = unit
    }

    static func number(_ text: String, comma: Bool) -> Double? {
        let decimal = comma ? "," : #"\."#
        let group = comma ? #"\."# : ","
        let space = "[ \u{00A0}\u{202F}\u{2009}]"
        guard text.range(of: "^[-+]?(\\d+|\\d{1,3}(\(group)\\d{3})+|\\d{1,3}(\(space)\\d{3})+)(\(decimal)\\d+)?$", options: .regularExpression) != nil else { return nil }
        let digits = text.filter { !$0.isWhitespace && $0 != (comma ? "." : ",") }.replacingOccurrences(of: ",", with: ".")
        return Double(digits)
    }
}

nonisolated struct SourceTable {
    var heading = ""
    var header: [String]?
    var rows: [[String]]

    static func all(in text: String) -> [SourceTable] {
        let lines = text.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        var tables: [SourceTable] = []
        var heading = ""
        var age = 0
        var index = 0
        while index < lines.count {
            let line = lines[index]
            if line.hasPrefix("|") || line.contains(" | ") {
                var block: [String] = []
                while index < lines.count, lines[index].hasPrefix("|") || lines[index].contains(" | ") { block.append(lines[index]); index += 1 }
                if block.count >= 5, MarkdownBlocks.isDivider(block[1]) {
                    tables.append(SourceTable(heading: age <= 3 ? heading : "", header: MarkdownBlocks.cells(block[0]).map(clean), rows: block.dropFirst(2).map { MarkdownBlocks.cells($0).map(clean) }))
                }
                heading = ""
                continue
            }
            var pairs: [[String]] = []
            var next = index
            while next < lines.count, let pair = pair(lines[next]) { pairs.append(pair); next += 1 }
            if pairs.count >= 3 {
                if !heading.isEmpty, age <= 2 { tables.append(SourceTable(heading: heading, rows: pairs)) }
                heading = ""
                index = next
                continue
            }
            if let series = series(line) {
                tables.append(series)
            } else if !line.isEmpty {
                let title = clean(line.replacingOccurrences(of: #"^#{1,6}\s+"#, with: "", options: .regularExpression)).trimmingCharacters(in: CharacterSet(charactersIn: ": "))
                let titled = line.hasPrefix("#") || line.hasSuffix(":") || (line.hasPrefix("**") && line.hasSuffix("**"))
                if titled, (4...110).contains(title.count) {
                    heading = title
                    age = 0
                } else {
                    age += 1
                    if age > 1 { heading = "" }
                }
            }
            index += 1
        }
        return tables
    }

    private static func clean(_ text: String) -> String {
        text.replacingOccurrences(of: #"!\[[^\]]*\]\([^)]*\)"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\[([^\]]+)\]\([^)]*\)"#, with: "$1", options: .regularExpression)
            .replacingOccurrences(of: #"\[\w{1,3}\]|\*\*|__|`|<br ?/?>"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }

    private static func pair(_ line: String) -> [String]? {
        let text = clean(line.replacingOccurrences(of: #"^(?:[-*•]|\d{1,2}[.)])\s+"#, with: "", options: .regularExpression))
        guard text.count <= 90, let match = text.wholeMatch(of: /([^:]{1,40}):\s*(\S.{0,40})/), match.2.first.map({ $0.isNumber || "€$£¥-−+U".contains($0) }) == true else { return nil }
        return [String(match.1).trimmingCharacters(in: .whitespaces), String(match.2).trimmingCharacters(in: .whitespaces)]
    }

    private static func series(_ line: String) -> SourceTable? {
        let text = clean(line)
        guard text.count <= 900, let start = text.firstMatch(of: /\b(?:1[5-9]|20)\d{2}\s*[:=]\s*[-€$£\d]/) else { return nil }
        let heading = text[..<start.range.lowerBound].trimmingCharacters(in: CharacterSet(charactersIn: ":-–—•*# "))
        guard (4...110).contains(heading.count), !heading.contains(". ") else { return nil }
        let body = text[start.range.lowerBound...].trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        let items = body.split(separator: /;\s*|,\s+/)
        let rows = items.compactMap { item -> [String]? in
            item.wholeMatch(of: /((?:1[5-9]|20)\d{2})\s*[:=]\s*(.+)/).map { [String($0.1), String($0.2).trimmingCharacters(in: .whitespaces)] }
        }
        guard rows.count >= 4, rows.count == items.count else { return nil }
        return SourceTable(heading: heading, rows: rows)
    }
}
