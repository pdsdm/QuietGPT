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
            .font(.system(size: 17, weight: .medium))
            .foregroundStyle(palette.accent)
            .frame(width: 38, height: 38)
            .background(palette.accent.opacity(0.13), in: .rect(cornerRadius: 11))
    }
}

struct IntegrationScreen: View {
    let installed: InstalledIntegrations
    @State private var query = ""
    @State private var results: [Integration] = []
    @State private var installing: Set<String> = []
    @State private var failure: String?
    @State private var searching = false
    @State private var searchFailed = false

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
                Section("Installed") {
                    ForEach(installed.items) { item in
                        row(item)
                            .swipeActions {
                                Button("Remove", role: .destructive) { installed.remove(item) }
                            }
                            .accessibilityAction(named: Text("Remove")) { installed.remove(item) }
                    }
                }
            }
            Section("Discover") {
                ForEach(suggestions) { item in
                    HStack(spacing: 12) {
                        row(item)
                        Spacer(minLength: 4)
                        if installing.contains(item.id) {
                            ProgressView()
                        } else {
                            Button("Install") { install(item) }
                                .buttonStyle(.bordered)
                                .buttonBorderShape(.capsule)
                                .accessibilityLabel("Install \(item.name)")
                        }
                    }
                }
                if searching {
                    ProgressView()
                } else if searchFailed {
                    Text("The catalog could not be reached.").foregroundStyle(.secondary)
                } else if suggestions.isEmpty {
                    Text("No matching integrations").foregroundStyle(.secondary)
                }
            }
        }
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
                Text(item.name).font(QuietGPTFont.callout)
                Text(item.detail).font(QuietGPTFont.footnote).foregroundStyle(.secondary).lineLimit(2)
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
            let connector = MCPConnector(connection: connection)
            do {
                _ = try await connector.tools()
                installed.add(item)
            } catch MCPConnectorError.unauthorized {
                failure = String(localized: "This integration requires its own account. Choose an integration that connects automatically.")
            } catch {
                failure = error.localizedDescription
            }
            await connector.close()
            installing.remove(item.id)
        }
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
