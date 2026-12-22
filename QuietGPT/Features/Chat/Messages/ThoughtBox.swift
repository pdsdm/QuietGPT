import SwiftUI

struct ThoughtBox: View {
    let text: String
    let isLive: Bool
    @Binding var expanded: Bool

    @Environment(\.palette) private var palette
    @State private var textHeight: CGFloat = 0

    private let previewHeight: CGFloat = 104

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button {
                withAnimation(Motion.quick) { expanded.toggle() }
            } label: {
                HStack(spacing: 9) {
                    Image(systemName: "brain")
                        .font(.system(size: 14, weight: .medium))
                        .frame(width: 18)
                    Text(isLive ? "Thinking" : "Thought")
                        .font(QuietGPTFont.subheadline)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                        .rotationEffect(.degrees(expanded || isLive ? 90 : 0))
                }
                .foregroundStyle(palette.text2)
                .frame(minHeight: 32)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(expanded ? "Hide thought" : "Show thought")

            if expanded {
                thoughtText(text)
                    .textSelection(.enabled)
                    .transition(.opacity)
            } else if isLive, !text.isEmpty {
                thoughtText(text)
                    .fixedSize(horizontal: false, vertical: true)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { textHeight = $0 }
                    .frame(maxHeight: previewHeight, alignment: .bottom)
                    .clipped()
                    .mask {
                        LinearGradient(stops: [.init(color: textHeight > previewHeight ? .clear : .black, location: 0), .init(color: .black, location: 0.35)], startPoint: .top, endPoint: .bottom)
                    }
                    .transition(.opacity)
            }
        }
    }

    private func thoughtText(_ text: String) -> some View {
        Text(text)
            .font(QuietGPTFont.subheadline)
            .foregroundStyle(palette.text2)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 27)
    }
}
