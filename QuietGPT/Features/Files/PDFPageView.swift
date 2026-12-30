import PDFKit
import SwiftUI

struct PDFPageView: UIViewRepresentable {
    let document: PDFDocument
    let match: Passage?
    var marks: [FindMatch] = []
    var reveal = 0
    var found: [FindMatch] = []
    var current = 0
    var obscured: CGFloat = 0
    let background: Color
    let edge: Color
    var onPage: (Int) -> Void = { _ in }

    func makeUIView(context: Context) -> FocusingPDFView {
        let view = FocusingPDFView()
        view.displayMode = .singlePageContinuous
        view.displayDirection = .vertical
        view.pageShadowsEnabled = false
        view.pageBreakMargins = UIEdgeInsets(top: 0, left: 0, bottom: 20, right: 0)
        view.pageOverlayViewProvider = view
        view.document = document
        view.autoScales = true
        return view
    }

    func updateUIView(_ view: FocusingPDFView, context: Context) {
        view.backgroundColor = UIColor(background)
        view.outline(UIColor(edge))
        view.onPage = onPage
        view.obscure(obscured)
        view.mark(match, reveal: reveal)
        view.highlight(found, current: current, marks: marks)
    }
}

final class FocusingPDFView: PDFView, PDFPageOverlayViewProvider {
    var onPage: (Int) -> Void = { _ in }

    private var match: Passage?
    private var reveals = 0
    private var box: CGRect?
    private var strokes: [Int: [CGRect]] = [:]
    private var drawn: Set<Int> = []
    private var found: [FindMatch] = []
    private var marks: [FindMatch] = []
    private var current = 0
    private var obscured: CGFloat = 0
    private var laidOut = CGSize.zero
    private var observer: NSObjectProtocol?
    private var edge = UIColor.clear
    private let overlays = NSHashTable<PageMarks>.weakObjects()

    override init(frame: CGRect) {
        super.init(frame: frame)
        observer = NotificationCenter.default.addObserver(forName: .PDFViewPageChanged, object: self, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, let page = self.currentPage, let index = self.document?.index(for: page) else { return }
                self.onPage(index)
            }
        }
    }

    required init?(coder: NSCoder) {
        nil
    }

    isolated deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }

    private var scroller: UIScrollView? {
        subviews.compactMap { $0 as? UIScrollView }.first
    }

    func outline(_ color: UIColor) {
        edge = color
        for view in overlays.allObjects {
            view.layer.borderColor = color.cgColor
        }
    }

    func pdfView(_ view: PDFView, overlayViewFor page: PDFPage) -> UIView? {
        let overlay = PageMarks(page: page)
        overlay.layer.borderColor = edge.cgColor
        overlays.add(overlay)
        draw(on: overlay)
        return overlay
    }

    private func draw(on overlay: PageMarks) {
        guard let document, let page = overlay.page else { return }
        let index = document.index(for: page)
        let rect = match?.page == index ? box : nil
        let lines = strokes[index] ?? []
        let animated = !UIAccessibility.isReduceMotionEnabled && !drawn.contains(index)
        if rect != nil || !lines.isEmpty { drawn.insert(index) }
        overlay.show(box: rect, strokes: lines, animated: animated)
    }

    private func redraw() {
        drawn = []
        overlays.allObjects.forEach(draw)
    }

    func mark(_ next: Passage?, reveal: Int) {
        guard next != match else {
            if reveal != reveals {
                reveals = reveal
                overlays.allObjects.forEach { $0.pulse() }
                focus(animated: true)
            }
            return
        }
        match = next
        reveals = reveal
        box = next.flatMap { next in document?.page(at: next.page).flatMap { DocumentReading.box(on: $0, range: next.range) } }
        redraw()
        guard next != nil else { return }
        focus(animated: true)
    }

    func highlight(_ next: [FindMatch], current index: Int, marks evidence: [FindMatch]) {
        guard next != found || index != current || evidence != marks else { return }
        found = next
        marks = evidence
        current = index
        let wanted = next.isEmpty ? lines(of: evidence) : [:]
        if wanted != strokes {
            strokes = wanted
            redraw()
        }
        guard !next.isEmpty else {
            highlightedSelections = nil
            return
        }
        let selections = next.enumerated().compactMap { position, match -> PDFSelection? in
            guard let selection = selection(for: match) else { return nil }
            selection.color = position == index ? UIColor(Color(hex: 0x3D9BFF)).withAlphaComponent(0.6) : UIColor(white: 0.72, alpha: 0.6)
            return selection
        }
        highlightedSelections = selections.isEmpty ? nil : selections
        if next.indices.contains(index) { focus(animated: true) }
    }

    private func lines(of marks: [FindMatch]) -> [Int: [CGRect]] {
        var lines: [Int: [CGRect]] = [:]
        for mark in marks.sorted(by: { ($0.page, $0.range.location) < ($1.page, $1.range.location) }) {
            guard let page = document?.page(at: mark.page), let selection = selection(for: mark) else { continue }
            lines[mark.page, default: []] += selection.selectionsByLine().map { $0.bounds(for: page) }.filter { !$0.isEmpty }
        }
        return lines
    }

    func obscure(_ height: CGFloat) {
        guard height != obscured else { return }
        obscured = height
        applyInset()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        applyInset()
        guard bounds.size != laidOut else { return }
        laidOut = bounds.size
        focus()
    }

    private func applyInset() {
        guard let scroller, scroller.contentInset.bottom != obscured else { return }
        scroller.contentInset.bottom = obscured
    }

    private func selection(for match: FindMatch) -> PDFSelection? {
        guard let page = document?.page(at: match.page), NSMaxRange(match.range) <= (page.string as NSString?)?.length ?? 0 else { return nil }
        return page.selection(for: match.range)
    }

    private func target() -> (page: PDFPage, rect: CGRect?)? {
        if found.indices.contains(current), let selection = selection(for: found[current]), let page = document?.page(at: found[current].page) {
            return (page, selection.bounds(for: page))
        }
        guard let match, let page = document?.page(at: match.page) else { return nil }
        return (page, box)
    }

    private func focus(animated: Bool = false) {
        let moves = animated && laidOut != .zero && !UIAccessibility.isReduceMotionEnabled
        Task { [weak self] in
            guard let self, bounds.height > 0, let target = target() else { return }
            let glides = moves && target.rect != nil && visiblePages.contains(target.page)
            if !glides { go(to: target.page) }
            guard let rect = target.rect, let scroller else { return }
            layoutIfNeeded()
            let visible = max(1, bounds.height - obscured)
            let shift = convert(rect, from: target.page).minY - min(160, visible / 4)
            let top = -scroller.adjustedContentInset.top
            let end = max(top, scroller.contentSize.height + scroller.adjustedContentInset.bottom - scroller.bounds.height)
            scroller.setContentOffset(CGPoint(x: scroller.contentOffset.x, y: min(end, max(top, scroller.contentOffset.y + shift))), animated: glides)
        }
    }
}
