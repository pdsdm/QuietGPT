import Foundation

nonisolated enum NewsSearch {
    struct Found: Equatable, Sendable {
        var headlines: [NewsFeedTool.Headline] = []
        var text = ""
    }

    typealias Search = @Sendable (String) async -> Found

    private static let words = ["en": "news", "es": "noticias", "ca": "notícies", "fr": "actualités", "de": "Nachrichten"]

    static var automatic: Search? {
        UserDefaults.standard.object(forKey: SettingsKey.autoSearch) as? Bool ?? true ? live : nil
    }

    static let live: Search = { query in
        guard let connection = Integration.exa.connection else { return Found() }
        let connector = MCPConnector(connection: connection)
        var found = Found()
        if let tool = try? await connector.tools().first,
           let result = try? await connector.call(tool.remoteName, arguments: ["query": query, "numResults": "15"], parameters: tool.parameters, limit: 60_000), result.ok {
            found = Found(headlines: headlines(in: result.text), text: String(result.text.prefix(2800)))
        }
        await connector.close()
        return found
    }

    static func query(topics: [String], language: String, now: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: language)
        formatter.setLocalizedDateFormatFromTemplate("dMMMMyyyy")
        return "\(topics.joined(separator: " ")) \(words[language] ?? "news") \(formatter.string(from: now))"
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
