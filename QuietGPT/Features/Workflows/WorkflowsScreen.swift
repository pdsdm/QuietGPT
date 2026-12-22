import SwiftUI

struct WorkflowsScreen: View {
    @Environment(\.palette) private var palette
    @State private var editing: Workflow?
    private let store = WorkflowStore.shared
    private let alerts: any WorkflowAlerts = SystemAlerts()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("Workflows")
                        .font(QuietGPTFont.largeTitle)
                        .foregroundStyle(palette.text)
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    if !store.workflows.isEmpty && store.workflows.count < WorkflowStore.maximum {
                        Button { editing = .blank } label: {
                            Image(systemName: "plus")
                        }
                        .buttonStyle(CircleIconButtonStyle(filled: true))
                        .accessibilityLabel("New workflow")
                    }
                }
                .padding(.top, 24)
                .padding(.bottom, 16)

                if store.workflows.isEmpty {
                    empty
                } else {
                    ForEach(store.workflows) { row($0) }
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .background(palette.background.ignoresSafeArea())
        .sheet(item: $editing) { workflow in
            WorkflowEditor(workflow: workflow, isNew: store.workflow(workflow.id) == nil)
        }
        .onAppear {
            store.load()
            #if DEBUG
            switch DebugLaunch.workflows {
            case "editor": editing = .blank
            case "run": store.workflows.first.map { WorkflowHandoff.shared.submit(WorkflowHandoff.Request(id: $0.id, useSaved: false)) }
            default: break
            }
            #endif
        }
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Write what you want, and choose when. QuietGPT notifies you, and answers when you tap.")
                .font(QuietGPTFont.body)
                .foregroundStyle(palette.text2)
                .fixedSize(horizontal: false, vertical: true)
            Button("New workflow") { editing = .blank }
                .buttonStyle(PrimaryButtonStyle())
        }
    }

    private func description(_ workflow: Workflow) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(workflow.name)
                .font(QuietGPTFont.body)
                .foregroundStyle(palette.text)
            Text(workflow.scheduleText())
                .font(QuietGPTFont.subheadline)
                .foregroundStyle(palette.text2)
        }
        .multilineTextAlignment(.leading)
    }

    private func row(_ workflow: Workflow) -> some View {
        HStack(spacing: 8) {
            Button { editing = workflow } label: {
                description(workflow)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Edit")
            Button {
                WorkflowHandoff.shared.submit(WorkflowHandoff.Request(id: workflow.id, useSaved: false))
            } label: {
                Image(systemName: "play.fill")
            }
            .buttonStyle(CircleIconButtonStyle(filled: true))
            .accessibilityLabel("Run \(workflow.name) now")
            Toggle(isOn: Binding(get: { workflow.enabled }, set: { setEnabled($0, for: workflow) })) {
                Color.clear.frame(width: 0, height: 0)
            }
            .toggleStyle(MetalToggleStyle())
            .fixedSize()
            .accessibilityLabel(workflow.name)
        }
        .padding(.vertical, 12)
        .overlay(alignment: .bottom) {
            Rectangle().fill(palette.line).frame(height: 1)
        }
    }

    private func setEnabled(_ enabled: Bool, for workflow: Workflow) {
        var updated = workflow
        updated.enabled = enabled
        try? store.save(updated)
        WorkflowSchedule.sync()
        guard enabled else { return }
        Task {
            if await alerts.authorize() {
                WorkflowSchedule.sync()
            } else {
                editing = updated
            }
        }
    }
}
