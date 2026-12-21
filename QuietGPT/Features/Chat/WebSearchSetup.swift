import SwiftUI

struct WebSearchSetup: View {
    var onChange: (Bool) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var key = ""
    @State private var hasKey = false
    @State private var saveFailed = false

    private var trimmed: String { key.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var validKey: Bool {
        !trimmed.isEmpty && trimmed.utf8.count <= 256 && trimmed.utf8.allSatisfy { (33...126).contains($0) }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    SecureField("Brave Search API key", text: $key)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Link("Get an API key from Brave", destination: URL(string: "https://api-dashboard.search.brave.com/")!)
                } footer: {
                    Text("Each search shows the query before sending it to Brave. The answer is generated on this iPhone.")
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
            .navigationTitle("Web search")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        guard WebSearchKey.save(trimmed) else {
                            saveFailed = true
                            return
                        }
                        onChange(true)
                        dismiss()
                    }
                    .disabled(!validKey)
                }
            }
            .alert("Could not update the search key", isPresented: $saveFailed) {
                Button("OK", role: .cancel) {}
            }
            .task { hasKey = WebSearchKey.read() != nil }
        }
    }
}
