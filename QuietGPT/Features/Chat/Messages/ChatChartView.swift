import Accessibility
import Charts
import SwiftUI

struct ChatChartView: View {
    let chart: ChatChart

    @Environment(\.palette) private var palette
    @ScaledMetric(relativeTo: .footnote) private var barHeight = 10
    @State private var selectedYear: Int?

    private static let shades: [Double] = [1, 0.58, 0.8, 0.42]
    private static let dashes: [[CGFloat]] = [[], [6, 4], [2, 3], [10, 3, 2, 3]]
    private static let symbols: [BasicChartSymbolShape] = [.circle, .square, .triangle, .diamond]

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

    private var isHorizontal: Bool {
        guard chart.type == .bar else { return false }
        let longest = chart.labels.map(\.count).max() ?? 0
        return chart.labels.count > 6 || longest * chart.labels.count > 36
    }

    private var showsValues: Bool {
        chart.type == .bar && chart.labels.count * chart.series.count <= 8
    }

    private var hasBothSigns: Bool {
        let values = chart.series.flatMap(\.values)
        return (values.min() ?? 0) < 0 && (values.max() ?? 0) > 0
    }

    private var pieValues: [Double] {
        chart.series.first?.values ?? []
    }

    private var pieTotal: Double {
        pieValues.reduce(0, +)
    }

    private var markedIndex: Int {
        guard let years, let selectedYear else { return chart.labels.count - 1 }
        return years.indices.min { abs(years[$0] - selectedYear) < abs(years[$1] - selectedYear) } ?? years.count - 1
    }

    private var change: String? {
        guard chart.type == .bar, chart.series.count == 1, chart.labels.count == 2, chart.labels.allSatisfy({ Int($0) != nil }) else { return nil }
        let values = chart.series[0].values
        let difference = values[1] - values[0]
        let sign = difference < 0 ? "−" : "+"
        let amount = abs(difference).formatted(.number.precision(.fractionLength(0...2)))
        guard values[0] > 0 else { return "\(sign)\(amount)" }
        let percent = (abs(difference) / abs(values[0])).formatted(.percent.precision(.fractionLength(0...1)))
        return "\(sign)\(amount) (\(sign)\(percent))"
    }

    private func compact(_ value: Double) -> String {
        let largest = chart.series.flatMap(\.values).map(abs).max() ?? 0
        guard largest >= 10_000, abs(value) >= 1000 else { return value.formatted(.number.precision(.significantDigits(1...4))) }
        return value.formatted(.number.notation(.compactName).precision(.significantDigits(1...3)))
    }

    private func share(_ value: Double) -> String {
        guard pieTotal > 0 else { return "" }
        return (value / pieTotal).formatted(.percent.precision(.fractionLength(0...1)))
    }

    private func shade(_ index: Int) -> Color {
        palette.background.mix(with: palette.text, by: Self.shades[index % Self.shades.count])
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 10) {
                Text(chart.title)
                    .font(QuietGPTFont.headline)
                    .foregroundStyle(palette.text)
                    .fixedSize(horizontal: false, vertical: true)
                if chart.type == .line || chart.unit?.isEmpty == false { reading }
                if chart.type != .pie, chart.series.count > 1 { legend }
                if isHorizontal {
                    rows
                } else {
                    plot
                        .chartForegroundStyleScale(range: chart.type == .pie ? [1, 0.4, 0.7, 0.25, 0.55, 0.85, 0.15, 0.48].map { palette.text.opacity($0) } : chart.series.indices.map(shade))
                        .chartLegend(chart.type == .pie ? .visible : .hidden)
                        .frame(height: chart.type == .bar ? 190 : 200)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(chart.title)
            .accessibilityValue(summary)
            .accessibilityChartDescriptor(ChartDescription(chart: chart, summary: summary, valueLabel: valueLabel, format: compact))
            if let change {
                Text(change)
                    .font(QuietGPTFont.footnote)
                    .foregroundStyle(palette.text2)
            }
            if let note = chart.note, !note.isEmpty {
                Text(note)
                    .font(QuietGPTFont.footnote)
                    .foregroundStyle(palette.text2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var summary: String {
        guard chart.type == .line, let first = chart.labels.first, let last = chart.labels.last else {
            return chart.labels.indices.map { index in
                let values = chart.series.map { series in
                    (chart.series.count > 1 ? "\(series.name) " : "") + compact(series.values[index])
                }
                return "\(chart.labels[index]): \(values.joined(separator: ", "))" + (chart.type == .pie ? ", \(share(pieValues[index]))" : "")
            }.joined(separator: "; ")
        }
        return chart.series.map { series in
            let start = compact(series.values.first ?? 0), end = compact(series.values.last ?? 0)
            let low = compact(series.values.min() ?? 0), high = compact(series.values.max() ?? 0)
            return String(localized: "\(series.name): \(start) in \(first), \(end) in \(last). Lowest \(low), highest \(high).")
        }.joined(separator: " ")
    }

    private var reading: some View {
        HStack(spacing: 6) {
            if chart.type == .line {
                Text(chart.labels[markedIndex])
                if chart.series.count == 1 {
                    Text(compact(chart.series[0].values[markedIndex]))
                        .foregroundStyle(palette.text)
                        .monospacedDigit()
                }
            }
            if let unit = chart.unit, !unit.isEmpty { Text(unit) }
        }
        .font(QuietGPTFont.footnote)
        .foregroundStyle(palette.text2)
        .lineLimit(1)
    }

    private var legend: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(chart.series.indices, id: \.self) { index in
                HStack(spacing: 8) {
                    swatch(index)
                    Text(chart.series[index].name)
                    if chart.type == .line {
                        Text(compact(chart.series[index].values[markedIndex]))
                            .monospacedDigit()
                    }
                }
                .font(QuietGPTFont.footnote)
                .foregroundStyle(palette.text)
                .lineLimit(1)
            }
        }
    }

    @ViewBuilder
    private func swatch(_ index: Int) -> some View {
        if chart.type == .line {
            ZStack {
                Path { path in
                    path.move(to: CGPoint(x: 0, y: 5))
                    path.addLine(to: CGPoint(x: 26, y: 5))
                }
                .stroke(shade(index), style: StrokeStyle(lineWidth: 2, dash: Self.dashes[index % Self.dashes.count]))
                Self.symbols[index % Self.symbols.count]
                    .fill(shade(index))
                    .frame(width: 8, height: 8)
            }
            .frame(width: 26, height: 10)
        } else {
            RoundedRectangle(cornerRadius: 3)
                .fill(shade(index))
                .frame(width: 12, height: 12)
        }
    }

    private var rows: some View {
        let values = chart.series.flatMap(\.values)
        let low = min(0, values.min() ?? 0)
        let span = max(max(0, values.max() ?? 0) - low, .leastNonzeroMagnitude)
        return VStack(alignment: .leading, spacing: 12) {
            ForEach(chart.labels.indices, id: \.self) { index in
                VStack(alignment: .leading, spacing: 5) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(chart.labels[index])
                            .foregroundStyle(palette.text)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(chart.series.map { compact($0.values[index]) }.joined(separator: " · "))
                            .foregroundStyle(palette.text2)
                            .monospacedDigit()
                    }
                    .font(QuietGPTFont.footnote)
                    ForEach(chart.series.indices, id: \.self) { position in
                        let value = chart.series[position].values[index]
                        GeometryReader { proxy in
                            RoundedRectangle(cornerRadius: 3)
                                .fill(shade(position))
                                .frame(width: max(2, proxy.size.width * abs(value) / span))
                                .offset(x: proxy.size.width * (min(0, value) - low) / span)
                        }
                        .frame(height: barHeight)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var plot: some View {
        if let years, let first = years.first, let last = years.last {
            Chart {
                zeroRule
                if selectedYear != nil {
                    RuleMark(x: .value("Year", years[markedIndex]))
                        .foregroundStyle(palette.text2)
                        .lineStyle(StrokeStyle(lineWidth: 1))
                }
                yearMarks(years)
            }
            .chartXScale(domain: first...last, range: .plotDimension(padding: 12))
            .chartXSelection(value: $selectedYear)
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 5)) { mark in
                    AxisTick()
                    AxisValueLabel {
                        if let year = mark.as(Int.self) { Text(verbatim: String(year)) }
                    }
                }
            }
            .chartYScale(domain: .automatic(includesZero: false))
            .chartYAxis { valueAxis }
        } else if chart.type == .line {
            Chart {
                zeroRule
                lineMarks
            }
            .chartXScale(domain: chart.labels)
            .chartXAxis { labelAxis }
            .chartYScale(domain: .automatic(includesZero: false))
            .chartYAxis { valueAxis }
        } else if chart.type == .pie {
            Chart { pieMarks }
        } else {
            Chart {
                zeroRule
                barMarks
            }
            .chartXScale(domain: chart.labels)
            .chartXAxis { labelAxis }
            .chartYAxis { valueAxis }
        }
    }

    private var labelAxis: some AxisContent {
        AxisMarks(values: chart.type == .bar ? chart.labels : axisLabels) {
            AxisTick()
            AxisValueLabel()
        }
    }

    private var valueAxis: some AxisContent {
        AxisMarks(values: .automatic(desiredCount: 4)) { mark in
            AxisGridLine()
            AxisValueLabel {
                if let value = mark.as(Double.self) { Text(compact(value)) }
            }
        }
    }

    @ChartContentBuilder
    private var zeroRule: some ChartContent {
        if hasBothSigns {
            RuleMark(y: .value(valueLabel, 0))
                .foregroundStyle(palette.text2)
                .lineStyle(StrokeStyle(lineWidth: 1))
        }
    }

    @ChartContentBuilder
    private var barMarks: some ChartContent {
        ForEach(chart.series) { series in
            ForEach(chart.labels.indices, id: \.self) { index in
                let value = series.values[index]
                BarMark(x: .value("Category", chart.labels[index]), y: .value(valueLabel, value), width: .automatic)
                    .cornerRadius(6)
                    .foregroundStyle(by: .value("Series", series.name))
                    .position(by: .value("Series", series.name))
                    .annotation(position: value < 0 ? .bottom : .top) {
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
        ForEach(chart.series.indices, id: \.self) { position in
            let series = chart.series[position]
            ForEach(years.indices, id: \.self) { index in
                LineMark(x: .value("Year", years[index]), y: .value(valueLabel, series.values[index]))
                    .foregroundStyle(by: .value("Series", series.name))
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round, dash: Self.dashes[position % Self.dashes.count]))
            }
            ForEach(years.indices.filter { years.count <= 12 || $0 == markedIndex }, id: \.self) { index in
                PointMark(x: .value("Year", years[index]), y: .value(valueLabel, series.values[index]))
                    .foregroundStyle(by: .value("Series", series.name))
                    .symbol(Self.symbols[position % Self.symbols.count])
                    .symbolSize(index == markedIndex ? 60 : 30)
            }
        }
    }

    @ChartContentBuilder
    private var lineMarks: some ChartContent {
        ForEach(chart.series.indices, id: \.self) { position in
            let series = chart.series[position]
            ForEach(chart.labels.indices, id: \.self) { index in
                LineMark(x: .value("Category", chart.labels[index]), y: .value(valueLabel, series.values[index]))
                    .foregroundStyle(by: .value("Series", series.name))
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round, dash: Self.dashes[position % Self.dashes.count]))
            }
            ForEach(chart.labels.indices.filter { chart.labels.count <= 12 || $0 == markedIndex }, id: \.self) { index in
                PointMark(x: .value("Category", chart.labels[index]), y: .value(valueLabel, series.values[index]))
                    .foregroundStyle(by: .value("Series", series.name))
                    .symbol(Self.symbols[position % Self.symbols.count])
                    .symbolSize(index == markedIndex ? 60 : 30)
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
        }
    }
}

private struct ChartDescription: AXChartDescriptorRepresentable {
    let chart: ChatChart
    let summary: String
    let valueLabel: String
    let format: (Double) -> String

    func makeChartDescriptor() -> AXChartDescriptor {
        let values = chart.series.flatMap(\.values)
        let low = min(0, values.min() ?? 0)
        let high = max(low + 1, values.max() ?? 1)
        return AXChartDescriptor(
            title: chart.title,
            summary: summary,
            xAxis: AXCategoricalDataAxisDescriptor(title: String(localized: "Label"), categoryOrder: chart.labels),
            yAxis: AXNumericDataAxisDescriptor(title: valueLabel, range: low...high, gridlinePositions: [], valueDescriptionProvider: format),
            additionalAxes: [],
            series: chart.series.map { series in
                AXDataSeriesDescriptor(name: series.name, isContinuous: chart.type == .line, dataPoints: zip(chart.labels, series.values).map { AXDataPoint(x: $0, y: $1) })
            }
        )
    }
}
