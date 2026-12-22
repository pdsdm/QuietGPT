import SwiftUI

struct Composer: View {
    @Binding var text: String
    let placeholder: String
    let isResponding: Bool
    let canSend: Bool
    var thinks: Binding<Bool>?
    var toolsOpen = false
    let onTools: () -> Void
    let onSend: () -> Void
    let onStop: () -> Void
    var onSecretHold: () -> Void = {}

    @Environment(\.palette) private var palette
    @FocusState private var focused: Bool
    @State private var sends = 0
    @State private var secretHolds = 0
    @State private var skipsNextSend = false

    var body: some View {
        HStack(alignment: .bottom, spacing: 0) {
            Button(action: onTools) {
                Image(systemName: "plus")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(palette.text)
                    .rotationEffect(.degrees(toolsOpen ? 135 : 0))
                    .animation(Motion.release, value: toolsOpen)
                    .frame(width: 40, height: 44)
                    .background { Circle().fill(palette.line).frame(width: 32, height: 32) }
            }
            .buttonStyle(PressableStyle(scale: 0.86))
            .padding(.leading, 5)
            .padding(.vertical, 4)
            .disabled(isResponding)
            .accessibilityLabel("Chat tools")

            TextField(placeholder, text: $text, axis: .vertical)
                .font(QuietGPTFont.body)
                .foregroundStyle(palette.text)
                .tint(palette.text)
                .lineLimit(1...6)
                .focused($focused)
                .padding(.vertical, 12)
                .padding(.leading, 5)
                .padding(.trailing, 8)
                .frame(minHeight: 52)
                .submitLabel(.send)
                .onSubmit(send)
                #if DEBUG
                .onAppear { focused = DebugLaunch.focusesComposer }
                #endif

            if let thinks {
                Button {
                    thinks.wrappedValue.toggle()
                } label: {
                    Image(systemName: thinks.wrappedValue ? "brain.fill" : "brain")
                        .font(.system(size: 18, weight: .medium))
                        .contentTransition(.symbolEffect(.replace))
                        .foregroundStyle(thinks.wrappedValue ? palette.text : palette.text2)
                        .frame(width: 40, height: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(PressableStyle(scale: 0.86))
                .padding(.vertical, 4)
                .accessibilityLabel("Think first")
                .accessibilityValue(thinks.wrappedValue ? "On" : "Off")
                .sensoryFeedback(.selection, trigger: thinks.wrappedValue)
                .animation(Motion.soft, value: thinks.wrappedValue)
            }
            Button(action: isResponding ? stop : send) {
                ZStack {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 18, weight: .medium))
                        .scaleEffect(isResponding ? 0.2 : 1)
                        .opacity(isResponding ? 0 : 1)
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .frame(width: 14, height: 14)
                        .scaleEffect(isResponding ? 1 : 0.2)
                        .opacity(isResponding ? 1 : 0)
                }
                    .foregroundStyle(buttonForeground)
                    .frame(width: 44, height: 44)
                    .background(buttonBackground, in: .circle)
            }
            .buttonStyle(PressableStyle(scale: 0.86))
            .disabled(!canSend && !isResponding)
            .accessibilityLabel(isResponding ? "Stop" : "Send")
            .padding(4)
            .animation(Motion.release, value: isResponding)
            .animation(Motion.quick, value: canSend)
            .simultaneousGesture(
                LongPressGesture(minimumDuration: 10).onEnded { _ in
                    skipsNextSend = true
                    secretHolds += 1
                    onSecretHold()
                }
            )
        }
        .background(palette.surface, in: .rect(cornerRadius: Radius.large, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Radius.large, style: .continuous)
                .strokeBorder(lineWidth: 1.5)
                .animation(Motion.quick) {
                    $0.foregroundStyle(focused ? palette.text2 : .clear)
                }
        }
        .sensoryFeedback(.impact(weight: .medium), trigger: sends)
        .sensoryFeedback(.success, trigger: secretHolds)
    }

    private var buttonBackground: Color {
        if isResponding { return palette.text }
        return canSend ? palette.text : palette.line
    }

    private var buttonForeground: Color {
        if isResponding { return palette.background }
        return canSend ? palette.background : palette.text2
    }

    private func stop() {
        Haptics.click()
        onStop()
    }

    private func send() {
        if skipsNextSend {
            skipsNextSend = false
            return
        }
        guard canSend else { return }
        sends += 1
        onSend()
    }
}
