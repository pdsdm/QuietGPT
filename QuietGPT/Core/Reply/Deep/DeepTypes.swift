import Foundation

nonisolated struct DeepSource: Equatable, Sendable {
    let title: String
    let url: URL
    var date: Date?
    let text: String
    var tables = ""

    var host: String {
        (url.host() ?? "").replacingOccurrences(of: "www.", with: "")
    }
}

nonisolated struct DeepStory: Equatable, Sendable {
    let title: String
    let url: URL
    var date: Date?
    var detail = ""
}

nonisolated struct DeepStories: Equatable, Sendable {
    var stories: [DeepStory] = []
    var onTopic = true
}

nonisolated struct DeepResearch: Sendable {
    var search: @Sendable (_ query: String, _ objective: String) async -> [DeepSource]
    var read: @Sendable (_ urls: [URL]) async -> [DeepSource]
    var stories: @Sendable (_ question: String, _ language: String, _ now: Date) async -> DeepStories
    var charts: @Sendable (_ question: String, _ language: String, _ sources: [DeepSource]) async -> [String]
    var isLimited: @Sendable () -> Bool = { false }
    var load: (@Sendable (URLRequest) async throws -> (Data, URLResponse))?
}

nonisolated enum DeepError: Error {
    case paused
}

nonisolated struct DeepPass: Sendable {
    let system: String
    let prompt: String
    let maxTokens: Int
    var exact = false
}
