import SwiftUI

struct StyleCard: View {
    let item: DrawnStyle
    let preview: String
    let active: Bool
    let onTry: () -> Void
    let onToggle: () -> Void
    let onEdit: () -> Void

    @Environment(\.palette) private var palette

    private var isOn: Bool { item.value.isOn }

    var body: some View {
        Button(action: onTry) {
            VStack(alignment: .leading, spacing: 0) {
                Image(systemName: item.value.symbol(isPerson: item.isPerson))
                    .font(.system(size: 19, weight: .regular))
                    .frame(height: 22)
                    .accessibilityHidden(true)
                Text(item.value.title)
                    .font(QuietGPTFont.headline)
                    .lineLimit(1)
                    .padding(.top, 10)
                Text(preview)
                    .font(BrandFont.font(.subheadline))
                    .lineLimit(2, reservesSpace: true)
                    .multilineTextAlignment(.leading)
                    .opacity(active ? 0.72 : 1)
                    .foregroundStyle(active ? palette.background : palette.text2)
                    .padding(.top, 3)
            }
            .foregroundStyle(active ? palette.background : isOn ? palette.text : palette.text2)
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 132, alignment: .topLeading)
            .background(active ? palette.text : .clear, in: .rect(cornerRadius: Radius.medium, style: .continuous))
            .overlay {
                if !active {
                    RoundedRectangle(cornerRadius: Radius.medium, style: .continuous).strokeBorder(palette.line, lineWidth: 1.5)
                }
            }
            .contentShape(.rect(cornerRadius: Radius.medium, style: .continuous))
        }
        .buttonStyle(PressableStyle(scale: 0.97))
        .accessibilityAddTraits(active ? .isSelected : [])
        .overlay(alignment: .topTrailing) {
            HStack(spacing: 0) {
                if active {
                    Button(action: onEdit) {
                        Image(systemName: "pencil")
                            .font(.system(size: 17, weight: .medium))
                            .foregroundStyle(palette.background)
                            .frame(width: 44, height: 44)
                            .contentShape(.rect)
                    }
                    .buttonStyle(PressableStyle(scale: 0.86))
                    .accessibilityLabel(Text("Edit \(item.value.title)"))
                }
                check
            }
            .padding(2)
        }
    }

    private var check: some View {
        Button(action: onToggle) {
            Image(systemName: isOn ? "checkmark" : "plus")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(isOn ? (active ? palette.text : palette.background) : (active ? palette.background : palette.text2))
                .frame(width: 26, height: 26)
                .background(isOn ? (active ? palette.background : palette.text) : .clear, in: .circle)
                .overlay {
                    if !isOn {
                        Circle().strokeBorder(active ? palette.background : palette.line, lineWidth: 1.5)
                    }
                }
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(PressableStyle(scale: 0.7))
        .accessibilityLabel(Text("Show \(item.value.title) on the keyboard"))
        .accessibilityAddTraits(isOn ? [.isSelected, .isToggle] : .isToggle)
    }
}

struct NewStyleCard: View {
    let action: () -> Void

    @Environment(\.palette) private var palette

    var body: some View {
        Button(action: action) {
            VStack(spacing: 10) {
                Image(systemName: "plus")
                    .font(.system(size: 20, weight: .medium))
                    .accessibilityHidden(true)
                Text("New style")
                    .font(QuietGPTFont.headline)
            }
            .foregroundStyle(palette.text)
            .frame(maxWidth: .infinity, minHeight: 132, maxHeight: .infinity)
            .overlay {
                RoundedRectangle(cornerRadius: Radius.medium, style: .continuous)
                    .strokeBorder(palette.line, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
            }
            .contentShape(.rect(cornerRadius: Radius.medium, style: .continuous))
        }
        .buttonStyle(PressableStyle(scale: 0.97))
    }
}
