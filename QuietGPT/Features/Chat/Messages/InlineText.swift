import SwiftUI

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
