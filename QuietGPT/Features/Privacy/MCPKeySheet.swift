import SwiftUI

struct MCPKeySheet: View {
    let item: Integration
    let connect: (String) async throws -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette
    @State private var key = ""
    @State private var feedback: String?
    @State private var checking = false

    private var host: String { item.endpoint?.host() ?? "" }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    Section {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(item.name).font(QuietGPTFont.headline).foregroundStyle(palette.text)
                            Text(host).font(QuietGPTFont.footnote).foregroundStyle(palette.text2)
                        }
                        SecureField("Key", text: $key)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    } footer: {
                        Text("The key stays on this iPhone and is sent only to \(host). Get it on the website of the service.")
                    }
                    if checking { ProgressView() }
                    if let feedback { Text(feedback).font(.footnote) }
                }
                .listRowBackground(palette.surface)
                .listRowSeparatorTint(palette.line)
            }
            .font(QuietGPTFont.body)
            .scrollContentBackground(.hidden)
            .background(palette.background.ignoresSafeArea())
            .navigationTitle("Connect")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Connect") { submit() }
                        .disabled(checking || key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func submit() {
        checking = true
        feedback = nil
        Task {
            do {
                try await connect(key)
                dismiss()
            } catch {
                feedback = error.localizedDescription
            }
            checking = false
        }
    }
}
