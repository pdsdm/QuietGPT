import CoreText
import SwiftUI
import UIKit

struct PDFTextStyle {
    var size: CGFloat
    var weight = Font.Weight.regular
    var color = PDFInk.black
    var mono = false
    var lineHeight: CGFloat

    static let body = PDFTextStyle(size: 10.8, lineHeight: 16.6)
    static let quote = PDFTextStyle(size: 10.8, color: PDFInk.gray, lineHeight: 16.6)
    static let cell = PDFTextStyle(size: 9.4, lineHeight: 13.6)
    static let small = PDFTextStyle(size: 8.8, color: PDFInk.gray, lineHeight: 12.8)
    static let label = PDFTextStyle(size: 8.4, lineHeight: 11.5)
    static let code = PDFTextStyle(size: 8.8, mono: true, lineHeight: 13)
    static let chartTitle = PDFTextStyle(size: 11.4, weight: .semibold, lineHeight: 15.5)

    static func heading(_ level: Int) -> PDFTextStyle {
        switch level {
        case 1, 2: PDFTextStyle(size: 16, weight: .semibold, lineHeight: 21)
        case 3: PDFTextStyle(size: 12.6, weight: .semibold, lineHeight: 17.5)
        default: PDFTextStyle(size: 10.8, weight: .semibold, lineHeight: 16.6)
        }
    }

    func with(color: UIColor? = nil, weight: Font.Weight? = nil, size: CGFloat? = nil) -> PDFTextStyle {
        var style = self
        if let color { style.color = color }
        if let weight { style.weight = weight }
        if let size { style.size = size }
        return style
    }

    func font(strong: Bool = false, slanted: Bool = false, mono code: Bool = false) -> UIFont {
        let monospaced = mono || code
        let face: UIFont
        if monospaced {
            face = .monospacedSystemFont(ofSize: mono ? size : size * 0.92, weight: strong ? .semibold : .regular)
        } else {
            let chosen = strong ? Font.Weight.semibold : weight
            face = BrandFont.uiFont(size: size, weight: chosen) ?? .systemFont(ofSize: size, weight: chosen == .regular ? .regular : .semibold)
        }
        guard slanted else { return face }
        return UIFont(descriptor: face.fontDescriptor.withMatrix(CGAffineTransform(a: 1, b: 0, c: 0.2, d: 1, tx: 0, ty: 0)), size: face.pointSize)
    }
}

enum PDFInk {
    static let black = UIColor(white: 0.04, alpha: 1)
    static let gray = UIColor(white: 0.36, alpha: 1)
    static let line = UIColor(white: 0.84, alpha: 1)
    static let soft = UIColor(white: 0.955, alpha: 1)

    static let link = NSAttributedString.Key("QuietGPTPDFLink")
    static let quiet = NSAttributedString.Key("QuietGPTPDFQuiet")
    static let strike = NSAttributedString.Key("QuietGPTPDFStrike")

    enum Alignment {
        case leading
        case center
        case trailing
    }

    static func clean(_ text: String) -> String {
        let spaced = text.precomposedStringWithCanonicalMapping
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\t", with: "    ")
        return String(String.UnicodeScalarView(spaced.unicodeScalars.filter { $0 == "\n" || $0.properties.generalCategory != .control }))
    }

    static func plain(_ text: String, style: PDFTextStyle) -> NSAttributedString {
        NSAttributedString(string: clean(text), attributes: [.font: style.font(), .foregroundColor: style.color, .ligature: 0])
    }

    static func inline(_ text: String, style: PDFTextStyle, showsHost: Bool = false, underlines: Bool = true) -> NSAttributedString {
        let source = clean(text).replacingOccurrences(of: #"(?i)<br\s*/?>"#, with: "\n", options: .regularExpression)
        let parsed = AttributedString.inlineMarkdown(source)
        let result = NSMutableAttributedString()
        var last: URL?
        for run in parsed.runs {
            let intent = run.inlinePresentationIntent ?? []
            var attributes: [NSAttributedString.Key: Any] = [
                .font: style.font(strong: intent.contains(.stronglyEmphasized), slanted: intent.contains(.emphasized), mono: intent.contains(.code)),
                .foregroundColor: style.color,
                .ligature: 0,
            ]
            if intent.contains(.strikethrough) { attributes[strike] = true }
            if let url = run.link, opens(url) {
                attributes[link] = url
                if !underlines { attributes[quiet] = true }
                last = url
            }
            result.append(NSAttributedString(string: String(parsed.characters[run.range]), attributes: attributes))
        }
        if showsHost, let url = last, let host = url.host()?.replacingOccurrences(of: "www.", with: ""), !result.string.localizedCaseInsensitiveContains(host) {
            result.append(NSAttributedString(string: "  \(host)", attributes: [.font: PDFTextStyle.small.font(), .foregroundColor: gray]))
        }
        return result
    }

    static func opens(_ url: URL) -> Bool {
        switch url.scheme?.lowercased() {
        case "http", "https": url.host()?.isEmpty == false
        case "mailto": true
        default: false
        }
    }

    static func lines(_ string: NSAttributedString, width: CGFloat, justified: Bool = false) -> [CTLine] {
        let text = string.string as NSString
        var result: [CTLine] = []
        var start = 0
        while start < text.length {
            let newline = text.range(of: "\n", range: NSRange(location: start, length: text.length - start))
            let end = newline.location == NSNotFound ? text.length : newline.location
            if end > start {
                let part = string.attributedSubstring(from: NSRange(location: start, length: end - start))
                let typesetter = CTTypesetterCreateWithAttributedString(part)
                var position = 0
                while position < part.length {
                    let count = min(part.length - position, max(1, CTTypesetterSuggestLineBreak(typesetter, position, Double(max(1, width)))))
                    let line = CTTypesetterCreateLine(typesetter, CFRange(location: position, length: count))
                    let fills = justified && position + count < part.length && self.width(line) > width * 0.75
                    result.append(fills ? CTLineCreateJustifiedLine(line, 1, Double(width)) ?? line : line)
                    position += count
                }
            }
            start = end + 1
        }
        return result
    }

    static func width(_ line: CTLine) -> CGFloat {
        max(0, CTLineGetTypographicBounds(line, nil, nil, nil) - CTLineGetTrailingWhitespaceWidth(line))
    }

    static func width(_ text: String, style: PDFTextStyle) -> CGFloat {
        width(CTLineCreateWithAttributedString(plain(text, style: style)))
    }

    static func fitted(_ text: String, style: PDFTextStyle, width: CGFloat) -> CTLine {
        let string = plain(text.replacingOccurrences(of: "\n", with: " "), style: style)
        let line = CTLineCreateWithAttributedString(string)
        guard self.width(line) > width else { return line }
        let token = CTLineCreateWithAttributedString(plain("…", style: style))
        return CTLineCreateTruncatedLine(line, Double(max(1, width)), .end, token) ?? token
    }

    static func draw(_ line: CTLine, in renderer: UIGraphicsPDFRendererContext, x: CGFloat, baseline: CGFloat, alignment: Alignment = .leading) {
        let context = renderer.cgContext
        let shift: CGFloat = switch alignment {
        case .leading: 0
        case .center: -width(line) / 2
        case .trailing: -width(line)
        }
        let origin = CGPoint(x: x + shift, y: baseline)
        context.saveGState()
        context.translateBy(x: origin.x, y: origin.y)
        context.scaleBy(x: 1, y: -1)
        context.textMatrix = .identity
        context.textPosition = .zero
        CTLineDraw(line, context)
        context.restoreGState()
        marks(of: line, at: origin, in: renderer)
    }

    static func rule(from start: CGPoint, to end: CGPoint, width: CGFloat = 0.6, color: UIColor = line, dash: [CGFloat] = [], in context: CGContext) {
        context.saveGState()
        context.setStrokeColor(color.cgColor)
        context.setLineWidth(width)
        context.setLineDash(phase: 0, lengths: dash)
        context.move(to: start)
        context.addLine(to: end)
        context.strokePath()
        context.restoreGState()
    }

    private static func marks(of line: CTLine, at origin: CGPoint, in renderer: UIGraphicsPDFRendererContext) {
        guard let runs = CTLineGetGlyphRuns(line) as? [CTRun] else { return }
        let limit = width(line)
        var links: [(url: URL, start: CGFloat, end: CGFloat, quiet: Bool)] = []
        for run in runs {
            let attributes = CTRunGetAttributes(run) as NSDictionary
            let url = attributes[link.rawValue] as? URL
            let struck = attributes[strike.rawValue] != nil
            guard url != nil || struck else { continue }
            let range = CTRunGetStringRange(run)
            let edges = [CTLineGetOffsetForStringIndex(line, range.location, nil), CTLineGetOffsetForStringIndex(line, range.location + range.length, nil)]
            let start = min(limit, edges.min() ?? 0), end = min(limit, edges.max() ?? 0)
            guard end > start else { continue }
            if struck {
                rule(from: CGPoint(x: origin.x + start, y: origin.y - 3.4), to: CGPoint(x: origin.x + end, y: origin.y - 3.4), color: black, in: renderer.cgContext)
            }
            guard let url else { continue }
            if let previous = links.last, previous.url == url, abs(previous.end - start) < 1 {
                links[links.count - 1].end = end
            } else {
                links.append((url, start, end, attributes[quiet.rawValue] != nil))
            }
        }
        for item in links {
            if !item.quiet { rule(from: CGPoint(x: origin.x + item.start, y: origin.y + 2.3), to: CGPoint(x: origin.x + item.end, y: origin.y + 2.3), width: 0.5, color: UIColor(white: 0.5, alpha: 1), in: renderer.cgContext) }
            renderer.setURL(item.url, for: CGRect(x: origin.x + item.start, y: renderer.format.bounds.height - origin.y - 3.5, width: item.end - item.start, height: 13.5))
        }
    }
}
