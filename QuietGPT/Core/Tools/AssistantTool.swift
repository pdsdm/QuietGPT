import Foundation

nonisolated enum ToolTier: Int, Sendable, Comparable {
    case helper
    case read
    case change
    case outward
    case internet

    static func < (left: ToolTier, right: ToolTier) -> Bool {
        left.rawValue < right.rawValue
    }
}

nonisolated struct ToolParameter: Sendable {
    let name: String
    let type: String
    let description: String
    var required = true
    var items: String? = nil
    var fields: [String: String]? = nil
    var requiredFields: [String] = []
}

nonisolated struct ToolResult: Sendable, Equatable {
    let text: String
    let summary: String
    var ok = true
    var sources: [URL] = []
    var performedAction = false
    var chart: String?
    var answer: String?
    var exact = false
}

nonisolated struct ToolContext: Sendable {
    var now: Date
    var calendar: Calendar
    var data: any PhoneData
}

nonisolated struct ToolProposal: Codable, Equatable, Sendable, Identifiable {
    var id = UUID()
    let tool: String
    let title: String
    let lines: [String]
}

nonisolated enum ToolStep: Sendable {
    case result(ToolResult)
    case proposal(ToolProposal, apply: @Sendable () async -> ToolResult)
}

nonisolated protocol AssistantTool: Sendable {
    var name: String { get }
    var description: String { get }
    var parameters: [ToolParameter] { get }
    var tier: ToolTier { get }
    func step(_ arguments: [String: String], context: ToolContext) async -> ToolStep
}

nonisolated protocol HelperTool: AssistantTool {
    func run(_ arguments: [String: String], now: Date, calendar: Calendar) async -> ToolResult
}

nonisolated extension HelperTool {
    func step(_ arguments: [String: String], context: ToolContext) async -> ToolStep {
        .result(await run(arguments, now: context.now, calendar: context.calendar))
    }
}

nonisolated extension AssistantTool {
    var schemaLine: String {
        let properties = parameters.map { parameter in
            let items = parameter.items.map { ", \"items\": {\"type\": \(ToolJSON.string($0))}" } ?? ""
            return "\(ToolJSON.string(parameter.name)): {\"type\": \(ToolJSON.string(parameter.type))\(items), \"description\": \(ToolJSON.string(parameter.description))}"
        }
        let required = parameters.filter(\.required).map { ToolJSON.string($0.name) }
        let schema = "{\"type\": \"object\", \"properties\": {\(properties.joined(separator: ", "))}, \"required\": [\(required.joined(separator: ", "))]}"
        return "{\"name\": \(ToolJSON.string(name)), \"description\": \(ToolJSON.string(description)), \"parameters\": \(schema)}"
    }
}

nonisolated enum ToolJSON {
    static func string(_ text: String) -> String {
        var result = "\""
        for scalar in text.unicodeScalars {
            switch scalar {
            case "\"": result += "\\\""
            case "\\": result += "\\\\"
            case "\n": result += "\\n"
            case "\r": result += "\\r"
            case "\t": result += "\\t"
            case "\u{08}": result += "\\b"
            case "\u{0C}": result += "\\f"
            default:
                if scalar.value < 0x20 {
                    result += String(format: "\\u%04x", scalar.value)
                } else {
                    result.unicodeScalars.append(scalar)
                }
            }
        }
        return result + "\""
    }
}

nonisolated struct ToolActivity: Codable, Equatable, Sendable, Identifiable {
    var id = UUID()
    let tool: String
    let summary: String
    let ok: Bool
}
