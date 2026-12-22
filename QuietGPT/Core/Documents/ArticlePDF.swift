import CoreText
import UIKit

enum ArticlePDF {
    static let page = CGRect(x: 0, y: 0, width: 595.2, height: 841.8)
    static let margin: CGFloat = 66
    static let top: CGFloat = 86
    static let bottom: CGFloat = 841.8 - 78
    static var width: CGFloat { page.width - margin * 2 }

    struct Piece {
        var height: CGFloat
        var space: CGFloat = 0
        var keeps = false
        var header: [Piece] = []
        var compact: (() -> Piece)?
        var draw: (UIGraphicsPDFRendererContext, CGPoint) -> Void = { _, _ in }
    }

    private struct Placed {
        let piece: Piece
        let y: CGFloat
    }

    static func data(title: String, markdown: String, date: Date = .now) -> Data {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let locale = Locale(identifier: DeepLanguage.code(of: "\(title). \(String(markdown.prefix(1200)))", history: []))
        let pages = paginate(opening(title: title, date: date, locale: locale) + body(blocks(markdown, title: title), locale: locale))
        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = [
            kCGPDFContextTitle as String: title.isEmpty ? String(localized: "Document") : title,
            kCGPDFContextCreator as String: "QuietGPT",
        ]
        return UIGraphicsPDFRenderer(bounds: page, format: format).pdfData { renderer in
            for (index, pieces) in pages.enumerated() {
                renderer.beginPage()
                for placed in pieces {
                    placed.piece.draw(renderer, CGPoint(x: margin, y: placed.y))
                }
                if index > 0 { header(title: title, in: renderer) }
                footer(number: index + 1, count: pages.count, in: renderer)
            }
        }
    }

    static func title(in markdown: String) -> String? {
        guard let first = MarkdownBlocks.parse(markdown).first, first.kind == .heading(1) else { return nil }
        let title = words(first.text)
        return title.isEmpty ? nil : title
    }

    static func title(from prompt: String) -> String {
        let line = words(prompt.split(whereSeparator: \.isNewline).first.map(String.init) ?? "")
        guard !line.isEmpty else { return String(localized: "Document") }
        let short = line.count <= 90 ? line : line.prefix(90).split(separator: " ").dropLast().joined(separator: " ") + "…"
        return short.prefix(1).uppercased() + short.dropFirst()
    }

    static func fileName(for title: String, taken: (String) -> Bool = { _ in false }) -> String {
        let marks = CharacterSet(charactersIn: "/\\:*?\"<>|¿¡@%#").union(.controlCharacters).union(.newlines)
        let safe = title.replacingOccurrences(of: ": ", with: " - ").components(separatedBy: marks).joined(separator: " ").split(separator: " ").joined(separator: " ")
        var base = String(safe.prefix(60)).trimmingCharacters(in: CharacterSet(charactersIn: " .…,;"))
        if base.isEmpty { base = String(localized: "Document") }
        var name = "\(base).pdf"
        var number = 2
        while taken(name) {
            name = "\(base) \(number).pdf"
            number += 1
        }
        return name
    }

    static func plainText(title: String, markdown: String) -> String {
        let parts = blocks(markdown, title: title).compactMap { block -> String? in
            switch block.kind {
            case .rule: nil
            case .table: MarkdownBlocks.rows(block.text).map { $0.map(words).joined(separator: " | ") }.joined(separator: "\n")
            case .code: block.text
            case .numbered(let number): "\(number). \(words(block.text))"
            case .bullet: "- \(words(block.text))"
            case .chart(let chart): plainText(of: chart)
            case .paragraph, .heading, .quote: words(block.text)
            }
        }
        return ([title] + parts).filter { !$0.isEmpty }.joined(separator: "\n\n")
    }

    private static func plainText(of chart: ChatChart) -> String {
        let rows = chart.labels.indices.map { index in
            "\(chart.labels[index]): " + chart.series.map { series in
                let value = series.values[index].formatted(.number.precision(.fractionLength(0...4)))
                return chart.series.count > 1 ? "\(series.name) \(value)" : value
            }.joined(separator: ", ")
        }
        let heading = [chart.title, chart.unit.map { "(\($0))" } ?? ""].filter { !$0.isEmpty }.joined(separator: " ")
        return ([heading] + rows + [chart.note ?? ""]).filter { !$0.isEmpty }.joined(separator: "\n")
    }

    private static func words(_ text: String) -> String {
        String(AttributedString.inlineMarkdown(PDFInk.clean(text)).characters).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func blocks(_ markdown: String, title: String) -> [MarkdownBlock] {
        var blocks = MarkdownBlocks.parse(ChatChart.withoutBrokenBlocks(markdown))
        if let first = blocks.first, case .heading = first.kind, words(first.text).caseInsensitiveCompare(title) == .orderedSame {
            blocks.removeFirst()
        }
        return blocks
    }

    private static func opening(title: String, date: Date, locale: Locale) -> [Piece] {
        let day = date.formatted(Date.FormatStyle(date: .long, time: .omitted, locale: locale))
        return [ArticleCover(title: title, day: day).piece(), Piece(height: 16)]
    }

    private static func body(_ blocks: [MarkdownBlock], locale: Locale) -> [Piece] {
        var result: [Piece] = []
        var inSources = false
        var previous: MarkdownBlock.Kind?
        for block in blocks {
            var pieces: [Piece] = []
            var space: CGFloat = 9
            switch block.kind {
            case .heading(let level):
                inSources = DeepLanguage.isSourcesTitle(words(block.text))
                let style = PDFTextStyle.heading(level)
                pieces = text(PDFInk.inline(block.text, style: style, underlines: false), style: style) { renderer, point in
                    guard level <= 2 else { return }
                    renderer.cgContext.setFillColor(PDFInk.black.cgColor)
                    renderer.cgContext.fill(CGRect(x: point.x - 17, y: point.y - 9.2, width: 7, height: 7))
                }
                for index in pieces.indices { pieces[index].keeps = true }
                space = level <= 2 ? 24 : 16
            case .paragraph where block.isByline:
                pieces = text(PDFInk.plain(words(block.text), style: .small), style: .small)
                for index in pieces.indices { pieces[index].keeps = true }
            case .paragraph:
                pieces = text(PDFInk.inline(block.text, style: .body, showsHost: inSources), style: .body, justified: !inSources)
                if block.text.hasSuffix(":"), !pieces.isEmpty { pieces[pieces.count - 1].keeps = true }
            case .bullet:
                pieces = item(block.text, marker: nil, showsHost: inSources)
                if previous == .bullet { space = 4.5 }
            case .numbered(let number):
                pieces = item(block.text, marker: "\(number).", showsHost: inSources)
                if case .numbered = previous { space = 4.5 }
            case .quote:
                pieces = quote(block.text)
                space = 13
            case .code:
                pieces = code(block.text)
                space = 13
            case .rule:
                pieces = [Piece(height: 1) { renderer, origin in
                    PDFInk.rule(from: origin, to: CGPoint(x: origin.x + width, y: origin.y), in: renderer.cgContext)
                }]
                space = 15
            case .table:
                pieces = ArticleTable(rows: MarkdownBlocks.rows(block.text), width: width).pieces()
                space = 12
            case .chart(let chart):
                pieces = [chartPiece(chart, locale: locale)]
                space = 18
            }
            guard !pieces.isEmpty else { continue }
            switch previous {
            case .heading: space = block.isByline ? 3 : 6
            case .chart: space = max(space, 20)
            case .table, .quote, .code, .rule: space = max(space, 15)
            default: break
            }
            pieces[0].space = space
            previous = block.kind
            result += pieces
        }
        return result
    }

    private static func chartPiece(_ chart: ChatChart, locale: Locale) -> Piece {
        var piece = ArticleChart(chart: chart, width: width, locale: locale).piece()
        piece.compact = { ArticleChart(chart: chart, width: width, locale: locale, scale: 0.68).piece() }
        return piece
    }

    static func baseline(_ style: PDFTextStyle, y: CGFloat) -> CGFloat {
        y + style.lineHeight / 2 + style.size * 0.35
    }

    private static func text(
        _ string: NSAttributedString,
        style: PDFTextStyle,
        indent: CGFloat = 0,
        justified: Bool = false,
        first: @escaping (UIGraphicsPDFRendererContext, CGPoint) -> Void = { _, _ in }
    ) -> [Piece] {
        let lines = PDFInk.lines(string, width: width - indent, justified: justified)
        return lines.enumerated().map { index, line in
            Piece(height: style.lineHeight, keeps: lines.count > 1 && (index == 0 || index == lines.count - 2)) { renderer, origin in
                let baseline = baseline(style, y: origin.y)
                if index == 0 { first(renderer, CGPoint(x: origin.x, y: baseline)) }
                PDFInk.draw(line, in: renderer, x: origin.x + indent, baseline: baseline)
            }
        }
    }

    private static func item(_ words: String, marker: String?, showsHost: Bool) -> [Piece] {
        let string = PDFInk.inline(words, style: .body, showsHost: showsHost)
        guard let marker else {
            return text(string, style: .body, indent: 15, justified: !showsHost) { renderer, point in
                renderer.cgContext.setFillColor(PDFInk.black.cgColor)
                renderer.cgContext.fill(CGRect(x: point.x + 1, y: point.y - 5.6, width: 3.4, height: 3.4))
            }
        }
        let style = PDFTextStyle.body.with(color: PDFInk.gray)
        return text(string, style: .body, indent: max(18, PDFInk.width(marker, style: style) + 7), justified: !showsHost) { renderer, point in
            PDFInk.draw(CTLineCreateWithAttributedString(PDFInk.plain(marker, style: style)), in: renderer, x: point.x, baseline: point.y)
        }
    }

    private static func quote(_ words: String) -> [Piece] {
        text(PDFInk.inline(words, style: .quote), style: .quote, indent: 16, justified: true).map { piece in
            var barred = piece
            barred.draw = { renderer, origin in
                renderer.cgContext.setFillColor(PDFInk.black.cgColor)
                renderer.cgContext.fill(CGRect(x: origin.x, y: origin.y, width: 1.6, height: piece.height + 0.2))
                piece.draw(renderer, origin)
            }
            return barred
        }
    }

    private static func code(_ words: String) -> [Piece] {
        let source = words.trimmingCharacters(in: .newlines).replacingOccurrences(of: "\n\n", with: "\n \n")
        let pieces = text(PDFInk.plain(source, style: .code), style: .code, indent: 10)
        guard !pieces.isEmpty else { return [] }
        func band(_ height: CGFloat, keeps: Bool, inner: Piece? = nil) -> Piece {
            Piece(height: height, keeps: keeps) { renderer, origin in
                renderer.cgContext.setFillColor(PDFInk.soft.cgColor)
                renderer.cgContext.fill(CGRect(x: origin.x, y: origin.y, width: width, height: height + 0.2))
                inner?.draw(renderer, origin)
            }
        }
        let lines = pieces.enumerated().map { index, piece in
            band(piece.height, keeps: piece.keeps || index == pieces.count - 1, inner: piece)
        }
        return [band(7, keeps: true)] + lines + [band(7, keeps: false)]
    }

    private static func paginate(_ pieces: [Piece]) -> [[Placed]] {
        var pages: [[Placed]] = [[]]
        var y = top
        var index = 0

        func place(_ piece: Piece) {
            if !pages[pages.count - 1].isEmpty { y += piece.space }
            pages[pages.count - 1].append(Placed(piece: piece, y: y))
            y += piece.height
        }

        func turn(for piece: Piece) {
            pages.append([])
            y = top
            piece.header.forEach(place)
        }

        while index < pieces.count {
            var end = index
            while end < pieces.count - 1, pieces[end].keeps { end += 1 }
            var group = Array(pieces[index...end])
            var height = group.reduce(0) { $0 + $1.space + $1.height }
            if y + height > bottom, let last = group.last, var small = last.compact?(), y + height - last.height + small.height <= bottom {
                small.space = last.space
                group[group.count - 1] = small
                height += small.height - last.height
            }
            let fits = height <= bottom - top - pieces[index].header.reduce(0) { $0 + $1.height }
            if fits, y + height > bottom, !pages[pages.count - 1].isEmpty { turn(for: pieces[index]) }
            for piece in group {
                if y + piece.space + piece.height > bottom, !pages[pages.count - 1].isEmpty { turn(for: piece) }
                place(piece)
            }
            index = end + 1
        }
        return pages
    }

    private static func header(title: String, in renderer: UIGraphicsPDFRendererContext) {
        ArticleCover.drawMark(at: CGPoint(x: margin, y: 38), size: 13, color: PDFInk.black, in: renderer.cgContext)
        PDFInk.draw(PDFInk.fitted(title, style: .small, width: width - 24), in: renderer, x: margin + 21, baseline: 48)
        PDFInk.rule(from: CGPoint(x: margin, y: 62), to: CGPoint(x: page.width - margin, y: 62), in: renderer.cgContext)
    }

    private static func footer(number: Int, count: Int, in renderer: UIGraphicsPDFRendererContext) {
        let baseline = page.height - 42
        let name = PDFTextStyle.small.with(color: PDFInk.black, weight: .semibold)
        PDFInk.draw(CTLineCreateWithAttributedString(PDFInk.plain(BrandFont.name, style: name)), in: renderer, x: margin, baseline: baseline)
        let figure = CTLineCreateWithAttributedString(PDFInk.plain("\(number) / \(count)", style: .small))
        PDFInk.draw(figure, in: renderer, x: page.width - margin, baseline: baseline, alignment: .trailing)
    }
}
