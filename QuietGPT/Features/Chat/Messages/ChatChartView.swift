import Charts
import SwiftUI

struct ChatChartView: View {
    let chart: ChatChart

    @Environment(\.palette) private var palette

    private var valueLabel: String {
        chart.unit.flatMap { $0.isEmpty ? nil : $0 } ?? String(localized: "Value")
    }

    private var axisLabels: [String] {
        let step = max(1, (chart.labels.count + 5) / 6)
        return stride(from: 0, to: chart.labels.count, by: step).map { chart.labels[$0] }
    }

    private var years: [Int]? {
        guard chart.type == .line else { return nil }
        let values = chart.labels.compactMap { $0.count == 4 ? Int($0) : nil }
        guard values.count == chart.labels.count, values == values.sorted() else { return nil }
        return values
    }

    private var showsValues: Bool {
        chart.type == .bar && chart.labels.count <= 8
    }

    private var pieValues: [Double] {
        chart.series.first?.values ?? []
    }

    private var pieTotal: Double {
        pieValues.reduce(0, +)
    }

    private var change: String? {
        guard chart.type == .bar, chart.series.count == 1, chart.labels.count == 2 else { return nil }
        let values = chart.series[0].values
        let difference = values[1] - values[0]
        let sign = difference < 0 ? "−" : "+"
        let amount = abs(difference).formatted(.number.precision(.fractionLength(0...2)))
        guard values[0] != 0 else { return "\(sign)\(amount)" }
        let percent = (abs(difference) / abs(values[0])).formatted(.percent.precision(.fractionLength(0...1)))
        return "\(sign)\(amount) (\(sign)\(percent))"
    }

    private func compact(_ value: Double) -> String {
        value.formatted(.number.notation(.compactName).precision(.significantDigits(1...3)))
    }

    private func share(_ value: Double) -> String {
        guard pieTotal > 0 else { return "" }
        return (value / pieTotal).formatted(.percent.precision(.fractionLength(0...1)))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(chart.title)
                .font(QuietGPTFont.headline)
                .foregroundStyle(palette.text)
            Group {
                if let years, let first = years.first, let last = years.last {
                    Chart { yearMarks(years) }
                        .chartXScale(domain: first...last, range: .plotDimension(padding: 12))
                        .chartXAxis {
                            AxisMarks(values: .automatic(desiredCount: 5)) { mark in
                                AxisTick()
                                AxisValueLabel {
                                    if let year = mark.as(Int.self) { Text(verbatim: String(year)) }
                                }
                            }
                        }
                } else {
                    Chart {
                        switch chart.type {
                        case .bar: barMarks
                        case .line: lineMarks
                        case .pie: pieMarks
                        }
                    }
                    .chartXScale(domain: chart.labels)
                    .chartXAxis {
                        AxisMarks(values: axisLabels) {
                            AxisTick()
                            AxisValueLabel()
                        }
                    }
                }
            }
            .chartYScale(domain: .automatic(includesZero: chart.type != .line))
            .chartYAxis {
                AxisMarks { mark in
                    AxisGridLine()
                    AxisValueLabel {
                        if let value = mark.as(Double.self) { Text(compact(value)) }
                    }
                }
            }
            .chartForegroundStyleScale(range: [1, 0.4, 0.7, 0.25, 0.55, 0.85].map { palette.text.opacity($0) })
            .chartYAxisLabel(chart.unit ?? "")
            .chartLegend(chart.series.count > 1 || chart.type == .pie ? .visible : .hidden)
            .frame(height: chart.type == .pie ? 200 : 180)
            .accessibilityLabel(chart.title)
            if let change {
                Text(change)
                    .font(QuietGPTFont.footnote)
                    .foregroundStyle(palette.text2)
            }
            if let note = chart.note, !note.isEmpty {
                Text(note)
                    .font(QuietGPTFont.footnote)
                    .foregroundStyle(palette.text2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ChartContentBuilder
    private var barMarks: some ChartContent {
        ForEach(chart.series) { series in
            ForEach(chart.labels.indices, id: \.self) { index in
                let label = chart.labels[index]
                let value = series.values[index]
                BarMark(x: .value("Category", label), y: .value(valueLabel, value))
                    .cornerRadius(6)
                    .foregroundStyle(by: .value("Series", series.name))
                    .position(by: .value("Series", series.name))
                    .annotation(position: .top) {
                        if showsValues {
                            Text(compact(value))
                                .font(QuietGPTFont.footnote)
                                .foregroundStyle(palette.text2)
                        }
                    }
            }
        }
    }

    @ChartContentBuilder
    private func yearMarks(_ years: [Int]) -> some ChartContent {
        ForEach(chart.series) { series in
            ForEach(years.indices, id: \.self) { index in
                LineMark(x: .value("Year", years[index]), y: .value(valueLabel, series.values[index]))
                    .foregroundStyle(by: .value("Series", series.name))
                    .symbol(by: .value("Series", series.name))
            }
        }
    }

    @ChartContentBuilder
    private var lineMarks: some ChartContent {
        ForEach(chart.series) { series in
            ForEach(chart.labels.indices, id: \.self) { index in
                let label = chart.labels[index]
                let value = series.values[index]
                LineMark(x: .value("Category", label), y: .value(valueLabel, value))
                    .foregroundStyle(by: .value("Series", series.name))
                    .symbol(by: .value("Series", series.name))
            }
        }
    }

    @ChartContentBuilder
    private var pieMarks: some ChartContent {
        ForEach(chart.labels.indices, id: \.self) { index in
            let label = chart.labels[index]
            let value = pieValues[index]
            SectorMark(angle: .value(label, value), innerRadius: .ratio(0.55), angularInset: 1.5)
                .foregroundStyle(by: .value("Category", label))
                .annotation(position: .overlay) {
                    if pieTotal > 0, value / pieTotal >= 0.05 {
                        Text(share(value))
                            .font(QuietGPTFont.footnote)
                            .foregroundStyle(palette.text)
                            .padding(.horizontal, 4)
                            .background(palette.background, in: .capsule)
                    }
                }
                .accessibilityLabel("\(label), \(compact(value)), \(share(value))")
        }
    }
}
