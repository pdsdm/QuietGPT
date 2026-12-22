import Foundation
import SwiftData
import Testing
@testable import QuietGPT

struct ChatStoreTests {
    private let root: URL
    fileprivate let folder: URL
    private let legacy: URL

    init() throws {
        root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        folder = root.appending(path: "Chats", directoryHint: .isDirectory)
        legacy = root.appending(path: "Group", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: legacy, withIntermediateDirectories: true)
    }

    private func write(_ name: String, in folder: URL) throws {
        try Data(name.utf8).write(to: folder.appending(path: name))
    }

    private func exists(_ name: String, in folder: URL) -> Bool {
        FileManager.default.fileExists(atPath: folder.appending(path: name).path)
    }

    private struct StoreError: Error {}

    private func memoryContainer() throws -> ModelContainer {
        let schema = Schema([Conversation.self, Message.self])
        return try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
    }

    @Test func usesSavedStoreWhenItOpens() throws {
        let container = try memoryContainer()
        let result = ChatStore.resolve(saved: { container }, temporary: { throw StoreError() })

        guard case .saved = result else {
            Issue.record("Expected the saved store")
            return
        }
    }

    @Test func usesTemporaryStoreWhenSavedStoreFails() throws {
        let container = try memoryContainer()
        let result = ChatStore.resolve(saved: { throw StoreError() }, temporary: { container })

        guard case .temporary = result else {
            Issue.record("Expected the temporary store")
            return
        }
    }

    @Test func reportsFailureWhenNoStoreOpens() {
        let result = ChatStore.resolve(saved: { throw StoreError() }, temporary: { throw StoreError() })

        guard case .failed = result else {
            Issue.record("Expected a failure")
            return
        }
    }

    @Test func folderStaysOutOfBackups() throws {
        try ChatStore.prepare(folder: folder, legacyFolder: nil)

        let values = try folder.resourceValues(forKeys: [.isExcludedFromBackupKey])
        #expect(values.isExcludedFromBackup == true)
    }

    @Test func movesOldChatsOutOfTheSharedFolder() throws {
        for name in ["default.store", "default.store-wal", "default.store-shm"] {
            try write(name, in: legacy)
        }
        try write("other.file", in: legacy)

        let url = try ChatStore.prepare(folder: folder, legacyFolder: legacy)

        #expect(url == folder.appending(path: "default.store"))
        for name in ["default.store", "default.store-wal", "default.store-shm"] {
            #expect(exists(name, in: folder))
            #expect(!exists(name, in: legacy))
        }
        #expect(exists("other.file", in: legacy))
    }

    @Test func keepsTheNewStoreAndRemovesAnOldCopy() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("new".utf8).write(to: folder.appending(path: "default.store"))
        try write("default.store", in: legacy)

        try ChatStore.prepare(folder: folder, legacyFolder: legacy)

        #expect(try Data(contentsOf: folder.appending(path: "default.store")) == Data("new".utf8))
        #expect(!exists("default.store", in: legacy))
    }

    @Test func movedChatsStillOpen() throws {
        let schema = Schema([Conversation.self, Message.self])
        do {
            let old = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: legacy.appending(path: "default.store"), cloudKitDatabase: .none))
            let context = ModelContext(old)
            context.insert(Conversation(title: "Kept"))
            try context.save()
        }

        let url = try ChatStore.prepare(folder: folder, legacyFolder: legacy)
        let moved = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none))

        #expect(try ModelContext(moved).fetch(FetchDescriptor<Conversation>()).map(\.title) == ["Kept"])
    }
}

enum StoreBeforePlaces {
    @Model final class Conversation {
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

    @Model final class Message {
        var id: UUID
        var roleValue: String
        var text: String
        var thought: String?
        var toolData: Data?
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

extension ChatStoreTests {
    @Test func chatsSavedBeforePlacesStillOpen() throws {
        let url = folder.appending(path: "default.store")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        do {
            let schema = Schema([StoreBeforePlaces.Conversation.self, StoreBeforePlaces.Message.self])
            let old = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none))
            let context = ModelContext(old)
            let conversation = StoreBeforePlaces.Conversation(title: "Kept")
            context.insert(conversation)
            conversation.messages.append(StoreBeforePlaces.Message(text: "Old reply"))
            try context.save()
        }

        let schema = Schema([Conversation.self, Message.self])
        let current = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none))
        let context = ModelContext(current)
        let messages = try context.fetch(FetchDescriptor<Message>())

        #expect(messages.map(\.text) == ["Old reply"])
        #expect(messages.first?.place == nil)
        #expect(messages.first?.conversation?.title == "Kept")

        let place = DocumentPlace(fileID: UUID(), passage: Passage(page: 3, range: NSRange(location: 10, length: 40), text: ""))
        let conversation = try #require(messages.first?.conversation)
        let reply = Message(role: .assistant, text: "New reply", place: place)
        conversation.messages.append(reply)
        try context.save()

        let saved = try ModelContext(current).fetch(FetchDescriptor<Message>(predicate: #Predicate { $0.text == "New reply" }))
        #expect(saved.first?.place == place)
    }
}
