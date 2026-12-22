import SwiftUI

struct SettingsSheet<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content

    @Environment(\.palette) private var palette
    @State private var height: CGFloat = 320

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(title)
                    .font(BrandFont.font(.title2, weight: .medium))
                    .foregroundStyle(palette.text)
                    .accessibilityAddTraits(.isHeader)
                content
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20)
            .padding(.top, 24)
            .padding(.bottom, 12)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .presentationDetents([.height(height)])
        .presentationBackground {
            palette.background
                .overlay {
                    UnevenRoundedRectangle(topLeadingRadius: 26, topTrailingRadius: 26)
                        .strokeBorder(palette.line, lineWidth: 1.5)
                        .padding(.bottom, -2)
                }
                .ignoresSafeArea()
        }
        .presentationCornerRadius(26)
        .presentationDragIndicator(.hidden)
    }
}

struct PrimaryLink: View {
    let title: String
    let url: URL

    @Environment(\.palette) private var palette

    var body: some View {
        Link(destination: url) {
            Text(title)
                .font(QuietGPTFont.headline)
                .foregroundStyle(palette.background)
                .frame(maxWidth: .infinity, minHeight: 54)
                .background(palette.text, in: .capsule)
        }
        .buttonStyle(PressableStyle(scale: 0.97))
    }
}

struct SwitchRow<Label: View>: View {
    let name: String
    @Binding var isOn: Bool
    @ViewBuilder var label: Label

    var body: some View {
        HStack(spacing: 14) {
            label
            Toggle(isOn: $isOn) { EmptyView() }
                .toggleStyle(MetalToggleStyle())
                .fixedSize()
                .accessibilityLabel(name)
        }
        .padding(.vertical, 6)
        .frame(minHeight: 68)
    }
}

struct ValueChevron: View {
    var value: String?

    @Environment(\.palette) private var palette

    var body: some View {
        HStack(spacing: 14) {
            if let value {
                Text(value)
                    .font(QuietGPTFont.mono)
                    .foregroundStyle(palette.text2)
            }
            Image(systemName: "chevron.right")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(palette.text2)
                .accessibilityHidden(true)
        }
    }
}
