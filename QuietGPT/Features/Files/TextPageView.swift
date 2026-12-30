import SwiftUI

struct TextPageView: View {
    let text: String
    let match: Passage?
    var marks: [FindMatch] = []
    var reveal = 0
    var found: [FindMatch] = []
    var current = 0
    var obscured: CGFloat = 0

    @Environment(\.palette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Line: Identifiable {
        let id: Int
        let range: NSRange
        let text: String
    }

    @State private var lines: [Line] = []
    @State private var drawn = 0

    private var target: NSRange? {
        found.indices.contains(current) ? found[current].range : match?.range
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 6) {
                    ForEach(lines) { line in
                        Text(marked(line))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .id(line.id)
                    }
                }
                .textSelection(.enabled)
                .padding(24)
                .background(.white, in: .rect(cornerRadius: 4))
                .overlay { RoundedRectangle(cornerRadius: 4).strokeBorder(palette.line, lineWidth: 1) }
                .padding(.vertical, 4)
            }
            .contentMargins(.bottom, obscured, for: .scrollContent)
            .onChange(of: Focus(range: target, reveal: reveal, lines: lines.count), initial: true) {
                guard let target, let line = lines.first(where: { NSIntersectionRange($0.range, target).length > 0 }) else { return }
                Task { withAnimation(reduceMotion ? nil : Motion.soft) { proxy.scrollTo(line.id, anchor: UnitPoint(x: 0.5, y: 0.25)) } }
            }
        }
        .task { lines = split() }
        .task(id: marks) { await draw() }
    }

    private func draw() async {
        let total = marks.reduce(0) { $0 + $1.range.length }
        drawn = reduceMotion ? total : 0
        guard total > 0, !reduceMotion else { return }
        try? await Task.sleep(for: .milliseconds(300))
        let steps = 40
        for step in 1...steps where !Task.isCancelled {
            let part = Double(step) / Double(steps)
            drawn = Int((Double(total) * part * part * (3 - 2 * part)).rounded())
            try? await Task.sleep(for: .milliseconds(16))
        }
    }

    private func drawnRanges() -> [NSRange] {
        var left = drawn
        return marks.map(\.range).sorted { $0.location < $1.location }.compactMap { range in
            let length = min(left, range.length)
            left -= length
            return length > 0 ? NSRange(location: range.location, length: length) : nil
        }
    }

    private struct Focus: Equatable {
        let range: NSRange?
        let reveal: Int
        let lines: Int
    }

    private func split() -> [Line] {
        let whole = text as NSString
        var lines: [Line] = []
        whole.enumerateSubstrings(in: NSRange(location: 0, length: whole.length), options: .byLines) { part, range, _, _ in
            lines.append(Line(id: lines.count, range: range, text: part ?? ""))
        }
        return lines
    }

    private func marked(_ line: Line) -> AttributedString {
        var result = AttributedString(line.text.isEmpty ? " " : line.text)
        result.font = QuietGPTFont.subheadline
        result.foregroundColor = Palette.light.text
        if let match {
            paint(&result, line, match.range, Palette.light.line)
        }
        if found.isEmpty {
            for range in drawnRanges() {
                paint(&result, line, range, Palette.dark.blue.opacity(0.45))
            }
        }
        for (position, item) in found.enumerated() {
            paint(&result, line, item.range, position == current ? Palette.dark.blue : Palette.light.line)
        }
        return result
    }

    private func paint(_ result: inout AttributedString, _ line: Line, _ range: NSRange, _ color: Color) {
        let shared = NSIntersectionRange(line.range, range)
        guard shared.length > 0, let part = Range(NSRange(location: shared.location - line.range.location, length: shared.length), in: result) else { return }
        result[part].backgroundColor = color
    }
}
