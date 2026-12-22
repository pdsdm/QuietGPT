import SwiftUI

struct PermissionPanel: View {
    let proposals: [ToolProposal]
    let answer: (Bool) -> Void

    @Environment(\.palette) private var palette
    @State private var slide = 0.0
    @State private var open = 0.0
    @State private var changesHeight: CGFloat = 0

    private static let tallest: CGFloat = 250

    private var words: PermissionWords { PermissionWords(proposals) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                MetalLock(open: max(slide, open), turn: -0.42 + slide * 0.34)
                    .frame(width: 66, height: 66)
                    .padding(.vertical, -4)
                VStack(alignment: .leading, spacing: 1) {
                    Text("QuietGPT asks to")
                        .font(QuietGPTFont.subheadline)
                        .foregroundStyle(palette.text2)
                    Text(words.title)
                        .font(BrandFont.font(.title2, weight: .semibold))
                        .foregroundStyle(palette.text)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(proposals) { proposal in
                        ProposalChange(proposal: proposal, slide: slide, showsTitle: proposals.count > 1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { changesHeight = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: min(Self.tallest, max(44, changesHeight)))

            Text(words.note)
                .font(QuietGPTFont.subheadline)
                .foregroundStyle(palette.text2)
                .fixedSize(horizontal: false, vertical: true)

            VStack(spacing: 4) {
                MetalSlider(title: words.slide, done: words.done, value: $slide, height: 62, danger: words.deletes) {
                    answer(true)
                }
                Button("Not now") { answer(false) }
                    .buttonStyle(QuietButtonStyle())
            }
        }
        .padding(EdgeInsets(top: 18, leading: 16, bottom: 8, trailing: 16))
        .background(palette.background, in: .rect(cornerRadius: 34, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 34, style: .continuous)
                .strokeBorder(palette.line, lineWidth: 1)
        }
        .onChange(of: slide) { _, value in
            guard value >= 1 else { return }
            withAnimation(Motion.release) { open = 1 }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: proposals.map(\.id), condition: { _, _ in true })
    }
}

struct PermissionWords {
    let title: String
    let note: String
    let slide: String
    let done: String
    let deletes: Bool

    init(_ proposals: [ToolProposal]) {
        let kinds = Set(proposals.map { Kind($0.tool) })
        let kind = kinds.count == 1 ? kinds.first ?? .other : .other
        title = proposals.count == 1 ? proposals[0].title : String(localized: "Make \(proposals.count) changes")
        deletes = kinds.contains(.delete)
        switch kind {
        case .send:
            slide = String(localized: "Slide to send")
            done = String(localized: "Sent")
        case .add:
            slide = String(localized: "Slide to add")
            done = String(localized: "Added")
        case .move:
            slide = String(localized: "Slide to move")
            done = String(localized: "Moved")
        case .delete:
            slide = String(localized: "Slide to delete")
            done = String(localized: "Deleted")
        case .start:
            slide = String(localized: "Slide to set")
            done = String(localized: "Set")
        case .other:
            slide = String(localized: "Slide to allow")
            done = String(localized: "Allowed")
        }
        if kinds.contains(.send) {
            note = String(localized: "Only what you see here leaves your iPhone.")
        } else if proposals.contains(where: { $0.tool.hasPrefix("mcp_") || Kind($0.tool) == .other && !Self.local.contains($0.tool) }) {
            note = String(localized: "This uses a service outside your iPhone.")
        } else {
            note = String(localized: "This changes data on this iPhone only.")
        }
    }

    private static let local: Set<String> = ["reminders_complete"]

    enum Kind {
        case send, add, move, delete, start, other

        init(_ tool: String) {
            switch tool {
            case "calendar_create_event", "reminders_create": self = .add
            case "calendar_move_event": self = .move
            case "calendar_delete_event": self = .delete
            case "alarm_set", "timer_start": self = .start
            case WebSearchTool.toolName, WikipediaSearchTool.toolName: self = .send
            default: self = .other
            }
        }
    }
}

private struct ProposalChange: View {
    let proposal: ToolProposal
    let slide: Double
    let showsTitle: Bool

    @Environment(\.palette) private var palette

    private var kind: PermissionWords.Kind { .init(proposal.tool) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if showsTitle {
                Label(proposal.title, systemImage: ToolSteps.symbol(for: proposal.tool))
                    .font(QuietGPTFont.subheadline)
                    .foregroundStyle(palette.text2)
            }
            switch kind {
            case .send:
                journey
            case .move where proposal.lines.count >= 3:
                Text(proposal.lines[1])
                    .font(QuietGPTFont.mono)
                    .foregroundStyle(palette.text2)
                    .padding(.horizontal, 14)
                FillRow(title: proposal.lines[0], details: Array(proposal.lines.dropFirst(2)), slide: slide, danger: false)
            default:
                FillRow(title: proposal.lines.first ?? proposal.title, details: Array(proposal.lines.dropFirst()), slide: slide, danger: kind == .delete)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var destination: String {
        proposal.tool == WikipediaSearchTool.toolName ? "Wikipedia" : "Brave Search"
    }

    private var journey: some View {
        VStack(spacing: 8) {
            HStack(spacing: 12) {
                Image(systemName: "iphone")
                Travel(value: slide) {
                    Text(proposal.lines.first ?? "")
                        .font(.system(.footnote, design: .monospaced, weight: .bold))
                        .foregroundStyle(palette.text)
                        .padding(.horizontal, 6)
                        .background(palette.background)
                }
                .background {
                    Line()
                        .stroke(palette.text2, style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [0.1, 8]))
                        .frame(height: 2)
                }
                Image(systemName: "globe")
            }
            .font(.system(size: 20))
            .foregroundStyle(palette.text)
            HStack {
                Text("Your iPhone")
                Spacer()
                Text(destination)
            }
            .font(QuietGPTFont.footnote)
            .foregroundStyle(palette.text2)
        }
    }
}

private struct Line: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.minX, y: rect.midY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        }
    }
}

private struct Travel: Layout {
    var value: Double

    var animatableData: Double {
        get { value }
        set { value = newValue }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let size = subviews.first?.sizeThatFits(proposal) ?? .zero
        return CGSize(width: proposal.width ?? size.width, height: size.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let view = subviews.first else { return }
        let size = view.sizeThatFits(proposal)
        let room = max(0, bounds.width - size.width)
        view.place(at: CGPoint(x: bounds.minX + room * min(1, max(0, value)), y: bounds.minY), proposal: ProposedViewSize(size))
    }
}

private struct FillRow: View {
    let title: String
    let details: [String]
    let slide: Double
    let danger: Bool

    @Environment(\.palette) private var palette

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Radius.medium, style: .continuous) }

    var body: some View {
        content(palette.text, palette.text2)
            .overlay { shape.strokeBorder(palette.text2.opacity(0.6), style: StrokeStyle(lineWidth: 1, dash: [3, 3])) }
            .overlay {
                content(palette.background, palette.background)
                    .background(danger ? palette.danger : palette.text, in: shape)
                    .mask(alignment: .leading) {
                        Rectangle().scaleEffect(x: min(1, max(0, slide)), anchor: .leading)
                    }
                    .accessibilityHidden(true)
            }
    }

    private func content(_ first: Color, _ second: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(QuietGPTFont.headline)
                .foregroundStyle(first)
            ForEach(Array(details.enumerated()), id: \.offset) { _, line in
                Text(line)
                    .font(QuietGPTFont.mono)
                    .foregroundStyle(second)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }
}
