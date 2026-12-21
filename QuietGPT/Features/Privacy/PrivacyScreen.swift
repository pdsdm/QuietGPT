import SwiftData
import SwiftUI

struct PrivacyScreen: View {
    var controller: ChatController
    var onDeleteAll: () -> Void

    @Environment(\.palette) private var palette
    @AppStorage(SettingsKey.lockEnabled) private var lockEnabled = true
    @ScaledMetric(relativeTo: .largeTitle) private var counterSize: CGFloat = 72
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

            LiquidField(mode: .ripple, mask: .fadeDown)
                .frame(height: 360)
                .ignoresSafeArea(edges: .top)

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Settings")
                        .font(QuietGPTFont.largeTitle)
                        .foregroundStyle(palette.text)
                        .padding(.top, 24)

                    card {
                        NavigationLink {
                            IntegrationScreen(installed: .shared)
                        } label: {
                            settingsRow("MCPs & CLIs", detail: "Discover and install integrations", symbol: "powerplug")
                        }
                        .buttonStyle(.plain)
                        Divider().overlay(palette.line)
                        NavigationLink {
                            LibraryScreen(library: .shared)
                        } label: {
                            settingsRow("Files", detail: "Add documents and set your profile", symbol: "folder")
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.top, 20)

                    Text("Privacy")
                        .font(QuietGPTFont.headline)
                        .foregroundStyle(palette.text2)
                        .padding(.top, 28)

                    counter
                        .padding(.top, 12)
                        .padding(.bottom, 24)

                    card {
                        ForEach(Array(Self.checks.enumerated()), id: \.offset) { index, check in
                            HStack(alignment: .firstTextBaseline, spacing: 12) {
                                Text("ok")
                                    .font(QuietGPTFont.mono)
                                    .foregroundStyle(palette.local)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(check.title)
                                        .font(QuietGPTFont.callout)
                                        .foregroundStyle(palette.text)
                                    Text(check.body)
                                        .font(QuietGPTFont.footnote)
                                        .foregroundStyle(palette.text2)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 13)
                            .opacity(appeared ? 1 : 0)
                            .offset(x: appeared ? 0 : -12)
                            .animation(Motion.gentle.delay(0.2 + Double(index) * 0.08), value: appeared)
                            if index < Self.checks.count - 1 {
                                Divider().overlay(palette.line)
                            }
                        }
                    }

                    networkCard
                        .padding(.top, 12)

                    accessCard
                        .padding(.top, 12)

                    card {
                        Toggle(isOn: $lockEnabled) {
                            Text("Face ID lock")
                                .font(QuietGPTFont.callout)
                                .foregroundStyle(palette.text)
                        }
                        .tint(palette.toggle)
                        .padding(.horizontal, 16)
                        .frame(minHeight: 52)
                    }
                    .padding(.top, 12)

                    Menu {
                        Button("Search provider", systemImage: "globe") { showingSearchProvider = true }
                        Button("Custom MCP server", systemImage: "terminal") { showingLegacyConnection = true }
                    } label: {
                        Label("Connection settings", systemImage: "ellipsis.circle")
                            .font(QuietGPTFont.callout)
                            .padding(.top, 12)
                    }

                    card {
                        Button {
                            showingAgent = true
                        } label: {
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Web agent")
                                        .font(QuietGPTFont.callout)
                                        .foregroundStyle(palette.text)
                                    Text("Works on a web page for you. Uses the internet only when you turn it on.")
                                        .font(QuietGPTFont.footnote)
                                        .foregroundStyle(palette.text2)
                                }
                                Spacer(minLength: 0)
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(palette.text3)
                                    .accessibilityHidden(true)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 13)
                            .contentShape(.rect)
                        }
                        .buttonStyle(PressableStyle(scale: 0.98))
                    }
                    .padding(.top, 12)

                    Text("Test it: turn on airplane mode and keep chatting.")
                        .font(QuietGPTFont.footnote)
                        .foregroundStyle(palette.text2)
                        .padding(.top, 20)

                    if let policyURL = Self.policyURL {
                        Link("Privacy policy", destination: policyURL)
                            .buttonStyle(QuietButtonStyle())
                            .padding(.top, 12)
                    }

                    if let sourceURL = Self.sourceURL {
                        Link("Open source project", destination: sourceURL)
                            .buttonStyle(QuietButtonStyle())
                            .padding(.top, 12)
                    }

                    if let mailURL = Self.mailURL {
                        Link("Write to the developer", destination: mailURL)
                            .buttonStyle(QuietButtonStyle())
                            .padding(.top, 12)
                    }

                    Button("Delete all data", role: .destructive) {
                        confirmingDelete = true
                    }
                    .buttonStyle(QuietButtonStyle(color: palette.danger))
                    .padding(.top, 12)
                    .padding(.bottom, 32)
                }
                .padding(.horizontal, 20)
            }
            .scrollIndicators(.hidden)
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

    private func settingsRow(_ title: LocalizedStringKey, detail: LocalizedStringKey, symbol: String) -> some View {
        HStack(spacing: 12) {
            IntegrationIcon(symbol: symbol)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(QuietGPTFont.headline).foregroundStyle(palette.text)
                Text(detail).font(QuietGPTFont.footnote).foregroundStyle(palette.text2)
            }
            Spacer()
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(palette.text3)
        }
        .padding(12)
        .contentShape(.rect)
    }

    private var counter: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 7) {
                LiveDot(color: palette.local)
                Text("live")
            }
            .font(QuietGPTFont.footnote)
            .foregroundStyle(palette.local)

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

    private var networkCard: some View {
        card {
            VStack(alignment: .leading, spacing: 0) {
                networkRow("Connections opened by QuietGPT", value: "\(network.total.connections)")
                    .padding(.bottom, -5)
                Text("iOS does not count the bytes of Apple's writing service. To check network activity on this iPhone, go to Settings > Privacy & Security > App Privacy Report.")
                    .font(QuietGPTFont.footnote)
                    .foregroundStyle(palette.text2)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 13)
            }
        }
    }

    private static let accessRows: [(access: PhoneAccess, title: LocalizedStringKey)] = [
        (.calendar, "Calendar"),
        (.reminders, "Reminders"),
        (.contacts, "Contacts"),
        (.alarms, "Alarms"),
    ]

    private var accessCard: some View {
        card {
            VStack(alignment: .leading, spacing: 0) {
                Text("What the chat can use")
                    .font(QuietGPTFont.footnote)
                    .foregroundStyle(palette.text2)
                    .padding(.horizontal, 16)
                    .padding(.top, 13)
                    .padding(.bottom, 3)
                ForEach(Self.accessRows, id: \.access) { row in
                    accessRow(row.title, status: access[row.access] ?? .notAsked)
                }
                Text("The chat asks the first time it needs each one, and every change waits for your Allow. Nothing leaves this iPhone.")
                    .font(QuietGPTFont.footnote)
                    .foregroundStyle(palette.text2)
                    .padding(.horizontal, 16)
                    .padding(.top, 2)
                if access.values.contains(.denied), let settings = URL(string: UIApplication.openSettingsURLString) {
                    Button("Change in Settings") { openURL(settings) }
                        .buttonStyle(QuietButtonStyle())
                        .padding(.horizontal, 16)
                }
                Spacer().frame(height: access.values.contains(.denied) ? 4 : 13)
            }
        }
    }

    private func accessRow(_ title: LocalizedStringKey, status: LivePhoneData.Status) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(title)
                .font(QuietGPTFont.callout)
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
            .foregroundStyle(status == .allowed ? palette.local : palette.text3)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .accessibilityElement(children: .combine)
    }

    private func refreshAccess() {
        access = Dictionary(uniqueKeysWithValues: PhoneAccess.allCases.map { ($0, LivePhoneData.status($0)) })
    }

    private func networkRow(_ title: LocalizedStringKey, value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(title)
                .font(QuietGPTFont.callout)
                .foregroundStyle(palette.text)
            Spacer(minLength: 0)
            Text(value)
                .font(QuietGPTFont.mono)
                .foregroundStyle(palette.local)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
    }

    private func card<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 0, content: content)
            .background(palette.surface, in: .rect(cornerRadius: Radius.card, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                    .strokeBorder(palette.line, lineWidth: 1)
            }
    }

    private func deleteAll() {
        controller.deleteAll()
        StyleStore.reset()
        UserDefaults.standard.removeObject(forKey: SettingsKey.agentOnline)
        WebSearchKey.remove()
        MCPConnection.remove()
        InstalledIntegrations.shared.removeAll()
        LocalLibrary.shared.removeAll()
        Task { await AgentBrowser.clearData() }
        onDeleteAll()
    }
}

struct ScrambleText: View {
    let final: String
    var active: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown: String = ""

    private static let glyphs: [Character] = Array(".·:-=+*#%")

    var body: some View {
        Text(shown.isEmpty ? final : shown)
            .accessibilityLabel(final)
            .task(id: "\(active) \(final)") {
                guard active, !reduceMotion else {
                    shown = final
                    return
                }
                let characters = Array(final)
                for step in 0...14 {
                    let settled = Int(Double(characters.count) * Double(step) / 14)
                    shown = String(characters.enumerated().map { index, character in
                        index < settled || character == " " ? character : Self.glyphs.randomElement() ?? character
                    })
                    try? await Task.sleep(for: .milliseconds(45))
                    if Task.isCancelled { return }
                }
                shown = final
            }
    }
}
