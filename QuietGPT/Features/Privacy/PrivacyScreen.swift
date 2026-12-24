import SwiftData
import SwiftUI

struct PrivacyScreen: View {
    var controller: ChatController
    @Binding var authenticating: Bool
    var onAsk: (String) -> Void
    var onDeleteAll: () -> Void

    @Environment(\.palette) private var palette
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(SettingsKey.lockEnabled) private var lockEnabled = true
    @AppStorage(SettingsKey.lockDelay) private var lockDelay = LockDelay.immediately
    @AppStorage(SettingsKey.autoSearch) private var autoSearch = true
    @AppStorage(SettingsKey.agentOnline) private var agentOnline = false
    @AppStorage(Appearance.key) private var appearance = Appearance.dark
    @State private var sheet: Sheet?
    @State private var showingApps = false
    @State private var showingAgent = false
    @State private var allowed: Set<PhoneAccess> = []
    @State private var usage: SpaceUsage?
    @State private var measurement = 0
    @State private var slide = 0.0

    private let installed = InstalledIntegrations.shared
    private var network: NetworkWatch { .shared }

    private enum Sheet: String, Identifiable {
        case webSearch, delete, privacy, source, contact

        var id: String { rawValue }
    }

    private enum Part: String {
        case lock, appearance, access, connections, space, about, end
    }

    private static let policyURL = (Bundle.main.object(forInfoDictionaryKey: "QuietGPTPrivacyPolicyURL") as? String)
        .flatMap { URL(string: $0) }

    private static let sourceURL = URL(string: "https://github.com/pdsdm/QuietGPT")

    private static let mailURL = URL(string: "mailto:pepmoyanofont@gmail.com")

    private static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""

    var body: some View {
        ZStack(alignment: .top) {
            palette.background.ignoresSafeArea()

            VStack(alignment: .leading, spacing: 0) {
                Text("Settings")
                    .font(QuietGPTFont.largeTitle)
                    .foregroundStyle(palette.text)
                    .accessibilityAddTraits(.isHeader)
                    .frame(minHeight: 66)
                    .padding(.horizontal, 20)

                ScrollViewReader { scroll in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            lockRows.id(Part.lock)
                            appearancePicker.id(Part.appearance)
                            accessRows.id(Part.access)
                            connectionRows.id(Part.connections)
                            spaceRows.id(Part.space)
                            aboutRows.id(Part.about)
                            Text("QuietGPT \(Self.version)")
                                .font(QuietGPTFont.mono)
                                .foregroundStyle(palette.text2)
                                .frame(maxWidth: .infinity)
                                .padding(.top, 22)
                                .padding(.bottom, 16)
                                .id(Part.end)
                        }
                        .padding(.horizontal, 20)
                    }
                    .scrollIndicators(.hidden)
                    .shrinksTabBar()
                    .onAppear { applyDebugLaunch(scroll) }
                }
            }
        }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .webSearch: webSearchSheet
            case .delete: deleteSheet
            case .privacy: privacySheet
            case .source: linkSheet("Source code", text: "The code of QuietGPT is public.", action: "Open the project", url: Self.sourceURL)
            case .contact: linkSheet("Contact", text: "Write to the person who makes QuietGPT.", action: "Write a message", url: Self.mailURL)
            }
        }
        .sheet(isPresented: $showingAgent) {
            AgentScreen()
                .presentationDragIndicator(.visible)
        }
        .navigationDestination(isPresented: $showingApps) {
            IntegrationScreen(installed: installed)
        }
        .toolbar(.hidden, for: .navigationBar)
        .sensoryFeedback(.warning, trigger: sheet) { _, new in new == .delete }
        .onAppear {
            refreshAccess()
            network.refresh()
            measurement += 1
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                refreshAccess()
                measurement += 1
            }
            if phase == .background {
                sheet = nil
            }
        }
        .task(id: measurement) { await measure() }
    }

    private var lockRows: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                HStack(spacing: 0) {
                    MetalLock(open: lockEnabled ? 0 : 1, turn: -0.42)
                        .frame(width: 118, height: 128)
                        .animation(reduceMotion ? nil : Motion.release, value: lockEnabled)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Face ID")
                            .font(BrandFont.font(.title2))
                            .foregroundStyle(palette.text)
                        ZStack(alignment: .leading) {
                            Text(lockEnabled ? String(localized: "Locked") : String(localized: "Open"))
                                .font(QuietGPTFont.callout)
                                .foregroundStyle(palette.text2)
                                .id(lockEnabled)
                                .transition(reduceMotion ? .identity : .push(from: .bottom))
                        }
                        .clipped()
                        .animation(Motion.soft, value: lockEnabled)
                    }
                    Spacer(minLength: 8)
                }
                .contentShape(.rect)
                .onTapGesture { lockBinding.wrappedValue.toggle() }
                .accessibilityElement(children: .combine)

                Toggle(isOn: lockBinding) { EmptyView() }
                    .toggleStyle(MetalToggleStyle())
                    .fixedSize()
                    .accessibilityLabel("Face ID lock")
            }
            .padding(.leading, -14)

            if lockEnabled {
                VStack(spacing: 0) {
                    Hairline()
                    Button {
                        Haptics.tick()
                        withAnimation(Motion.soft) { lockDelay = lockDelay.next }
                    } label: {
                        IconRow(symbol: "clock", title: String(localized: "Lock again"), on: true) {
                            Text(title(of: lockDelay))
                                .font(QuietGPTFont.callout)
                                .foregroundStyle(palette.text2)
                                .contentTransition(.numericText())
                                .multilineTextAlignment(.trailing)
                        }
                    }
                    .buttonStyle(PressableStyle(scale: 0.98))
                }
                .transition(.opacity)
            }
        }
        .animation(Motion.soft, value: lockEnabled)
    }

    private var lockBinding: Binding<Bool> {
        Binding(
            get: { lockEnabled },
            set: { on in
                if on {
                    lockEnabled = true
                } else {
                    turnOffLock()
                }
            }
        )
    }

    private func turnOffLock() {
        guard !authenticating else { return }
        switch LockAuthentication.check(biometricsOnly: false) {
        case .unprotected:
            lockEnabled = false
        case .unavailable:
            Haptics.tick()
        case .ready(let context, let policy):
            authenticating = true
            Task {
                if await LockAuthentication.passes(context, policy, reason: String(localized: "Turn off the lock")) {
                    lockEnabled = false
                }
                authenticating = false
            }
        }
    }

    private func title(of delay: LockDelay) -> String {
        switch delay {
        case .immediately: String(localized: "Right away")
        case .oneMinute: String(localized: "After 1 minute")
        case .fifteenMinutes: String(localized: "After 15 minutes")
        }
    }

    private var appearancePicker: some View {
        VStack(alignment: .leading, spacing: 0) {
            GroupTitle("Appearance")
            MetalPicker(
                options: Appearance.allCases.map { ($0, $0 == .system ? String(localized: "Auto") : $0.title) },
                symbols: ["moon", "sun.max", "circle.lefthalf.filled"],
                selection: $appearance
            )
        }
    }

    private static var accessItems: [(access: PhoneAccess, symbol: String, title: String, question: String)] {
        [
            (.calendar, "calendar", String(localized: "Calendar"), String(localized: "Am I free on Friday?")),
            (.reminders, "checklist", String(localized: "To-dos"), String(localized: "Remind me to buy milk.")),
            (.contacts, "person.crop.circle", String(localized: "Contacts"), String(localized: "What is Ana’s number?")),
            (.alarms, "alarm", String(localized: "Alarms"), String(localized: "Wake me up at 7.")),
        ]
    }

    private var accessRows: some View {
        VStack(alignment: .leading, spacing: 0) {
            GroupTitle("The chat can use")
            ForEach(Self.accessItems, id: \.access) { item in
                SwitchRow(name: item.title, isOn: accessBinding(item.access)) {
                    Button {
                        onAsk(item.question)
                    } label: {
                        HStack(spacing: 14) {
                            IconDisc(symbol: item.symbol, on: allowed.contains(item.access))
                            RowText(title: item.title, detail: "“\(item.question)”")
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(PressableStyle(scale: 0.98))
                    .accessibilityHint("Writes this question in the chat")
                }
                Hairline()
            }
        }
    }

    private func accessBinding(_ access: PhoneAccess) -> Binding<Bool> {
        Binding(
            get: { allowed.contains(access) },
            set: { setAccess(access, on: $0) }
        )
    }

    private func setAccess(_ access: PhoneAccess, on: Bool) {
        AccessSwitches.set(access, off: !on)
        if on {
            switch LivePhoneData.status(access) {
            case .allowed:
                break
            case .notAsked:
                Task {
                    _ = await LivePhoneData.shared.ask(access)
                    refreshAccess()
                }
            case .denied:
                if let settings = URL(string: UIApplication.openSettingsURLString) {
                    openURL(settings)
                }
            }
        }
        refreshAccess()
    }

    private func refreshAccess() {
        allowed = Set(PhoneAccess.allCases.filter { LivePhoneData.status($0) == .allowed && !AccessSwitches.isOff($0) })
    }

    private var connectionRows: some View {
        VStack(alignment: .leading, spacing: 0) {
            GroupTitle("Connections")
            let names = installed.items.map(\.name)
            navigationRow("powerplug", String(localized: "Apps"), detail: names.isEmpty ? String(localized: "None") : names.joined(separator: ", "), value: names.isEmpty ? String(localized: "off") : String(localized: "\(names.count) on"), on: !names.isEmpty) {
                showingApps = true
            }
            Hairline()
            navigationRow("magnifyingglass", String(localized: "Web search"), detail: Self.searchProviders, value: onOff(autoSearch), on: autoSearch) {
                sheet = .webSearch
            }
            Hairline()
            navigationRow("wrench.adjustable", String(localized: "Web agent"), detail: String(localized: "Does tasks on web pages"), value: onOff(agentOnline), on: agentOnline) {
                showingAgent = true
            }
        }
    }

    private static var searchProviders: String {
        String(localized: "Web search services, Wikipedia and news sites")
    }

    private func onOff(_ on: Bool) -> String {
        on ? String(localized: "on") : String(localized: "off")
    }

    private func navigationRow(_ symbol: String, _ title: String, detail: String, value: String? = nil, on: Bool = false, danger: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            IconRow(symbol: symbol, title: title, detail: detail, on: on, danger: danger) {
                ValueChevron(value: value)
            }
        }
        .buttonStyle(PressableStyle(scale: 0.98))
    }

    private var spaceRows: some View {
        VStack(alignment: .leading, spacing: 0) {
            GroupTitle("Space on this iPhone")
            SpaceBar(usage: usage)
            navigationRow("trash", String(localized: "Delete all data"), detail: String(localized: "Chats, files, rules and styles"), danger: true) {
                slide = 0
                sheet = .delete
            }
        }
    }

    private func measure() async {
        let support = URL.applicationSupportDirectory
        let legacy = StyleStore.group
            .flatMap { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0) }?
            .appending(path: "Library/Application Support", directoryHint: .isDirectory)
        let places = SpaceUsage.Places(
            app: [Bundle.main.bundleURL, CoreMLTextEngine.storeFolder, URL.cachesDirectory],
            files: [support.appending(path: "LocalFiles", directoryHint: .isDirectory)],
            chats: [support.appending(path: "Chats", directoryHint: .isDirectory)]
                + ["default.store", "default.store-wal", "default.store-shm"].compactMap { legacy?.appending(path: $0) }
        )
        let measured = await Task.detached(priority: .utility) { SpaceUsage.measure(places) }.value
        guard !Task.isCancelled else { return }
        usage = measured
    }

    private var aboutRows: some View {
        VStack(alignment: .leading, spacing: 0) {
            GroupTitle("About")
            navigationRow("checkmark.shield", String(localized: "Privacy"), detail: String(localized: "No account, no ads")) {
                sheet = .privacy
            }
            Hairline()
            navigationRow("chevron.left.forwardslash.chevron.right", String(localized: "Source code"), detail: String(localized: "Anyone can read it")) {
                sheet = .source
            }
            Hairline()
            navigationRow("envelope", String(localized: "Contact"), detail: String(localized: "Ideas and problems")) {
                sheet = .contact
            }
        }
    }

    private var webSearchSheet: some View {
        SettingsSheet(title: String(localized: "Web search")) {
            VStack(spacing: 0) {
                SwitchRow(name: String(localized: "Search the web automatically"), isOn: $autoSearch) {
                    HStack(spacing: 14) {
                        IconDisc(symbol: "magnifyingglass", on: autoSearch)
                        RowText(title: String(localized: "Search the web automatically"), detail: Self.searchProviders)
                    }
                }
                Hairline()
                fact("arrow.up", String(localized: "Only your questions and their topics leave this iPhone"))
                Hairline()
                fact("checkmark.shield", String(localized: "Your chats and files stay here"))
            }
        }
    }

    private func fact(_ symbol: String, _ title: String, detail: String? = nil) -> some View {
        IconRow(symbol: symbol, title: title, detail: detail) { EmptyView() }
            .accessibilityElement(children: .combine)
    }

    private var deleteSheet: some View {
        SettingsSheet(title: String(localized: "Delete all data?")) {
            Text("Chats, files, rules and styles. You cannot undo it.")
                .font(QuietGPTFont.body)
                .foregroundStyle(palette.text2)
                .fixedSize(horizontal: false, vertical: true)
            MetalSlider(title: String(localized: "Slide to delete"), done: String(localized: "Deleted"), value: $slide, danger: true) {
                deleteAll()
                sheet = nil
            }
            Button {
                sheet = nil
            } label: {
                Text("Not now")
                    .font(QuietGPTFont.body)
                    .foregroundStyle(palette.text2)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(PressableStyle(scale: 0.97))
        }
    }

    private var privacySheet: some View {
        SettingsSheet(title: String(localized: "Privacy")) {
            VStack(spacing: 0) {
                fact("iphone", String(localized: "Runs on this iPhone"), detail: String(localized: "QuietGPT answers on the device. No server."))
                Hairline()
                fact("lock", String(localized: "Encrypted storage"), detail: String(localized: "Chats are locked with your passcode."))
                Hairline()
                fact("person.slash", String(localized: "No account, no analytics"), detail: String(localized: "No tracking, no crash reports, no ads."))
                Hairline()
                IconRow(symbol: "arrow.up", title: String(localized: "Sent by QuietGPT")) {
                    Text(NetworkMeter.format(network.total.sentBytes))
                        .font(QuietGPTFont.mono)
                        .foregroundStyle(palette.text)
                }
                .accessibilityElement(children: .combine)
            }
            Text("iOS does not count the bytes of Apple's writing service. To check network activity on this iPhone, go to Settings > Privacy & Security > App Privacy Report.")
                .font(QuietGPTFont.footnote)
                .foregroundStyle(palette.text2)
                .fixedSize(horizontal: false, vertical: true)
            if let url = Self.policyURL {
                PrimaryLink(title: String(localized: "Read the policy"), url: url)
            }
        }
    }

    private func linkSheet(_ title: String.LocalizationValue, text: LocalizedStringKey, action: String.LocalizationValue, url: URL?) -> some View {
        SettingsSheet(title: String(localized: title)) {
            Text(text)
                .font(QuietGPTFont.body)
                .foregroundStyle(palette.text2)
                .fixedSize(horizontal: false, vertical: true)
            if let url {
                PrimaryLink(title: String(localized: action), url: url)
            }
        }
    }

    private func deleteAll() {
        controller.deleteAll()
        StyleStore.reset()
        UserDefaults.standard.removeObject(forKey: SettingsKey.agentOnline)
        UserDefaults.standard.removeObject(forKey: SettingsKey.lockDelay)
        AccessSwitches.reset()
        ToolCredential.removeAll(service: "web-search")
        MCPConnection.remove()
        MCPSignIn.removeAll()
        MCPKey.removeAll()
        InstalledIntegrations.shared.removeAll()
        LocalLibrary.shared.removeAll()
        ShellWorkspace.deleteAll()
        Workflows.deleteAll()
        Task {
            await AgentBrowser.clearData()
            measurement += 1
        }
        refreshAccess()
        measurement += 1
        onDeleteAll()
    }

    private func applyDebugLaunch(_ scroll: ScrollViewProxy) {
        #if DEBUG
        let defaults = UserDefaults.standard
        if let part = defaults.string(forKey: "QuietGPTSettingsScroll").flatMap(Part.init(rawValue:)) {
            Task {
                try? await Task.sleep(for: .milliseconds(300))
                scroll.scrollTo(part, anchor: part == .end ? .bottom : .top)
            }
        }
        guard let name = defaults.string(forKey: "QuietGPTSettingsSheet") else { return }
        Task {
            try? await Task.sleep(for: .seconds(3))
            switch name {
            case "apps": showingApps = true
            case "agent": showingAgent = true
            default: sheet = Sheet(rawValue: name)
            }
        }
        #endif
    }
}
