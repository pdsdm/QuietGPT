import Foundation

nonisolated extension DeepResearch {
    typealias Fetch = @Sendable (URLRequest) async throws -> (Data, URLResponse)
    typealias Charts = @Sendable (_ question: String, _ language: String, _ sources: [DeepSource]) async -> [String]

    static func live(
        connection: MCPConnection? = Integration.exa.connection,
        calendar: Calendar = .current,
        limitPause: Duration = .milliseconds(1200),
        idle: Duration = .seconds(15),
        charts: @escaping Charts = { await DeepCharts.charts(for: $0, language: $1, sources: $2) },
        fetch: @escaping Fetch = { try await ToolHTTP.load($0) }
    ) -> DeepResearch {
        let web = DeepWeb(connection: connection, limitPause: limitPause, idle: idle, fetch: fetch)
        return DeepResearch(
            search: { query, objective in
                let found = DeepText.sources(in: await web.search(query, objective: objective, count: 6))
                guard found.isEmpty, !Task.isCancelled else { return found }
                return await WikipediaSearchTool(fetch: fetch).sources(query, language: DeepLanguage.code(of: query, history: []))
            },
            read: { urls in
                let direct = await PageReader(fetch: fetch).read(urls)
                let missing = urls.filter { url in !direct.contains { $0.url == url } }
                return missing.isEmpty || Task.isCancelled ? direct : direct + (await web.read(missing))
            },
            stories: { question, language, now in
                await DeepNews(web: web, calendar: calendar, fetch: fetch).stories(question, language: language, now: now)
            },
            charts: charts,
            isLimited: { connection.map { MCPConnector.isLimited($0.endpoint) } ?? false },
            load: fetch
        )
    }
}

actor DeepWeb {
    private static let pageTool = "web_fetch_exa"
    private static let pageParameters = [
        ToolParameter(name: "urls", type: "array", description: "Pages to read."),
        ToolParameter(name: "maxCharacters", type: "number", description: "Characters for each page.", required: false),
    ]
    private static let pagesPerCall = 5
    private static let pageLimit = 8000
    private static let blockedTitle = #"(?i)^(just a moment|access denied|attention required|are you a robot|robot check|security check|page not found|404|403|error\b|verify you|un momento|acceso denegado|before you continue)"#
    private static let wall = #"(?i)(subscribers? only|for subscribers|already a subscriber|to continue reading|create a free account|members only|solo para suscriptores|para suscriptores|ya eres suscriptor|para seguir leyendo|contenido exclusivo|nom[eé]s per a subscriptors|per continuar llegint|we value your privacy|valoramos tu privacidad|our partners|nuestros socios|consentimiento|your consent|verify you are human|enable cookies|r[eé]serv[eé] aux abonn[eé]s|nur f[uü]r abonnenten)"#

    private let connection: MCPConnection?
    private let limitPause: Duration
    private let idle: Duration
    private let fetch: DeepResearch.Fetch
    private var connector: MCPConnector?
    private var setup: Task<MCPTool?, Never>?
    private var active = 0
    private var uses = 0

    init(connection: MCPConnection?, limitPause: Duration, idle: Duration, fetch: @escaping DeepResearch.Fetch) {
        self.connection = connection
        self.limitPause = limitPause
        self.idle = idle
        self.fetch = fetch
    }

    func search(_ query: String, objective: String, count: Int) async -> String {
        await use { connector, tool in
            let arguments = ["query": Self.cut(query, bytes: 400), "objective": Self.cut(objective, bytes: 1100), "numResults": String(count)]
            return try await connector.call(tool.remoteName, arguments: arguments, parameters: tool.parameters, limit: 60_000)
        }
    }

    func read(_ urls: [URL]) async -> [DeepSource] {
        var seen: Set<URL> = []
        let pages = urls.filter { $0.scheme == "https" && $0.host() != nil && $0.user == nil && $0.absoluteString.utf8.count <= 2000 && seen.insert($0).inserted }
        let batches = stride(from: 0, to: pages.count, by: Self.pagesPerCall).map { Array(pages[$0..<min($0 + Self.pagesPerCall, pages.count)]) }
        let found = await withTaskGroup(of: [DeepSource].self) { group in
            for batch in batches { group.addTask { await self.page(batch) } }
            var found: [DeepSource] = []
            for await sources in group { found += sources }
            return found
        }
        func place(_ source: DeepSource) -> Int { pages.firstIndex { Self.key($0) == Self.key(source.url) } ?? pages.count }
        return found.filter(Self.isReadable).sorted { place($0) < place($1) }
    }

    private func page(_ urls: [URL]) async -> [DeepSource] {
        guard let list = try? JSONEncoder().encode(urls.map(\.absoluteString)) else { return [] }
        let text = await use { connector, _ in
            try await connector.call(Self.pageTool, arguments: ["urls": String(decoding: list, as: UTF8.self), "maxCharacters": String(Self.pageLimit)], parameters: Self.pageParameters, limit: 60_000)
        }
        return DeepText.sources(in: text, limit: Self.pageLimit)
    }

    static func isReadable(_ source: DeepSource) -> Bool {
        guard source.title.range(of: blockedTitle, options: .regularExpression) == nil else { return false }
        let lines = source.text.components(separatedBy: "\n")
        let open = lines.filter { $0.range(of: wall, options: .regularExpression) == nil }
        return open.count == lines.count || open.map(\.count).reduce(0, +) >= 500
    }

    private static func key(_ url: URL) -> String {
        ((url.host() ?? "").replacingOccurrences(of: "www.", with: "") + url.path()).trimmingCharacters(in: CharacterSet(charactersIn: "/")).lowercased()
    }

    private static func cut(_ text: String, bytes: Int) -> String {
        var value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        while value.utf8.count > bytes { value.removeLast() }
        return value
    }

    private func use(_ body: @Sendable (MCPConnector, MCPTool) async throws -> (text: String, ok: Bool)) async -> String {
        guard let connection, !Task.isCancelled else { return "" }
        active += 1
        uses += 1
        defer { release() }
        let current = connector ?? MCPConnector(connection: connection, limitPause: limitPause, fetch: fetch)
        connector = current
        let ready = setup ?? Task { try? await current.tools().first }
        setup = ready
        guard let tool = await ready.value else {
            if setup == ready { setup = nil }
            return ""
        }
        guard !Task.isCancelled, let result = try? await body(current, tool), result.ok else { return "" }
        return result.text
    }

    private func release() {
        active -= 1
        guard active == 0 else { return }
        let mark = uses
        Task {
            try? await Task.sleep(for: idle)
            await closeIfIdle(mark)
        }
    }

    private func closeIfIdle(_ mark: Int) async {
        guard active == 0, uses == mark, let current = connector else { return }
        connector = nil
        setup = nil
        await current.close()
    }
}

nonisolated struct DeepNews: Sendable {
    static let defaultCount = 7
    private static let resultsPerSearch = 15
    private static let nearestLimit = 60.0 * 86400
    private static let recentLimit = 14.0 * 86400
    private static let general = [
        "en": "most important world and national news", "es": "noticias más importantes nacionales e internacionales", "ca": "notícies més importants de Catalunya i del món",
        "fr": "actualités les plus importantes France et monde", "de": "wichtigste Nachrichten Deutschland und Welt",
    ]

    let web: DeepWeb
    let calendar: Calendar
    let fetch: DeepResearch.Fetch

    static func count(in question: String) -> Int {
        let count = NewsFeedTool.requestedCount(in: question)
        return count == NewsFeedTool.defaultCount ? defaultCount : count
    }

    func stories(_ question: String, language: String, now: Date) async -> DeepStories {
        let window = NewsWindow.read(question, now: now, calendar: calendar)
        let count = Self.count(in: window.topicText)
        let (feeds, topics, section) = NewsFeedTool.selection(for: window.topicText, language: language)
        let subject = NewsFeedTool.topics(in: window.topicText)
        let picker = NewsPicker(topics: topics, calendar: calendar, now: now)
        let chosenFeeds = section ? feeds : feeds.filter { !$0.contains("/technology/") }

        async let loaded = NewsFeedTool.load(chosenFeeds, fetch: fetch)
        async let searched = search(subject, windows: subject.isEmpty ? [window] : window.halves(calendar: calendar), language: language, picker: picker)
        let headlines = candidates(await loaded, picker: picker)
        let fromFeeds = topics.isEmpty ? headlines : headlines.filter { NewsFeedTool.matches(NewsFeedTool.Headline(title: $0.title, detail: $0.detail), topics: topics) }
        var pool = fromFeeds + (await searched)
        if !subject.isEmpty, picker.pick(pool.filter { window.contains($0.date) }, count: count).count < count, !Task.isCancelled {
            pool += await search(subject, windows: [window], language: language, picker: picker, wider: true)
        }
        var chosen = choose(pool, window: window, picker: picker, count: count)
        var onTopic = true
        if chosen.isEmpty, !topics.isEmpty {
            onTopic = false
            chosen = choose(headlines, window: window, picker: NewsPicker(topics: [], calendar: calendar, now: now), count: count)
        }
        return DeepStories(stories: chosen.map { DeepStory(title: $0.title, url: $0.url, date: $0.date, detail: $0.detail) }, onTopic: onTopic)
    }

    private func choose(_ pool: [NewsPicker.Candidate], window: NewsWindow, picker: NewsPicker, count: Int) -> [NewsPicker.Candidate] {
        let inside = picker.pick(pool.filter { window.contains($0.date) }, count: count)
        if window.explicit, !inside.isEmpty { return inside }
        let limit = inside.isEmpty ? Self.nearestLimit : Self.recentLimit
        let outside = pool.filter { !window.contains($0.date) && window.distance(to: $0.date) <= limit }
        let days = Dictionary(grouping: outside) { Int(window.distance(to: $0.date) / 86400) }.sorted { $0.key < $1.key }
        var chosen = inside
        for (_, near) in days where chosen.count < count {
            let fresh = near.filter { candidate in !chosen.contains { picker.sameEvent($0, candidate) } }
            chosen += picker.pick(fresh, count: count - chosen.count)
        }
        return chosen
    }

    private func candidates(_ lists: [[NewsFeedTool.Headline]], picker: NewsPicker) -> [NewsPicker.Candidate] {
        lists.flatMap { list in
            list.enumerated().compactMap { rank, headline in
                guard let url = URL(string: headline.link), let date = headline.date, picker.isArticle(title: headline.title, url: url) else { return nil }
                let detail = ToolHTTP.untrustedText(NewsFeedTool.shortened(headline.detail, limit: 600), limit: 600)
                return NewsPicker.Candidate(title: ToolHTTP.untrustedText(NewsPicker.title(headline.title), limit: 200), url: url, date: picker.published(date, url: url), detail: detail, rank: rank, text: detail)
            }
        }
    }

    private func search(_ topics: [String], windows: [NewsWindow], language: String, picker: NewsPicker, wider: Bool = false) async -> [NewsPicker.Candidate] {
        let results = await withTaskGroup(of: (Int, [NewsPicker.Candidate]).self) { group in
            for (index, window) in windows.enumerated() {
                group.addTask { (index, await search(topics, window: window, language: language, picker: picker, wider: wider)) }
            }
            var results: [(Int, [NewsPicker.Candidate])] = []
            for await result in group { results.append(result) }
            return results.sorted { $0.0 < $1.0 }.flatMap(\.1)
        }
        return results
    }

    private func search(_ topics: [String], window: NewsWindow, language: String, picker: NewsPicker, wider: Bool) async -> [NewsPicker.Candidate] {
        let dates = window.phrase(language: language, calendar: calendar)
        let subject = topics.isEmpty ? Self.general[language] ?? Self.general["en"] ?? "" : "\(topics.joined(separator: " ")) \(NewsSearch.words[language] ?? "news")"
        let query = wider && !topics.isEmpty ? "\(DeepLanguage.name(language)) news article about one event, \(topics.joined(separator: " ")), \(dates)" : "\(subject) \(dates)"
        let style = Date.ISO8601FormatStyle(timeZone: calendar.timeZone).year().month().day()
        let objective = "Rank first individual news articles about one event, in \(DeepLanguage.name(language)) if possible, published from \(window.interval.start.formatted(style)) to \(window.interval.end.addingTimeInterval(-1).formatted(style)). Exclude home pages, section and tag pages, daily digests, newsletters, live TV, event listings and lists of headlines."
        let text = await web.search(query, objective: objective, count: Self.resultsPerSearch)
        let bodies = Dictionary(DeepText.sources(in: text, limit: 3000).map { ($0.url, $0.text) }) { first, _ in first }
        return NewsSearch.headlines(in: text).enumerated().compactMap { rank, headline in
            guard let url = URL(string: headline.link), let date = headline.date, picker.isArticle(title: headline.title, url: url) else { return nil }
            let body = bodies[url] ?? ""
            let candidate = NewsPicker.Candidate(title: NewsPicker.title(headline.title), url: url, date: picker.published(date, url: url), detail: NewsPicker.detail(body, title: headline.title), rank: rank, text: body)
            return picker.relevance(candidate) >= 0.5 ? candidate : nil
        }
    }
}
