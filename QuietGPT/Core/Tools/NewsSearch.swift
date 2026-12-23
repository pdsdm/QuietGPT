import Foundation

nonisolated enum NewsSearch {
    struct Found: Equatable, Sendable {
        var headlines: [NewsFeedTool.Headline] = []
        var text = ""
    }

    typealias Search = @Sendable (String) async -> Found

    static let words = ["en": "news", "es": "noticias", "ca": "notícies", "fr": "actualités", "de": "Nachrichten"]

    static var automatic: Search? {
        UserDefaults.standard.object(forKey: SettingsKey.autoSearch) as? Bool ?? true ? live : nil
    }

    static let live: Search = { query in
        let text = await DeepWeb().search(query, objective: "Rank first individual news articles about one event, with their date. Exclude home pages, section pages and lists of headlines.", count: 15)
        return Found(headlines: headlines(in: text), text: String(text.prefix(2800)))
    }

    static func named(_ topics: [String]) -> String {
        topics.joined(separator: " ").replacingOccurrences(of: "fcbarcelona", with: "FC Barcelona")
    }

    static func query(topics: [String], language: String, now: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: language)
        formatter.setLocalizedDateFormatFromTemplate("dMMMMyyyy")
        return "\(named(topics)) \(words[language] ?? "news") \(formatter.string(from: now))"
    }

    static func headlines(in text: String) -> [NewsFeedTool.Headline] {
        text.components(separatedBy: "\n---\n").compactMap { entry in
            func value(_ key: String) -> String? {
                entry.components(separatedBy: "\n").first { $0.hasPrefix(key + ": ") }.map { String($0.dropFirst(key.count + 2)).trimmingCharacters(in: .whitespaces) }
            }
            guard let title = value("Title"), !title.isEmpty, title != "N/A", let link = value("URL"), let published = value("Published"),
                  let date = try? Date(published, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)) ?? Date(published, strategy: .iso8601)
            else { return nil }
            return NewsFeedTool.Headline(title: title, link: link, date: date)
        }
    }
}
