import SwiftUI

struct SheetFrame: ViewModifier {
    @Environment(\.palette) private var palette

    func body(content: Content) -> some View {
        content
            .presentationBackground(palette.background)
            .presentationCornerRadius(Radius.large)
            .presentationDragIndicator(.visible)
    }
}

private struct SheetField: ViewModifier {
    @Environment(\.palette) private var palette

    func body(content: Content) -> some View {
        content
            .font(QuietGPTFont.body)
            .foregroundStyle(palette.text)
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .overlay {
                RoundedRectangle(cornerRadius: Radius.medium, style: .continuous).strokeBorder(palette.line, lineWidth: 1.5)
            }
    }
}

private struct BigField: View {
    let placeholder: String
    @Binding var text: String

    @Environment(\.palette) private var palette

    var body: some View {
        VStack(spacing: 12) {
            TextField(placeholder, text: $text, axis: .vertical)
                .font(BrandFont.font(.title))
                .foregroundStyle(palette.text)
                .lineLimit(1...3)
            Rectangle().fill(palette.line).frame(height: 1.5)
        }
    }
}

struct StyleEditor: View {
    let isPerson: Bool
    let isNew: Bool
    let onSave: (RewriteStyle, Bool) -> Void
    let onDelete: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette
    @State private var style: RewriteStyle
    @State private var showsAbove: Bool

    init(style: RewriteStyle, isPerson: Bool, isNew: Bool, showsAbove: Bool, onSave: @escaping (RewriteStyle, Bool) -> Void, onDelete: @escaping () -> Void) {
        self.isPerson = isPerson
        self.isNew = isNew
        self.onSave = onSave
        self.onDelete = onDelete
        _style = State(initialValue: style)
        _showsAbove = State(initialValue: showsAbove)
    }

    private var canSave: Bool {
        !style.title.trimmingCharacters(in: .whitespaces).isEmpty
            && !style.prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var heading: String {
        switch (isPerson, isNew) {
        case (false, true): String(localized: "New style")
        case (false, false): String(localized: "Edit style")
        case (true, _): String(localized: "Edit person")
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(heading)
                    .font(QuietGPTFont.title)
                    .foregroundStyle(palette.text)
                    .accessibilityAddTraits(.isHeader)
                BigField(placeholder: String(localized: "Name"), text: $style.title)
                TextField(isPerson ? String(localized: "How you write to this person") : String(localized: "What QuietGPT does with your text"), text: $style.prompt, axis: .vertical)
                    .lineLimit(3...8)
                    .modifier(SheetField())
                VStack(spacing: 0) {
                    toggle("Show above the keys", isOn: $showsAbove)
                    Hairline()
                    toggle("Use my rules", isOn: $style.usesRules)
                }
                TryItSection(request: style.prompt, usesRules: style.usesRules)
                Button("Save", action: save)
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(!canSave)
                if !isNew {
                    Button(isPerson ? "Delete person" : "Delete style") {
                        onDelete()
                        dismiss()
                    }
                    .buttonStyle(QuietButtonStyle(color: palette.danger))
                }
            }
            .padding(EdgeInsets(top: 28, leading: 20, bottom: 24, trailing: 20))
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private func toggle(_ title: LocalizedStringKey, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            Text(title)
                .font(QuietGPTFont.body)
                .foregroundStyle(palette.text)
        }
        .toggleStyle(MetalToggleStyle())
        .frame(minHeight: 56)
    }

    private func save() {
        style.title = style.title.trimmingCharacters(in: .whitespaces)
        style.prompt = style.prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        onSave(style, showsAbove)
        dismiss()
    }
}

struct RuleEditor: View {
    let onSave: (String) -> Void
    let onDelete: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette
    @State private var text: String

    init(edit: RuleEdit, onSave: @escaping (String) -> Void, onDelete: @escaping () -> Void) {
        self.onSave = onSave
        self.onDelete = onDelete
        _text = State(initialValue: edit.text)
    }

    private var trimmed: String { RuleBook.clean(text) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Edit rule")
                    .font(QuietGPTFont.title)
                    .foregroundStyle(palette.text)
                    .accessibilityAddTraits(.isHeader)
                BigField(placeholder: String(localized: "Rule"), text: $text)
                    .onChange(of: text) { _, value in
                        if value.count > StyleStore.maxRuleLength {
                            text = String(value.prefix(StyleStore.maxRuleLength))
                        }
                    }
                Text("\(text.count) of \(StyleStore.maxRuleLength) characters. Short rules work best.")
                    .font(QuietGPTFont.footnote)
                    .foregroundStyle(palette.text2)
                Button("Save") {
                    onSave(trimmed)
                    dismiss()
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(trimmed.isEmpty)
                Button("Delete rule") {
                    onDelete()
                    dismiss()
                }
                .buttonStyle(QuietButtonStyle(color: palette.danger))
            }
            .padding(EdgeInsets(top: 28, leading: 20, bottom: 24, trailing: 20))
        }
    }
}

struct InstructionsEditor: View {
    let onSave: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette
    @State private var text: String

    init(text: String, onSave: @escaping (String) -> Void) {
        self.onSave = onSave
        _text = State(initialValue: text)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Base instructions")
                    .font(QuietGPTFont.title)
                    .foregroundStyle(palette.text)
                    .accessibilityAddTraits(.isHeader)
                Text("QuietGPT reads these before your rules. Most people do not need to change them.")
                    .font(QuietGPTFont.subheadline)
                    .foregroundStyle(palette.text2)
                TextField("Base instructions", text: $text, axis: .vertical)
                    .lineLimit(6...14)
                    .modifier(SheetField())
                Button("Save") {
                    onSave(text)
                    dismiss()
                }
                .buttonStyle(PrimaryButtonStyle())
                Button("Use the default rules") {
                    withAnimation(Motion.quick) { text = StyleStore.defaultInstructions }
                }
                .buttonStyle(QuietButtonStyle())
            }
            .padding(EdgeInsets(top: 28, leading: 20, bottom: 24, trailing: 20))
        }
        .scrollDismissesKeyboard(.interactively)
    }
}

struct SetupSheet: View {
    @Environment(\.palette) private var palette
    @Environment(\.openURL) private var openURL

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Add the keyboard")
                    .font(QuietGPTFont.title)
                    .foregroundStyle(palette.text)
                    .accessibilityAddTraits(.isHeader)
                Text("Settings > General > Keyboard > Keyboards > Add New Keyboard > QuietGPT. Full access is not needed.")
                    .font(QuietGPTFont.body)
                    .foregroundStyle(palette.text2)
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        openURL(url)
                    }
                }
                .buttonStyle(PrimaryButtonStyle())
            }
            .padding(EdgeInsets(top: 28, leading: 20, bottom: 24, trailing: 20))
        }
        .scrollBounceBehavior(.basedOnSize)
    }
}

private struct TryItSection: View {
    let request: String
    let usesRules: Bool

    @Environment(\.palette) private var palette
    @State private var sample = KeyboardSample.raw
    @State private var result = ""
    @State private var failure: String?
    @State private var isWriting = false
    @State private var task: Task<Void, Never>?

    private let rewriter = Rewriter()

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Try it")
                .font(QuietGPTFont.lead)
                .foregroundStyle(palette.text)
                .accessibilityAddTraits(.isHeader)
            TextField("Write a message", text: $sample, axis: .vertical)
                .lineLimit(1...4)
                .modifier(SheetField())
            if !result.isEmpty || failure != nil {
                Text(failure ?? result)
                    .font(QuietGPTFont.body)
                    .foregroundStyle(failure == nil ? palette.text : palette.danger)
                    .contentTransition(.opacity)
                    .padding(.horizontal, 16)
            }
            Button(isWriting ? "Stop" : "Try it") {
                isWriting ? stop() : run()
            }
            .buttonStyle(QuietButtonStyle(color: palette.text))
            .disabled(request.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || sample.isEmpty)
        }
        .animation(Motion.quick, value: result.isEmpty)
        .onDisappear(perform: stop)
    }

    private func run() {
        task?.cancel()
        result = ""
        failure = nil
        guard rewriter.isAvailable else {
            failure = Rewriter.unavailableMessage
            return
        }
        isWriting = true
        let stream = rewriter.rewrite(sample, request: request, usesRules: usesRules)
        task = Task {
            do {
                for try await text in stream {
                    result = text
                }
            } catch is CancellationError {
                return
            } catch {
                failure = Rewriter.message(for: error)
            }
            isWriting = false
        }
    }

    private func stop() {
        task?.cancel()
        task = nil
        isWriting = false
    }
}
