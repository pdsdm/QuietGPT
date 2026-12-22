import SwiftUI

struct SpaceBar: View {
    var usage: SpaceUsage?

    @Environment(\.palette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var parts: [(name: String, bytes: Int64, opacity: Double)] {
        [
            ("QuietGPT", usage?.app ?? 0, 1),
            (String(localized: "Files"), usage?.files ?? 0, 0.6),
            (String(localized: "Chats"), usage?.chats ?? 0, 0.32),
        ]
    }

    var body: some View {
        VStack(spacing: 14) {
            GeometryReader { proxy in
                let widths = SpaceUsage.widths(parts.map(\.bytes), total: proxy.size.width)
                HStack(spacing: 3) {
                    ForEach(Array(parts.enumerated()), id: \.offset) { index, part in
                        UnevenRoundedRectangle(
                            topLeadingRadius: index == 0 ? 12 : 5,
                            bottomLeadingRadius: index == 0 ? 12 : 5,
                            bottomTrailingRadius: index == parts.count - 1 ? 12 : 5,
                            topTrailingRadius: index == parts.count - 1 ? 12 : 5
                        )
                        .fill(palette.text.opacity(part.opacity))
                        .frame(width: widths[index])
                    }
                }
                .animation(reduceMotion ? nil : Motion.soft, value: usage)
            }
            .frame(height: 28)
            .accessibilityHidden(true)

            HStack(alignment: .top) {
                ForEach(Array(parts.enumerated()), id: \.offset) { index, part in
                    if index > 0 { Spacer(minLength: 8) }
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 7) {
                            RoundedRectangle(cornerRadius: 3)
                                .fill(palette.text.opacity(part.opacity))
                                .frame(width: 9, height: 9)
                            Text(part.name)
                                .font(BrandFont.font(.body, weight: .medium))
                                .foregroundStyle(palette.text)
                        }
                        Text(usage == nil ? "–" : SpaceUsage.text(part.bytes))
                            .font(QuietGPTFont.subheadline)
                            .foregroundStyle(palette.text2)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .padding(.top, 4)
        .padding(.bottom, 8)
    }
}
