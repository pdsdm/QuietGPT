import SwiftUI

struct ProposalCard: View {
    let proposals: [ToolProposal]
    let answer: (Bool) -> Void

    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(proposals.enumerated()), id: \.element.id) { index, proposal in
                if index > 0 {
                    Rectangle()
                        .fill(palette.line)
                        .frame(height: 1)
                        .padding(.vertical, 12)
                }
                change(proposal)
            }
            Text(proposals.count == 1 ? "Nothing changes until you tap Allow." : "Nothing changes until you tap Allow. Allow does all \(proposals.count).")
                .font(QuietGPTFont.footnote)
                .foregroundStyle(palette.text3)
                .padding(.top, 14)
            HStack(spacing: 10) {
                Button("Cancel") { answer(false) }
                    .buttonStyle(ProposalButtonStyle(primary: false))
                Button(proposals.count == 1 ? "Allow" : "Allow all") { answer(true) }
                    .buttonStyle(ProposalButtonStyle(primary: true))
            }
            .padding(.top, 12)
        }
        .padding(14)
        .background(palette.raised, in: .rect(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(palette.line, lineWidth: 1)
        }
        .sensoryFeedback(.impact(weight: .light), trigger: proposals.map(\.id))
    }

    private func change(_ proposal: ToolProposal) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: ToolSteps.symbol(for: proposal.tool))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(proposal.tool.contains("delete") ? palette.danger : palette.local)
                Text(proposal.title)
                    .font(QuietGPTFont.footnote)
                    .foregroundStyle(palette.text2)
            }
            if let first = proposal.lines.first {
                Text(first)
                    .font(QuietGPTFont.headline)
                    .foregroundStyle(palette.text)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(Array(proposal.lines.dropFirst().enumerated()), id: \.offset) { _, line in
                Text(line)
                    .font(QuietGPTFont.mono)
                    .foregroundStyle(palette.text2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

private struct ProposalButtonStyle: ButtonStyle {
    let primary: Bool

    @Environment(\.palette) private var palette

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(BrandFont.font(.callout, weight: .medium))
            .foregroundStyle(primary ? palette.onPrimary : palette.text)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(primary ? palette.primary : palette.elevated, in: .capsule)
            .contentShape(.capsule)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(Motion.snappy, value: configuration.isPressed)
    }
}
