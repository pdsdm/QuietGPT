import SwiftUI
import UIKit

struct AssistantMessage: View {
    let text: String
    var thought: String?
    var tools: [ToolActivity] = []
    var thoughtOpen = false
    var isLatest = false
    var onRegenerate: (() -> Void)?

    @Environment(\.palette) private var palette
    @State private var copied = false
    @State private var expanded: Bool?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if isLatest {
                ReplyStatus(text: "Done", working: false)
                    .transition(.opacity)
            }
            if let thought, !thought.isEmpty {
                ThoughtBox(text: thought, isLive: false, expanded: Binding(get: { expanded ?? thoughtOpen }, set: { expanded = $0 }))
            }
            if !tools.isEmpty {
                ToolSteps(steps: tools)
            }
            MarkdownView(text: text)
            HStack(spacing: 0) {
                Button {
                    UIPasteboard.general.string = text
                    withAnimation(Motion.quick) { copied = true }
                    Task {
                        try? await Task.sleep(for: Motion.copiedHold)
                        withAnimation(Motion.quick) { copied = false }
                    }
                } label: {
                    Image(systemName: copied ? "checkmark" : "square.on.square")
                        .contentTransition(.symbolEffect(.replace))
                        .frame(width: 44, height: 44)
                        .contentShape(.rect)
                }
                .accessibilityLabel(copied ? "Copied" : "Copy")
                .sensoryFeedback(.success, trigger: copied) { _, new in new }

                if isLatest, let onRegenerate {
                    Button(action: onRegenerate) {
                        Image(systemName: "arrow.clockwise")
                            .frame(width: 44, height: 44)
                        .contentShape(.rect)
                    }
                    .accessibilityLabel("Try again")
                }
            }
            .font(.system(size: 16))
            .foregroundStyle(palette.text2)
            .buttonStyle(PressableStyle(scale: 0.85))
            .padding(.leading, -13)
            .padding(.top, -6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
