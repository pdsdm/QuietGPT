import PDFKit
import SwiftUI

final class PageMarks: UIView {
    private(set) weak var page: PDFPage?
    private let box = CAShapeLayer()
    private var strokes: [CALayer] = []
    private var boxRect: CGRect?
    private var rects: [CGRect] = []
    private var drawsBox = false
    private var drawsStrokes = false

    init(page: PDFPage) {
        self.page = page
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        layer.borderWidth = 1.5
        box.fillColor = UIColor(white: 0, alpha: 0.06).cgColor
        box.strokeColor = UIColor.black.cgColor
        box.lineWidth = 2
        box.actions = ["path": NSNull(), "position": NSNull(), "bounds": NSNull(), "hidden": NSNull()]
        box.isHidden = true
        layer.addSublayer(box)
    }

    required init?(coder: NSCoder) {
        nil
    }

    static func place(_ rect: CGRect, on page: PDFPage, in size: CGSize) -> CGRect {
        let turn = page.transform(for: .cropBox)
        let whole = page.bounds(for: .cropBox).applying(turn).standardized
        guard whole.width > 0, whole.height > 0 else { return .zero }
        let turned = rect.applying(turn).standardized
        let across = size.width / whole.width
        let down = size.height / whole.height
        return CGRect(x: (turned.minX - whole.minX) * across, y: (whole.maxY - turned.maxY) * down, width: turned.width * across, height: turned.height * down)
    }

    func show(box next: CGRect?, strokes lines: [CGRect], animated: Bool) {
        if next != boxRect { drawsBox = animated }
        if lines != rects {
            drawsStrokes = animated
            strokes.forEach { $0.removeFromSuperlayer() }
            strokes = lines.map { _ in
                let stroke = CALayer()
                stroke.backgroundColor = UIColor(Color(hex: 0x3D9BFF)).withAlphaComponent(0.35).cgColor
                stroke.anchorPoint = CGPoint(x: 0, y: 0.5)
                stroke.actions = ["position": NSNull(), "bounds": NSNull()]
                layer.insertSublayer(stroke, below: box)
                return stroke
            }
        }
        boxRect = next
        rects = lines
        setNeedsLayout()
    }

    func pulse() {
        guard boxRect != nil else { return }
        let fill = CABasicAnimation(keyPath: "fillColor")
        fill.fromValue = UIColor(white: 0, alpha: 0.2).cgColor
        fill.duration = 0.7
        fill.timingFunction = CAMediaTimingFunction(name: .easeOut)
        box.add(fill, forKey: "pulse")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let page, bounds.width > 0, bounds.height > 0 else { return }
        box.isHidden = boxRect == nil
        if let boxRect {
            box.path = CGPath(roundedRect: Self.place(boxRect, on: page, in: bounds.size).insetBy(dx: 1, dy: 1), cornerWidth: 7, cornerHeight: 7, transform: nil)
        }
        for (stroke, rect) in zip(strokes, rects) {
            let frame = Self.place(rect, on: page, in: bounds.size)
            stroke.bounds = CGRect(origin: .zero, size: frame.size)
            stroke.position = CGPoint(x: frame.minX, y: frame.midY)
            stroke.cornerRadius = min(3, frame.height / 4)
        }
        guard window != nil else { return }
        if drawsBox { fadeBox() }
        if drawsStrokes { sweep() }
        drawsBox = false
        drawsStrokes = false
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { setNeedsLayout() }
    }

    private func fadeBox() {
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0
        fade.duration = 0.35
        fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
        box.add(fade, forKey: "fade")
    }

    private func sweep() {
        let start = CACurrentMediaTime() + 0.3
        let gap = min(0.16, 0.8 / Double(max(1, strokes.count)))
        for (index, stroke) in strokes.enumerated() {
            let draw = CABasicAnimation(keyPath: "bounds.size.width")
            draw.fromValue = 0
            draw.duration = 0.42
            draw.beginTime = start + gap * Double(index)
            draw.fillMode = .backwards
            draw.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            stroke.add(draw, forKey: "draw")
        }
    }
}
