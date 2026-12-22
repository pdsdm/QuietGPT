import Foundation

nonisolated extension DeepResearch {
    static func live() -> DeepResearch {
        DeepResearch(search: { _, _ in [] }, read: { _ in [] }, stories: { _, _, _ in DeepStories() }, charts: { _, _, _ in [] })
    }
}
