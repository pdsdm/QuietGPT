import Foundation
import PDFKit
import SwiftData
import Testing
@testable import QuietGPT

@MainActor
struct ChatPDFTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)

    private func makeController(_ results: [Result<String, TextEngineError>]) throws -> (ChatController, LocalLibrary, FakeTextEngine) {
        let container = try ModelContainer(for: Conversation.self, Message.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let engine = FakeTextEngine(results)
        let library = LocalLibrary(folder: folder)
        let controller = ChatController(engine: ReplyEngine(engine: engine), library: library)
        controller.attach(ModelContext(container))
        return (controller, library, engine)
    }

    private func send(_ prompt: String, to controller: ChatController) async {
        controller.send(prompt)
        while controller.isResponding {
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    private func answers(_ controller: ChatController) -> [Message] {
        controller.conversation?.orderedMessages.filter { $0.role == .assistant } ?? []
    }

    @Test func theButtonMakesOneFile() async throws {
        let (controller, library, _) = try makeController([.success("Los precios **suben**.")])
        await send("Explícame la inflación", to: controller)
        let answer = try #require(answers(controller).first)
        #expect(controller.pdf(of: answer) == nil)

        let file = try controller.makePDF(of: answer)
        #expect(try controller.makePDF(of: answer) == file)
        #expect(library.files == [file])
        #expect(file.name == "Explícame la inflación.pdf")
        #expect(file.text.contains("Los precios suben."))
        #expect(PDFDocument(url: library.original(file))?.string?.contains("Los precios suben.") == true)

        try library.remove(file)
        #expect(controller.pdf(of: answer) == nil)
        #expect(try controller.makePDF(of: answer).id != file.id)
    }

    @Test func aTopicRequestMakesThePDF() async throws {
        let (controller, library, engine) = try makeController([.success("Los precios suben cada año.")])
        await send("hazme un PDF sobre la inflación", to: controller)

        #expect(engine.prompts == ["la inflación"])
        #expect(library.files.map(\.name) == ["La inflación.pdf"])
        #expect(answers(controller).first?.pdfID == library.files.first?.id)
        #expect(controller.conversation?.orderedMessages.first?.text == "hazme un PDF sobre la inflación")
    }

    @Test func failuresAndRefusalsMakeNoPDF() async throws {
        let (controller, library, _) = try makeController([.failure(.refused), .success("Lo siento, no puedo ayudarte con eso.")])
        await send("hazme un PDF sobre la inflación", to: controller)
        await send("hazme un PDF sobre volcanes", to: controller)

        #expect(answers(controller).count == 2)
        #expect(library.files.isEmpty)
    }

    @Test func aStoppedReplyMakesNoPDF() async throws {
        let (controller, library, _) = try makeController([])
        controller.simulateReplies(with: String(repeating: "palabra ", count: 200))
        controller.send("hazme un PDF sobre la inflación")
        while controller.streamingText.isEmpty {
            try await Task.sleep(for: .milliseconds(5))
        }
        controller.stop()
        while controller.isResponding {
            try await Task.sleep(for: .milliseconds(5))
        }

        #expect(answers(controller).count == 1)
        #expect(library.files.isEmpty)
    }

    @Test func thePreviousAnswerBecomesAPDFWithoutAReply() async throws {
        let (controller, library, engine) = try makeController([.success("Los precios suben.")])
        await send("Explícame la inflación", to: controller)
        await send("pásalo a PDF", to: controller)
        await send("hazme un PDF", to: controller)

        #expect(engine.prompts.count == 1)
        #expect(library.files.count == 1)
        #expect(library.files.first?.text.contains("Los precios suben.") == true)
        #expect(answers(controller).map(\.pdfID) == Array(repeating: library.files.first?.id, count: 3))

        try library.remove(#require(library.files.first))
        let again = try controller.makePDF(of: #require(answers(controller).last))
        #expect(again.text.contains("Los precios suben."))
    }

    @Test func aRequestWithoutAnAnswerExplainsWhatToDo() async throws {
        let (controller, library, engine) = try makeController([])
        await send("hazme un PDF", to: controller)

        #expect(engine.prompts.isEmpty)
        #expect(library.files.isEmpty)
        #expect(answers(controller).count == 1)
        #expect(answers(controller).first?.pdfID == nil)
    }

    @Test func aFileProblemIsVisible() async throws {
        try Data().write(to: folder.deletingLastPathComponent().appending(path: folder.lastPathComponent))
        let (controller, _, _) = try makeController([.success("Los precios suben."), .success("Los precios suben.")])
        await send("hazme un PDF sobre la inflación", to: controller)
        #expect(controller.pdfFailure != nil)

        await send("pásalo a PDF", to: controller)
        #expect(answers(controller).count == 2)
        #expect(answers(controller).last?.pdfID == nil)
    }

    @Test func fileNamesAreSafeAndUnique() {
        #expect(ArticlePDF.fileName(for: "¿Qué es A/B: \"test\"?") == "Qué es A B - test.pdf")
        #expect(ArticlePDF.fileName(for: "Té") { $0 == "Té.pdf" } == "Té 2.pdf")
        #expect(ArticlePDF.fileName(for: "...").hasSuffix(".pdf"))
        #expect(ArticlePDF.fileName(for: String(repeating: "a", count: 300)).count == 64)
    }

    @Test func aSharedFileHasItsNameAndGoesAway() async throws {
        let (controller, library, _) = try makeController([.success("Hola.")])
        await send("Saluda", to: controller)
        let file = try controller.makePDF(of: #require(answers(controller).first))
        let shared = try SharedDocument(file, in: library)
        #expect(shared.url.lastPathComponent == "Saluda.pdf")
        #expect(FileManager.default.fileExists(atPath: shared.url.path))
        shared.remove()
        #expect(!FileManager.default.fileExists(atPath: shared.url.deletingLastPathComponent().path))
    }

    @Test func savedChatsFromBeforeStillOpen() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: "old.store")
        do {
            let schema = Schema([Before.Conversation.self, Before.Message.self])
            let context = ModelContext(try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)))
            let conversation = Before.Conversation(title: "Viejo")
            context.insert(conversation)
            conversation.messages.append(Before.Message(text: "Hola"))
            try context.save()
        }
        let schema = Schema([Conversation.self, Message.self])
        let context = ModelContext(try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)))
        let conversation = try #require(try context.fetch(FetchDescriptor<Conversation>()).first)
        #expect(conversation.title == "Viejo")
        #expect(conversation.messages.map(\.text) == ["Hola"])
        #expect(conversation.messages.first?.pdfID == nil)
    }
}

private enum Before {
    @Model
    final class Conversation {
        var id: UUID
        var title: String
        var createdAt: Date
        var updatedAt: Date
        @Relationship(deleteRule: .cascade, inverse: \Message.conversation)
        var messages: [Message] = []

        init(title: String) {
            id = UUID()
            self.title = title
            createdAt = .now
            updatedAt = .now
        }
    }

    @Model
    final class Message {
        var id: UUID
        var roleValue: String
        var text: String
        var thought: String?
        var toolData: Data?
        var placeData: Data?
        var createdAt: Date
        var conversation: Conversation?

        init(text: String) {
            id = UUID()
            roleValue = "assistant"
            self.text = text
            createdAt = .now
        }
    }
}
