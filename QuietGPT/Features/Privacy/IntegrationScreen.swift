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
    var choose: ((Integration) -> Void)? = nil
    @Environment(\.palette) private var palette
    @State private var query = ""
    @State private var results: [Integration] = []
    @State private var installing: Set<String> = []
    @State private var failure: String?
    @State private var searching = false
    @State private var searchFailed = false
    @State private var showingServer = false
    @State private var keyRequest: Integration?
    @Environment(\.webAuthenticationSession) private var webAuthenticationSession

    private var added: [Integration] {
        installed.items.filter(matches)
    }

    private func matches(_ item: Integration) -> Bool {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return query.isEmpty || item.name.localizedCaseInsensitiveContains(query) || item.detail.localizedCaseInsensitiveContains(query)
            || RegistryWords.matches(query, in: item.name + " " + item.detail)
    }

    private var suggestions: [Integration] {
        let builtIn = Integration.featured.filter(matches)
        return (builtIn + results).filter { candidate in
            !installed.items.contains { $0.id == candidate.id || (candidate.endpoint != nil && $0.endpoint == candidate.endpoint) }
        }
    }

    var body: some View {
        List {
            if !added.isEmpty {
                Section {
                    ForEach(added) { item in
                        installedRow(item)
                            .swipeActions {
                                Button("Remove", role: .destructive) { remove(item) }
                            }
                            .accessibilityAction(named: Text("Remove")) { remove(item) }
                    }
                } header: {
                    GroupTitle("Installed")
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
                    Text("No matching apps").foregroundStyle(palette.text2)
                }
            } header: {
                GroupTitle("Discover")
            }
            .listRowBackground(Color.clear)
            .listRowSeparatorTint(palette.line)
            Section {
                Button { showingServer = true } label: {
                    IconRow(symbol: "server.rack", title: String(localized: "Custom server")) {
                        ValueChevron()
                    }
                }
                .buttonStyle(PressableStyle(scale: 0.98))
            }
            .listRowBackground(Color.clear)
            .listRowSeparatorTint(palette.line)
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .contentMargins(.bottom, choose == nil ? MetalTabBar.height + 12 : 16, for: .scrollContent)
        .background {
            Color.clear.sheet(item: $keyRequest) { item in
                MCPKeySheet(item: item) { key in
                    try await connect(item, key: key)
                }
            }
        }
        .sheet(isPresented: $showingServer) {
            MCPConnectorSetup { saved in
                if saved { add(.savedBridge) }
                else { installed.remove(.savedBridge) }
            }
        }
        .background(palette.background.ignoresSafeArea())
        .navigationTitle(choose == nil ? "Apps" : "MCPs & CLIs")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search apps")
        .task(id: query) { await search() }
        #if DEBUG
        .onAppear { query = DebugLaunch.appSearch ?? query }
        #endif
        .alert("Could not install the app", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("OK", role: .cancel) { failure = nil }
        } message: { Text(failure ?? "") }
    }

    @ViewBuilder
    private func installedRow(_ item: Integration) -> some View {
        if let choose {
            Button { choose(item) } label: {
                row(item)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(.rect)
            }
            .buttonStyle(PressableStyle(scale: 0.98))
        } else {
            row(item)
        }
    }

    private func add(_ item: Integration) {
        installed.add(item)
        choose?(item)
    }

    private func row(_ item: Integration) -> some View {
        HStack(spacing: 14) {
            if let url = item.icon {
                IntegrationIcon(symbol: item.symbol, url: url)
                    .frame(width: 40)
            } else {
                IconDisc(symbol: item.symbol, on: installed.items.contains { $0.id == item.id })
            }
            VStack(alignment: .leading, spacing: 2) {
                RowText(title: item.name, detail: item.detail)
                    .lineLimit(2)
                if let host = item.host {
                    Text(item.needsKey ? String(localized: "\(host) · Needs a key") : host)
                        .font(QuietGPTFont.footnote)
                        .foregroundStyle(palette.text2)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func install(_ item: Integration) {
        guard let connection = item.connection(key: nil) else {
            add(item)
            return
        }
        if item.needsKey {
            keyRequest = item
            return
        }
        installing.insert(item.id)
        Task {
            defer { installing.remove(item.id) }
            do {
                do {
                    if item.signsIn == true, MCPSignIn.read(for: connection.endpoint) == nil { throw SignInNeeded(challenge: nil) }
                    try await check(connection)
                } catch let needed as SignInNeeded {
                    let signIn = try await MCPOAuth.signIn(endpoint: connection.endpoint, challenge: needed.challenge, fetch: { try await ToolHTTP.load($0) }) { url in
                        try await webAuthenticationSession.authenticate(using: url, callback: .customScheme(MCPOAuth.callbackScheme), preferredBrowserSession: nil, additionalHeaderFields: [:])
                    }
                    guard signIn.save(for: connection.endpoint) else { throw MCPOAuthError.failed }
                    try await check(connection)
                }
                add(item)
            } catch MCPOAuthError.cancelled {
                if item.keyHeader != nil { keyRequest = item }
            } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
                if item.keyHeader != nil { keyRequest = item }
            } catch let error as MCPOAuthError where item.keyHeader != nil && error != .cancelled {
                keyRequest = item
            } catch {
                failure = error.localizedDescription
            }
        }
    }

    private func connect(_ item: Integration, key: String) async throws {
        guard let connection = item.connection(key: key), connection.header != nil else { throw MCPConnectorError.unauthorized }
        try await check(connection)
        guard let template = item.keyTemplate, let cleaned = MCPKey.cleaned(key, template: template),
              MCPKey.save(cleaned, for: connection.endpoint) else { throw MCPConnectorError.unsavedKey }
        add(item)
    }

    private func check(_ connection: MCPConnection) async throws {
        let connector = MCPConnector(connection: connection, timeout: 15)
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
            let remote = try await IntegrationRegistry.search(term, cache: .session)
            guard !Task.isCancelled else { return }
            results = remote
            #if DEBUG
            if DebugLaunch.tools == "key" { keyRequest = remote.first(where: \.needsKey) }
            #endif
        } catch {
            guard !Task.isCancelled else { return }
            searchFailed = true
        }
        searching = false
    }
}
