import SwiftUI
import Testing
import UIKit
@testable import QuietGPT

@MainActor
struct ProseTextTests {
    private static let text = "En el FontaShow de la temporada, el 22 de diciembre de 2026, Baloncesto Girona venció al Valencia Basket con un marcador de 92-88. Los protagonistas fueron Juani Marcos e Ike Ireogbu, quienes anotaron la mitad de los puntos del equipo."

    private func string(_ text: String, role: ProseRole = .body, size: DynamicTypeSize = .large) -> NSAttributedString {
        ProseInk.string(.inlineMarkdown(text), role: role, color: .white, size: size)
    }

    @Test(arguments: [DynamicTypeSize.small, .large, .accessibility3])
    func writtenTextStaysInsideItsWidth(size: DynamicTypeSize) {
        for source in [Self.text, String(repeating: "supercalifragilístico", count: 12)] {
            let view = ArrivalView()
            view.show(string(source, size: size), isLast: true, ink: .gray, still: false)
            let fitted = ProseSize.fit(ProposedViewSize(width: 361, height: nil), measure: view.measure)
            #expect(fitted.width == 361)
            #expect(view.measure(361).width <= 361.5)
        }
    }

    @Test func writtenAndFinishedTextHaveTheSameHeight() {
        for width in [280.0, 329, 361, 398] {
            let live = ArrivalView()
            live.show(string(Self.text), isLast: true, ink: .gray, still: false)
            let done = UITextView(usingTextLayoutManager: false)
            done.isScrollEnabled = false
            done.textContainerInset = .zero
            done.textContainer.lineFragmentPadding = 0
            done.attributedText = string(Self.text)
            let height = done.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
            #expect(abs(live.measure(width).height - height) <= 1)
        }
    }

    @Test func paragraphsAreJustifiedAndCodeIsNot() {
        func alignment(_ role: ProseRole) -> NSTextAlignment? {
            (string("Hola", role: role).attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle)?.alignment
        }
        #expect(alignment(.body) == .justified)
        #expect(alignment(.note) == .justified)
        #expect(alignment(.code) == .natural)
        #expect(alignment(.heading(2)) == .natural)
    }

    @Test func onlyWebLinksOpen() {
        let string = string("[a](https://www.ine.es) [b](javascript:alert) [c](http://a.es)")
        var links: [URL] = []
        string.enumerateAttribute(.link, in: NSRange(location: 0, length: string.length)) { value, _, _ in
            if let url = value as? URL { links.append(url) }
        }
        #expect(links.map(\.absoluteString) == ["https://www.ine.es"])
    }

    @Test func bareAddressesAreBlueLinks() {
        let string = string("Mira https://www.ine.es/dyngs/Prensa/EAES2024.htm.")
        var range = NSRange()
        let link = string.attribute(.link, at: 8, effectiveRange: &range) as? URL
        #expect(link?.absoluteString == "https://www.ine.es/dyngs/Prensa/EAES2024.htm")
        #expect(string.attribute(.foregroundColor, at: 8, effectiveRange: nil) as? UIColor == .link)
        #expect(string.attribute(.link, at: 0, effectiveRange: nil) == nil)
    }

    @Test func aNewsBylineIsFound() {
        let blocks = MarkdownBlocks.parse("## Título\n\n*sport.es · 16 de diciembre*\n\nTexto normal · con punto.\n\n*Solo énfasis*")
        #expect(blocks.map(\.isByline) == [false, true, false, false])
    }
}
