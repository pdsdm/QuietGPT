import SwiftData
import SwiftUI
import UserNotifications

@main
struct QuietGPTApp: App {
    @State private var store: ChatStoreResult?

    init() {
        UNUserNotificationCenter.current().delegate = WorkflowNotificationDelegate.shared
        _store = State(initialValue: UIApplication.shared.isProtectedDataAvailable ? ChatStore.open() : nil)
        let group = StyleStore.group.flatMap { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0) }
        try? StyleStore.excludeFromBackup(preferencesIn: group)
        StyleStore.savedLayout = StyleStore.options.layoutChoice
        let bar = UINavigationBar.appearance()
        if let title = BrandFont.uiFont(size: 17, weight: .medium) {
            bar.titleTextAttributes = [.font: UIFontMetrics(forTextStyle: .headline).scaledFont(for: title)]
        }
        if let large = BrandFont.uiFont(size: 34) {
            bar.largeTitleTextAttributes = [.font: UIFontMetrics(forTextStyle: .largeTitle).scaledFont(for: large)]
        }
    }

    var body: some Scene {
        WindowGroup {
            switch store {
            case .saved(let container):
                RootView(chatsAreTemporary: false)
                    .modelContainer(container)
            case .temporary(let container):
                RootView(chatsAreTemporary: true)
                    .modelContainer(container)
            case .failed:
                StoreFailureScreen()
            case nil:
                Color("LaunchBackground")
                    .ignoresSafeArea()
                    .onAppear(perform: openStore)
                    .onReceive(NotificationCenter.default.publisher(for: UIApplication.protectedDataDidBecomeAvailableNotification)) { _ in openStore() }
                    .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in openStore() }
            }
        }
        .backgroundTask(.appRefresh(WorkflowSchedule.taskIdentifier)) {
            await WorkflowSchedule.refresh()
        }
    }

    private func openStore() {
        guard case nil = store, UIApplication.shared.isProtectedDataAvailable else { return }
        store = ChatStore.open()
    }
}
