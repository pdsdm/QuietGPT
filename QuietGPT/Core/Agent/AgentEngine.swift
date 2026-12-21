import Foundation
import FoundationModels

protocol AgentEngine: Sendable {
    var isAvailable: Bool { get }
    func next(task: String, page: PageSnapshot, done: [String]) async throws -> AgentDecision
}

@Generable
enum AgentVerb {
    case tap
    case type
    case select
    case scroll
    case finish
    case stop
}

@Generable
struct AgentStep {
    @Guide(description: "One short sentence that says why this is the next step")
    var reason: String
    @Guide(description: "The next step")
    var action: AgentVerb
    @Guide(description: "The number of the element from the list. 0 for scroll, finish and stop")
    var element: Int
    @Guide(description: "The text to type, the option to select, or a short message for the user. Empty for tap and scroll")
    var text: String

    var decision: AgentDecision {
        let action: AgentAction = switch action {
        case .tap: .tap(element)
        case .type: .type(element, text)
        case .select: .select(element, text)
        case .scroll: .scroll
        case .finish: .finish(text)
        case .stop: .stop(text)
        }
        return AgentDecision(action: action, reason: reason)
    }
}

@Generable
struct AgentReadStep {
    @Generable
    enum Action {
        case finish
        case scroll
        case stop
    }

    @Guide(description: "Finish with the answer if it is in the page text. Scroll to look for more information or stop if the task is blocked.")
    var action: Action
    @Guide(description: "The answer, grounded in the page text, or a short explanation of what is missing. Empty for scroll.")
    var text: String

    var decision: AgentDecision {
        switch action {
        case .finish: AgentDecision(action: .finish(text), reason: text)
        case .scroll: AgentDecision(action: .scroll, reason: text)
        case .stop: AgentDecision(action: .stop(text), reason: text)
        }
    }
}

struct AppleAgentEngine: AgentEngine {
    private static let shortElementLimit = 25

    var isAvailable: Bool {
        SystemLanguageModel.default.availability == .available
    }

    func next(task: String, page: PageSnapshot, done: [String]) async throws -> AgentDecision {
        do {
            return try await decide(task: task, page: page, done: done)
        } catch {
            throw AppleTextEngine.translate(error)
        }
    }

    private func decide(task: String, page: PageSnapshot, done: [String]) async throws -> AgentDecision {
        do {
            return try await ask(AgentPrompt.text(task: task, page: page, done: done), hasControls: !page.elements.isEmpty)
        } catch LanguageModelSession.GenerationError.exceededContextWindowSize {
            let prompt = AgentPrompt.text(task: task, page: page, done: Array(done.suffix(6)), elementLimit: Self.shortElementLimit, textLimit: 500)
            return try await ask(prompt, hasControls: !page.elements.isEmpty)
        }
    }

    private func ask(_ prompt: String, hasControls: Bool) async throws -> AgentDecision {
        let session = LanguageModelSession(instructions: AgentPrompt.instructions)
        let options = GenerationOptions(sampling: .greedy)
        guard hasControls else {
            let response = try await session.respond(to: prompt, generating: AgentReadStep.self, options: options)
            return response.content.decision
        }
        let response = try await session.respond(to: prompt, generating: AgentStep.self, options: options)
        return response.content.decision
    }
}
