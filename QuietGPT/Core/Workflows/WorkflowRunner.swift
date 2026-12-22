import Foundation
import Observation

@MainActor
@Observable
final class WorkflowRunner {
    enum State: Equatable {
        case idle
        case running(Workflow)
        case failed(Workflow, String)
    }

    static let shared = WorkflowRunner()

    private(set) var state = State.idle
    private(set) var starts = 0

    private let store: WorkflowStore
    private let producer: WorkflowProducer
    private var task: Task<Void, Never>?
    private var deliver: ((Workflow, String) -> Void)?

    init(store: WorkflowStore? = nil, producer: WorkflowProducer? = nil) {
        self.store = store ?? .shared
        self.producer = producer ?? WorkflowProducer()
    }

    func start(_ request: WorkflowHandoff.Request, ask: (Workflow) -> Void = { _ in }, deliver: @escaping (Workflow, String) -> Void) {
        store.load()
        guard let workflow = store.workflow(request.id) else { return }
        cancel()
        starts += 1
        if workflow.kind == .custom {
            try? store.markRun(workflow.id, at: producer.now())
            ask(workflow)
            return
        }
        self.deliver = deliver
        if request.useSaved, let saved = store.result(for: workflow.id), saved.isFresh(now: producer.now(), calendar: producer.calendar) {
            finish(workflow, text: saved.text)
        } else {
            run(workflow)
        }
    }

    func retry() {
        guard case .failed(let workflow, _) = state else { return }
        run(workflow)
    }

    func cancel() {
        task?.cancel()
        task = nil
        deliver = nil
        state = .idle
    }

    private func run(_ workflow: Workflow) {
        state = .running(workflow)
        task = Task { [weak self, producer] in
            do {
                let result = try await producer.result(for: workflow)
                guard !Task.isCancelled else { return }
                self?.finish(workflow, text: result.text)
            } catch {
                guard !Task.isCancelled else { return }
                self?.state = .failed(workflow, error.localizedDescription)
            }
        }
    }

    private func finish(_ workflow: Workflow, text: String) {
        try? store.markRun(workflow.id, at: producer.now())
        state = .idle
        task = nil
        deliver?(workflow, text)
        deliver = nil
    }
}
