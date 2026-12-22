import SwiftUI

struct WebSearchSetup: View {
    var onChange: (Bool) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette
    @State private var key = ""
    @State private var exaKey = ""
    @State private var hasKey = false
    @State private var hasExaKey = false
    @State private var saveFailed = false

    private var trimmed: String { key.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var trimmedExa: String { exaKey.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func valid(_ text: String) -> Bool {
        !text.isEmpty && text.utf8.count <= 256 && text.utf8.allSatisfy { (33...126).contains($0) }
    }

    private var canSave: Bool {
        (trimmed.isEmpty || valid(trimmed)) && (trimmedExa.isEmpty || valid(trimmedExa)) && !(trimmed.isEmpty && trimmedExa.isEmpty)
    }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    Section {
                        SecureField("Brave Search API key", text: $key)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        Link("Get an API key from Brave", destination: URL(string: "https://api-dashboard.search.brave.com/")!)
                    } footer: {
                        Text("With a Brave key, QuietGPT sends your question to Brave Search. The answer is generated on this iPhone.")
                    }
                    Section {
                        SecureField("Exa API key", text: $exaKey)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        Link("Get a free API key from Exa", destination: URL(string: "https://dashboard.exa.ai/api-keys")!)
                        if hasExaKey {
                            Button("Remove Exa key", role: .destructive) {
                                guard ExaKey.remove() else {
                                    saveFailed = true
                                    return
                                }
                                hasExaKey = false
                            }
                        }
                    } footer: {
                        Text("Without a Brave key, QuietGPT searches with Exa. Exa's shared free use has a limit. A free Exa key gives you your own limit. If Exa can't answer, QuietGPT searches Wikipedia.")
                    }
                    if hasKey {
                        Button("Remove search key", role: .destructive) {
                            guard WebSearchKey.remove() else {
                                saveFailed = true
                                return
                            }
                            onChange(false)
                            dismiss()
                        }
                    }
                }
                .listRowBackground(palette.surface)
                .listRowSeparatorTint(palette.line)
            }
            .font(QuietGPTFont.body)
            .scrollContentBackground(.hidden)
            .background(palette.background.ignoresSafeArea())
            .navigationTitle("Web search")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        if !trimmed.isEmpty, !WebSearchKey.save(trimmed) {
                            saveFailed = true
                            return
                        }
                        if !trimmedExa.isEmpty, !ExaKey.save(trimmedExa) {
                            saveFailed = true
                            return
                        }
                        onChange(!trimmed.isEmpty || hasKey)
                        dismiss()
                    }
                    .disabled(!canSave)
                }
            }
            .alert("Could not update the search key", isPresented: $saveFailed) {
                Button("OK", role: .cancel) {}
            }
            .task {
                hasKey = WebSearchKey.read() != nil
                hasExaKey = ExaKey.read() != nil
            }
        }
    }
}
