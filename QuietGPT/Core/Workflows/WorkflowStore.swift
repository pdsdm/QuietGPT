import Foundation
import Observation

@MainActor
@Observable
final class WorkflowStore {
    static let shared = WorkflowStore(folder: .applicationSupportDirectory.appending(path: "Workflows", directoryHint: .isDirectory))
    static let maximum = 9

    private struct State: Codable {
        var workflows: [Workflow] = []
        var results: [UUID: WorkflowResult] = [:]
    }

    private let folder: URL
    private var state = State()
    private var loaded = false
    private var fileURL: URL { folder.appending(path: "workflows.json") }

    init(folder: URL) {
        self.folder = folder
        load()
    }

    var workflows: [Workflow] { state.workflows }

    func workflow(_ id: UUID) -> Workflow? {
        state.workflows.first { $0.id == id }
    }

    func result(for id: UUID) -> WorkflowResult? {
        state.results[id]
    }

    func save(_ workflow: Workflow) throws {
        try change { state in
            if let index = state.workflows.firstIndex(where: { $0.id == workflow.id }) {
                let old = state.workflows[index]
                if (old.kind, old.topic, old.count) != (workflow.kind, workflow.topic, workflow.count) {
                    state.results[workflow.id] = nil
                }
                state.workflows[index] = workflow
            } else {
                state.workflows.append(workflow)
            }
        }
    }

    func save(_ result: WorkflowResult, for id: UUID) throws {
        try change { state in
            guard state.workflows.contains(where: { $0.id == id }) else { return }
            state.results[id] = result
        }
    }

    func markRun(_ id: UUID, at date: Date) throws {
        try change { state in
            guard let index = state.workflows.firstIndex(where: { $0.id == id }) else { return }
            state.workflows[index].lastRun = date
        }
    }

    func remove(_ id: UUID) throws {
        try change { state in
            state.workflows.removeAll { $0.id == id }
            state.results[id] = nil
        }
    }

    func removeAll() {
        guard !FileManager.default.fileExists(atPath: folder.path) || (try? FileManager.default.removeItem(at: folder)) != nil else { return }
        state = State()
        loaded = true
    }

    func load() {
        guard !loaded else { return }
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            loaded = true
            return
        }
        guard let data = try? Data(contentsOf: fileURL) else { return }
        state = (try? JSONDecoder().decode(State.self, from: data)) ?? State()
        loaded = true
    }

    private func change(_ edit: (inout State) -> Void) throws {
        load()
        guard loaded else { throw CocoaError(.fileReadNoPermission) }
        var updated = state
        edit(&updated)
        var directory = folder
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: directory.path)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try directory.setResourceValues(values)
        try JSONEncoder().encode(updated).write(to: fileURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        state = updated
    }
}
