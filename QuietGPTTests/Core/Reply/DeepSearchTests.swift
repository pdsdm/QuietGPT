import Foundation
import os
import Testing
@testable import QuietGPT

struct DeepSearchTests {
    private static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Madrid") ?? .gmt
        return calendar
    }

    private static func date(_ text: String) -> Date {
        (try? Date(text, strategy: .iso8601)) ?? .distantPast
    }

    private static let now = date("2026-12-22T16:00:00Z")
    private static let exa = Integration.exa.connection
    private static let filler = "The city council explained the decision in a long public session with many neighbours and local reporters in the room. "

    private static func entry(_ title: String, _ link: String, _ published: String, _ text: String = "") -> String {
        "Title: \(title)\nURL: \(link)\nPublished: \(published)\nAuthor: N/A\nHighlights:\n\(text.isEmpty ? title + ". " + filler : text)"
    }

    private static func feed(_ items: [(String, String, String)]) -> String {
        "<rss><channel>" + items.map { "<item><title>\($0.0)</title><link>\($0.1)</link><description>\($0.0).</description><pubDate>\($0.2)</pubDate></item>" }.joined() + "</channel></rss>"
    }

    private final class Server: Sendable {
        let calls = OSAllocatedUnfairLock(initialState: [String]())
        let arguments = OSAllocatedUnfairLock(initialState: [Data]())
        let feed: String
        let found: String
        let pages: String
        let works: Bool

        init(feed: String = "<rss></rss>", found: String = "", pages: String = "", works: Bool = true) {
            self.feed = feed
            self.found = found
            self.pages = pages
            self.works = works
        }

        func load(_ request: URLRequest) async throws -> (Data, URLResponse) {
            let url = request.url!
            func reply(_ data: Data, _ status: Int = 200, _ headers: [String: String] = [:]) -> (Data, URLResponse) {
                (data, HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: headers)!)
            }
            if url.host()?.hasSuffix("wikipedia.org") == true {
                calls.withLock { $0.append(url.host() ?? "") }
                let article = String(repeating: "Una bomba de calor mueve la energía térmica de un lugar frío a un lugar caliente. ", count: 3)
                let page = #"{"title":"Bomba de calor","index":1,"fullurl":"https://es.wikipedia.org/wiki/Bomba_de_calor","extract":"\#(article)"}"#
                return reply(Data(#"{"query":{"pages":[\#(page)]}}"#.utf8))
            }
            guard url.host() == "mcp.exa.ai" else { return reply(Data(feed.utf8)) }
            guard works else { throw URLError(.notConnectedToInternet) }
            if request.httpMethod == "DELETE" {
                calls.withLock { $0.append("DELETE") }
                return reply(Data())
            }
            let body = try JSONSerialization.jsonObject(with: request.httpBody ?? Data()) as? [String: Any] ?? [:]
            let method = body["method"] as? String ?? ""
            let parameters = body["params"] as? [String: Any] ?? [:]
            let name = parameters["name"] as? String
            calls.withLock { $0.append(name ?? method) }
            var result: [String: Any] = [:]
            switch method {
            case "initialize": result = ["protocolVersion": "2025-11-25"]
            case "tools/list":
                let search: [String: Any] = ["type": "object", "properties": ["query": ["type": "string"], "numResults": ["type": "number"], "objective": ["type": "string"]], "required": ["query", "objective"]]
                let read: [String: Any] = ["type": "object", "properties": ["urls": ["type": "array"], "maxCharacters": ["type": "number"]], "required": ["urls"]]
                result = ["tools": [["name": "web_search_exa", "inputSchema": search], ["name": "web_fetch_exa", "inputSchema": read]]]
            case "tools/call":
                let sent = try JSONSerialization.data(withJSONObject: parameters["arguments"] ?? [:], options: [.sortedKeys, .withoutEscapingSlashes])
                arguments.withLock { $0.append(sent) }
                result = ["content": [["type": "text", "text": name == "web_fetch_exa" ? pages : found]]]
            default: break
            }
            let data = try JSONSerialization.data(withJSONObject: ["jsonrpc": "2.0", "id": body["id"] as? String ?? "", "result": result])
            return reply(data, 200, ["Content-Type": "application/json", "MCP-Session-Id": "session"])
        }

        var sent: [String] { arguments.withLock { $0.map { String(decoding: $0, as: UTF8.self) } } }
    }

    private static func research(_ server: Server, idle: Duration = .milliseconds(5)) -> DeepResearch {
        .live(services: [SearchService.exa].compactMap { $0 }, calendar: calendar, limitPause: .milliseconds(1), idle: idle, cache: SearchCache()) { try await server.load($0) }
    }

    @Test func yesterdayInChicagoGivesOnlyStoriesFromYesterday() async {
        let server = Server(found: [
            Self.entry("Today's Headlines for Tuesday, December 22", "https://chi.streetsblog.org/2026/12/22/todays-headlines-for-tuesday-december-22", "2026-12-22T12:00:00.000Z"),
            Self.entry("Urbanize Chicago Daily | December 22, 2026", "https://chicago.urbanize.city/post/urbanize-chicago-daily-december-22-2026", "2026-12-22T11:00:00.000Z"),
            Self.entry("Chicago mayor signs a new transport plan", "https://news.test/2026/12/22/chicago-mayor-signs-new-transport-plan", "2026-12-22T10:00:00.000Z"),
            Self.entry("Monday's Headlines: Chicago news for December 21", "https://news.test/2026/12/21/mondays-headlines-chicago-december-21", "2026-12-21T10:00:00.000Z"),
            Self.entry("Watch live: Chicago news at 5", "https://tv.test/chicago/watch-live-chicago-news-at-5", "2026-12-21T10:00:00.000Z"),
            Self.entry("Chicago Local News and Weather Coverage", "https://tv.test/", "2026-12-21T10:00:00.000Z"),
            Self.entry("Two officers wounded in Chatham shootout, police say | Chicago News | WTTW", "https://a.test/2026/12/21/two-officers-wounded-chatham-shootout", "2026-12-21T09:00:00.000Z"),
            Self.entry("Man killed, 2 officers wounded in Chatham shootout - CBS Chicago", "https://b.test/2026/12/21/man-killed-officers-wounded-chatham-shootout", "2026-12-21T11:00:00.000Z"),
            Self.entry("Alders propose rival Chicago budget as last resort", "https://c.test/2026/12/21/alders-propose-rival-budget-last-resort", "2026-12-21T00:00:00.000Z"),
        ].joined(separator: "\n\n---\n\n"))
        let result = await Self.research(server).stories("Give me the most recent news from Chicago from yesterday", "en", Self.now)
        #expect(result.onTopic)
        #expect(result.stories.count == 2)
        #expect(result.stories.allSatisfy { Self.calendar.isDate($0.date ?? .distantPast, inSameDayAs: Self.date("2026-12-21T12:00:00Z")) })
        #expect(result.stories.contains { $0.title == "Alders propose rival Chicago budget as last resort" })
        #expect(result.stories.count { $0.title.contains("Chatham") } == 1)
        #expect(result.stories.allSatisfy { !$0.title.contains("|") && !$0.title.contains("CBS") && !$0.detail.isEmpty })
        #expect(server.sent.contains { $0.contains(#""query":"chicago news December 21, 2026""#) && $0.contains(#""objective""#) && $0.contains(#""numResults":15"#) })
        #expect(server.sent.allSatisfy { !$0.contains("Give me") })
    }

    @Test(arguments: [
        ("Give me the news from yesterday", "2026-12-21", "2026-12-22"), ("Noticias de ayer en Girona", "2026-12-21", "2026-12-22"), ("Notícies d'ahir", "2026-12-21", "2026-12-22"),
        ("What is in the news today", "2026-12-22", "2026-12-23"), ("Noticias de hoy", "2026-12-22", "2026-12-23"), ("Notícies d’avui", "2026-12-22", "2026-12-23"), ("Quelles sont les nouvelles d'aujourd'hui", "2026-12-22", "2026-12-23"), ("Nachrichten von gestern", "2026-12-21", "2026-12-22"),
        ("News from last week", "2026-12-14", "2026-12-21"), ("Noticias de la semana pasada", "2026-12-14", "2026-12-21"), ("Notícies de la setmana passada", "2026-12-14", "2026-12-21"),
        ("News this week", "2026-12-21", "2026-12-23"), ("Noticias de esta semana", "2026-12-21", "2026-12-23"), ("Noticias de los últimos 7 días", "2026-12-15", "2026-12-23"),
        ("News of this month", "2026-12-01", "2026-12-23"), ("Noticias de este mes", "2026-12-01", "2026-12-23"), ("Noticias del mes pasado", "2026-11-01", "2026-12-01"), ("News from November", "2026-11-01", "2026-12-01"),
        ("News from Friday", "2026-12-18", "2026-12-19"), ("Noticias del lunes", "2026-12-21", "2026-12-22"), ("Notícies de divendres", "2026-12-18", "2026-12-19"), ("News from last Tuesday", "2026-12-15", "2026-12-16"),
        ("Noticias del 14 de diciembre de 2026", "2026-12-14", "2026-12-15"), ("News from December 14", "2026-12-14", "2026-12-15"), ("News from the 30th of December", "2025-12-30", "2025-12-31"), ("Notícies del 2 d'octubre", "2026-10-02", "2026-10-03"),
        ("Noticias del 10 al 12 de diciembre", "2026-12-10", "2026-12-13"), ("News from last weekend", "2026-12-19", "2026-12-21"), ("Noticias de anteayer", "2026-12-20", "2026-12-21"),
    ])
    func readsTheDatesInTheQuestion(question: String, start: String, end: String) {
        let window = NewsWindow.read(question, now: Self.now, calendar: Self.calendar)
        let style = Date.ISO8601FormatStyle(timeZone: Self.calendar.timeZone).year().month().day()
        #expect(window.explicit)
        #expect(window.interval.start.formatted(style) == start)
        #expect(window.interval.end.formatted(style) == end)
    }

    @Test(arguments: [("Latest news about Marc Márquez", ["marc", "marquez"]), ("Últimas noticias de Rio de Janeiro", ["rio", "janeiro"])] as [(String, [String])])
    func aQuestionWithoutADateKeepsItsTopic(question: String, topics: [String]) {
        let window = NewsWindow.read(question, now: Self.now, calendar: Self.calendar)
        #expect(!window.explicit)
        #expect(NewsFeedTool.topics(in: window.topicText) == topics)
    }

    @Test(arguments: [("Give me the most recent news from Chicago from yesterday", ["chicago"]), ("Noticias de Barcelona de la semana pasada", ["barcelona"]), ("News about Tesla from December 14, 2026", ["tesla"]), ("Notícies de Girona d'ahir", ["girona"])] as [(String, [String])])
    func theDateIsNotPartOfTheTopic(question: String, topics: [String]) {
        #expect(NewsFeedTool.topics(in: NewsWindow.read(question, now: Self.now, calendar: Self.calendar).topicText) == topics)
    }

    @Test func anEmptyDayGivesTheNearestStories() async {
        let server = Server(found: [
            Self.entry("Girona opens a new bridge over the Onyar", "https://a.test/2026/12/19/girona-opens-new-bridge-onyar", "2026-12-19T09:00:00.000Z"),
            Self.entry("Girona approves the budget for the old town", "https://b.test/2026/01/02/girona-approves-budget-old-town", "2026-01-02T09:00:00.000Z"),
        ].joined(separator: "\n\n---\n\n"))
        let result = await Self.research(server).stories("Girona news from yesterday", "en", Self.now)
        #expect(result.onTopic)
        #expect(result.stories.map(\.title) == ["Girona opens a new bridge over the Onyar"])
    }

    @Test func aTopicWithoutNewsGivesTheGeneralStories() async {
        let server = Server(feed: Self.feed([
            ("Parliament approves the new housing law", "https://news.test/2026/parliament-approves-new-housing-law", "Tue, 22 Dec 2026 08:00:00 GMT"),
            ("Storm closes three airports in the north", "https://news.test/2026/storm-closes-three-airports-north", "Tue, 22 Dec 2026 09:00:00 GMT"),
        ]))
        let result = await Self.research(server).stories("News about zorbing", "en", Self.now)
        #expect(!result.onTopic)
        #expect(result.stories.count == 2)
    }

    @Test func generalNewsRespectsTheDayAndTheCount() async {
        let subjects = ["Parliament approves housing law", "Storm closes northern airports", "Scientists map deep ocean floor", "Museum recovers stolen painting", "Farmers protest milk prices", "Tennis champion announces retirement", "Railway workers suspend strike"]
        let server = Server(feed: Self.feed(subjects.enumerated().map { ($0.element, "https://news.test/2026/\($0.element.lowercased().replacingOccurrences(of: " ", with: "-"))", $0.offset == 6 ? "Tue, 22 Dec 2026 08:00:00 GMT" : "Mon, 21 Dec 2026 08:00:00 GMT") }))
        let research = Self.research(server)
        let all = await research.stories("What was in the news yesterday", "en", Self.now)
        #expect(all.stories.count == 6)
        #expect(!all.stories.contains { $0.title.hasPrefix("Railway") })
        #expect(await research.stories("Top 3 news from yesterday", "en", Self.now).stories.count == 3)
    }

    @Test(arguments: [
        ("Today's Headlines for Tuesday, December 22", "https://a.test/2026/12/22/todays-headlines-for-tuesday", false),
        ("Urbanize Chicago Daily | December 22, 2026", "https://a.test/post/urbanize-chicago-daily-december-22-2026", false),
        ("The Rundown: Chicago’s budget back-and-forth", "https://a.test/news/the-rundown-chicagos-budget-back-and-forth", false),
        ("Early Edition: December 22, 2026", "https://a.test/128181/early-edition-december-22-2026", false),
        ("Chicago Bears live updates: Latest news on football season", "https://a.test/post/chicago-bears-live-updates-latest-news/20060646", false),
        ("Daily World Briefing, Dec. 22-Xinhua", "https://a.test/20261222/c4g0k7z2lxyoa/c.html", false),
        ("Chicago Breaking News, Weather and Live Video", "https://a.test/chicago", false),
        ("Noticias de hoy en Barcelona, 21 de diciembre", "https://a.test/noticias/barcelona-hoy-21-diciembre-2026", false),
        ("Council votes to close the old harbour bridge", "https://a.test/tag/council-votes-close-bridge", false),
        ("Council votes to close the old harbour bridge", "https://youtube.com/watch-council-votes-close-bridge", false),
        ("Council votes to close the old harbour bridge", "https://a.test/news/council-votes-close-old-harbour-bridge", true),
        ("El Ayuntamiento cierra el puente viejo del puerto", "https://a.test/noticias/articles/c4g0k7z2lxyo", true),
    ])
    func rejectsPagesThatAreNotOneStory(title: String, link: String, expected: Bool) throws {
        let picker = NewsPicker(topics: ["chicago"], calendar: Self.calendar, now: Self.now)
        #expect(picker.isArticle(title: title, url: try #require(URL(string: link))) == expected)
    }

    @Test func theDetailStartsWithTheStory() {
        let body = "Council closes the old harbour bridge - City Times\nPublished Sun, Dec 20 2026 1:14 PM EST Updated Sun, Dec 20 2026\nJulio Collado Girona Foto: CME 21/12/2026 19:10 2 minuts\nEngineers found deep cracks in two of the main supports."
        #expect(NewsPicker.detail(body, title: "Council closes the old harbour bridge") == "Engineers found deep cracks in two of the main supports.")
    }

    @Test func aTitleOfOneWordUsesTheNextPart() {
        #expect(DeepText.cleanTitle("España | La escasez de vivienda") == "La escasez de vivienda")
        #expect(DeepText.cleanTitle("Heat pump | Energy Department of the country") == "Heat pump")
    }

    @Test func readsPagesInOneCallAndDropsWalls() async throws {
        let long = String(repeating: "A heat pump moves thermal energy from a cold place to a warm place with electricity. ", count: 8)
        let server = Server(pages: """
        # Heat pump
        URL: https://a.test/heat-pump
        Published: 2026-12-15

        Heat pump

        \(long)<sup>[1]</sup>

        ---

        Author: the second part of the page has more useful facts about the compressor and the refrigerant.

        [Showing characters 0 to 598. Call web_fetch_exa with this URL and offset=598 to read more.]

        # Members page
        URL: https://b.test/members

        This story is for subscribers only and the rest of the text is not available to you right now, sorry about that.
        Already a subscriber? Open your account in the application to continue reading this story today.

        # Second page
        URL: https://c.test/second

        \(long)

        Error fetching https://d.test/x: CRAWL_NETWORK_ERROR
        """)
        let urls = try ["https://c.test/second", "https://a.test/heat-pump", "https://b.test/members", "http://d.test/x"].map { try #require(URL(string: $0)) }
        let pages = await Self.research(server).read(urls)
        #expect(pages.map(\.title) == ["Second page", "Heat pump"])
        #expect(pages.last?.text.contains("compressor") == true)
        #expect(pages.allSatisfy { !$0.text.contains("sup") && !$0.text.contains("web_fetch_exa") && !$0.text.contains("Error fetching") })
        #expect(server.sent == [#"{"maxCharacters":8000,"urls":["https://c.test/second","https://a.test/heat-pump","https://b.test/members"]}"#])
    }

    @Test func callsShareOneSessionAndCloseIt() async throws {
        let server = Server(found: Self.entry("Heat pumps in cold homes", "https://a.test/heat-pumps", "2026-12-01T00:00:00.000Z", String(repeating: Self.filler, count: 2)))
        let research = Self.research(server, idle: .milliseconds(200))
        async let first = research.search("heat pump efficiency", "Find figures.")
        async let second = research.search("heat pump cost", "Find figures.")
        #expect(await first.count == 1)
        #expect(await second.count == 1)
        for _ in 0..<100 where !server.calls.withLock({ $0.contains("DELETE") }) { try await Task.sleep(for: .milliseconds(50)) }
        let calls = server.calls.withLock { $0 }
        #expect(calls.count { $0 == "initialize" } == 1)
        #expect(calls.count { $0 == "web_search_exa" } == 2)
        #expect(calls.last == "DELETE")
    }

    @Test func wikipediaAnswersWhenExaFails() async {
        let server = Server(works: false)
        let sources = await Self.research(server).search("cómo funciona una bomba de calor en invierno", "Encuentra datos.")
        #expect(sources.map(\.title) == ["Bomba de calor"])
        #expect(server.calls.withLock { $0.allSatisfy { $0 == "es.wikipedia.org" } })
    }

    @Test func aCancelledSearchStops() async {
        let server = Server(found: "")
        let research = Self.research(server)
        let task = Task {
            try? await Task.sleep(for: .seconds(30))
            return await research.search("heat pump", "Find figures.")
        }
        task.cancel()
        #expect(await task.value.isEmpty)
        #expect(server.calls.withLock { $0.isEmpty })
    }

    @Test func thePageReaderIsNotAChatTool() async throws {
        let server = Server()
        let connector = MCPConnector(connection: try #require(Self.exa)) { try await server.load($0) }
        #expect(try await connector.tools().map(\.remoteName) == ["web_search_exa"])
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["LIVE_SEARCH"] == "1"))
    func liveStories() async {
        let questions = [
            ("Give me the most recent news from Chicago from yesterday", "en"), ("What is in the news today", "en"), ("News about artificial intelligence from last week", "en"), ("What was in the news yesterday", "en"), ("News from New York on December 14", "en"),
            ("Qué noticias hay hoy", "es"), ("Noticias de Girona de ayer", "es"), ("Noticias de Barcelona de la semana pasada", "es"), ("Qué ha pasado hoy en España", "es"), ("Dame 8 noticias de tecnología de esta semana", "es"), ("Me puedes dar las noticias de Londres", "es"),
            ("Notícies de Girona d'aquesta setmana", "ca"), ("News about zxqvbn plork", "en"),
        ]
        let research = DeepResearch.live()
        for (question, language) in questions {
            let start = Date.now
            let result = await research.stories(question, language, .now)
            print("STORIES \(question) | onTopic \(result.onTopic) | \(String(format: "%.1f", Date.now.timeIntervalSince(start))) s")
            for story in result.stories {
                print("  - \(story.date?.formatted(.iso8601) ?? "no date") | \(story.title) | \(story.url.absoluteString) | \(story.detail.prefix(140))")
            }
            #expect(!result.stories.isEmpty)
        }
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["LIVE_SEARCH"] == "1"))
    func liveSearchAndRead() async {
        let research = DeepResearch.live()
        for query in ["how does a heat pump work and how efficient is it", "por qué sube el precio de la vivienda en España"] {
            let sources = await research.search(query, "Find clear explanations with figures and dates from reliable sources.")
            for source in sources { print("SEARCH \(query) | \(source.title) | \(source.url) | \(source.text.count)") }
            let pages = await research.read(Array(sources.map(\.url).prefix(6)))
            for page in pages { print("READ \(page.title) | \(page.url) | \(page.text.count) | \(page.text.prefix(160).replacingOccurrences(of: "\n", with: " "))") }
            #expect(!pages.isEmpty)
        }
        let wiki = await WikipediaSearchTool().sources("precio de la vivienda en España", language: "es")
        for page in wiki { print("WIKI \(page.title) | \(page.url) | \(page.text.count) | \(page.text.prefix(120))") }
        #expect(!wiki.isEmpty)
    }
}
