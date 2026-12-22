import SwiftUI

struct StreamingMessage: View {
    let text: String
    var thought = ""
    var tools: [ToolActivity] = []
    var waitsFor: [ToolProposal] = []
    let isThinking: Bool
    var readiness = TextReadiness.ready
    @Binding var thoughtOpen: Bool

    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ReplyStatus(text: status, working: waitsFor.isEmpty)
            if !thought.isEmpty {
                ThoughtBox(text: thought, isLive: text.isEmpty, expanded: $thoughtOpen)
            }
            if !tools.isEmpty {
                ToolSteps(steps: tools, isLive: text.isEmpty)
            }
            if let note, isThinking, text.isEmpty {
                Text(note)
                    .font(QuietGPTFont.subheadline)
                    .foregroundStyle(palette.text2)
                    .transition(.opacity)
            }
            if !text.isEmpty {
                content
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(Motion.soft, value: isThinking && text.isEmpty)
    }

    private var status: LocalizedStringKey {
        if !waitsFor.isEmpty { return "Waiting for you" }
        return text.isEmpty ? "Thinking" : "Writing"
    }

    private var note: String? {
        switch readiness {
        case .ready: nil
        case .loading: String(localized: "Getting ready on this iPhone. This takes a few seconds.")
        case .setup: String(localized: "Setting up on this iPhone. The first reply takes about a minute.")
        }
    }

    @ViewBuilder
    private var content: some View {
        let blocks = MarkdownBlocks.parse(text, streaming: true)
        VStack(alignment: .leading, spacing: 14) {
            ForEach(blocks) { block in
                if block.id >= blocks.count - 2, block.streamsAsText, !block.isByline {
                    StreamingText(
                        source: block.text,
                        isLast: block.id == blocks.last?.id,
                        role: block.role,
                        color: palette.text
                    )
                    .modifier(BlockChrome(kind: block.kind))
                } else {
                    MarkdownBlockView(block: block)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct MarkdownView: View {
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(MarkdownBlocks.parse(text)) { block in
                MarkdownBlockView(block: block)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .textSelection(.enabled)
    }
}

struct MarkdownBlockView: View {
    let block: MarkdownBlock

    @Environment(\.palette) private var palette

    var body: some View {
        switch block.kind {
        case .chart(let chart):
            ChatChartView(chart: chart)
        case .code(let language):
            CodeBlock(code: block.text, language: language)
        case .heading(let level):
            ProseText(string: .inlineMarkdown(block.text), role: block.role, color: palette.text)
                .padding(.top, level <= 2 ? 4 : 0)
        case .rule:
            Rectangle()
                .fill(palette.line)
                .frame(height: 1)
                .padding(.vertical, 4)
        case .table:
            MarkdownTable(text: block.text)
        case .paragraph where block.isByline:
            ProseText(string: AttributedString(block.text.trimmingCharacters(in: ["*"])), role: .note, color: palette.text2)
                .padding(.top, -8)
        case .bullet, .numbered, .paragraph, .quote:
            ProseText(string: .inlineMarkdown(block.text), color: palette.text)
                .modifier(BlockChrome(kind: block.kind))
        }
    }
}

private struct BlockChrome: ViewModifier {
    let kind: MarkdownBlock.Kind

    @Environment(\.palette) private var palette

    func body(content: Content) -> some View {
        switch kind {
        case .bullet:
            HStack(alignment: .firstTextBaseline, spacing: 14) {
                RoundedRectangle(cornerRadius: 1)
                    .fill(palette.text)
                    .frame(width: 6, height: 6)
                    .alignmentGuide(.firstTextBaseline) { $0[.bottom] + 3 }
                content
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        case .numbered(let number):
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(number)
                    .font(QuietGPTFont.mono)
                    .foregroundStyle(palette.text2)
                content
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        case .code:
            content
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(palette.surface, in: .rect(cornerRadius: Radius.medium, style: .continuous))
        case .quote:
            content
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .background(palette.surface, in: .rect(cornerRadius: Radius.medium, style: .continuous))
        case .paragraph, .heading, .table, .rule, .chart:
            content
        }
    }
}

private extension MarkdownBlock {
    var role: ProseRole {
        switch kind {
        case .code: .code
        case .heading(let level): .heading(level)
        default: .body
        }
    }
}
