enum Workflows {
    static func deleteAll(store: WorkflowStore = .shared, alerts: any WorkflowAlerts = SystemAlerts()) {
        WorkflowRunner.shared.cancel()
        WorkflowHandoff.shared.clear()
        store.removeAll()
        WorkflowSchedule.sync(store, alerts: alerts)
    }
}
