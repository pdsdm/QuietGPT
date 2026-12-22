import SwiftUI

struct MCPConnectorSetup: View {
    let onChange: (Bool) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette
    @State private var address = ""
    @State private var token = ""
    @State private var toolNames = ""
    @State private var saved: MCPConnection?
    @State private var feedback: String?
    @State private var checking = false

    private var connection: MCPConnection? {
        guard let endpoint = MCPConnection.endpoint(from: address) else { return nil }
        let key = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard key.utf8.count <= 2048, key.utf8.allSatisfy({ (33...126).contains($0) }) else { return nil }
        let effectiveKey = key.isEmpty && saved?.endpoint == endpoint ? saved?.token : (key.isEmpty ? nil : key)
        let allowed = toolNames.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        return MCPConnection(endpoint: endpoint, token: effectiveKey, allowedTools: allowed)
    }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    Section {
                        TextField("HTTPS MCP endpoint", text: $address)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        SecureField(saved?.token == nil ? "Bearer token (optional)" : "Replace Bearer token", text: $token)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        TextField("Allowed tool names (optional)", text: $toolNames)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    } footer: {
                        Text("Connect a Streamable HTTP MCP server. QuietGPT shows each tool and its arguments before it runs.")
                    }
                    Button("Check connection") { check() }
                        .disabled(connection == nil || checking)
                    if checking { ProgressView() }
                    if let feedback { Text(feedback).font(.footnote) }
                    if saved != nil {
                        Button("Remove connector", role: .destructive) {
                            if MCPConnection.remove() {
                                onChange(false)
                                dismiss()
                            } else {
                                feedback = String(localized: "Could not remove the connector.")
                            }
                        }
                    }
                }
                .listRowBackground(palette.surface)
                .listRowSeparatorTint(palette.line)
            }
            .font(QuietGPTFont.body)
            .scrollContentBackground(.hidden)
            .background(palette.background.ignoresSafeArea())
            .navigationTitle("Connected tools")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        guard connection?.save() == true else {
                            feedback = String(localized: "Could not save the connector.")
                            return
                        }
                        onChange(true)
                        dismiss()
                    }
                    .disabled(connection == nil || checking)
                }
            }
            .onAppear {
                saved = MCPConnection.read()
                address = saved?.endpoint.absoluteString ?? ""
                toolNames = saved?.allowedTools.joined(separator: ", ") ?? ""
            }
        }
    }

    private func check() {
        guard let connection else { return }
        checking = true
        feedback = nil
        Task {
            let connector = MCPConnector(connection: connection)
            do {
                feedback = try await connector.tools().map(\.remoteName).joined(separator: ", ")
            } catch {
                feedback = error.localizedDescription
            }
            await connector.close()
            checking = false
        }
    }
}
