import SwiftUI

struct MarkdownTable: View {
    let text: String

    @Environment(\.palette) private var palette
    @State private var available: CGFloat = 0

    var body: some View {
        let rows = MarkdownBlocks.rows(text)
        let columns = rows.map(\.count).max() ?? 0
        let numeric = (0..<columns).map { Self.isNumeric(column: $0, in: rows) }
        ScrollView(.horizontal) {
            TableLayout(columns: columns, available: available) {
                ForEach(0..<(rows.count * columns), id: \.self) { index in
                    let row = index / columns, column = index % columns
                    cell(column < rows[row].count ? rows[row][column] : "", heading: row == 0, numeric: numeric[column])
                        .padding(.trailing, column < columns - 1 ? 18 : 0)
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: numeric[column] ? .topTrailing : .topLeading)
                        .overlay(alignment: .bottom) {
                            if row < rows.count - 1 {
                                Rectangle().fill(row == 0 ? palette.text2 : palette.line).frame(height: 1)
                            }
                        }
                }
            }
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { available = $0 }
    }

    private func cell(_ text: String, heading: Bool, numeric: Bool) -> some View {
        InlineText.text(.inlineMarkdown(text), color: palette.text)
            .font(QuietGPTFont.subheadline)
            .fontWeight(heading ? .medium : .regular)
            .monospacedDigit()
            .foregroundStyle(palette.text)
            .multilineTextAlignment(numeric ? .trailing : .leading)
    }

    private static func isNumeric(column: Int, in rows: [[String]]) -> Bool {
        let cells = rows.dropFirst().compactMap { row in column < row.count ? row[column] : nil }.filter { !$0.isEmpty }
        return !cells.isEmpty && cells.allSatisfy(isNumber)
    }

    private static func isNumber(_ cell: String) -> Bool {
        var text = cell.filter { !$0.isWhitespace }
        if text.hasSuffix("%") { text.removeLast() }
        return Double(text.replacingOccurrences(of: ",", with: ".")) != nil
    }
}

struct TableLayout: Layout {
    static let narrowest: CGFloat = 124
    static let widest: CGFloat = 280

    let columns: Int
    let available: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let widths = widths(subviews)
        return CGSize(width: widths.reduce(0, +), height: heights(subviews, widths: widths).reduce(0, +))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let widths = widths(subviews)
        var y = bounds.minY
        for (row, height) in heights(subviews, widths: widths).enumerated() {
            var x = bounds.minX
            for column in 0..<columns {
                subviews[row * columns + column].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(width: widths[column], height: height))
                x += widths[column]
            }
            y += height
        }
    }

    private func widths(_ subviews: Subviews) -> [CGFloat] {
        guard columns > 0 else { return [] }
        var natural = [CGFloat](repeating: 0, count: columns)
        for (index, view) in subviews.enumerated() {
            natural[index % columns] = max(natural[index % columns], view.sizeThatFits(.unspecified).width.rounded(.up))
        }
        return Self.share(natural, available: available)
    }

    private func heights(_ subviews: Subviews, widths: [CGFloat]) -> [CGFloat] {
        guard columns > 0 else { return [] }
        return stride(from: 0, to: subviews.count, by: columns).map { start in
            (0..<columns).map { subviews[start + $0].sizeThatFits(ProposedViewSize(width: widths[$0], height: nil)).height }.max() ?? 0
        }
    }

    static func share(_ natural: [CGFloat], available: CGFloat) -> [CGFloat] {
        guard !natural.isEmpty else { return [] }
        let total = natural.reduce(0, +)
        guard total > available else {
            var widths = natural
            widths[widths.count - 1] += available - total
            return widths
        }
        var widths = natural
        var open = Set(natural.indices)
        var room = available
        while !open.isEmpty {
            let fair = room / CGFloat(open.count)
            let fitting = open.filter { natural[$0] <= fair }
            guard !fitting.isEmpty else {
                for index in open {
                    widths[index] = min(natural[index], max(narrowest, min(widest, fair)))
                }
                break
            }
            for index in fitting { room -= natural[index] }
            open.subtract(fitting)
        }
        return widths
    }
}
