import Foundation

struct ChatChart: Decodable, Equatable {
    enum Kind: String, Decodable {
        case bar
        case line
    }

    struct Series: Decodable, Equatable, Identifiable {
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
              let chart = try? JSONDecoder().decode(Self.self, from: Data(text.utf8)),
              valid(chart.title, max: 120),
              (chart.type == .line ? 2...24 : 1...24).contains(chart.labels.count),
              chart.labels.allSatisfy({ valid($0, max: 40) }),
              Set(chart.labels).count == chart.labels.count,
              (1...4).contains(chart.series.count),
              Set(chart.series.map(\.name)).count == chart.series.count,
              chart.series.allSatisfy({ series in
                  valid(series.name, max: 60) &&
                  series.values.count == chart.labels.count &&
                  series.values.allSatisfy { $0.isFinite && abs($0) <= 1e15 }
              }),
              (chart.unit?.count ?? 0) <= 32,
              (chart.note?.count ?? 0) <= 240
        else { return nil }
        return chart
    }

    private static func valid(_ text: String, max: Int) -> Bool {
        text.count <= max && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}
