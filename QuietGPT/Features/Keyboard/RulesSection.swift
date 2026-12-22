import SwiftUI

struct RuleEdit: Identifiable {
    let id = UUID()
    let text: String
}

struct RulesSection: View {
    @Binding var book: RuleBook
    let onEdit: (RuleEdit) -> Void

    @Environment(\.palette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var draft = ""

    private var suggestions: [RulePreset] {
        RulePreset.allCases.filter { !book.contains($0.rule) }
    }

    private var trimmed: String { RuleBook.clean(draft) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(book.rules) { rule in
                row(rule)
                Hairline()
            }
            field
                .padding(.top, 16)
                .padding(.bottom, 12)
            if !book.canTurnOn {
                Text("You have the maximum of \(StyleStore.maxRules) rules on.")
                    .font(QuietGPTFont.footnote)
                    .foregroundStyle(palette.text2)
                    .padding(.bottom, 12)
            }
            FlowLayout(spacing: 8) {
                ForEach(suggestions) { preset in
                    suggestion(preset)
                }
            }
        }
        .animation(reduceMotion ? nil : Motion.quick, value: book)
    }

    private func row(_ rule: RuleBook.Rule) -> some View {
        let preset = RulePreset.matching(rule.text)
        let title = preset?.title ?? rule.text
        return HStack(spacing: 14) {
            IconDisc(symbol: preset?.symbol ?? "pencil", on: rule.isOn)
            Button {
                onEdit(RuleEdit(text: rule.text))
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(QuietGPTFont.body)
                        .foregroundStyle(palette.text)
                    if let preset {
                        HStack(spacing: 6) {
                            Text(preset.before)
                                .strikethrough()
                                .opacity(0.75)
                                .accessibilityLabel(Text("Before: \(preset.before)"))
                            Text(preset.after)
                                .accessibilityLabel(Text("After: \(preset.after)"))
                        }
                        .font(BrandFont.font(.subheadline))
                        .foregroundStyle(palette.text2)
                    }
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint(Text("Edit rule"))
            Toggle(isOn: Binding { rule.isOn } set: { book.set(rule.text, on: $0) }) {
                EmptyView()
            }
            .toggleStyle(MetalToggleStyle())
            .fixedSize()
            .disabled(!rule.isOn && !book.canTurnOn)
            .accessibilityLabel(title)
        }
        .padding(.vertical, 6)
        .frame(minHeight: 68)
    }

    private var field: some View {
        HStack(spacing: 6) {
            TextField("Write your own rule", text: $draft)
                .font(QuietGPTFont.body)
                .foregroundStyle(palette.text)
                .submitLabel(.done)
                .onSubmit(add)
                .onChange(of: draft) { _, value in
                    if value.count > StyleStore.maxRuleLength {
                        draft = String(value.prefix(StyleStore.maxRuleLength))
                    }
                }
            Button(action: add) {
                Image(systemName: "plus")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(trimmed.isEmpty ? palette.text2 : palette.background)
                    .frame(width: 44, height: 44)
                    .background(trimmed.isEmpty ? palette.line : palette.text, in: .circle)
                    .contentShape(.circle)
            }
            .buttonStyle(PressableStyle(scale: 0.86))
            .disabled(trimmed.isEmpty)
            .accessibilityLabel(Text("Add the rule"))
        }
        .padding(.leading, 18)
        .padding(.trailing, 4)
        .frame(height: 52)
        .background(palette.surface, in: .capsule)
    }

    private func suggestion(_ preset: RulePreset) -> some View {
        Button {
            Haptics.tick()
            book.add(preset.rule)
        } label: {
            HStack(spacing: 8) {
                Image(systemName: preset.symbol)
                    .font(.system(size: 16, weight: .medium))
                    .accessibilityHidden(true)
                Text(preset.title)
                    .font(BrandFont.font(.subheadline))
            }
            .foregroundStyle(palette.text2)
            .padding(.leading, 13)
            .padding(.trailing, 16)
            .frame(minHeight: 44)
            .overlay { Capsule().strokeBorder(palette.line, lineWidth: 1.5) }
            .contentShape(.capsule)
        }
        .buttonStyle(PressableStyle())
        .accessibilityHint(Text("Add the rule"))
    }

    private func add() {
        guard !trimmed.isEmpty else { return }
        book.add(trimmed)
        draft = ""
    }
}

private struct FlowLayout: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        let frames = frames(width: width, subviews: subviews)
        return CGSize(width: proposal.width ?? frames.map(\.maxX).max() ?? 0, height: frames.map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, frame) in zip(subviews, frames(width: bounds.width, subviews: subviews)) {
            subview.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), proposal: ProposedViewSize(frame.size))
        }
    }

    private func frames(width: CGFloat, subviews: Subviews) -> [CGRect] {
        var origin = CGPoint.zero
        var line: CGFloat = 0
        return subviews.map { subview in
            let size = subview.sizeThatFits(ProposedViewSize(width: width, height: nil))
            if origin.x > 0 && origin.x + size.width > width {
                origin = CGPoint(x: 0, y: origin.y + line + spacing)
                line = 0
            }
            let frame = CGRect(origin: origin, size: size)
            origin.x += size.width + spacing
            line = max(line, size.height)
            return frame
        }
    }
}
