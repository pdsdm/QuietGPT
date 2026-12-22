enum Workflows {
    static func deleteAll(store: WorkflowStore? = nil, alerts: any WorkflowAlerts = SystemAlerts()) {
        let store = store ?? .shared
        WorkflowRunner.shared.cancel()
        WorkflowHandoff.shared.clear()
        store.removeAll()
        WorkflowSchedule.sync(store, alerts: alerts)
    }
}
