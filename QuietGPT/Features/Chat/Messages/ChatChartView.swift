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

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(chart.title)
                .font(QuietGPTFont.headline)
                .foregroundStyle(palette.text)
            Chart {
                ForEach(chart.series) { series in
                    ForEach(chart.labels.indices, id: \.self) { index in
                        let label = chart.labels[index]
                        let value = series.values[index]
                        switch chart.type {
                        case .bar:
                            BarMark(x: .value("Category", label), y: .value(valueLabel, value))
                                .foregroundStyle(by: .value("Series", series.name))
                                .position(by: .value("Series", series.name))
                        case .line:
                            LineMark(x: .value("Category", label), y: .value(valueLabel, value))
                                .foregroundStyle(by: .value("Series", series.name))
                                .symbol(by: .value("Series", series.name))
                        }
                    }
                }
            }
            .chartXScale(domain: chart.labels)
            .chartXAxis {
                AxisMarks(values: axisLabels) {
                    AxisTick()
                    AxisValueLabel()
                }
            }
            .chartYAxisLabel(valueLabel)
            .chartLegend(chart.series.count > 1 ? .visible : .hidden)
            .frame(height: 180)
            .accessibilityLabel(chart.title)
            if let note = chart.note, !note.isEmpty {
                Text(note)
                    .font(QuietGPTFont.footnote)
                    .foregroundStyle(palette.text2)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.background, in: .rect(cornerRadius: Radius.medium))
    }
}
