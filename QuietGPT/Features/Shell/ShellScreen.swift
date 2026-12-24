import SwiftUI

struct ShellScreen: View {
    @State private var model = ShellModel()
    @State private var copied = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(spacing: 0) {
            header
            Hairline()
            scrollback
            Hairline()
            accessory
            prompt
        }
        .background(palette.background.ignoresSafeArea())
        .onDisappear { model.stop() }
        .accessibilityAction(.escape) { dismiss() }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text("Terminal")
                .font(QuietGPTFont.title)
                .foregroundStyle(palette.text)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 4)
            Button {
                copy(model.transcript)
                copied = true
                Task {
                    try? await Task.sleep(for: Motion.copiedHold)
                    copied = false
                }
            } label: {
                Image(systemName: copied ? "checkmark" : "doc.on.doc")
            }
            .buttonStyle(CircleIconButtonStyle())
            .disabled(model.entries.isEmpty)
            .opacity(model.entries.isEmpty ? 0.4 : 1)
            .accessibilityLabel("Copy all")
            Button { dismiss() } label: {
                Image(systemName: "xmark")
            }
            .buttonStyle(CircleIconButtonStyle(filled: true))
            .accessibilityLabel("Close")
        }
        .padding(.leading, 16)
        .padding(.trailing, 10)
        .padding(.vertical, 6)
    }

    private var scrollback: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    if model.entries.isEmpty {
                        Text("Type help to see the commands. Your files are in /files.")
                            .font(QuietGPTFont.mono)
                            .foregroundStyle(palette.text2)
                    }
                    ForEach(model.entries) { entry in
                        row(entry)
                    }
                    Color.clear.frame(height: 1).id("end")
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: model.entries.last?.id) { proxy.scrollTo("end", anchor: .bottom) }
            .onChange(of: model.isRunning) { proxy.scrollTo("end", anchor: .bottom) }
        }
    }

    private func row(_ entry: ShellModel.Entry) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(entry.promptLine)
                .font(QuietGPTFont.mono.weight(.bold))
                .foregroundStyle(palette.text)
            if !entry.output.isEmpty {
                Text(styled(entry.output))
                    .font(QuietGPTFont.mono)
                    .textSelection(.enabled)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect)
        .contextMenu {
            Button("Copy", systemImage: "doc.on.doc") { copy(entry.transcript) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(entry.transcript)
        .accessibilityAction(named: Text("Copy")) { copy(entry.transcript) }
    }

    private func styled(_ pieces: [ShellOutput.Piece]) -> AttributedString {
        var result = AttributedString()
        for (index, piece) in pieces.enumerated() {
            var text = piece.text
            if index == pieces.count - 1, text.hasSuffix("\n") { text.removeLast() }
            var part = AttributedString(text)
            part.foregroundColor = piece.isError ? palette.danger : palette.text2
            result += part
        }
        return result
    }

    private var accessory: some View {
        HStack(spacing: 4) {
            Button { model.recallOlder() } label: { Image(systemName: "chevron.up") }
                .buttonStyle(CircleIconButtonStyle())
                .disabled(!model.canRecallOlder)
                .opacity(model.canRecallOlder ? 1 : 0.35)
                .accessibilityLabel("Previous command")
            Button { model.recallNewer() } label: { Image(systemName: "chevron.down") }
                .buttonStyle(CircleIconButtonStyle())
                .disabled(!model.canRecallNewer)
                .opacity(model.canRecallNewer ? 1 : 0.35)
                .accessibilityLabel("Next command")
            ScrollView(.horizontal) {
                HStack(spacing: 6) {
                    ForEach(model.suggestions, id: \.self) { name in
                        Button { model.complete(name) } label: {
                            Text(name)
                                .font(QuietGPTFont.mono)
                                .foregroundStyle(palette.text)
                                .padding(.horizontal, 12)
                                .frame(minHeight: 36)
                                .background(palette.surface, in: .capsule)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Insert \(name)")
                    }
                }
                .frame(minHeight: 44)
            }
            .scrollIndicators(.hidden)
        }
        .padding(.horizontal, 8)
    }

    private var prompt: some View {
        HStack(spacing: 8) {
            Text("\(model.directory) $")
                .font(QuietGPTFont.mono.weight(.bold))
                .foregroundStyle(palette.text)
                .lineLimit(1)
                .truncationMode(.head)
                .frame(maxWidth: 140, alignment: .leading)
                .fixedSize(horizontal: true, vertical: false)
                .accessibilityHidden(true)
            ShellField(text: $model.input, label: String(localized: "Command in \(model.directory)"), color: palette.text) { model.submit() }
            if model.isRunning {
                Button { model.stop() } label: { Image(systemName: "stop.fill") }
                    .buttonStyle(CircleIconButtonStyle(filled: true))
                    .accessibilityLabel("Stop")
            } else {
                Button { model.submit() } label: { Image(systemName: "return") }
                    .buttonStyle(CircleIconButtonStyle(filled: true))
                    .accessibilityLabel("Run command")
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, 10)
        .padding(.bottom, 8)
    }

    private func copy(_ text: String) {
        UIPasteboard.general.string = text
        Haptics.tick()
    }
}
