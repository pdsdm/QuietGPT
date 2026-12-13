import Foundation
import SwiftData

enum MessageRole: String, Codable {
    case user
    case assistant
}

@Model
final class Message {
    var id: UUID
    var roleValue: String
    var text: String
    var thought: String?
    var toolData: Data?
    var createdAt: Date
    var conversation: Conversation?

    init(role: MessageRole, text: String, thought: String? = nil, tools: [ToolActivity] = [], createdAt: Date = .now) {
        self.id = UUID()
        self.roleValue = role.rawValue
        self.text = text
        self.thought = thought
        self.toolData = tools.isEmpty ? nil : try? JSONEncoder().encode(tools)
        self.createdAt = createdAt
    }

    var tools: [ToolActivity] {
        guard let toolData else { return [] }
        return (try? JSONDecoder().decode([ToolActivity].self, from: toolData)) ?? []
    }

    var role: MessageRole {
        get { MessageRole(rawValue: roleValue) ?? .assistant }
        set { roleValue = newValue.rawValue }
    }
}
