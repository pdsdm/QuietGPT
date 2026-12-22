import CoreText
import UIKit

struct ArticleChart {
    let chart: ChatChart
    let width: CGFloat
    let locale: Locale
    var scale: CGFloat = 1

    private typealias Renderer = UIGraphicsPDFRendererContext

    private static let plotHeight: CGFloat = 158
    private static let headroom: CGFloat = 14
    private static let shades: [CGFloat] = [0.06, 0.62, 0.36, 0.8]
    private static let dashes: [[CGFloat]] = [[], [6, 3], [2, 2.5], [9, 3, 2, 3]]

    func piece() -> ArticlePDF.Piece {
        let title = PDFInk.lines(PDFInk.plain(chart.title, style: .chartTitle), width: width)
        let unit = PDFInk.lines(PDFInk.plain(chart.unit ?? "", style: .small), width: width)
        let note = PDFInk.lines(PDFInk.plain(chart.note ?? "", style: .small), width: width)
        let legend = legendRows()
        let titleHeight = CGFloat(title.count) * PDFTextStyle.chartTitle.lineHeight + CGFloat(unit.count) * PDFTextStyle.small.lineHeight
        let legendHeight = legend.isEmpty ? 0 : CGFloat(legend.count) * 14 + 5
        let plotHeight = plotHeight
        let noteHeight = note.isEmpty ? 0 : CGFloat(note.count) * PDFTextStyle.small.lineHeight + 7
        return ArticlePDF.Piece(height: titleHeight + legendHeight + 8 + plotHeight + noteHeight) { renderer, origin in
            var y = origin.y
            func write(_ lines: [CTLine], style: PDFTextStyle) {
                for line in lines {
                    PDFInk.draw(line, in: renderer, x: origin.x, baseline: ArticlePDF.baseline(style, y: y))
                    y += style.lineHeight
                }
            }
            write(title, style: .chartTitle)
            write(unit, style: .small)
            if !legend.isEmpty {
                y += 5
                for row in legend {
                    for entry in row { key(entry.series, at: CGPoint(x: origin.x + entry.x, y: y), in: renderer) }
                    y += 14
                }
            }
            y += 8
            let area = CGRect(x: origin.x, y: y, width: width, height: plotHeight)
            switch chart.type {
            case .bar: liesDown ? drawRows(in: area, renderer) : drawColumns(in: area, renderer)
            case .line: drawLines(in: area, renderer)
            case .pie: drawRing(in: area, renderer)
            }
            y += plotHeight + 7
            write(note, style: .small)
        }
    }

    private var plotHeight: CGFloat {
        switch chart.type {
        case .pie: max(136, CGFloat(chart.labels.count) * 17)
        case .line: Self.plotHeight * scale + Self.headroom + 18
        case .bar: liesDown ? CGFloat(chart.labels.count) * rowHeight : Self.plotHeight * scale + Self.headroom + 18 + footroom
        }
    }

    private var footroom: CGFloat { values.contains { $0 < 0 } ? 9 : 0 }

    private var slot: CGFloat { (width - axisWidth) / CGFloat(max(1, chart.labels.count)) }

    private var liesDown: Bool {
        let widest = chart.labels.map { PDFInk.width($0, style: .label) }.max() ?? 0
        return widest > slot - 5 && !chart.labels.allSatisfy { $0.count <= 5 }
    }

    private var values: [Double] { chart.series.flatMap(\.values) }

    func number(_ value: Double) -> String {
        let size = abs(value)
        if size >= 100_000 {
            return value.formatted(.number.notation(.compactName).precision(.significantDigits(1...3)).locale(locale))
        }
        if size > 0, size < 1 {
            return value.formatted(.number.precision(.significantDigits(1...3)).locale(locale))
        }
        return value.formatted(.number.precision(.fractionLength(0...(size >= 100 ? 1 : 2))).locale(locale))
    }

    static func ticks(from low: Double, to high: Double) -> [Double] {
        var low = min(low, high), high = max(low, high)
        let size = max(abs(low), abs(high))
        if size < 1e-12 {
            low = 0
            high = 1
        } else if high - low < size * 1e-6 {
            low -= size * 0.1
            high += size * 0.1
        }
        let raw = (high - low) / 4
        let power = pow(10, floor(log10(raw)))
        let step = ([1, 2, 2.5, 5].first { raw / power <= $0 * 1.0001 } ?? 10) * power
        let start = floor(low / step + 1e-9)
        let count = min(9, max(1, Int(ceil(high / step - 1e-9) - start)))
        return (0...count).map { (start + Double($0)) * step }
    }

    private var ticks: [Double] {
        let low = values.min() ?? 0, high = values.max() ?? 1
        guard chart.type == .line else { return Self.ticks(from: min(0, low), to: max(0, high)) }
        let nearZero = low >= 0 && low < (high - low) * 0.6
        return Self.ticks(from: nearZero ? 0 : low, to: high)
    }

    private var axisWidth: CGFloat {
        (ticks.map { PDFInk.width(number($0), style: .label) }.max() ?? 0) + 9
    }

    private func shade(_ index: Int) -> UIColor {
        UIColor(white: Self.shades[index % Self.shades.count], alpha: 1)
    }

    private func write(_ text: String, style: PDFTextStyle = .label, x: CGFloat, y: CGFloat, width: CGFloat = 1000, alignment: PDFInk.Alignment = .leading, _ renderer: Renderer) {
        PDFInk.draw(PDFInk.fitted(text, style: style, width: width), in: renderer, x: x, baseline: y + style.size * 0.35, alignment: alignment)
    }

    private func tag(_ text: String, x: CGFloat, y: CGFloat, _ renderer: Renderer) {
        let size = PDFInk.width(text, style: .label) + 3
        bar(CGRect(x: x - size / 2, y: y - 4.5, width: size, height: 9), color: .white, renderer)
        write(text, x: x, y: y, alignment: .center, renderer)
    }

    private func bar(_ rect: CGRect, color: UIColor, _ renderer: Renderer) {
        guard rect.width > 0, rect.height > 0 else { return }
        renderer.cgContext.setFillColor(color.cgColor)
        renderer.cgContext.fill(rect)
    }

    private func legendRows() -> [[(series: Int, x: CGFloat)]] {
        guard chart.type != .pie, chart.series.count > 1 else { return [] }
        var rows: [[(series: Int, x: CGFloat)]] = [[]]
        var x: CGFloat = 0
        for (index, series) in chart.series.enumerated() {
            let size = min(width, PDFInk.width(series.name, style: .label) + 40)
            if x > 0, x + size > width {
                rows.append([])
                x = 0
            }
            rows[rows.count - 1].append((index, x))
            x += size
        }
        return rows
    }

    private func key(_ index: Int, at point: CGPoint, in renderer: Renderer) {
        let middle = point.y + 7
        if chart.type == .line {
            PDFInk.rule(from: CGPoint(x: point.x, y: middle), to: CGPoint(x: point.x + 18, y: middle), width: 1.5, color: shade(index), dash: Self.dashes[index % Self.dashes.count], in: renderer.cgContext)
            marker(index, at: CGPoint(x: point.x + 9, y: middle), renderer)
        } else {
            bar(CGRect(x: point.x, y: middle - 4, width: 8, height: 8), color: shade(index), renderer)
        }
        write(chart.series[index].name, x: point.x + (chart.type == .line ? 24 : 13), y: middle, width: width - 30, renderer)
    }

    private func marker(_ index: Int, at point: CGPoint, _ renderer: Renderer) {
        let context = renderer.cgContext
        let path = CGMutablePath()
        switch index % 4 {
        case 0: path.addEllipse(in: CGRect(x: point.x - 2.6, y: point.y - 2.6, width: 5.2, height: 5.2))
        case 1: path.addRect(CGRect(x: point.x - 2.4, y: point.y - 2.4, width: 4.8, height: 4.8))
        case 2: path.addLines(between: [CGPoint(x: point.x, y: point.y - 3.2), CGPoint(x: point.x + 3.1, y: point.y + 2.4), CGPoint(x: point.x - 3.1, y: point.y + 2.4)])
        default: path.addLines(between: [CGPoint(x: point.x, y: point.y - 3.4), CGPoint(x: point.x + 3.4, y: point.y), CGPoint(x: point.x, y: point.y + 3.4), CGPoint(x: point.x - 3.4, y: point.y)])
        }
        path.closeSubpath()
        context.saveGState()
        context.addPath(path)
        context.setFillColor(shade(index).cgColor)
        context.setStrokeColor(UIColor.white.cgColor)
        context.setLineWidth(0.8)
        context.drawPath(using: .fillStroke)
        context.restoreGState()
    }

    private func grid(in plot: CGRect, area: CGRect, _ renderer: Renderer) -> (Double) -> CGFloat {
        let ticks = ticks
        let low = ticks.first ?? 0, high = ticks.last ?? 1
        let position: (Double) -> CGFloat = { plot.maxY - CGFloat(($0 - low) / max(high - low, .leastNormalMagnitude)) * plot.height }
        for tick in ticks {
            let y = position(tick)
            let zero = abs(tick) < (high - low) * 1e-6
            PDFInk.rule(from: CGPoint(x: plot.minX, y: y), to: CGPoint(x: plot.maxX, y: y), width: zero ? 0.8 : 0.5, color: zero ? PDFInk.black : PDFInk.line, in: renderer.cgContext)
            write(number(zero ? 0 : tick), style: .label.with(color: PDFInk.gray), x: plot.minX - 7, y: y, alignment: .trailing, renderer)
        }
        return position
    }

    private func plot(in area: CGRect) -> CGRect {
        CGRect(x: area.minX + axisWidth, y: area.minY + Self.headroom, width: area.width - axisWidth, height: Self.plotHeight * scale)
    }

    private func drawColumns(in area: CGRect, _ renderer: Renderer) {
        let plot = plot(in: area)
        let position = grid(in: plot, area: area, renderer)
        let count = CGFloat(chart.series.count)
        let band = min(slot * 0.72, 46 * count)
        let thickness = band / count
        let widest = values.map { PDFInk.width(number($0), style: .label) }.max() ?? 0
        let showsValues = widest + 3 <= max(thickness, count == 1 ? slot : 0)
        let step = labelStep(slot)
        for (index, label) in chart.labels.enumerated() {
            let center = plot.minX + slot * (CGFloat(index) + 0.5)
            for (order, series) in chart.series.enumerated() {
                let value = series.values[index]
                let x = center - band / 2 + thickness * CGFloat(order)
                let start = position(0), end = position(value)
                bar(CGRect(x: x + 0.4, y: min(start, end), width: max(0.6, thickness - 0.8), height: abs(end - start)), color: shade(order), renderer)
                if showsValues {
                    tag(number(value), x: x + thickness / 2, y: value < 0 ? end + 7 : end - 7, renderer)
                }
            }
            if index.isMultiple(of: step) {
                write(label, x: center, y: plot.maxY + 13 + footroom, width: slot * CGFloat(step), alignment: .center, renderer)
            }
        }
    }

    private func labelStep(_ slot: CGFloat) -> Int {
        let widest = min(100, chart.labels.map { PDFInk.width($0, style: .label) }.max() ?? 0) + 8
        return max(1, Int((widest / max(1, slot)).rounded(.up)))
    }

    private var rowHeight: CGFloat {
        let wanted = CGFloat(chart.series.count) * 11 + 9
        return min(wanted, 520 / CGFloat(max(1, chart.labels.count)))
    }

    private func drawRows(in area: CGRect, _ renderer: Renderer) {
        let labelWidth = min(area.width * 0.38, (chart.labels.map { PDFInk.width($0, style: .label) }.max() ?? 0) + 2)
        let valueWidth = (values.map { PDFInk.width(number($0), style: .label) }.max() ?? 0) + 7
        let low = min(0, values.min() ?? 0), high = max(0, values.max() ?? 0)
        let left = area.minX + labelWidth + 10 + (low < 0 ? valueWidth : 0)
        let room = area.maxX - valueWidth - left
        let scale = high - low > 0 ? room / CGFloat(high - low) : 0
        let zero = left - CGFloat(low) * scale
        let thickness = rowHeight * 0.74 / CGFloat(chart.series.count)
        for (index, label) in chart.labels.enumerated() {
            let middle = area.minY + rowHeight * (CGFloat(index) + 0.5)
            write(label, x: area.minX + labelWidth, y: middle, width: labelWidth, alignment: .trailing, renderer)
            for (order, series) in chart.series.enumerated() {
                let value = series.values[index]
                let y = middle - rowHeight * 0.37 + thickness * CGFloat(order)
                let end = zero + CGFloat(value) * scale
                bar(CGRect(x: min(zero, end), y: y + 0.4, width: abs(end - zero), height: max(0.6, thickness - 0.8)), color: shade(order), renderer)
                if thickness >= 7 {
                    write(number(value), x: value < 0 ? end - 4 : end + 4, y: y + thickness / 2, alignment: value < 0 ? .trailing : .leading, renderer)
                }
            }
        }
        PDFInk.rule(from: CGPoint(x: zero, y: area.minY), to: CGPoint(x: zero, y: area.maxY), width: 0.8, color: PDFInk.black, in: renderer.cgContext)
    }

    private func drawLines(in area: CGRect, _ renderer: Renderer) {
        let plot = plot(in: area)
        let position = grid(in: plot, area: area, renderer)
        let inner = plot.insetBy(dx: 14, dy: 0)
        let count = chart.labels.count
        let years = chart.labels.compactMap { $0.count == 4 ? Int($0) : nil }
        let spaced = years.count == count && zip(years, years.dropFirst()).allSatisfy { $0 < $1 }
        let columns = chart.labels.indices.map { index -> CGFloat in
            let part = spaced ? CGFloat(years[index] - years[0]) / CGFloat(max(1, years[count - 1] - years[0])) : CGFloat(index) / CGFloat(max(1, count - 1))
            return inner.minX + part * inner.width
        }
        for (order, series) in chart.series.enumerated() {
            let points = zip(columns, series.values).map { CGPoint(x: $0, y: position($1)) }
            let context = renderer.cgContext
            context.saveGState()
            context.setStrokeColor(shade(order).cgColor)
            context.setLineWidth(1.6)
            context.setLineJoin(.round)
            context.setLineDash(phase: 0, lengths: Self.dashes[order % Self.dashes.count])
            context.addLines(between: points)
            context.strokePath()
            context.restoreGState()
            for point in points { marker(order, at: point, renderer) }
        }
        if chart.series.count == 1, count <= 10 {
            let numbers = chart.series[0].values
            for (index, value) in numbers.enumerated() {
                let before = index > 0 ? numbers[index - 1] : value
                let after = index < count - 1 ? numbers[index + 1] : value
                let dips = value < before && value <= after || value <= before && value < after
                let y = position(value)
                let under = dips && y + 14 < plot.maxY
                let lean = (value - before).sign == (after - value).sign ? (after - before) / max(abs(after - before), .leastNormalMagnitude) : 0
                let steep = abs(position(before) - position(after)) > 24
                let side = steep ? CGFloat(-lean) * (PDFInk.width(number(value), style: .label) / 2 + 5) : 0
                tag(number(value), x: columns[index] + side, y: under ? y + 10 : side == 0 ? y - 10 : y - 6, renderer)
            }
        }
        let widest = min(100, chart.labels.map { PDFInk.width($0, style: .label) }.max() ?? 0)
        var edge = -CGFloat.infinity
        for (index, label) in chart.labels.enumerated() {
            let size = min(widest, PDFInk.width(label, style: .label))
            let x = min(area.maxX - size / 2, max(area.minX + size / 2, columns[index]))
            guard x - size / 2 >= edge + 7 else { continue }
            write(label, x: x, y: plot.maxY + 13, width: widest + 1, alignment: .center, renderer)
            edge = x + size / 2
        }
    }

    private func drawRing(in area: CGRect, _ renderer: Renderer) {
        let parts = chart.series.first?.values ?? []
        let total = parts.reduce(0, +)
        guard total > 0 else { return }
        let context = renderer.cgContext
        let radius: CGFloat = 64
        let center = CGPoint(x: area.minX + radius + 2, y: area.midY)
        let count = parts.count
        let visible = parts.filter { $0 > 0 }.count
        func color(_ index: Int) -> UIColor {
            UIColor(white: 0.06 + 0.8 * CGFloat(index) / CGFloat(max(1, count - 1)), alpha: 1)
        }
        var angle = -CGFloat.pi / 2
        for (index, value) in parts.enumerated() where value > 0 {
            let end = angle + CGFloat(value / total) * 2 * .pi
            context.saveGState()
            context.addArc(center: center, radius: radius, startAngle: angle, endAngle: end, clockwise: false)
            context.addArc(center: center, radius: radius * 0.56, startAngle: end, endAngle: angle, clockwise: true)
            context.closePath()
            context.setFillColor(color(index).cgColor)
            context.setStrokeColor(UIColor.white.cgColor)
            context.setLineWidth(visible > 1 ? 1.4 : 0)
            context.drawPath(using: visible > 1 ? .fillStroke : .fill)
            context.restoreGState()
            angle = end
        }
        let unit = (chart.unit ?? "").trimmingCharacters(in: .whitespaces)
        let suffix = unit.isEmpty || unit == "%" || unit.count > 6 ? "" : " \(unit)"
        let shares = parts.map { ($0 / total).formatted(.percent.precision(.fractionLength(0...1)).locale(locale)) }
        let amounts = unit == "%" ? parts.map { _ in "" } : parts.map { number($0) + suffix }
        let left = center.x + radius + 34
        let shareWidth = (shares.map { PDFInk.width($0, style: .label.with(weight: .semibold)) }.max() ?? 0) + 14
        let amountWidth = (amounts.map { PDFInk.width($0, style: .label) }.max() ?? 0) + 10
        let start = area.midY - CGFloat(count) * 17 / 2
        for index in parts.indices {
            let middle = start + 17 * (CGFloat(index) + 0.5)
            bar(CGRect(x: left, y: middle - 4, width: 8, height: 8), color: color(index), renderer)
            write(chart.labels[index], x: left + 15, y: middle, width: area.maxX - left - 15 - shareWidth - amountWidth, renderer)
            write(amounts[index], style: .label.with(color: PDFInk.gray), x: area.maxX - shareWidth, y: middle, alignment: .trailing, renderer)
            write(shares[index], style: .label.with(weight: .semibold), x: area.maxX, y: middle, alignment: .trailing, renderer)
            if index < count - 1 {
                PDFInk.rule(from: CGPoint(x: left, y: middle + 8.5), to: CGPoint(x: area.maxX, y: middle + 8.5), width: 0.4, in: renderer.cgContext)
            }
        }
    }
}
