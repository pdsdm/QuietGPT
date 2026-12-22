import SwiftUI

struct WorkflowRunScreen: View {
    var runner: WorkflowRunner

    @Environment(\.palette) private var palette

    var body: some View {
        ZStack {
            palette.background.ignoresSafeArea()
            VStack(spacing: 16) {
                Spacer()
                switch runner.state {
                case .idle:
                    EmptyView()
                case .running(let workflow):
                    title(workflow)
                    ProgressView()
                        .controlSize(.large)
                        .accessibilityLabel("Loading")
                case .failed(let workflow, let message):
                    title(workflow)
                    Text(message)
                        .font(QuietGPTFont.callout)
                        .foregroundStyle(palette.text2)
                        .multilineTextAlignment(.center)
                    Button("Try again") { runner.retry() }
                        .buttonStyle(PrimaryButtonStyle())
                }
                Spacer()
                Button("Cancel") { runner.cancel() }
                    .buttonStyle(QuietButtonStyle())
            }
            .padding(24)
        }
        .accessibilityAddTraits(.isModal)
    }

    private func title(_ workflow: Workflow) -> some View {
        Text(workflow.name)
            .font(QuietGPTFont.title)
            .foregroundStyle(palette.text)
            .multilineTextAlignment(.center)
            .accessibilityAddTraits(.isHeader)
    }
}
