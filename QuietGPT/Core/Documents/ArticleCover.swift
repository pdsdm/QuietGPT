import CoreText
import UIKit

struct ArticleCover {
    let title: String
    let day: String

    private static let art: CGFloat = 148
    private static let foot: CGFloat = 30
    private static let mark: CGFloat = 30
    private static let step: CGFloat = 7
    private static let mostLines = 12
    private static let paper = UIColor(white: 1, alpha: 1)

    func piece() -> ArticlePDF.Piece {
        let style = Self.style(for: title)
        let lines = Array(PDFInk.lines(PDFInk.plain(title, style: style), width: ArticlePDF.width).prefix(Self.mostLines))
        let date = PDFTextStyle.small.with(color: UIColor(white: 0.68, alpha: 1), size: 9.8)
        let titleHeight = CGFloat(lines.count) * style.lineHeight
        let height = Self.art + titleHeight + (lines.isEmpty ? 0 : 10) + date.lineHeight + Self.foot
        return ArticlePDF.Piece(height: height - ArticlePDF.top) { renderer, origin in
            let context = renderer.cgContext
            context.setFillColor(PDFInk.black.cgColor)
            context.fill(CGRect(x: 0, y: 0, width: ArticlePDF.page.width, height: height))
            drawArt(in: context)
            Self.drawMark(at: CGPoint(x: origin.x, y: 46), size: Self.mark, color: Self.paper, in: context)
            let name = PDFTextStyle(size: 17, weight: .semibold, color: Self.paper, lineHeight: 22)
            PDFInk.draw(CTLineCreateWithAttributedString(PDFInk.plain(BrandFont.name, style: name)), in: renderer, x: origin.x + Self.mark + 11, baseline: 46 + Self.mark / 2 + 6)
            var y = Self.art
            for line in lines {
                PDFInk.draw(line, in: renderer, x: origin.x, baseline: ArticlePDF.baseline(style, y: y))
                y += style.lineHeight
            }
            if !lines.isEmpty { y += 10 }
            PDFInk.draw(CTLineCreateWithAttributedString(PDFInk.plain(day, style: date)), in: renderer, x: origin.x, baseline: ArticlePDF.baseline(date, y: y))
        }
    }

    static func drawMark(at origin: CGPoint, size: CGFloat, color: UIColor, in context: CGContext) {
        let cell = size / CGFloat(LockMark.size)
        let gap = cell * 0.1
        context.setFillColor(color.cgColor)
        context.fill(LockMark.cells.map { item in
            CGRect(x: origin.x + CGFloat(item.column) * cell, y: origin.y + CGFloat(item.row) * cell, width: cell - gap, height: cell - gap)
        })
    }

    private static func style(for title: String) -> PDFTextStyle {
        let sizes: [CGFloat] = [31, 26, 21]
        let styles = sizes.map { PDFTextStyle(size: $0, weight: .semibold, color: paper, lineHeight: ($0 * 1.18).rounded(.up)) }
        return styles.first { PDFInk.lines(PDFInk.plain(title, style: $0), width: ArticlePDF.width).count <= 3 } ?? styles[2]
    }

    private func drawArt(in context: CGContext) {
        let phase = Double(title.unicodeScalars.reduce(UInt32(7)) { $0 &* 31 &+ $1.value } % 628) / 100
        var levels: [Int: [CGRect]] = [:]
        for row in 0..<Int(Self.art / Self.step) {
            for column in 0...Int(ArticlePDF.page.width / Self.step) {
                let x = (CGFloat(column) + 0.5) * Self.step, y = (CGFloat(row) + 0.5) * Self.step
                let light = Self.light(x: x, y: y, phase: phase)
                guard light > 0.06 else { continue }
                let side = Self.step * (0.16 + 0.72 * light)
                levels[Int((light * 5).rounded()), default: []].append(CGRect(x: x - side / 2, y: y - side / 2, width: side, height: side))
            }
        }
        for (level, squares) in levels {
            context.setFillColor(UIColor(white: 0.24 + 0.15 * CGFloat(level), alpha: 1).cgColor)
            context.fill(squares)
        }
    }

    private static func light(x: CGFloat, y: CGFloat, phase: Double) -> CGFloat {
        let u = Double(x) / 100, v = Double(y) / 100
        let bend = 1.5 * sin(u * 0.95 + phase) + 0.8 * sin(v * 2.3 - u * 0.6 + phase * 1.7)
        let fold = sin(u * 1.5 + v * 2.6 + bend)
        let shine = pow(max(0, fold), 2.2)
        let across = min(1, max(0, (x - 190) / 260))
        let down = min(1, max(0, (art - 10 - y) / 80))
        return CGFloat(shine) * across * down
    }
}
