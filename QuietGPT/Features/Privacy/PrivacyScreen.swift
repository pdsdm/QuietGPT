import SwiftData
import SwiftUI

struct PrivacyScreen: View {
    var controller: ChatController
    var onDeleteAll: () -> Void

    @Environment(\.palette) private var palette
    @AppStorage(SettingsKey.lockEnabled) private var lockEnabled = true
    @AppStorage(SettingsKey.autoSearch) private var autoSearch = true
    @AppStorage(Appearance.key) private var appearance = Appearance.dark
    @ScaledMetric(relativeTo: .largeTitle) private var counterSize: CGFloat = 84
    @State private var confirmingDelete = false
    @State private var showingAgent = false
    @State private var showingLegacyConnection = false
    @State private var showingSearchProvider = false
    @State private var appeared = false
    @State private var access: [PhoneAccess: LivePhoneData.Status] = [:]
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL

    private var network: NetworkWatch { .shared }

    private static let checks: [(title: LocalizedStringKey, body: LocalizedStringKey)] = [
        ("Runs on this iPhone", "QuietGPT answers on the device. No server."),
        ("Encrypted storage", "Chats are locked with your passcode."),
        ("No account, no analytics", "No tracking, no crash reports, no ads.")
    ]

    private static let policyURL = (Bundle.main.object(forInfoDictionaryKey: "QuietGPTPrivacyPolicyURL") as? String)
        .flatMap { URL(string: $0) }

    private static let sourceURL = URL(string: "https://github.com/pdsdm/QuietGPT")

    private static let mailURL = URL(string: "mailto:pepmoyanofont@gmail.com")

    var body: some View {
        ZStack(alignment: .top) {
            palette.background.ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Settings")
                        .font(QuietGPTFont.largeTitle)
                        .foregroundStyle(palette.text)
                        .padding(.top, 24)

                    counter
                        .padding(.top, 28)

                    group("Appearance") {
                        MetalPicker(options: Appearance.allCases.map { ($0, $0.title) }, selection: $appearance)
                            .overlay { Capsule().strokeBorder(palette.line, lineWidth: 1) }
                            .padding(.vertical, 8)
                    }

                    group("Privacy") {
                        Toggle(isOn: $lockEnabled) {
                            rowText("Face ID lock", detail: "Only your face opens QuietGPT.")
                        }
                        .toggleStyle(MetalToggleStyle())
                        .modifier(SettingsLine())
                        Toggle(isOn: $autoSearch) {
                            rowText("Search the web automatically", detail: "Questions about current facts are sent to Exa or Brave.")
                        }
                        .toggleStyle(MetalToggleStyle())
                        .modifier(SettingsLine())
                        ForEach(Array(Self.checks.enumerated()), id: \.offset) { _, check in
                            HStack(alignment: .firstTextBaseline, spacing: 12) {
                                rowText(check.title, detail: check.body)
                                Spacer(minLength: 0)
                                Image(systemName: "checkmark")
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundStyle(palette.text)
                            }
                            .accessibilityElement(children: .combine)
                            .modifier(SettingsLine())
                        }
                        networkRow("Connections opened by QuietGPT", value: "\(network.total.connections)")
                            .modifier(SettingsLine(last: true))
                        note("iOS does not count the bytes of Apple's writing service. To check network activity on this iPhone, go to Settings > Privacy & Security > App Privacy Report.")
                    }

                    group("What the chat can use") {
                        ForEach(Array(Self.accessRows.enumerated()), id: \.element.access) { index, row in
                            accessRow(row.title, status: access[row.access] ?? .notAsked)
                                .modifier(SettingsLine(last: index == Self.accessRows.count - 1))
                        }
                        note("The chat asks the first time it needs each one, and every change waits for your slide. Nothing leaves this iPhone.")
                        if access.values.contains(.denied), let settings = URL(string: UIApplication.openSettingsURLString) {
                            Button("Change in Settings") { openURL(settings) }
                                .buttonStyle(QuietButtonStyle(color: palette.text))
                        }
                    }

                    group("Connections") {
                        NavigationLink {
                            IntegrationScreen(installed: .shared)
                        } label: {
                            linkRow("MCPs & CLIs", detail: "Discover and install integrations")
                        }
                        .buttonStyle(PressableStyle(scale: 0.98))
                        .modifier(SettingsLine())
                        Button { showingAgent = true } label: {
                            linkRow("Web agent", detail: "Works on a web page for you. Uses the internet only when you turn it on.")
                        }
                        .buttonStyle(PressableStyle(scale: 0.98))
                        .modifier(SettingsLine())
                        Button { showingSearchProvider = true } label: {
                            linkRow("Search provider")
                        }
                        .buttonStyle(PressableStyle(scale: 0.98))
                        .modifier(SettingsLine())
                        Button { showingLegacyConnection = true } label: {
                            linkRow("Custom MCP server")
                        }
                        .buttonStyle(PressableStyle(scale: 0.98))
                        .modifier(SettingsLine(last: true))
                    }

                    Text("Test it: turn on airplane mode and keep chatting.")
                        .font(QuietGPTFont.lead)
                        .foregroundStyle(palette.text)
                        .padding(.top, 40)
                        .padding(.bottom, 16)

                    if let policyURL = Self.policyURL {
                        Link("Privacy policy", destination: policyURL)
                            .modifier(TextLink())
                    }
                    if let sourceURL = Self.sourceURL {
                        Link("Open source project", destination: sourceURL)
                            .modifier(TextLink())
                    }
                    if let mailURL = Self.mailURL {
                        Link("Write to the developer", destination: mailURL)
                            .modifier(TextLink())
                    }
                    Button("Delete all data", role: .destructive) {
                        confirmingDelete = true
                    }
                    .modifier(TextLink(color: palette.danger))
                    .padding(.bottom, 32)
                }
                .padding(.horizontal, 20)
            }
            .scrollIndicators(.hidden)
            .shrinksTabBar()
        }
        .confirmationDialog("Delete all data?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Delete all data", role: .destructive, action: deleteAll)
        } message: {
            Text("This removes every chat, rule, person and style from this iPhone. It cannot be undone.")
        }
        .sheet(isPresented: $showingAgent) {
            AgentScreen()
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showingSearchProvider) {
            WebSearchSetup { _ in }
        }
        .sheet(isPresented: $showingLegacyConnection) {
            MCPConnectorSetup { saved in
                if saved { InstalledIntegrations.shared.add(.savedBridge) }
                else { InstalledIntegrations.shared.remove(.savedBridge) }
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .sensoryFeedback(.warning, trigger: confirmingDelete) { _, new in new }
        .onAppear {
            appeared = true
            refreshAccess()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { refreshAccess() }
        }
        .onDisappear { appeared = false }
    }

    private func group<Content: View>(_ title: LocalizedStringKey, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .font(QuietGPTFont.lead)
                .foregroundStyle(palette.text)
                .padding(.bottom, 8)
                .accessibilityAddTraits(.isHeader)
            content()
        }
        .padding(.top, 40)
    }

    private func note(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .font(QuietGPTFont.footnote)
            .foregroundStyle(palette.text2)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 6)
    }

    private func rowText(_ title: LocalizedStringKey, detail: LocalizedStringKey? = nil) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(QuietGPTFont.body)
                .foregroundStyle(palette.text)
            if let detail {
                Text(detail)
                    .font(QuietGPTFont.subheadline)
                    .foregroundStyle(palette.text2)
            }
        }
        .multilineTextAlignment(.leading)
    }

    private func linkRow(_ title: LocalizedStringKey, detail: LocalizedStringKey? = nil) -> some View {
        HStack(spacing: 12) {
            rowText(title, detail: detail)
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(palette.text2)
                .accessibilityHidden(true)
        }
        .contentShape(.rect)
    }

    private var counter: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 7) {
                LiveDot(color: palette.text)
                Text("live")
            }
            .font(QuietGPTFont.footnote)
            .foregroundStyle(palette.text)

            ScrambleText(final: NetworkMeter.format(network.total.sentBytes), active: appeared)
                .font(.system(size: counterSize, weight: .light, design: .monospaced))
                .tracking(-3)
                .foregroundStyle(palette.text)

            Text("sent by QuietGPT. Measured each second on this iPhone.")
                .font(QuietGPTFont.subheadline)
                .foregroundStyle(palette.text2)
        }
        .accessibilityElement(children: .combine)
    }

    private static let accessRows: [(access: PhoneAccess, title: LocalizedStringKey)] = [
        (.calendar, "Calendar"),
        (.reminders, "Reminders"),
        (.contacts, "Contacts"),
        (.alarms, "Alarms"),
    ]

    private func accessRow(_ title: LocalizedStringKey, status: LivePhoneData.Status) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(title)
                .font(QuietGPTFont.body)
                .foregroundStyle(palette.text)
            Spacer(minLength: 0)
            Group {
                switch status {
                case .allowed: Text("allowed")
                case .denied: Text("off")
                case .notAsked: Text("not asked")
                }
            }
            .font(QuietGPTFont.mono)
            .foregroundStyle(status == .allowed ? palette.text : palette.text2)
        }
        .accessibilityElement(children: .combine)
    }

    private func refreshAccess() {
        access = Dictionary(uniqueKeysWithValues: PhoneAccess.allCases.map { ($0, LivePhoneData.status($0)) })
    }

    private func networkRow(_ title: LocalizedStringKey, value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(title)
                .font(QuietGPTFont.body)
                .foregroundStyle(palette.text)
            Spacer(minLength: 0)
            Text(value)
                .font(QuietGPTFont.mono)
                .foregroundStyle(palette.text)
        }
    }

    private func deleteAll() {
        controller.deleteAll()
        StyleStore.reset()
        UserDefaults.standard.removeObject(forKey: SettingsKey.agentOnline)
        WebSearchKey.remove()
        ExaKey.remove()
        MCPConnection.remove()
        MCPSignIn.removeAll()
        InstalledIntegrations.shared.removeAll()
        LocalLibrary.shared.removeAll()
        Task { await AgentBrowser.clearData() }
        onDeleteAll()
    }
}

private struct SettingsLine: ViewModifier {
    var last = false

    @Environment(\.palette) private var palette

    func body(content: Content) -> some View {
        content
            .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
            .padding(.vertical, 10)
            .overlay(alignment: .bottom) {
                if !last { Rectangle().fill(palette.line).frame(height: 1) }
            }
    }
}

private struct TextLink: ViewModifier {
    var color: Color?

    @Environment(\.palette) private var palette

    func body(content: Content) -> some View {
        content
            .font(QuietGPTFont.body)
            .foregroundStyle(color ?? palette.text2)
            .frame(minHeight: 44)
    }
}
