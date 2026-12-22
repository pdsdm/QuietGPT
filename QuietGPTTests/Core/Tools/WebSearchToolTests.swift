import Foundation
import os
import Testing
@testable import QuietGPT

struct WebSearchToolTests {
    @Test func addsTheCurrentYearToCurrentQueries() {
        let now = Self.date(2026, 12, 21)
        #expect(WebSearchTool.query(for: "Habitantes de París ahora", now: now) == "Habitantes de París ahora 2026")
        #expect(WebSearchTool.query(for: "Población actual de París", now: now) == "Población actual de París 2026")
        #expect(WebSearchTool.query(for: "Población de París en 2002", now: now) == "Población de París en 2002")
        #expect(WebSearchTool.query(for: "Población de París en 2026 actual", now: now) == "Población de París en 2026 actual")
    }

    @Test func fillsTheSearchObjectiveForExa() {
        let parameters = [
            ToolParameter(name: "query", type: "string", description: "Query"),
            ToolParameter(name: "objective", type: "string", description: "Goal"),
            ToolParameter(name: "numResults", type: "number", description: "Count", required: false),
        ]
        let arguments = WebSearchTool.arguments(query: "Paris", for: parameters)
        #expect(arguments["query"] == "Paris")
        #expect(arguments["objective"]?.isEmpty == false)
        #expect(arguments["numResults"] == "5")
        #expect(WebSearchTool.arguments(query: "Paris", for: []) == ["query": "Paris"])
    }

    @Test func wikipediaReadsTheArticleAndDatedFigures() async {
        let question = "Cuántos habitantes tenía París en 2002 vs ahora"
        #expect(WikipediaSearchTool.keywords(in: question) == "habitantes París 2002")
        #expect(WikipediaSearchTool.name(in: question) == "París")
        #expect(WikipediaSearchTool.name(in: "How tall is the Eiffel Tower?") == "Eiffel Tower")
        #expect(WikipediaSearchTool.name(in: "cuánto mide la torre más alta") == nil)
        #expect(WikipediaSearchTool.language(of: question) == "es")
        let tool = WikipediaSearchTool { request in
            let query = request.url?.query() ?? ""
            let json: String
            if request.url?.host() == "www.wikidata.org" {
                #expect(query.contains("entity=Q90"))
                json = #"{"claims":{"P1082":[{"mainsnak":{"datavalue":{"value":{"amount":"+2125246","unit":"1"}}},"qualifiers":{"P585":[{"datavalue":{"value":{"time":"+1999-01-01T00:00:00Z"}}}],"P459":[{"datavalue":{"value":"census"}}]},"rank":"normal"},{"mainsnak":{"datavalue":{"value":{"amount":"+2089752"}}},"qualifiers":{"P585":[{"datavalue":{"value":{"time":"+2025-01-01T00:00:00Z"}}}]},"rank":"preferred"}]}}"#
            } else if query.contains("titles=") {
                json = #"{"query":{"pages":[{"title":"París","extract":"París es la capital de Francia y tiene muchos museos conocidos.\nEn 2011 la ciudad tenía 2 249 975 habitantes según el censo oficial.","fullurl":"https://es.wikipedia.org/wiki/Par%C3%ADs","pageprops":{"wikibase_item":"Q90"}}]}}"#
            } else {
                Issue.record("Unexpected request")
                json = "{}"
            }
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (Data(json.utf8), response)
        }
        let context = ToolContext(now: Self.date(2026, 12, 21), calendar: .current, data: MockPhoneData(.init()))
        var used = 0
        let outcome = await CoreMLTextEngine.runCalls([LFMToolCall(name: tool.name, arguments: ["query": question])], tools: [tool], context: context, used: &used, confirm: { _ in true }, onTool: nil)
        #expect(outcome.sources.map { $0.host() } == ["es.wikipedia.org", "www.wikidata.org"])
        #expect(outcome.results.first?.contains("1999: 2 125 246; 2025: 2 089 752.") == true)
        #expect(outcome.results.first?.contains("There is no figure for 2002. The nearest years are 1999: 2 125 246 and 2025: 2 089 752.") == true)
        let chart = WikipediaSearchTool.chart(of: [1999: 2125246, 2025: 2089752], title: "París", language: "es") ?? ""
        guard case .chart(let parsed)? = MarkdownBlocks.parse(chart).first?.kind else { Issue.record("No chart"); return }
        #expect(parsed.title == "Población: París")
        #expect(parsed.series.first?.values == [2125246, 2089752])
        #expect(outcome.results.first?.contains("2 249 975") == true)
        #expect((outcome.results.first?.count ?? Int.max) <= 3800)
    }

    @Test func wikipediaSearchesWhenThereIsNoTitle() async {
        let tool = WikipediaSearchTool { request in
            let query = request.url?.query() ?? ""
            let extract = query.contains("titles=") ? "La Copa Mundial de Fútbol de 2022 se jugó en Catar. Argentina ganó la final." : "La Copa Mundial de Fútbol de 2022."
            #expect(query.contains("titles=Copa") || query.contains("2022"))
            let json = #"{"query":{"pages":[{"title":"Copa Mundial de Fútbol de 2022","index":1,"extract":"\#(extract)","fullurl":"https://es.wikipedia.org/wiki/Copa"}]}}"#
            return (Data(json.utf8), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
        let result = await Self.run(tool, "Quién ganó el mundial de fútbol de 2022")
        #expect(result.results.first?.contains("Argentina ganó la final") == true)
    }

    @Test func asksWikidataFirstForFacts() {
        #expect(WikipediaSearchTool.asksFacts("Cuántos habitantes tenía Barcelona en 2002 vs ahora"))
        #expect(WikipediaSearchTool.asksFacts("Quién es el presidente de España"))
        #expect(!WikipediaSearchTool.asksFacts("Quién ganó el mundial de fútbol de 2022"))
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["LIVE_SEARCH"] == "1"), arguments: [("Cuántos habitantes tenía Barcelona en 2002 vs ahora", true), ("Quién es el presidente de España", true), ("Cuántos habitantes tenía París en 2002 vs ahora", false)])
    func liveExactFacts(question: String, exact: Bool) async {
        let context = ToolContext(now: .now, calendar: .current, data: MockPhoneData(.init()))
        guard case .proposal(_, let apply) = await WikipediaSearchTool().step(["query": question], context: context) else { return }
        let result = await apply()
        print("FACTS \(question) | \(result.exact) | \(result.text.prefix(900).replacingOccurrences(of: "\n", with: " "))")
        #expect(result.exact == exact)
        #expect(!result.text.contains("Felipe VI"))
        try? await Task.sleep(for: .seconds(15))
    }

    @Test func choosesTheHolderOfTheAskedOffice() {
        #expect(WikipediaSearchTool.holding(["rey de España desde 2014", "presidente del Gobierno de España"], question: "Quién es el presidente de España") == 1)
        #expect(WikipediaSearchTool.holding(["rey de España desde 2014", "presidente del Gobierno de España"], question: "Quién es el rey de España") == 0)
        #expect(WikipediaSearchTool.holding(["rey de España", "texto falso"], question: "Quién es el presidente de España") == 1)
        #expect(WikipediaSearchTool.holding(["político francés", "político"], question: "Quién es el presidente de Francia") == nil)
    }

    @Test func findsTheOfficeInTheQuestion() {
        #expect(WikipediaSearchTool.offices(in: "Quién es el presidente de Francia ahora").map(\.property) == ["P35", "P6", "P488"])
        #expect(WikipediaSearchTool.offices(in: "Who is the CEO of Microsoft").map(\.property) == ["P169"])
        #expect(WikipediaSearchTool.offices(in: "Quién era presidente de Francia en 1990").isEmpty)
        #expect(WikipediaSearchTool.offices(in: "Cuántos habitantes tiene París").isEmpty)
        #expect(WikipediaSearchTool.name(in: "Who is the CEO of Microsoft") == "Microsoft")
        #expect(WikipediaSearchTool.name(in: "Quién es el Presidente de España") == "España")
    }

    @Test func newsFindsTheTopicInTheFeeds() async {
        #expect(NewsFeedTool.asksNews("Qué noticias hay hoy sobre inteligencia artificial"))
        #expect(!NewsFeedTool.asksNews("Cuántos habitantes tiene París"))
        #expect(NewsFeedTool.topics(in: "Qué noticias hay hoy").isEmpty)
        #expect(NewsFeedTool.topics(in: "Quelles sont les nouvelles").isEmpty)
        #expect(NewsFeedTool.topics(in: "Was sind die Nachrichten heute").isEmpty)
        let tool = NewsFeedTool { request in
            let xml = """
            <rss><channel><title>Feed</title>
            <item><title><![CDATA[La IA llega a las escuelas]]></title><link>https://news.test/ia</link><description>Un plan nuevo.</description><pubDate>Mon, 21 Dec 2026 08:00:00 GMT</pubDate></item>
            <item><title>Elecciones</title><link>https://news.test/e</link><description>Resultados.</description><pubDate>Mon, 21 Dec 2026 09:00:00 GMT</pubDate></item>
            <item><title>IA antigua</title><link>https://news.test/old</link><description>Vieja.</description><pubDate>Fri, 10 Jun 2022 01:05:00 +0200</pubDate></item>
            </channel></rss>
            """
            return (Data(xml.utf8), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
        let context = ToolContext(now: Self.date(2026, 12, 22), calendar: .current, data: MockPhoneData(.init()))
        guard case .proposal(_, let topic) = await tool.step(["query": "Qué noticias hay hoy sobre inteligencia artificial"], context: context),
              case .proposal(_, let general) = await tool.step(["query": "Qué noticias hay hoy"], context: context) else {
            Issue.record("No proposal")
            return
        }
        #expect(await topic().sources.map(\.absoluteString) == ["https://news.test/ia"])
        #expect(await general().sources.count == 2)
        let answer = await topic().answer ?? ""
        #expect(answer.contains("**[La IA llega a las escuelas](https://news.test/ia)**\nnews.test"))
        #expect(CoreMLTextEngine.answerWithSources(answer, sources: await topic().sources) == answer)
        guard case .proposal(_, let missing) = await tool.step(["query": "Qué noticias hay hoy sobre ajedrez"], context: context) else { return }
        let result = await missing()
        #expect(!result.ok)
        #expect(result.answer?.hasPrefix("No he encontrado noticias recientes") == true)
    }

    @Test(arguments: ["Qué noticias hay de hoy de España", "¿Qué noticias hay de hoy de España?", "Dame las 10 noticias más importantes de tecnología", "What is in the news today", "Últimas noticias", "Give me the next news from today in New York City", "Can you give me today's news in New York City?", "NYC news", "I want the news from New York", "What's happening in New York City today?", "Me puedes dar las noticias de Nueva York", "Quiero las noticias de hoy", "Is there any news about the strike?", "¿Qué está pasando hoy en Girona?", "Ponme al día de España"])
    func readsNewsWithoutTheSearchButton(prompt: String) {
        #expect(NewsFeedTool.requestsHeadlines(prompt))
    }

    @Test(arguments: ["Write a message with the news that I am pregnant", "Tell me how to give bad news to a friend", "Recuérdame leer las noticias", "Dame ideas para contar mis noticias", "I have news!", "Why is the news so negative", "Translate this news headline", "Cuántos habitantes tiene París"])
    func otherRequestsDoNotReadNews(prompt: String) {
        #expect(!NewsFeedTool.requestsHeadlines(prompt))
    }

    @Test(arguments: [("Dame las 10 noticias más importantes de tecnología", 10), ("dame las diez noticias", 10), ("Top 3 news today", 3), ("Show me 8 technology news", 8), ("Dame 25 noticias", 10), ("Qué noticias hay hoy", 6), ("Noticias del 10 de mayo", 6), ("Noticias de las últimas 24 horas", 6)])
    func newsReadsTheCountInTheRequest(prompt: String, count: Int) {
        #expect(NewsFeedTool.requestedCount(in: prompt) == count)
    }

    @Test(arguments: [(nil, "Qué noticias hay hoy", 6), (nil, "Dame las 10 noticias", 10), (3, "Dame las 10 noticias", 3), (9, "tecnología", 9)] as [(Int?, String, Int)])
    func newsGivesTheRequestedNumberOfItems(count: Int?, query: String, expected: Int) async {
        let tool = NewsFeedTool(count: count, language: "es") { request in
            let items = (1...12).map { "<item><title>Titular \($0)</title><link>https://news.test/\(request.url!.absoluteString.count)-\($0)</link><pubDate>Mon, 21 Dec 2026 08:00:00 GMT</pubDate></item>" }
            return (Data("<rss><channel>\(items.joined())</channel></rss>".utf8), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
        let context = ToolContext(now: Self.date(2026, 12, 22), calendar: .current, data: MockPhoneData(.init()))
        guard case .proposal(_, let apply) = await tool.step(["query": query], context: context) else {
            Issue.record("No proposal")
            return
        }
        #expect(await apply().sources.count == expected)
    }

    @Test(arguments: [("Give me the next news from today in New York City", ["new", "york", "city"]), ("Dame las noticias de hoy", []), ("Can you please tell me the news about AI", ["ai"]), ("Me puedes dar las noticias de Nueva York", ["nueva", "york"])] as [(String, [String])])
    func newsKeepsOnlyTheTopic(prompt: String, topics: [String]) {
        #expect(NewsFeedTool.topics(in: prompt) == topics)
    }

    @Test func newsWithoutAMatchInTheFeedsSearchesTheWeb() async {
        let found = """
        Title: Subway fares change
        URL: https://city.test/subway
        Published: 2026-12-21T09:00:00.000Z
        Author: N/A
        Highlights:
        Text.

        ---

        Title: Old story
        URL: https://city.test/old
        Published: 2026-02-01T09:00:00.000Z

        ---

        Title: Home page
        URL: https://city.test/
        Published: N/A
        """
        #expect(NewsSearch.headlines(in: found).map(\.title) == ["Subway fares change", "Old story"])
        let tool = NewsFeedTool(search: { query in
            #expect(query == "new york city news December 22, 2026")
            return NewsSearch.Found(headlines: NewsSearch.headlines(in: found), text: found)
        }) { request in
            (Data("<rss><channel><item><title>Other</title><link>https://news.test/o</link><pubDate>Mon, 21 Dec 2026 08:00:00 GMT</pubDate></item></channel></rss>".utf8), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
        let context = ToolContext(now: Self.date(2026, 12, 22), calendar: .current, data: MockPhoneData(.init()))
        guard case .proposal(_, let apply) = await tool.step(["query": "Give me the next news from today in New York City"], context: context) else { return }
        let result = await apply()
        #expect(result.ok)
        #expect(result.sources.map(\.absoluteString) == ["https://city.test/subway"])
        #expect(result.answer?.hasPrefix("These are the recent headlines on this topic") == true)
    }

    @Test func aShortFollowUpKeepsAskingForNews() {
        let previous = "¿Qué noticias hay de hoy de España?"
        #expect(NewsFeedTool.followUp("¿Y en Nueva York?", previous: previous) == "news: Nueva York")
        #expect(NewsFeedTool.followUp("And in New York City?", previous: "News today") == "news: New York City")
        #expect(NewsFeedTool.followUp("¿Y en Nueva York?", previous: "¿Quién fue Gaudí?") == nil)
        #expect(NewsFeedTool.followUp("Explain the first one", previous: previous) == nil)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["LIVE_SEARCH"] == "1"), arguments: ["Give me the next news from today in New York City", "Noticias de Girona de hoy", "Latest news about AI", "news: Tokyo"])
    func liveTopicNews(question: String) async {
        let context = ToolContext(now: .now, calendar: .current, data: MockPhoneData(.init()))
        guard case .proposal(_, let apply) = await NewsFeedTool(search: NewsSearch.live).step(["query": question], context: context) else { return }
        let result = await apply()
        print("TOPIC \(question) | \(result.sources.count) | \(result.answer?.replacingOccurrences(of: "\n", with: " ") ?? "TEXT \(result.text.prefix(300))")")
        #expect(result.ok)
        #expect(result.sources.count > 0)
    }

    @Test func newsRemovesTheReadMoreLink() {
        let xml = "<rss><channel><item><title>A</title><description><![CDATA[Un acuerdo cerrado&nbsp;<a href='x'>Leer</a>]]></description></item><item><title>B</title><description>Tiempo de Leer más</description></item></channel></rss>"
        #expect(NewsFeedTool.parse(Data(xml.utf8)).map(\.detail) == ["Un acuerdo cerrado", "Tiempo de Leer más"])
    }

    @Test func newsSummariesEndAtAWholeWord() {
        #expect(NewsFeedTool.shortened("Texto corto", limit: 20) == "Texto corto")
        #expect(NewsFeedTool.shortened("Una frase, con ecuaciones largas", limit: 20) == "Una frase, con…")
        #expect(NewsFeedTool.shortened("Primera frase aquí. Segunda parte", limit: 24) == "Primera frase aquí.")
    }

    @Test func newsUsesTheFeedsOfTheSection() {
        let spain = NewsFeedTool.selection(for: "¿Qué noticias hay de hoy de España?", language: "es")
        #expect(spain.section)
        #expect(spain.topics.isEmpty)
        #expect(spain.feeds.allSatisfy { $0.contains("espana") })
        let technology = NewsFeedTool.selection(for: "Noticias del sector tecnología", language: "es")
        #expect(technology.section)
        #expect(technology.topics.isEmpty)
        #expect(!NewsFeedTool.selection(for: "Qué noticias hay hoy", language: "es").section)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["LIVE_SEARCH"] == "1"), arguments: ["¿Qué noticias hay de hoy de España?", "Noticias del sector tecnología", "Qué noticias hay hoy", "Qué noticias hay hoy sobre inteligencia artificial", "What is in the news today", "Quelles sont les nouvelles", "Was sind die Nachrichten heute"])
    func liveNews(question: String) async {
        let context = ToolContext(now: .now, calendar: .current, data: MockPhoneData(.init()))
        guard case .proposal(_, let apply) = await NewsFeedTool().step(["query": question], context: context) else { return }
        let result = await apply()
        print("NEWS \(question) | \(result.sources.count) | \(result.text.replacingOccurrences(of: "\n", with: " ").prefix(400))")
        #expect(result.sources.count > 0)
    }

    @Test func wikipediaReportsItsLimit() async {
        let tool = WikipediaSearchTool { request in
            (Data(), HTTPURLResponse(url: request.url!, statusCode: 429, httpVersion: nil, headerFields: nil)!)
        }
        let result = await Self.run(tool, "How tall is the Eiffel Tower")
        #expect(result.results.first?.contains("try again in one minute") == true)
        #expect(result.sources.isEmpty)
    }

    private static func run(_ tool: WikipediaSearchTool, _ question: String) async -> (results: [String], sources: [URL]) {
        let context = ToolContext(now: date(2026, 12, 21), calendar: .current, data: MockPhoneData(.init()))
        var used = 0
        let outcome = await CoreMLTextEngine.runCalls([LFMToolCall(name: tool.name, arguments: ["query": question])], tools: [tool], context: context, used: &used, confirm: { _ in true }, onTool: nil)
        return (outcome.results, outcome.sources)
    }

    @Test(.serialized, .enabled(if: ProcessInfo.processInfo.environment["LIVE_SEARCH"] == "1"), arguments: [
        ("Quién es el presidente de España", "head of government: Pedro Sánchez"),
        ("Cuántos habitantes tenía París en 2002 vs ahora", "2 089 752"),
        ("Quién ganó el mundial de fútbol de 2022", "Argentina"),
        ("How tall is the Eiffel Tower", "330 metres"),
        ("Quin any es va fundar el Barça", "1899"),
        ("Cuándo murió Antoni Gaudí", "1926"),
        ("Who founded Wikipedia", "Jimmy Wales"),
        ("Quién es el presidente de Francia ahora", "head of state: Emmanuel Macron"),
        ("Who is the CEO of Microsoft", "Satya Nadella"),
    ])
    func liveOpenSources(question: String, answer: String) async {
        try? await Task.sleep(for: .seconds(20))
        let outcome = await Self.run(WikipediaSearchTool(), question)
        let text = outcome.results.first ?? ""
        print("LIVE \(question) | \(text.components(separatedBy: "\n").first { $0.contains("(Wikidata)") } ?? "-")")
        #expect(text.contains(answer), "\(question): \(text)")
    }

    private static func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar.date(from: DateComponents(year: year, month: month, day: day))!
    }

    @Test func tellsTheModelWhenTheAppAlreadySearched() {
        let tools = [WikipediaSearchTool()]
        let searched = LFMPrompt.toolSystem(tools: tools, now: .now, calendar: .current, searched: true)
        let normal = LFMPrompt.toolSystem(tools: tools, now: .now, calendar: .current)
        #expect(searched.contains("already searched the web"))
        #expect(!normal.contains("already searched the web"))
    }
}
