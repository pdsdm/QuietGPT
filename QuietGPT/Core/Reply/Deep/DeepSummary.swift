import Foundation

nonisolated enum DeepSummary {
    private struct Words {
        let since: String
        let decade: String
        let highest: String
        let lowest: String
        let from: String
        let to: String
        let preposition: String
    }

    private static func words(_ language: String) -> Words {
        switch language {
        case "es": Words(since: "Desde", decade: "Últimos 10 años", highest: "Máximo", lowest: "Mínimo", from: "de", to: "a", preposition: "en")
        case "ca": Words(since: "Des de", decade: "Últims 10 anys", highest: "Màxim", lowest: "Mínim", from: "de", to: "a", preposition: "el")
        case "fr": Words(since: "Depuis", decade: "10 dernières années", highest: "Maximum", lowest: "Minimum", from: "de", to: "à", preposition: "en")
        case "de": Words(since: "Seit", decade: "Letzte 10 Jahre", highest: "Höchstwert", lowest: "Tiefstwert", from: "von", to: "auf", preposition: "im Jahr")
        default: Words(since: "Since", decade: "Last 10 years", highest: "Highest", lowest: "Lowest", from: "from", to: "to", preposition: "in")
        }
    }

    static func large(_ value: Double, language: String) -> String? {
        let scales: (thousands: String, million: String, trillion: String)
        switch language {
        case "es": scales = ("", "millones", "billones")
        case "ca": scales = ("", "milions", "bilions")
        case "fr": scales = ("milliards", "", "billions")
        case "de": scales = ("Milliarden", "", "Billionen")
        case "en": scales = ("billion", "", "trillion")
        default: return nil
        }
        let locale = Locale(identifier: language)
        if abs(value) >= 1e12 { return (value / 1e12).formatted(.number.precision(.fractionLength(0...2)).locale(locale)) + " " + scales.trillion }
        return scales.thousands.isEmpty
            ? (value / 1e6).formatted(.number.grouping(.automatic).precision(.fractionLength(0)).locale(locale)) + " " + scales.million
            : (value / 1e9).formatted(.number.precision(.fractionLength(0...2)).locale(locale)) + " " + scales.thousands
    }

    static func text(_ block: String, language: String) -> String? {
        guard let chart = ChatChart.parse(block.replacingOccurrences(of: "```chart", with: "").replacingOccurrences(of: "```", with: "")), let first = chart.series.first, !first.values.isEmpty else { return nil }
        let words = words(language)
        let unit = ["índice", "index", "índex"].contains(chart.unit?.lowercased() ?? "") ? "" : chart.unit ?? ""
        let isRate = unit.contains("%") || unit.contains("°")
        func number(_ value: Double) -> String {
            if abs(value) >= 1_000_000_000, let short = large(value, language: language) { return short }
            let digits = abs(value) >= 1000 ? 0 : 2
            return value.formatted(.number.grouping(.automatic).precision(.fractionLength(0...digits)).locale(Locale(identifier: language)))
        }
        func amount(_ value: Double) -> String {
            unit.isEmpty ? number(value) : unit.hasPrefix("%") ? "\(number(value)) \(unit)" : "\(number(value)) \(unit)"
        }
        func change(_ old: Double, _ new: Double) -> String {
            guard !isRate, old > 0, new > 0 else { return "" }
            let ratio = new / old
            guard ratio < 100 else { return "" }
            if ratio >= 2.5 { return " (×\(ratio.formatted(.number.precision(.fractionLength(0...1)).locale(Locale(identifier: language)))))" }
            let percent = ((ratio - 1) * 100).rounded()
            return percent == 0 ? "" : " (\(percent > 0 ? "+" : "−")\(Int(abs(percent))) %)"
        }
        guard chart.type == .line else {
            guard chart.type == .bar, chart.series.count == 1 else { return nil }
            return zip(chart.labels, first.values).prefix(3).map { "- **\($0)**: \(amount($1))" }.joined(separator: "\n")
        }
        let years = chart.labels.compactMap(Int.init)
        guard years.count == chart.labels.count, let start = years.first, let last = years.last, years.count > 1 else { return nil }
        func moved(_ values: [Double], from place: Int) -> String {
            let (old, new) = (values[place], values[values.count - 1])
            return "\(words.from) \(number(old)) \(words.to) \(amount(new))\(change(old, new))"
        }
        guard chart.series.count == 1 else {
            return chart.series.map { "- **\($0.name)**: \(amount($0.values[$0.values.count - 1])) \(words.preposition) \(last). \(words.since) \(start), \(moved($0.values, from: 0))." }.joined(separator: "\n")
        }
        let values = first.values
        var points = ["- **\(words.since) \(start)**: \(moved(values, from: 0))."]
        if let place = years.indices.min(by: { abs(years[$0] - (last - 10)) < abs(years[$1] - (last - 10)) }), place > 0, abs(last - years[place] - 10) <= 3 {
            points.append("- **\(last - years[place] == 10 ? words.decade : "\(words.since) \(years[place])")**: \(moved(values, from: place)).")
        }
        if let top = values.indices.max(by: { values[$0] < values[$1] }), top != values.count - 1 {
            points.append("- **\(words.highest)**: \(amount(values[top])) \(words.preposition) \(years[top]).")
        }
        if let bottom = values.indices.min(by: { values[$0] < values[$1] }), bottom != 0, bottom != values.count - 1 {
            points.append("- **\(words.lowest)**: \(amount(values[bottom])) \(words.preposition) \(years[bottom]).")
        }
        return "**\(first.name): \(amount(values[values.count - 1])) \(words.preposition) \(last).**\n\n" + points.joined(separator: "\n")
    }
}
