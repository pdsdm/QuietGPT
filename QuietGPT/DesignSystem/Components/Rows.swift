import SwiftUI

struct IconDisc: View {
    let symbol: String
    var on = false
    var danger = false

    @Environment(\.palette) private var palette

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 17, weight: .medium))
            .foregroundStyle(danger ? palette.danger : on ? palette.background : palette.text2)
            .frame(width: 40, height: 40)
            .background(on ? palette.text : .clear, in: .circle)
            .overlay { Circle().strokeBorder(danger ? palette.danger : palette.line, lineWidth: 1.5).opacity(on ? 0 : 1) }
            .animation(.easeOut(duration: 0.25), value: on)
            .accessibilityHidden(true)
    }
}

struct RowText: View {
    let title: String
    var detail: String?
    var color: Color?

    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(QuietGPTFont.body)
                .foregroundStyle(color ?? palette.text)
            if let detail {
                Text(detail)
                    .font(QuietGPTFont.subheadline)
                    .foregroundStyle(palette.text2)
            }
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct IconRow<Trailing: View>: View {
    let symbol: String
    let title: String
    var detail: String?
    var on = false
    var danger = false
    @ViewBuilder var trailing: Trailing

    @Environment(\.palette) private var palette

    var body: some View {
        HStack(spacing: 14) {
            IconDisc(symbol: symbol, on: on, danger: danger)
            RowText(title: title, detail: detail, color: danger ? palette.danger : nil)
            trailing
        }
        .padding(.vertical, 6)
        .frame(minHeight: 68)
        .contentShape(.rect)
    }
}

struct Hairline: View {
    @Environment(\.palette) private var palette

    var body: some View {
        Rectangle()
            .fill(palette.line)
            .frame(height: 1)
    }
}

struct GroupTitle: View {
    let title: LocalizedStringKey

    @Environment(\.palette) private var palette

    init(_ title: LocalizedStringKey) {
        self.title = title
    }

    var body: some View {
        Text(title)
            .font(QuietGPTFont.lead)
            .foregroundStyle(palette.text)
            .accessibilityAddTraits(.isHeader)
            .padding(.top, 34)
            .padding(.bottom, 10)
    }
}
