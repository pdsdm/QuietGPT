import SwiftUI

struct ArrivalAttribute: TextAttribute {
    let time: TimeInterval
    let index: Int
    let stagger: TimeInterval
}

struct ArrivalRenderer: TextRenderer {
    static let decode: TimeInterval = 0.07
    static let fade: TimeInterval = 0.1
    static let tailLength = 3

    var now: TimeInterval
    var showsTail: Bool
    var width: CGFloat
    var ink: Color

    var displayPadding: EdgeInsets {
        EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 48)
    }

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        var glyphs: AsciiPen?
        var end: (x: CGFloat, baseline: CGFloat, ascent: CGFloat)?
        for line in layout {
            for run in line {
                let arrival = run[ArrivalAttribute.self]
                guard let arrival, age(of: arrival, at: run.count) < Self.decode + Self.fade else {
                    context.draw(run)
                    let bounds = run.typographicBounds
                    end = (bounds.rect.maxX, bounds.origin.y, bounds.ascent)
                    continue
                }
                for (index, glyph) in run.enumerated() {
                    let age = age(of: arrival, at: index)
                    guard age >= 0 else { continue }
                    let bounds = glyph.typographicBounds
                    end = (bounds.rect.maxX, bounds.origin.y, bounds.ascent)
                    let shown = min(1, max(0, (age - Self.decode) / Self.fade))
                    if shown < 1 {
                        let pen = glyphs ?? AsciiPen(context: context, size: bounds.ascent * 0.86, ink: ink)
                        glyphs = pen
                        let level = 1 - age / (Self.decode + Self.fade)
                        pen.draw(level: level, seed: arrival.index + index, centre: bounds.rect.midX, baseline: bounds.origin.y, room: bounds.rect.width, opacity: 1 - shown, in: context)
                    }
                    if shown > 0 {
                        var copy = context
                        copy.opacity = shown
                        copy.draw(glyph)
                    }
                }
            }
        }
        guard showsTail, let end else { return }
        let pen = glyphs ?? AsciiPen(context: context, size: end.ascent * 0.86, ink: ink)
        let step = Int(now * 9)
        for index in 0..<Self.tailLength {
            let centre = end.x + 2 + (CGFloat(index) + 0.5) * pen.cell
            guard centre + pen.cell / 2 <= width else { return }
            let level = 0.8 - Double(index) * 0.26 + Double((step + index * 2) % 3) * 0.06
            pen.draw(level: level, seed: 0, centre: centre, baseline: end.baseline, room: pen.cell, opacity: 1 - Double(index) * 0.25, in: context)
        }
    }

    private func age(of arrival: ArrivalAttribute, at index: Int) -> TimeInterval {
        now - arrival.time - Double(arrival.index + index) * arrival.stagger
    }
}

private struct AsciiPen {
    private let marks: [GraphicsContext.ResolvedText]
    private let sizes: [CGSize]
    private let baselines: [CGFloat]
    let cell: CGFloat

    init(context: GraphicsContext, size: CGFloat, ink: Color) {
        let room = CGSize(width: 100, height: 100)
        marks = AsciiGlyphs.ramp.dropFirst().map {
            context.resolve(Text(String($0)).font(.system(size: size, weight: .regular, design: .monospaced)).foregroundStyle(ink))
        }
        sizes = marks.map { $0.measure(in: room) }
        baselines = marks.map { $0.firstBaseline(in: room) }
        cell = sizes.first?.width ?? size * 0.6
    }

    func draw(level: Double, seed: Int, centre: CGFloat, baseline: CGFloat, room: CGFloat, opacity: Double, in context: GraphicsContext) {
        let top = room < cell * 0.6 ? 1 : marks.count - 1
        let index = min(top, max(0, Int(level * Double(marks.count - 1)) - seed % 3))
        var copy = context
        copy.opacity = opacity
        copy.draw(marks[index], at: CGPoint(x: centre - sizes[index].width / 2, y: baseline - baselines[index]), anchor: .topLeading)
    }
}

struct StreamingText: View {
    let source: String
    var isCode = false
    var isLast = true
    var font: Font = QuietGPTFont.body
    var color: Color

    @Environment(\.palette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var arrivals: [StreamArrival] = []
    @State private var seen = 0
    @State private var width: CGFloat = 0

    var body: some View {
        let string = isCode ? AttributedString(source) : .inlineMarkdown(MarkdownBlocks.closingMarks(source))
        let count = string.characters.count
        let text = composed(string, count: count)
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion)) { context in
            text
                .font(font)
                .foregroundStyle(color)
                .textRenderer(ArrivalRenderer(
                    now: reduceMotion ? .greatestFiniteMagnitude : context.date.timeIntervalSinceReferenceDate,
                    showsTail: isLast && !reduceMotion,
                    width: width,
                    ink: palette.text2
                ))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(string.characters))
        .onChange(of: count, initial: true) { _, count in
            let now = Date.now.timeIntervalSinceReferenceDate
            arrivals.removeAll { $0.offset >= count || now - $0.time > 1 }
            if count > seen {
                arrivals.append(StreamArrival(offset: seen, count: count - seen, time: now))
            }
            seen = count
        }
    }

    private func composed(_ string: AttributedString, count: Int) -> Text {
        var fresh = arrivals
        if count > seen {
            fresh.append(StreamArrival(offset: seen, count: count - seen, time: .greatestFiniteMagnitude))
        }
        let settled = min(count, fresh.first?.offset ?? count)
        let split = string.characters.index(string.startIndex, offsetBy: settled)
        var written = InlineText.text(AttributedString(string[string.startIndex..<split]), color: palette.text)
        for arrival in fresh {
            let lower = min(count, arrival.offset), upper = min(count, arrival.offset + arrival.count)
            guard lower < upper else { continue }
            let start = string.characters.index(string.startIndex, offsetBy: lower)
            let end = string.characters.index(start, offsetBy: upper - lower)
            var position = 0
            for run in string[start..<end].runs {
                for word in Self.words(String(string.characters[run.range])) {
                    let piece = InlineText.piece(word, like: run, color: palette.text)
                    written = word.first?.isWhitespace == true
                        ? Text("\(written)\(piece)")
                        : Text("\(written)\(piece.customAttribute(ArrivalAttribute(time: arrival.time, index: position, stagger: arrival.stagger)))")
                    position += word.count
                }
            }
        }
        return written
    }

    private static func words(_ text: String) -> [String] {
        var words: [String] = []
        for character in text {
            if let last = words.last?.last, last.isWhitespace == character.isWhitespace {
                words[words.count - 1].append(character)
            } else {
                words.append(String(character))
            }
        }
        return words
    }
}

struct StreamArrival: Equatable {
    let offset: Int
    let count: Int
    let time: TimeInterval

    var stagger: TimeInterval { min(0.016, 0.18 / Double(max(1, count))) }
}

enum InlineText {
    static func text(_ string: AttributedString, color: Color) -> Text {
        string.runs.reduce(Text("")) { partial, run in
            Text("\(partial)\(piece(String(string.characters[run.range]), like: run, color: color))")
        }
    }

    static func piece(_ text: String, like run: AttributedString.Runs.Run, color: Color) -> Text {
        let intent = run.inlinePresentationIntent ?? []
        var content = AttributedString(text)
        if let link = run.link, link.scheme == "https", link.host() != nil {
            content.link = link
        }
        var piece = Text(content)
        if intent.contains(.code) {
            return piece.font(.system(.callout, design: .monospaced)).foregroundStyle(color)
        }
        if intent.contains(.stronglyEmphasized) {
            piece = piece.fontWeight(.semibold)
        }
        if intent.contains(.emphasized) {
            piece = piece.italic()
        }
        return piece
    }
}
