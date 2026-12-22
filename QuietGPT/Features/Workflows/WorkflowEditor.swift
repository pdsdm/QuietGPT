import SwiftUI

struct WorkflowEditor: View {
    let isNew: Bool

    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @State private var draft: Workflow
    @State private var denied = false
    @State private var confirmingDelete = false
    @State private var failed = false
    private let store = WorkflowStore.shared
    private let alerts: any WorkflowAlerts = SystemAlerts()
    private let calendar = Calendar.current

    init(workflow: Workflow, isNew: Bool) {
        self.isNew = isNew
        _draft = State(initialValue: workflow)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    MetalPicker(options: [(Workflow.Kind.custom, String(localized: "My own")), (.news, String(localized: "News")), (.myDay, String(localized: "My day"))], selection: $draft.kind)
                        .overlay { Capsule().strokeBorder(palette.line, lineWidth: 1) }
                    if draft.kind == .custom { request }
                    if draft.kind == .news {
                        field(String(localized: "Topic, for example technology"), text: $draft.topic, label: "Topic")
                        counter
                    }
                    field(draft.fallbackName, text: $draft.name, label: "Name")
                    Toggle(isOn: $draft.enabled) {
                        Text("Notify me")
                            .font(QuietGPTFont.body)
                            .foregroundStyle(palette.text)
                    }
                    .toggleStyle(MetalToggleStyle())
                    .frame(minHeight: 44)
                    if draft.enabled && denied { permission }
                    days
                    DatePicker("Time", selection: time, displayedComponents: .hourAndMinute)
                        .font(QuietGPTFont.body)
                        .foregroundStyle(palette.text)
                        .frame(minHeight: 44)
                    if !isNew {
                        Button("Delete workflow", role: .destructive) { confirmingDelete = true }
                            .buttonStyle(QuietButtonStyle(color: palette.danger))
                    }
                }
                .padding(20)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(palette.background.ignoresSafeArea())
            .navigationTitle(isNew ? "New workflow" : "Edit workflow")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .disabled(!draft.isComplete)
                }
            }
            .confirmationDialog("Delete workflow?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                Button("Delete workflow", role: .destructive) {
                    try? store.remove(draft.id)
                    WorkflowSchedule.sync()
                    dismiss()
                }
            }
            .alert("Could not save", isPresented: $failed) {
                Button("OK", role: .cancel) {}
            }
        }
        .presentationDetents([.large])
        .task(id: scenePhase) { denied = await alerts.isDenied() }
        .onChange(of: draft.enabled) { _, enabled in
            guard enabled else { return }
            Task { denied = !(await alerts.authorize()) }
        }
    }

    private func field(_ placeholder: String, text: Binding<String>, label: LocalizedStringKey) -> some View {
        TextField(placeholder, text: text)
            .font(QuietGPTFont.body)
            .foregroundStyle(palette.text)
            .padding(.horizontal, 16)
            .frame(minHeight: 48)
            .background(palette.surface, in: .rect(cornerRadius: Radius.small))
            .accessibilityLabel(label)
    }

    private var request: some View {
        TextField("For example: weather in Barcelona today and what to wear", text: Binding(get: { draft.prompt ?? "" }, set: { draft.prompt = $0 }), axis: .vertical)
            .font(QuietGPTFont.body)
            .foregroundStyle(palette.text)
            .lineLimit(3...8)
            .padding(16)
            .background(palette.surface, in: .rect(cornerRadius: Radius.small))
            .accessibilityLabel("What should it do?")
    }

    private var counter: some View {
        HStack(spacing: 8) {
            Text("Items")
                .font(QuietGPTFont.body)
                .foregroundStyle(palette.text)
            Spacer()
            step("minus", by: -1)
            Text(draft.count, format: .number)
                .font(QuietGPTFont.headline)
                .monospacedDigit()
                .foregroundStyle(palette.text)
                .frame(minWidth: 28)
            step("plus", by: 1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Items")
        .accessibilityValue(Text(draft.count, format: .number))
        .accessibilityAdjustableAction { change(by: $0 == .increment ? 1 : -1) }
    }

    private func step(_ symbol: String, by amount: Int) -> some View {
        Button {
            Haptics.tick()
            change(by: amount)
        } label: {
            Image(systemName: symbol)
        }
        .buttonStyle(CircleIconButtonStyle(filled: true))
        .disabled(!Workflow.countRange.contains(draft.count + amount))
        .opacity(Workflow.countRange.contains(draft.count + amount) ? 1 : 0.4)
    }

    private func change(by amount: Int) {
        let next = draft.count + amount
        if Workflow.countRange.contains(next) { draft.count = next }
    }

    private var days: some View {
        HStack(spacing: 0) {
            ForEach(Workflow.ordered(calendar), id: \.self) { weekday in
                let selected = draft.weekdays.contains(weekday)
                Button {
                    Haptics.tick()
                    draft.weekdays.formSymmetricDifference([weekday])
                } label: {
                    Text(calendar.veryShortStandaloneWeekdaySymbols[weekday - 1])
                        .font(QuietGPTFont.callout)
                        .foregroundStyle(selected ? palette.background : palette.text)
                        .frame(width: 40, height: 40)
                        .background(selected ? palette.text : palette.surface, in: .circle)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(PressableStyle())
                .accessibilityLabel(calendar.standaloneWeekdaySymbols[weekday - 1])
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }

    private var permission: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Notifications are off for QuietGPT. Turn them on in Settings to get this workflow on time.")
                .font(QuietGPTFont.footnote)
                .foregroundStyle(palette.danger)
                .fixedSize(horizontal: false, vertical: true)
            if let settings = URL(string: UIApplication.openNotificationSettingsURLString) {
                Button("Change in Settings") { openURL(settings) }
                    .buttonStyle(QuietButtonStyle(color: palette.text))
            }
        }
    }

    private var time: Binding<Date> {
        Binding(
            get: { calendar.date(bySettingHour: draft.hour, minute: draft.minute, second: 0, of: .now) ?? .now },
            set: {
                draft.hour = calendar.component(.hour, from: $0)
                draft.minute = calendar.component(.minute, from: $0)
            }
        )
    }

    private func save() {
        var workflow = draft
        workflow.name = workflow.name.trimmingCharacters(in: .whitespacesAndNewlines)
        workflow.prompt = workflow.kind == .custom ? workflow.prompt?.trimmingCharacters(in: .whitespacesAndNewlines) : nil
        workflow.topic = workflow.topic.trimmingCharacters(in: .whitespacesAndNewlines)
        if workflow.name.isEmpty { workflow.name = workflow.fallbackName }
        do {
            try store.save(workflow)
        } catch {
            failed = true
            return
        }
        WorkflowSchedule.sync()
        let warned = denied
        Task {
            if workflow.enabled, !(await alerts.authorize()), !warned {
                denied = true
                return
            }
            WorkflowSchedule.sync()
            dismiss()
        }
    }
}
