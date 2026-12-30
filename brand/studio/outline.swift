import CoreText
import Foundation

let arguments = CommandLine.arguments
guard arguments.count == 3,
      let provider = CGDataProvider(url: URL(fileURLWithPath: arguments[1]) as CFURL),
      let face = CGFont(provider) else {
    print("Usage: swift outline.swift <font.ttf> <text>")
    exit(1)
}

let size: CGFloat = 100
let font = CTFontCreateWithGraphicsFont(face, size, nil, nil)
let text = NSAttributedString(string: arguments[2], attributes: [
    NSAttributedString.Key(kCTFontAttributeName as String): font,
    NSAttributedString.Key(kCTKernAttributeName as String): -size * 0.025,
])
let line = CTLineCreateWithAttributedString(text)
let outline = CGMutablePath()
for run in CTLineGetGlyphRuns(line) as! [CTRun] {
    let count = CTRunGetGlyphCount(run)
    var glyphs = [CGGlyph](repeating: 0, count: count)
    var points = [CGPoint](repeating: .zero, count: count)
    CTRunGetGlyphs(run, CFRange(location: 0, length: 0), &glyphs)
    CTRunGetPositions(run, CFRange(location: 0, length: 0), &points)
    for index in 0..<count {
        guard let glyph = CTFontCreatePathForGlyph(font, glyphs[index], nil) else { continue }
        outline.addPath(glyph, transform: CGAffineTransform(translationX: points[index].x, y: points[index].y))
    }
}

func write(_ point: CGPoint) -> String {
    String(format: "%.2f %.2f", point.x, -point.y)
}

var path = ""
outline.applyWithBlock { element in
    let points = element.pointee.points
    switch element.pointee.type {
    case .moveToPoint: path += "M" + write(points[0])
    case .addLineToPoint: path += "L" + write(points[0])
    case .addQuadCurveToPoint: path += "Q" + write(points[0]) + " " + write(points[1])
    case .addCurveToPoint: path += "C" + write(points[0]) + " " + write(points[1]) + " " + write(points[2])
    case .closeSubpath: path += "Z"
    @unknown default: break
    }
}
let box = outline.boundingBoxOfPath
let report: [String: Any] = ["path": path, "x": box.minX, "width": box.width, "top": box.maxY, "bottom": box.minY, "cap": CTFontGetCapHeight(font)]
print(String(data: try JSONSerialization.data(withJSONObject: report), encoding: .utf8)!)
