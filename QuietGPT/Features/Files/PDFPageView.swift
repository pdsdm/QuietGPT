import PDFKit
import SwiftUI

struct PDFPageView: UIViewRepresentable {
    let document: PDFDocument
    let match: Passage?
    let background: Color

    func makeUIView(context: Context) -> FocusingPDFView {
        let view = FocusingPDFView()
        view.displayMode = .singlePageContinuous
        view.displayDirection = .vertical
        view.document = document
        view.autoScales = true
        return view
    }

    func updateUIView(_ view: FocusingPDFView, context: Context) {
        view.backgroundColor = UIColor(background)
        view.mark(match)
    }
}

final class FocusingPDFView: PDFView {
    private var match: Passage?
    private var box: BoxAnnotation?
    private var laidOut = CGSize.zero

    func mark(_ next: Passage?) {
        guard next != match else { return }
        match = next
        if let box {
            box.page?.removeAnnotation(box)
        }
        box = nil
        guard let next, let page = document?.page(at: next.page) else { return }
        if let rect = DocumentReading.box(on: page, range: next.range) {
            let added = BoxAnnotation(bounds: rect, forType: .square, withProperties: nil)
            page.addAnnotation(added)
            box = added
        }
        focus()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.size != laidOut else { return }
        laidOut = bounds.size
        focus()
    }

    private func focus() {
        Task { [weak self] in
            guard let self, bounds.height > 0, let match, let page = document?.page(at: match.page) else { return }
            if let box {
                go(to: box.bounds.insetBy(dx: 0, dy: -min(90, bounds.height / scaleFactor / 4)), on: page)
            } else {
                go(to: page)
            }
        }
    }
}

nonisolated final class BoxAnnotation: PDFAnnotation {
    override func draw(with box: PDFDisplayBox, in context: CGContext) {
        context.saveGState()
        page?.transform(context, for: box)
        let path = CGPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), cornerWidth: 7, cornerHeight: 7, transform: nil)
        context.addPath(path)
        context.setFillColor(CGColor(gray: 0, alpha: 0.06))
        context.fillPath()
        context.addPath(path)
        context.setStrokeColor(CGColor(gray: 0, alpha: 1))
        context.setLineWidth(2)
        context.strokePath()
        context.restoreGState()
    }
}
