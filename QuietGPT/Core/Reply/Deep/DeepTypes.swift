import Foundation

nonisolated struct DeepRequest: Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        case news
        case topic
    }

    enum Depth: Equatable, Sendable {
        case full
        case report
    }

    var question: String
    var kind = Kind.topic
    var depth = Depth.full
    var language = "en"
    var searches = true
    var wantsPDF = false
}

nonisolated struct DeepSource: Equatable, Sendable {
    var title: String
    var url: URL
    var date: Date?
    var text: String

    var publisher: String {
        (url.host() ?? "").replacingOccurrences(of: "www.", with: "")
    }
}

nonisolated struct DeepStory: Equatable, Sendable {
    var title: String
    var url: URL
    var date: Date?
    var detail = ""
}

nonisolated struct DeepResearch: Sendable {
    var search: @Sendable (_ query: String, _ objective: String) async -> [DeepSource]
    var read: @Sendable (_ urls: [URL]) async -> [DeepSource]
    var stories: @Sendable (_ question: String, _ language: String, _ now: Date) async -> [DeepStory]
}
