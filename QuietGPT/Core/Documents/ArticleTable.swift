import CoreText
import UIKit

struct ArticleTable {
    let rows: [[String]]
    let width: CGFloat

    private static let gap: CGFloat = 14
    private static let padding: CGFloat = 5.5
    private static let widestColumns = 9

    func pieces() -> [ArticlePDF.Piece] {
        let columns = rows.map(\.count).max() ?? 0
        guard columns > 0 else { return [] }
        guard columns <= Self.widestColumns else {
            return Self(rows: rows.map { [$0.filter { !$0.isEmpty }.joined(separator: " · ")] }, width: width).pieces()
        }
        let size: CGFloat = columns > 6 ? 7.6 : columns > 4 ? 8.6 : PDFTextStyle.cell.size
        var style = PDFTextStyle.cell.with(size: size)
        style.lineHeight = (size * 1.45).rounded(.up)
        let cells = rows.enumerated().map { index, row in
            (0..<columns).map { column in
                PDFInk.inline(column < row.count ? row[column] : "", style: index == 0 ? style.with(weight: .semibold) : style)
            }
        }
        let numeric = (0..<columns).map(isNumeric)
        let widths = Self.widths(
            natural: (0..<columns).map { column in cells.map { Self.natural($0[column]) }.max() ?? 0 },
            narrow: (0..<columns).map { column in cells.map { Self.longestWord($0[column]) }.max() ?? 0 },
            available: width - Self.gap * CGFloat(columns - 1)
        )
        var header: [ArticlePDF.Piece] = []
        var result: [ArticlePDF.Piece] = []
        for (index, row) in cells.enumerated() {
            var pieces = slices(row.enumerated().map { PDFInk.lines($1, width: widths[$0]) }, widths: widths, numeric: numeric, style: style, heading: index == 0)
            if index == 0 {
                for position in pieces.indices { pieces[position].keeps = rows.count > 1 }
                if pieces.reduce(0, { $0 + $1.height }) < 110 { header = pieces }
            } else {
                for position in pieces.indices { pieces[position].header = header }
                if index == cells.count - 2, pieces.count < 8 { pieces[pieces.count - 1].keeps = true }
            }
            result += pieces
        }
        return result
    }

    private func slices(_ cells: [[CTLine]], widths: [CGFloat], numeric: [Bool], style: PDFTextStyle, heading: Bool) -> [ArticlePDF.Piece] {
        let count = max(1, cells.map(\.count).max() ?? 1)
        return (0..<count).map { index in
            let above = index == 0 ? Self.padding : 0
            let below = index == count - 1 ? Self.padding : 0
            let height = above + style.lineHeight + below
            return ArticlePDF.Piece(height: height, keeps: index < count - 1 && (count <= 14 || index == 0 || index == count - 2)) { renderer, origin in
                var x = origin.x
                for (column, lines) in cells.enumerated() {
                    if index < lines.count {
                        PDFInk.draw(lines[index], in: renderer, x: numeric[column] ? x + widths[column] : x, baseline: ArticlePDF.baseline(style, y: origin.y + above), alignment: numeric[column] ? .trailing : .leading)
                    }
                    x += widths[column] + Self.gap
                }
                if index == count - 1 {
                    let y = origin.y + height
                    PDFInk.rule(from: CGPoint(x: origin.x, y: y), to: CGPoint(x: origin.x + width, y: y), width: heading ? 0.9 : 0.5, color: heading ? PDFInk.black : PDFInk.line, in: renderer.cgContext)
                }
            }
        }
    }

    static func widths(natural: [CGFloat], narrow: [CGFloat], available: CGFloat) -> [CGFloat] {
        guard !natural.isEmpty else { return [] }
        let total = natural.reduce(0, +)
        guard total > available else {
            let extra = (available - total) / CGFloat(natural.count)
            return natural.map { $0 + extra }
        }
        let least = narrow.map { min($0, available / 2) }
        let leastTotal = least.reduce(0, +)
        guard leastTotal < available else { return least.map { $0 * available / leastTotal } }
        let share = (available - leastTotal) / max(1, zip(natural, least).reduce(0) { $0 + max(0, $1.0 - $1.1) })
        return zip(natural, least).map { $1 + max(0, $0 - $1) * share }
    }

    private static func natural(_ string: NSAttributedString) -> CGFloat {
        (PDFInk.lines(string, width: 100_000).map { PDFInk.width($0) }.max() ?? 0) + 1
    }

    private static func longestWord(_ string: NSAttributedString) -> CGFloat {
        let text = string.string as NSString
        var widest: CGFloat = 0
        var start = 0
        while start < text.length {
            let space = text.rangeOfCharacter(from: .whitespacesAndNewlines, range: NSRange(location: start, length: text.length - start))
            let end = space.location == NSNotFound ? text.length : space.location
            if end > start {
                let word = string.attributedSubstring(from: NSRange(location: start, length: end - start))
                widest = max(widest, PDFInk.width(CTLineCreateWithAttributedString(word)))
            }
            start = end + 1
        }
        return widest + 1
    }

    private func isNumeric(_ column: Int) -> Bool {
        let cells = rows.dropFirst().compactMap { column < $0.count ? $0[column] : nil }.filter { !$0.isEmpty }
        return !cells.isEmpty && cells.allSatisfy { cell in
            cell.count <= 18 && cell.replacingOccurrences(of: "**", with: "").range(of: #"^[-+−~≈<>]?\s*[$€£]?\s*\d[\d.,\s]*\s*(%|€|\$|£|[kKMG]?|mil|M€)$|^[-–—]$"#, options: .regularExpression) != nil
        }
    }
}
