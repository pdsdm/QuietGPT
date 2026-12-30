import SwiftUI

struct AskFileButton: View {
    let action: () -> Void

    @Environment(\.palette) private var palette

    var body: some View {
        Button {
            Haptics.press()
            action()
        } label: {
            ZStack {
                MetalTime { time in
                    MetalBar(kind: .capsule, time: time)
                        .modifier(SoftMetal())
                }
                Text("Ask about this file")
                    .font(QuietGPTFont.subheadline)
                    .foregroundStyle(palette.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .padding(.horizontal, 12)
            }
            .frame(width: 196, height: 46)
            .background(palette.background)
            .clipShape(.capsule)
            .overlay { Capsule().strokeBorder(palette.line, lineWidth: 1.5) }
            .shadow(color: .black.opacity(0.25), radius: 10, y: 6)
            .contentShape(.capsule)
        }
        .buttonStyle(PressableStyle(scale: 0.94))
    }
}

struct AskPanel: View {
    @Bindable var reader: DocumentReader
    let showsPages: Bool
    var focused: FocusState<Bool>.Binding
    let send: () -> Void
    let point: () -> Void
    let close: () -> Void

    @Environment(\.palette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var answerHeight: CGFloat = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text("Ask about this file")
                    .font(BrandFont.font(.callout, weight: reader.asked.isEmpty ? .medium : .regular))
                    .foregroundStyle(reader.asked.isEmpty ? palette.text : palette.text2)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                Button(action: close) { Image(systemName: "xmark") }
                    .buttonStyle(CircleIconButtonStyle())
                    .accessibilityLabel("Close")
            }
            .padding(.leading, 12)
            if !reader.asked.isEmpty { answers }
            if showsPages, let match = reader.match {
                pages(match)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 8)
                    .transition(.opacity.combined(with: .scale(scale: 0.94, anchor: .leading)))
            }
            field
        }
        .padding(.horizontal, 8)
        .padding(.top, 6)
        .padding(.bottom, 8)
        .background(palette.background, in: .rect(cornerRadius: Radius.large, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Radius.large, style: .continuous)
                .strokeBorder(palette.line, lineWidth: 1.5)
                .allowsHitTesting(false)
        }
        .shadow(color: .black.opacity(0.35), radius: 24, y: 12)
        .animation(reduceMotion ? nil : Motion.soft, value: reader.asked)
        .animation(reduceMotion ? nil : Motion.soft, value: reader.match)
        .accessibilityElement(children: .contain)
    }

    private var answers: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Text(reader.asked)
                    .font(QuietGPTFont.callout)
                    .foregroundStyle(palette.text)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 11)
                    .background(palette.surface, in: .rect(topLeadingRadius: 22, bottomLeadingRadius: 22, bottomTrailingRadius: 6, topTrailingRadius: 22))
                    .frame(maxWidth: .infinity, alignment: .trailing)
                if let notice = reader.notice {
                    Text(notice)
                        .font(QuietGPTFont.callout)
                        .foregroundStyle(palette.text2)
                } else if !reader.answer.isEmpty {
                    MarkdownView(text: reader.answer)
                } else if reader.isAnswering {
                    ProgressView()
                        .frame(minHeight: 24)
                }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 12)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { answerHeight = $0 }
        }
        .frame(height: min(answerHeight, focused.wrappedValue ? 120 : 210))
        .defaultScrollAnchor(.bottom, for: .sizeChanges)
    }

    private func pages(_ match: Passage) -> some View {
        HStack(spacing: 0) {
            Button {
                Haptics.tick()
                point()
            } label: {
                Text("Page \(match.page + 1)")
                    .contentTransition(.numericText(value: Double(match.page)))
                    .font(QuietGPTFont.subheadline)
                    .foregroundStyle(palette.text)
                    .padding(.horizontal, 16)
                    .frame(height: 44)
                    .overlay { Capsule().strokeBorder(palette.line, lineWidth: 1.5) }
                    .contentShape(.capsule)
            }
            .buttonStyle(PressableStyle())
            Spacer(minLength: 8)
            if reader.matches.count > 1 {
                Group {
                    Button { reader.step(-1) } label: { Image(systemName: "chevron.up") }
                        .accessibilityLabel("Previous match")
                    Text("\(reader.current + 1)/\(reader.matches.count)")
                        .contentTransition(.numericText(value: Double(reader.current)))
                        .font(QuietGPTFont.monoSmall)
                        .foregroundStyle(palette.text2)
                    Button { reader.step(1) } label: { Image(systemName: "chevron.down") }
                        .accessibilityLabel("Next match")
                }
                .buttonStyle(CircleIconButtonStyle())
            }
        }
    }

    private var field: some View {
        HStack(alignment: .bottom, spacing: 0) {
            TextField("Ask about this file", text: $reader.question, prompt: Text("Ask about this file").foregroundStyle(palette.text2), axis: .vertical)
                .font(QuietGPTFont.body)
                .foregroundStyle(palette.text)
                .tint(palette.text)
                .lineLimit(1...4)
                .focused(focused)
                .submitLabel(.send)
                .onChange(of: reader.question) { _, question in
                    guard question.contains("\n") else { return }
                    reader.question = question.replacingOccurrences(of: "\n", with: "")
                    send()
                }
                .padding(.vertical, 14)
                .padding(.leading, 18)
                .padding(.trailing, 8)
                .frame(minHeight: 52)
            Button {
                if reader.isAnswering { reader.stop() } else { send() }
            } label: {
                Image(systemName: reader.isAnswering ? "stop.fill" : "arrow.up")
                    .font(.system(size: 18, weight: .medium))
                    .contentTransition(.symbolEffect(.replace))
                    .foregroundStyle(reader.isAnswering || reader.canAsk ? palette.background : palette.text2)
                    .frame(width: 44, height: 44)
                    .background(reader.isAnswering || reader.canAsk ? palette.text : palette.line, in: .circle)
            }
            .buttonStyle(PressableStyle(scale: 0.86))
            .disabled(!reader.canAsk && !reader.isAnswering)
            .accessibilityLabel(reader.isAnswering ? "Stop" : "Send")
            .padding(4)
        }
        .background(palette.surface, in: .rect(cornerRadius: Radius.large, style: .continuous))
    }
}
