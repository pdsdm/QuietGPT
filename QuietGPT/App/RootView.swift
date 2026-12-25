import SwiftData
import SwiftUI

enum AppTab: String, Hashable {
    case chat
    case calendar
    case files
    case keyboard
    case settings = "privacy"
}

struct RootView: View {
    var chatsAreTemporary: Bool

    @AppStorage(Appearance.key) private var appearance = Appearance.dark

    var body: some View {
        ThemedContent(chatsAreTemporary: chatsAreTemporary, chosen: appearance.scheme)
            .preferredColorScheme(appearance.scheme)
    }
}

private struct ThemedContent: View {
    var chatsAreTemporary: Bool
    var chosen: ColorScheme?

    @Environment(\.colorScheme) private var system

    var body: some View {
        let colorScheme = chosen ?? system
        let palette = Palette.forScheme(colorScheme)
        AppFlow(chatsAreTemporary: chatsAreTemporary)
            .environment(\.colorScheme, colorScheme)
            .environment(\.palette, palette)
            .tint(palette.text)
            .font(QuietGPTFont.body)
            .animation(Motion.soft, value: colorScheme)
    }
}

private struct IndexKey: Equatable {
    let files: [UUID]
    let active: Bool
}

private struct AppFlow: View {
    var chatsAreTemporary: Bool

    @AppStorage(SettingsKey.onboarded) private var onboarded = false
    @AppStorage(SettingsKey.lockEnabled) private var lockEnabled = true
    @AppStorage(SettingsKey.lockDelay) private var lockDelay = LockDelay.immediately

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.modelContext) private var modelContext
    @Environment(\.palette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var controller = ChatController()
    @State private var tab: AppTab = .chat
    @State private var locked = AppFlow.startsLocked
    @State private var away = LockTimer()
    @State private var loading = !AppFlow.opensLocked
    @State private var leaving = false
    @State private var authenticating = false
    @State private var unlocking = false
    @State private var openedPack: OpenedPack?
    @State private var packFailure: String?
    @State private var packRevision = 0
    @State private var temporaryNoticeClosed = false
    @State private var handoff = WorkflowHandoff.shared
    private let runner = WorkflowRunner.shared

    private static var startsLocked: Bool {
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "QuietGPTUnlocked") { return false }
        #endif
        return true
    }

    private static var opensLocked: Bool {
        let defaults = UserDefaults.standard
        return startsLocked && defaults.bool(forKey: SettingsKey.onboarded) && defaults.object(forKey: SettingsKey.lockEnabled) as? Bool ?? true
    }

    private var visibleTemporaryNotice: Binding<Bool> {
        Binding(
            get: { chatsAreTemporary && canShowPack && !temporaryNoticeClosed },
            set: { if !$0 { temporaryNoticeClosed = true } }
        )
    }

    private var canShowPack: Bool {
        onboarded && !loading && !(lockEnabled && (locked || away.isPending))
    }

    private var asking: Binding<Bool> {
        Binding(
            get: { authenticating },
            set: { value in
                if !value, UIApplication.shared.applicationState == .inactive { unlocking = true }
                authenticating = value
            }
        )
    }

    private var covered: Bool {
        guard onboarded && lockEnabled && !locked else { return false }
        return scenePhase == .background || away.isPending || (scenePhase != .active && !authenticating && !unlocking)
    }

    private func closeSheets() {
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            scene.windows.forEach { $0.rootViewController?.dismiss(animated: false) }
        }
    }

    private func comeBack() {
        guard away.isPending else { return }
        let expired = away.comeBack(delay: lockDelay)
        if expired && lockEnabled {
            locked = true
        }
    }

    private var visiblePack: Binding<OpenedPack?> {
        Binding(
            get: { canShowPack ? openedPack : nil },
            set: { openedPack = $0 }
        )
    }

    private var visibleFailure: Binding<Bool> {
        Binding(
            get: { canShowPack && packFailure != nil },
            set: { if !$0 { packFailure = nil } }
        )
    }

    private func open(_ url: URL) {
        guard url.isFileURL else { return }
        do {
            openedPack = OpenedPack(pack: try StylePack.read(from: url))
            packFailure = nil
        } catch {
            openedPack = nil
            packFailure = StylePack.message(for: error)
        }
    }

    private func leaveSplash() {
        Task {
            withAnimation(.easeIn(duration: 0.28)) { leaving = true }
            try? await Task.sleep(for: .milliseconds(280))
            withAnimation(.easeOut(duration: 0.4)) { loading = false }
        }
    }

    private func deliverWorkflow() {
        guard let request = handoff.take(unlocked: canShowPack) else { return }
        KeyboardDismissal.hide()
        controller.attach(modelContext)
        runner.start(request, ask: { workflow in
            controller.start(workflow.request, titled: workflow.name)
        }, deliver: { workflow, text in
            controller.show(workflow.request, answer: text, titled: workflow.name)
        })
        tab = .chat
    }

    var body: some View {
        ZStack {
            if onboarded {
                MainTabs(controller: controller, tab: $tab, packRevision: $packRevision, authenticating: asking)
                    .transition(AnyTransition.opacity.combined(with: .scale(scale: 1.04)))
            } else {
                OnboardingScreen { useLock in
                    lockEnabled = useLock
                    locked = false
                    withAnimation(Motion.soft) { onboarded = true }
                }
                .transition(.opacity.combined(with: AnyTransition(.blurReplace)))
            }

            if canShowPack && runner.state != .idle {
                WorkflowRunScreen(runner: runner)
                    .transition(.opacity)
                    .zIndex(1)
            }

            if onboarded && lockEnabled && locked {
                LockScreen(authenticating: asking) {
                    withAnimation(.easeInOut(duration: 0.4)) { locked = false }
                }
                .transition(.asymmetric(insertion: .identity, removal: AnyTransition.opacity.combined(with: .scale(scale: 1.06))))
                .zIndex(2)
            }

            if covered {
                PrivacyCover()
                    .transition(.opacity)
                    .zIndex(3)
            }

            if loading {
                SplashScreen(leaving: leaving, finished: leaveSplash)
                    .transition(.opacity)
                    .zIndex(4)
            }
        }
        .animation(Motion.soft, value: onboarded)
        .animation(.easeInOut(duration: 0.2), value: scenePhase)
        .animation(Motion.soft, value: runner.state)
        .onChange(of: handoff.pending) { deliverWorkflow() }
        .onChange(of: canShowPack) { deliverWorkflow() }
        .onOpenURL(perform: open)
        .sheet(item: visiblePack) { opened in
            PackImportScreen(pack: opened.pack) {
                packRevision += 1
                tab = .keyboard
            }
        }
        .alert("Style pack", isPresented: visibleFailure) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(packFailure ?? "")
        }
        .alert("Chats are not saved", isPresented: visibleTemporaryNotice) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("QuietGPT can't open its storage on this iPhone. You can chat, but your chats go away when QuietGPT closes.")
        }
        .onAppear {
            if UIApplication.shared.applicationState != .background {
                controller.attach(modelContext)
            }
            #if DEBUG
            DebugLaunch.apply(controller: controller, tab: &tab)
            #endif
        }
        .task(id: IndexKey(files: LocalLibrary.shared.files.map(\.id), active: scenePhase == .active)) {
            guard scenePhase == .active else { return }
            await LocalLibrary.shared.sync()
        }
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            while !Task.isCancelled {
                NetworkWatch.shared.scan()
                try? await Task.sleep(for: .seconds(1))
            }
        }
        .onChange(of: locked) { _, isLocked in
            if isLocked && lockEnabled { closeSheets() }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .inactive {
                unlocking = false
            }
            if phase != .background {
                comeBack()
            }
            if phase == .active {
                controller.attach(modelContext)
                WorkflowSchedule.sync()
            }
            if phase == .background {
                WorkflowSchedule.submitRefresh()
                KeyboardDismissal.hide()
                controller.stop()
                if lockEnabled && !locked {
                    if lockDelay == .immediately {
                        locked = true
                    } else {
                        away.leave()
                    }
                }
            }
        }
    }
}

private struct OpenedPack: Identifiable {
    let id = UUID()
    let pack: StylePack
}

private struct MainTabs: View {
    var controller: ChatController
    @Binding var tab: AppTab
    @Binding var packRevision: Int
    @Binding var authenticating: Bool

    @Environment(\.palette) private var palette
    @State private var compact = false
    @State private var typing = false
    @State private var reading = false

    private var showsBar: Bool {
        !typing && !reading && !(tab == .chat && controller.hasConversation)
    }

    var body: some View {
        TabView(selection: $tab) {
            Tab("Chat", systemImage: "bubble.left", value: AppTab.chat) {
                ChatScreen(controller: controller)
                    .modifier(TabRoom(shows: !typing && !controller.hasConversation))
            }
            Tab("Calendar", systemImage: "calendar", value: AppTab.calendar) {
                CalendarScreen()
                    .modifier(TabRoom())
            }
            Tab("Files", systemImage: "folder", value: AppTab.files) {
                NavigationStack {
                    LibraryScreen(library: .shared)
                        .modifier(TabRoom())
                }
                .environment(controller)
                .environment(\.hidesTabBar, $reading)
            }
            Tab("Keyboard", systemImage: "keyboard", value: AppTab.keyboard) {
                KeyboardScreen()
                    .id(packRevision)
                    .modifier(TabRoom())
            }
            Tab("Settings", systemImage: "gearshape", value: AppTab.settings) {
                NavigationStack {
                    PrivacyScreen(controller: controller, authenticating: $authenticating) { question in
                        controller.draft = question
                        tab = .chat
                    } onDeleteAll: {
                        packRevision += 1
                    }
                    .modifier(TabRoom())
                }
            }
        }
        .tint(palette.text)
        .environment(\.tabBarCompact, tab == .keyboard ? nil : $compact)
        .overlay(alignment: .bottom) {
            if showsBar, tab != .chat {
                LinearGradient(colors: [palette.background.opacity(0), palette.background], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.55))
                    .ignoresSafeArea(edges: .bottom)
                    .frame(height: 76)
                    .allowsHitTesting(false)
            }
        }
        .overlay(alignment: .bottom) {
            if showsBar {
                MetalTabBar(selection: $tab, compact: $compact)
                    .padding(.horizontal, 12)
                    .padding(.bottom, TabRoom.lift)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(Motion.soft, value: showsBar)
        .onChange(of: tab) { compact = false }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in typing = true }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in typing = false }
        .sensoryFeedback(.selection, trigger: tab)
    }
}

private struct TabRoom: ViewModifier {
    static let lift: CGFloat = -8

    var shows = true

    func body(content: Content) -> some View {
        content
            .toolbarVisibility(.hidden, for: .tabBar)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                Color.clear.frame(height: shows ? MetalTabBar.height + Self.lift + 10 : 0)
            }
    }
}

private struct PrivacyCover: View {
    @Environment(\.palette) private var palette

    var body: some View {
        let pose = SplashPose(at: 0)
        ZStack {
            palette.background.ignoresSafeArea()
            LockStage(lock: MetalLock(open: pose.open, turn: pose.turn, tilts: true, fluid: true)) {}
        }
    }
}
