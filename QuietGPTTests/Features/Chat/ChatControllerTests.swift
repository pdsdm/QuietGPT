import Foundation
import SwiftData
import Testing
@testable import QuietGPT

@MainActor
struct ChatControllerTests {
    private func makeController(reply: String = "one two three four five six seven eight") throws -> (ChatController, ModelContext) {
        let container = try ModelContainer(for: Conversation.self, Message.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = ModelContext(container)
        let controller = ChatController()
        controller.attach(context)
        controller.simulateReplies(with: reply)
        return (controller, context)
    }

    private func waitUntilIdle(_ controller: ChatController) async {
        while controller.isResponding {
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    @Test func savesTheReply() async throws {
        let (controller, _) = try makeController(reply: "hello there")

        controller.send("Hi")
        await waitUntilIdle(controller)

        let texts = controller.conversation?.orderedMessages.map(\.text)
        #expect(texts == ["Hi", "hello there"])
    }

    @Test func deletingTheChatDuringAReplyLeavesNothing() async throws {
        let (controller, context) = try makeController()

        controller.send("Hi")
        while controller.streamingText.isEmpty {
            try? await Task.sleep(for: .milliseconds(5))
        }
        let conversation = try #require(controller.conversation)
        controller.delete(conversation)

        #expect(!controller.isResponding)
        try? await Task.sleep(for: .milliseconds(150))
        #expect(try context.fetch(FetchDescriptor<Conversation>()).isEmpty)
        #expect(try context.fetch(FetchDescriptor<Message>()).isEmpty)
    }

    @Test func aDroppedReplyDoesNotEndTheNextOne() async throws {
        let (controller, _) = try makeController()

        controller.send("First")
        let first = try #require(controller.conversation)
        controller.delete(first)
        controller.send("Second")
        #expect(controller.isResponding)
        await waitUntilIdle(controller)

        let texts = controller.conversation?.orderedMessages.map(\.text)
        #expect(texts == ["Second", "one two three four five six seven eight"])
    }

    @Test func deleteAllDuringAReplyLeavesNothing() async throws {
        let (controller, context) = try makeController()

        controller.send("Hi")
        controller.deleteAll()
        try? await Task.sleep(for: .milliseconds(150))

        #expect(!controller.isResponding)
        #expect(controller.conversation == nil)
        #expect(try context.fetch(FetchDescriptor<Conversation>()).isEmpty)
        #expect(try context.fetch(FetchDescriptor<Message>()).isEmpty)
    }

    @Test func tryAgainReplacesTheLastReply() async throws {
        let (controller, context) = try makeController(reply: "answer")

        controller.send("Question")
        await waitUntilIdle(controller)
        controller.regenerate()
        await waitUntilIdle(controller)

        let texts = controller.conversation?.orderedMessages.map(\.text)
        #expect(texts == ["Question", "answer"])
        #expect(try context.fetch(FetchDescriptor<Message>()).count == 2)
    }

    @Test func tryAgainKeepsTheOptionsOfTheMessage() async throws {
        let (controller, _) = try makeController(reply: "answer")
        let weather = try #require(Integration.featured.first { $0.id == "weather" })
        let chosen = ChatController.SendOptions(searchWeb: false, integration: weather, readLibrary: true)

        controller.send("Question", integration: weather, readLibrary: true)
        await waitUntilIdle(controller)
        controller.regenerate()
        await waitUntilIdle(controller)

        let question = try #require(controller.conversation?.orderedMessages.first)
        #expect(controller.sendOptions == [question.id: chosen])
    }

    @Test func currentFactsSearchAutomaticallyUnlessSomethingElseIsChosen() throws {
        let suite = "ChatControllerTests.autoSearch"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }
        let prompt = "What is the price of bitcoin?"
        func searches(integration: Integration? = nil, readLibrary: Bool = false, usesFiles: Bool = false) -> Bool {
            ChatController.searchesAutomatically(prompt, integration: integration, readLibrary: readLibrary, usesFiles: usesFiles, defaults: defaults)
        }

        #expect(searches())
        #expect(!searches(integration: .exa))
        #expect(!searches(readLibrary: true))
        #expect(!searches(usesFiles: true))
        defaults.set(false, forKey: SettingsKey.autoSearch)
        #expect(!searches())
    }

    @Test func searchToolsRunWithoutAsking() {
        let search = ToolProposal(tool: "mcp_web_search_exa", title: "Run connected tool", lines: ["web_search_exa"])
        let wikipedia = ToolProposal(tool: WikipediaSearchTool.toolName, title: "Search Wikipedia", lines: ["Paris"])
        let other = ToolProposal(tool: "mcp_send_email", title: "Run connected tool", lines: ["send_email"])
        #expect(ChatController.isSearch([search, wikipedia]))
        #expect(!ChatController.isSearch([search, other]))
        #expect(!ChatController.isSearch([]))
    }
}

extension ChatControllerTests {
    @Test func aDocumentQuestionLeavesTheChatAlone() async throws {
        let controller = ChatController()
        let container = try ModelContainer(for: Conversation.self, Message.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        controller.attach(ModelContext(container))
        controller.simulateReplies(with: "on page two")

        let replies = try #require(controller.askAboutDocument("Where?", documents: "Page 2: here"))
        var answer = ""
        for try await text in replies {
            answer = text
        }

        #expect(answer == "on page two")
        #expect(controller.conversation == nil)
        #expect(!controller.isResponding)

        controller.send("Hi")
        #expect(controller.askAboutDocument("Where?", documents: "Page 2: here") == nil)
        controller.stop()
    }

    @Test func aReplyWithoutAccessSearchesTheWebOnce() async throws {
        let container = try ModelContainer(for: Conversation.self, Message.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let engine = FakeTextEngine([.success("I don't have access to live news."), .success("I don't have access to live news.")])
        engine.supportsTools = true
        let controller = ChatController(engine: ReplyEngine(engine: engine))
        controller.attach(ModelContext(container))

        controller.send("Tell me the mood in New York")
        await waitUntilIdle(controller)

        #expect(engine.options.map { $0.directSearch != nil || $0.deep?.searches == true } == [false, true])
        #expect(controller.conversation?.orderedMessages.map(\.role) == [.user, .assistant])
    }

    @Test func theInternetButtonGivesAShortAnswerWithAChart() async throws {
        let container = try ModelContainer(for: Conversation.self, Message.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let engine = FakeTextEngine([.success("Quedan unos 26.700.")])
        engine.supportsTools = true
        let controller = ChatController(engine: ReplyEngine(engine: engine))
        controller.attach(ModelContext(container))

        controller.send("Dame el grafico del numero de rinocerontes en el mundo", integration: .exa)
        await waitUntilIdle(controller)

        #expect(engine.options.count == 1)
        #expect(engine.options.first?.deep?.searches == true)
        #expect(engine.options.first?.deep?.chart == true)
        #expect(engine.options.first?.deep?.language == "es")
    }
}
