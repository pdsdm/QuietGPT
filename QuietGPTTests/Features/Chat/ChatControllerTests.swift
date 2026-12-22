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

    @Test func searchToolsRunWithoutAsking() {
        let search = ToolProposal(tool: "mcp_web_search_exa", title: "Run connected tool", lines: ["web_search_exa"])
        let brave = ToolProposal(tool: WebSearchTool.toolName, title: "Search the web", lines: ["Paris"])
        let other = ToolProposal(tool: "mcp_send_email", title: "Run connected tool", lines: ["send_email"])
        #expect(ChatController.isSearch([search, brave]))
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
}
