import SwiftUI

struct ArrivalAttribute: TextAttribute {
    let time: TimeInterval
}

struct ArrivalRenderer: TextRenderer {
    var now: TimeInterval
    var duration: TimeInterval = 0.45
    var stagger: TimeInterval = 0.012

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        for line in layout {
            for run in line {
                guard let arrival = run[ArrivalAttribute.self] else {
                    context.draw(run)
                    continue
                }
                for (index, glyph) in run.enumerated() {
                    let age = now - arrival.time - Double(index) * stagger
                    let progress = min(1, max(0, age / duration))
                    let eased = 1 - pow(1 - progress, 3)
                    var copy = context
                    copy.opacity = eased
                    copy.translateBy(x: 0, y: (1 - eased) * 5)
                    copy.draw(glyph)
                }
            }
        }
    }
}

struct StreamingText: View {
    let text: String
    let arrivals: [StreamArrival]
    let offset: Int
    var font: Font = QuietGPTFont.body
    var color: Color

    @Environment(\.palette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion)) { context in
            composed(now: context.date.timeIntervalSinceReferenceDate)
                .font(font)
                .foregroundStyle(color)
                .textRenderer(ArrivalRenderer(now: reduceMotion ? .greatestFiniteMagnitude : context.date.timeIntervalSinceReferenceDate))
        }
        .accessibilityLabel(text)
    }

    private func tail(now: TimeInterval) -> Text {
        let step = Int(now * 14)
        let glyphs = (0..<4).map { AsciiGlyphs.ramp[max(1, 9 - $0 * 2 - (step * 7 + $0 * 5) % 3 / 2)] }
        return Text(" " + String(glyphs))
            .font(.system(.footnote, design: .monospaced))
            .foregroundStyle(palette.text2)
    }

    private func composed(now: TimeInterval) -> Text {
        let characters = Array(text)
        let fresh = arrivals
            .filter { now - $0.time < 1.2 }
            .map { (offset: $0.offset - offset, time: $0.time) }
            .filter { $0.offset >= 0 && $0.offset < characters.count }

        var segments: [(range: Range<Int>, time: TimeInterval?)] = []
        var start = 0
        for (index, arrival) in fresh.enumerated() {
            if arrival.offset > start {
                segments.append((start..<arrival.offset, nil))
            }
            let lower = max(arrival.offset, start)
            let upper = index + 1 < fresh.count ? fresh[index + 1].offset : characters.count
            if upper > lower {
                segments.append((lower..<upper, arrival.time))
            }
            start = max(start, upper)
        }
        if start < characters.count {
            segments.append((start..<characters.count, nil))
        }

        let written = segments.reduce(Text("")) { partial, segment in
            let piece = Text(String(characters[segment.range]))
            let styled = segment.time.map { piece.customAttribute(ArrivalAttribute(time: $0)) } ?? piece
            return Text("\(partial)\(styled)")
        }
        return Text("\(written)\(tail(now: now))")
    }
}

struct StreamArrival: Equatable {
    let offset: Int
    let time: TimeInterval
}
