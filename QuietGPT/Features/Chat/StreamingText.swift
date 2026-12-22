import SwiftUI
import UIKit

struct StreamArrival: Equatable {
    static let decode: TimeInterval = 0.07
    static let fade: TimeInterval = 0.1

    let offset: Int
    let count: Int
    let time: TimeInterval

    var stagger: TimeInterval { min(0.016, 0.18 / Double(max(1, count))) }

    func age(at index: Int, now: TimeInterval) -> TimeInterval {
        now - time - Double(index - offset) * stagger
    }

    func isSettled(now: TimeInterval) -> Bool {
        age(at: offset + count, now: now) >= Self.decode + Self.fade
    }
}

struct StreamingText: View {
    let source: String
    var isLast = true
    var role = ProseRole.body
    var color: Color

    @Environment(\.palette) private var palette
    @Environment(\.dynamicTypeSize) private var size
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let string = role == .code ? AttributedString(source) : .inlineMarkdown(MarkdownBlocks.closingMarks(source))
        StreamingTextView(
            string: ProseInk.string(string, role: role, color: UIColor(color), size: size, opensLinks: false),
            isLast: isLast,
            ink: UIColor(palette.text2),
            still: reduceMotion
        )
        .alignmentGuide(.firstTextBaseline) { _ in role.font(size).ascender }
    }
}

private struct StreamingTextView: UIViewRepresentable {
    let string: NSAttributedString
    let isLast: Bool
    let ink: UIColor
    let still: Bool

    func makeUIView(context: Context) -> ArrivalView {
        ArrivalView()
    }

    func updateUIView(_ view: ArrivalView, context: Context) {
        view.show(string, isLast: isLast, ink: ink, still: still)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: ArrivalView, context: Context) -> CGSize? {
        ProseSize.fit(proposal, measure: uiView.measure)
    }
}

final class ArrivalView: UIView {
    static let tailLength = 3

    private let storage = NSTextStorage()
    private let manager = NSLayoutManager()
    private let container = NSTextContainer(size: .zero)
    private var arrivals: [StreamArrival] = []
    private var seen = 0
    private var isLast = true
    private var still = false
    private var ink = UIColor.gray
    private var pen: AsciiPen?
    private var link: CADisplayLink?
    private var top: CGFloat = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        container.lineFragmentPadding = 0
        manager.addTextContainer(container)
        storage.addLayoutManager(manager)
        backgroundColor = .clear
        isOpaque = false
        contentMode = .redraw
        isAccessibilityElement = true
        accessibilityTraits = .staticText
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError()
    }

    func show(_ string: NSAttributedString, isLast: Bool, ink: UIColor, still: Bool) {
        if self.ink != ink { pen = nil }
        self.isLast = isLast
        self.ink = ink
        self.still = still
        if !string.isEqual(to: storage) {
            let now = Date.now.timeIntervalSinceReferenceDate
            storage.setAttributedString(string)
            accessibilityLabel = string.string
            arrivals.removeAll { $0.offset >= string.length || $0.isSettled(now: now) }
            if string.length > seen {
                arrivals.append(StreamArrival(offset: seen, count: string.length - seen, time: now))
            }
            seen = string.length
            top = 0
        }
        setNeedsDisplay()
        run()
    }

    func measure(_ width: CGFloat) -> CGSize {
        fit(width)
        manager.ensureLayout(for: container)
        return manager.usedRect(for: container).size
    }

    private func fit(_ width: CGFloat) {
        guard container.size.width != width else { return }
        container.size = CGSize(width: width, height: .greatestFiniteMagnitude)
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        run()
    }

    private func run() {
        guard window != nil, !still, isLast || !arrivals.isEmpty else {
            link?.invalidate()
            link = nil
            return
        }
        guard link == nil else { return }
        let link = CADisplayLink(target: self, selector: #selector(step))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 20, maximum: 30, preferred: 30)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    @objc private func step() {
        let now = Date.now.timeIntervalSinceReferenceDate
        fit(bounds.width)
        setNeedsDisplay(CGRect(x: 0, y: top, width: bounds.width, height: bounds.height - top))
        arrivals.removeAll { $0.isSettled(now: now) }
        let first = arrivals.first?.offset ?? max(0, storage.length - 1)
        if first < storage.length {
            top = manager.lineFragmentRect(forGlyphAt: manager.glyphIndexForCharacter(at: first), effectiveRange: nil).minY
        }
        run()
    }

    override func draw(_ rect: CGRect) {
        guard storage.length > 0, let context = UIGraphicsGetCurrentContext() else { return }
        fit(bounds.width)
        let now = still ? .greatestFiniteMagnitude : Date.now.timeIntervalSinceReferenceDate
        let visible = manager.glyphRange(forBoundingRect: rect, in: container)
        let fresh = arrivals.first.map { manager.glyphIndexForCharacter(at: min($0.offset, storage.length - 1)) } ?? NSMaxRange(visible)
        let settled = NSRange(location: visible.location, length: max(0, min(fresh, NSMaxRange(visible)) - visible.location))
        if settled.length > 0 { manager.drawGlyphs(forGlyphRange: settled, at: .zero) }
        var last = settled.length > 0 ? NSMaxRange(settled) - 1 : nil
        for glyph in max(fresh, visible.location)..<max(fresh, visible.location, NSMaxRange(visible)) {
            let index = manager.characterIndexForGlyph(at: glyph)
            let age = arrivals.last { $0.offset <= index }?.age(at: index, now: now) ?? .greatestFiniteMagnitude
            guard age >= 0 else { continue }
            last = glyph
            let shown = min(1, max(0, (age - StreamArrival.decode) / StreamArrival.fade))
            if shown < 1, !isSpace(at: index) {
                let place = place(of: glyph)
                let level = 1 - age / (StreamArrival.decode + StreamArrival.fade)
                pen(for: index).draw(level: level, seed: index, centre: place.box.midX, baseline: place.baseline, room: place.box.width, opacity: 1 - shown, in: context)
            }
            if shown > 0 {
                context.saveGState()
                context.setAlpha(shown)
                manager.drawGlyphs(forGlyphRange: NSRange(location: glyph, length: 1), at: .zero)
                context.restoreGState()
            }
        }
        guard isLast, !still, let last else { return }
        let place = place(of: last)
        let pen = pen(for: storage.length - 1)
        let beat = Int(now * 9)
        for index in 0..<Self.tailLength {
            let centre = place.box.maxX + 2 + (CGFloat(index) + 0.5) * pen.cell
            guard centre + pen.cell / 2 <= bounds.width else { return }
            let level = 0.8 - Double(index) * 0.26 + Double((beat + index * 2) % 3) * 0.06
            pen.draw(level: level, seed: 0, centre: centre, baseline: place.baseline, room: pen.cell, opacity: 1 - Double(index) * 0.25, in: context)
        }
    }

    private func isSpace(at index: Int) -> Bool {
        UnicodeScalar((storage.string as NSString).character(at: index)).map(CharacterSet.whitespacesAndNewlines.contains) ?? false
    }

    private func place(of glyph: Int) -> (box: CGRect, baseline: CGFloat) {
        let line = manager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
        let box = manager.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: container)
        return (box, line.minY + manager.location(forGlyphAt: glyph).y)
    }

    private func pen(for index: Int) -> AsciiPen {
        if let pen { return pen }
        let font = storage.attribute(.font, at: index, effectiveRange: nil) as? UIFont
        let pen = AsciiPen(size: (font?.ascender ?? 16) * 0.86, ink: ink)
        self.pen = pen
        return pen
    }
}

private struct AsciiPen {
    private let marks: [NSAttributedString]
    private let ascent: CGFloat
    let cell: CGFloat

    init(size: CGFloat, ink: UIColor) {
        let font = UIFont.monospacedSystemFont(ofSize: size, weight: .regular)
        marks = AsciiGlyphs.ramp.dropFirst().map { NSAttributedString(string: String($0), attributes: [.font: font, .foregroundColor: ink]) }
        ascent = font.ascender
        cell = marks[0].size().width
    }

    func draw(level: Double, seed: Int, centre: CGFloat, baseline: CGFloat, room: CGFloat, opacity: Double, in context: CGContext) {
        let top = room < cell * 0.6 ? 1 : marks.count - 1
        let index = min(top, max(0, Int(level * Double(marks.count - 1)) - seed % 3))
        context.saveGState()
        context.setAlpha(opacity)
        marks[index].draw(at: CGPoint(x: centre - cell / 2, y: baseline - ascent))
        context.restoreGState()
    }
}
