import SwiftUI
import UIKit

enum ProseRole: Equatable {
    case body
    case note
    case code
    case heading(Int)

    func font(_ size: DynamicTypeSize) -> UIFont {
        switch self {
        case .body: BrandFont.uiFont(.body, at: size)
        case .note: BrandFont.uiFont(.subheadline, at: size)
        case .heading(1): BrandFont.uiFont(.title2, at: size)
        case .heading(2): BrandFont.uiFont(.title3, at: size)
        case .heading: BrandFont.uiFont(.headline, weight: .medium, at: size)
        case .code: .monospacedSystemFont(ofSize: BrandFont.uiFont(.footnote, at: size).pointSize, weight: .regular)
        }
    }

    var paragraph: NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        switch self {
        case .body, .note:
            style.alignment = .justified
            style.hyphenationFactor = 0.9
        case .heading, .code:
            style.alignment = .natural
        }
        return style
    }
}

enum ProseInk {
    static func string(_ source: AttributedString, role: ProseRole, color: UIColor, size: DynamicTypeSize, opensLinks: Bool = true) -> NSAttributedString {
        let base = role.font(size)
        let paragraph = role.paragraph
        let result = NSMutableAttributedString()
        for run in source.runs {
            let intent = run.inlinePresentationIntent ?? []
            var attributes: [NSAttributedString.Key: Any] = [
                .font: font(base, intent: intent),
                .foregroundColor: color,
                .paragraphStyle: paragraph,
            ]
            if intent.contains(.strikethrough) {
                attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
            }
            if opensLinks, let link = run.link, link.scheme == "https", link.host() != nil {
                attributes[.link] = link
                attributes[.foregroundColor] = UIColor.link
            }
            result.append(NSAttributedString(string: String(source.characters[run.range]), attributes: attributes))
        }
        return result
    }

    private static func font(_ base: UIFont, intent: InlinePresentationIntent) -> UIFont {
        if intent.contains(.code) {
            return .monospacedSystemFont(ofSize: base.pointSize * 0.94, weight: .regular)
        }
        var font = base
        if intent.contains(.stronglyEmphasized) {
            font = BrandFont.uiFont(size: base.pointSize, weight: .semibold) ?? .systemFont(ofSize: base.pointSize, weight: .semibold)
        }
        if intent.contains(.emphasized) {
            let slant = CGAffineTransform(a: 1, b: 0, c: 0.2, d: 1, tx: 0, ty: 0)
            font = UIFont(descriptor: font.fontDescriptor.withMatrix(slant), size: font.pointSize)
        }
        return font
    }
}

struct ProseText: View {
    let string: AttributedString
    var role = ProseRole.body
    var color: Color

    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        ProseTextView(string: ProseInk.string(string, role: role, color: UIColor(color), size: size))
            .alignmentGuide(.firstTextBaseline) { _ in role.font(size).ascender }
    }
}

private struct ProseTextView: UIViewRepresentable {
    let string: NSAttributedString

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView(usingTextLayoutManager: false)
        view.isEditable = false
        view.isScrollEnabled = false
        view.backgroundColor = .clear
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0
        view.linkTextAttributes = [:]
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        guard !string.isEqual(to: view.attributedText) else { return }
        view.attributedText = string
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextView, context: Context) -> CGSize? {
        ProseSize.fit(proposal) { uiView.sizeThatFits(CGSize(width: $0, height: .greatestFiniteMagnitude)) }
    }
}

enum ProseSize {
    static func fit(_ proposal: ProposedViewSize, measure: (CGFloat) -> CGSize) -> CGSize {
        let width = proposal.width ?? .infinity
        guard width > 0 else { return .zero }
        guard width < 10_000 else {
            let natural = measure(10_000)
            return CGSize(width: natural.width.rounded(.up), height: natural.height.rounded(.up))
        }
        return CGSize(width: width, height: measure(width).height.rounded(.up))
    }
}
