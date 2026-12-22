import AuthenticationServices
import SwiftUI

struct IntegrationIcon: View {
    let symbol: String
    var url: URL? = nil
    @Environment(\.palette) private var palette

    var body: some View {
        Group {
            if let url {
                AsyncImage(url: url) { phase in
                    if case .success(let image) = phase {
                        image
                            .resizable()
                            .scaledToFit()
                            .frame(width: 38, height: 38)
                            .clipShape(.rect(cornerRadius: 11))
                    } else {
                        symbolIcon
                    }
                }
            } else {
                symbolIcon
            }
        }
        .accessibilityHidden(true)
    }

    private var symbolIcon: some View {
        Image(systemName: symbol)
            .font(.system(size: 20, weight: .regular))
            .foregroundStyle(palette.text)
            .frame(width: 38, height: 38)
    }
}

struct IntegrationScreen: View {
    let installed: InstalledIntegrations
    @Environment(\.palette) private var palette
    @State private var query = ""
    @State private var results: [Integration] = []
    @State private var installing: Set<String> = []
    @State private var failure: String?
    @State private var searching = false
    @State private var searchFailed = false
    @Environment(\.webAuthenticationSession) private var webAuthenticationSession

    private var suggestions: [Integration] {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let builtIn = Integration.featured.filter {
            query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) || $0.detail.localizedCaseInsensitiveContains(query)
        }
        return (builtIn + results).filter { candidate in !installed.items.contains(where: { $0.id == candidate.id }) }
    }

    var body: some View {
        List {
            if !installed.items.isEmpty {
                Section {
                    ForEach(installed.items) { item in
                        row(item)
                            .swipeActions {
                                Button("Remove", role: .destructive) { remove(item) }
                            }
                            .accessibilityAction(named: Text("Remove")) { remove(item) }
                    }
                } header: {
                    Text("Installed").modifier(ListHeading())
                }
                .listRowBackground(Color.clear)
                .listRowSeparatorTint(palette.line)
            }
            Section {
                ForEach(suggestions) { item in
                    HStack(spacing: 12) {
                        row(item)
                        Spacer(minLength: 4)
                        if installing.contains(item.id) {
                            ProgressView()
                        } else {
                            Button("Install") { install(item) }
                                .font(QuietGPTFont.callout)
                                .foregroundStyle(palette.text)
                                .padding(.horizontal, 14)
                                .frame(minHeight: 34)
                                .background(palette.surface, in: .capsule)
                                .buttonStyle(PressableStyle(scale: 0.94))
                                .accessibilityLabel("Install \(item.name)")
                        }
                    }
                }
                if searching {
                    ProgressView()
                } else if searchFailed {
                    Text("The catalog could not be reached.").foregroundStyle(palette.text2)
                } else if suggestions.isEmpty {
                    Text("No matching integrations").foregroundStyle(palette.text2)
                }
            } header: {
                Text("Discover").modifier(ListHeading())
            }
            .listRowBackground(Color.clear)
            .listRowSeparatorTint(palette.line)
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(palette.background.ignoresSafeArea())
        .navigationTitle("MCPs & CLIs")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query, prompt: "Search integrations")
        .task(id: query) { await search() }
        .alert("Could not install integration", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("OK", role: .cancel) { failure = nil }
        } message: { Text(failure ?? "") }
    }

    private func row(_ item: Integration) -> some View {
        HStack(spacing: 11) {
            IntegrationIcon(symbol: item.symbol, url: item.icon)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.name).font(QuietGPTFont.body).foregroundStyle(palette.text)
                Text(item.detail).font(QuietGPTFont.footnote).foregroundStyle(palette.text2).lineLimit(2)
            }
        }
    }

    private func install(_ item: Integration) {
        guard let connection = item.connection else {
            installed.add(item)
            return
        }
        installing.insert(item.id)
        Task {
            defer { installing.remove(item.id) }
            do {
                do {
                    try await check(connection)
                } catch let needed as SignInNeeded {
                    let signIn = try await MCPOAuth.signIn(endpoint: connection.endpoint, challenge: needed.challenge, fetch: { try await ToolHTTP.load($0) }) { url in
                        try await webAuthenticationSession.authenticate(using: url, callback: .customScheme(MCPOAuth.callbackScheme), preferredBrowserSession: nil, additionalHeaderFields: [:])
                    }
                    guard signIn.save(for: connection.endpoint) else { throw MCPOAuthError.failed }
                    try await check(connection)
                }
                installed.add(item)
            } catch MCPOAuthError.cancelled {
            } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
            } catch {
                failure = error.localizedDescription
            }
        }
    }

    private func check(_ connection: MCPConnection) async throws {
        let connector = MCPConnector(connection: connection)
        do {
            _ = try await connector.tools()
            await connector.close()
        } catch MCPConnectorError.signInRequired {
            let challenge = await connector.challenge
            await connector.close()
            throw SignInNeeded(challenge: challenge)
        } catch {
            await connector.close()
            throw error
        }
    }

    private struct SignInNeeded: Error {
        let challenge: String?
    }

    private func remove(_ item: Integration) {
        if item.kind == .mcp, let endpoint = item.endpoint { MCPSignIn.remove(for: endpoint) }
        installed.remove(item)
    }

    private func search() async {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        results = []
        searchFailed = false
        searching = term.count >= 3
        guard searching else { return }
        do {
            try await Task.sleep(for: .milliseconds(350))
            let remote = try await IntegrationRegistry.search(term)
            guard !Task.isCancelled else { return }
            results = remote
        } catch {
            guard !Task.isCancelled else { return }
            searchFailed = true
        }
        searching = false
    }
}
