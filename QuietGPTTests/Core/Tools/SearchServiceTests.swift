import Foundation
import os
import Testing
@testable import QuietGPT

struct SearchServiceTests {
    private static let long = String(repeating: "The Aneto is the highest mountain in the Pyrenees and it is 3404 metres high. ", count: 25)

    private static func service(_ name: String, retries: Int = 0) throws -> SearchService {
        let endpoint = try #require(MCPConnection.endpoint(from: "https://\(name).search.test/mcp"))
        return SearchService(
            connection: MCPConnection(endpoint: endpoint, token: nil, allowedTools: []),
            tool: "find",
            parameters: [ToolParameter(name: "query", type: "string", description: "Question.")],
            retries: retries,
            rest: 600,
            arguments: { query, _, _ in ["query": query] },
            text: { SearchResults.parallel($0) }
        )
    }

    private final class Server: Sendable {
        let calls = OSAllocatedUnfairLock(initialState: [String]())
        let limited: @Sendable (String, Int) -> (status: Int, text: String)?

        init(limited: @escaping @Sendable (String, Int) -> (status: Int, text: String)?) { self.limited = limited }

        func load(_ request: URLRequest) async throws -> (Data, URLResponse) {
            let url = request.url!
            let host = url.host()!
            func reply(_ data: Data, _ status: Int = 200) -> (Data, URLResponse) {
                (data, HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!)
            }
            let body = try JSONSerialization.jsonObject(with: request.httpBody ?? Data()) as? [String: Any] ?? [:]
            var result: [String: Any] = ["protocolVersion": "2025-11-25"]
            if body["method"] as? String == "tools/call" {
                let count = calls.withLock { calls in
                    calls.append(host)
                    return calls.count { $0 == host }
                }
                let stop = limited(host, count)
                if let stop, stop.status != 200 { return reply(Data(), stop.status) }
                let found = try JSONSerialization.data(withJSONObject: ["results": [["url": "https://\(host)/aneto", "title": "Aneto", "publish_date": "2026-10-09", "excerpts": [SearchServiceTests.long]]]])
                result = ["content": [["type": "text", "text": stop?.text ?? String(decoding: found, as: UTF8.self)]], "isError": stop != nil]
            }
            return reply(try JSONSerialization.data(withJSONObject: ["jsonrpc": "2.0", "id": body["id"] as? String ?? "", "result": result]))
        }
    }

    private static func research(_ services: [SearchService], _ server: Server) -> DeepResearch {
        .live(services: services, limitPause: .milliseconds(1), idle: .milliseconds(5), cache: SearchCache()) { try await server.load($0) }
    }

    @Test func aLimitedServiceGivesTheTurnToTheNextOne() async throws {
        let server = Server { host, _ in host.hasPrefix("full-a") ? (429, "") : nil }
        let research = Self.research([try Self.service("full-a"), try Self.service("open-a")], server)
        #expect(await research.search("height of the Aneto", "Figures.").map(\.host) == ["open-a.search.test"])
        #expect(await research.search("where is the Aneto", "Places.").map(\.host) == ["open-a.search.test"])
        #expect(server.calls.withLock { $0 } == ["full-a.search.test", "open-a.search.test", "open-a.search.test"])
        #expect(!research.isLimited())
    }

    @Test func aShortLimitIsTriedAgain() async throws {
        let server = Server { _, count in count == 1 ? (200, "Error: Rate limited by the service.") : nil }
        let research = Self.research([try Self.service("busy-b", retries: 2)], server)
        #expect(await research.search("height of the Aneto", "Figures.").count == 1)
        #expect(server.calls.withLock { $0.count } == 2)
        #expect(!research.isLimited())
    }

    @Test func theSearchIsLimitedOnlyWhenAllServicesAre() async throws {
        let server = Server { _, _ in (429, "") }
        let services = [try Self.service("full-c"), try Self.service("full-d")]
        let web = DeepWeb(services: services, limitPause: .milliseconds(1), cache: SearchCache()) { try await server.load($0) }
        #expect(await web.search("height of the Aneto", objective: "Figures.", count: 5).isEmpty)
        #expect(services.allSatisfy { MCPConnector.isLimited($0.connection.endpoint) })
    }

    @Test func aDailyLimitWaitsForTheNextDay() async throws {
        let server = Server { host, _ in host.hasPrefix("day-f") ? (200, "The daily limit without an account was reached.") : nil }
        let day = try Self.service("day-f", retries: 2)
        let research = Self.research([day, try Self.service("open-f")], server)
        #expect(await research.search("height of the Aneto", "Figures.").map(\.host) == ["open-f.search.test"])
        #expect(server.calls.withLock { $0 } == ["day-f.search.test", "open-f.search.test"])
        #expect(MCPConnector.isLimited(day.connection.endpoint))
        #expect(DeepWeb.secondsToNextDay(from: Date(timeIntervalSince1970: 86_400 * 3 - 60)) == 60)
    }

    @Test(arguments: ["¿Cuánto mide el Aneto?", "Quand a été construite la tour Eiffel ?", "How does a heat pump work?", "Quina alçada té la Pica d’Estats?", "中国最长的河流是哪条", "Какая самая высокая гора в России?", "¿Quién fue Cleopatra?"])
    func wikipediaIsFirstForSettledFacts(question: String) {
        #expect(!SearchIntent.changesOften(question))
    }

    @Test(arguments: ["¿Cuál es el salario mínimo en España en 2026?", "Qui est le maire de Lyon ?", "Quem é o presidente de Portugal?", "日本の総理大臣は誰ですか", "Kto jest prezydentem Polski?", "precio del iPhone", "¿Quién ganó el Mundial?", "últimas noticias de Girona"])
    func theWebIsFirstForFactsThatChange(question: String) {
        #expect(SearchIntent.changesOften(question))
    }

    @Test func readsTheFactBox() {
        let html = #"<p>Texto</p><table class="infobox vcard"><style>.a{}</style><tr><th colspan="2">Presidente</th></tr><tr><th>Titular</th><td><a href="/x">António José Seguro</a><sup>[1]</sup></td></tr><tr><td>Desde</td><td>9 de março de 2026</td></tr></table>"#
        #expect(WikipediaSearchTool.box(in: html) == "Presidente · Titular: António José Seguro · Desde: 9 de março de 2026")
        #expect(WikipediaSearchTool.box(in: "<p>Texto</p>").isEmpty)
    }

    @Test func theExactArticleIsFirst() {
        let titles = ["Candidatura norteamericana para la Copa Mundial de Fútbol 2026", "Copa Mundial de Fútbol de 2026"]
        #expect(WikipediaSearchTool.ranked(titles, title: { $0 }, for: "Mundial fútbol 2026").first == titles[1])
    }

    @Test func anArticleMustMatchTheQuestion() throws {
        let link = try #require(URL(string: "https://es.wikipedia.org/wiki/Aneto"))
        let article = DeepSource(title: "Aneto", url: link, text: Self.long)
        #expect(WikipediaSearchTool.answers("¿Cuánto mide el Aneto?", with: [article]))
        #expect(!WikipediaSearchTool.answers("¿Quién fue Cleopatra?", with: [article]))
        #expect(!WikipediaSearchTool.answers("¿Cuánto mide el Aneto?", with: []))
    }

    @Test func theSameQuestionIsAskedOnce() async throws {
        let server = Server { _, _ in nil }
        let research = Self.research([try Self.service("open-e")], server)
        for _ in 0..<3 { #expect(await research.search("height of the Aneto", "Figures.").count == 1) }
        #expect(server.calls.withLock { $0.count } == 1)
    }

    @Test func readsTheResultsOfEachService() throws {
        let you = #"{"results":{"web":[{"title":"Nobel Prize in Literature 2026","url":"https://www.nobelprize.org/2026","description":"The Nobel Prize in Literature 2026 was awarded to Anne Carson for her bold and inventive oeuvre in dialogue with the classical tradition.","snippets":["She was born in Toronto."],"page_age":"2026-10-08T11:03:00"},{"title":"Video","url":"https://www.youtube.com/watch?v=1","description":"A video."}]}}"#
        let sources = DeepText.sources(in: SearchResults.you(you))
        #expect(sources.map(\.title) == ["Nobel Prize in Literature 2026"])
        #expect(sources.first?.date == (try Date("2026-10-08T11:03:00Z", strategy: .iso8601)))
        let firecrawl = #"{"data":{"web":[{"title":"El transporte de Barcelona","url":"https://www.larazon.es/a","description":"En vez de costar 22 euros, el nuevo precio será de 22,80 euros. Sencillo: de 2,65 euros a 2,74 euros. Familiar: de 11,05 a 11,44 euros."}]}}"#
        #expect(DeepText.sources(in: SearchResults.firecrawl(firecrawl)).first?.text.contains("22,80") == true)
        let mixed = #"{"data":{"web":[{"title":"Fan wiki","url":"https://a.fandom.com/x","description":"d"},{"title":"Blog","url":"https://blog.test/x","description":"d"},{"title":"Presidency","url":"https://www.president.go.kr/x","description":"d"}]}}"#
        #expect(WebSearchTool.links(in: SearchResults.firecrawl(mixed)).compactMap { $0.host() } == ["www.president.go.kr", "blog.test"])
        #expect(SearchResults.parallel("not json").isEmpty)
    }

    @Test func joinsShortLinesAndKeepsTables() {
        #expect(SearchResults.filled("## Població\n\n39.519 (2025)\n\n| a | b |\n---") == "Població · 39.519 (2025)\n| a | b |")
        #expect(SearchResults.published("2026-03-27") == "2026-03-27T12:00:00.000Z")
        #expect(SearchResults.published("yesterday") == nil)
    }

    @Test(arguments: [
        "Quand a été construite la tour Eiffel ?", "Quel est le montant du SMIC en 2026 ?", "Wie hoch ist der Mindestlohn 2026 in Deutschland?", "Quanti abitanti ha Bologna?", "日本の総理大臣は誰ですか", "中国最长的河流是哪条",
        "대한민국 대통령은 누구입니까", "ما هي عاصمة أستراليا؟", "Какая самая высокая гора в России?", "Türkiye nüfusu kaç?", "Kto jest prezydentem Polski?", "Wie is de premier van Nederland?", "Vem är Sveriges statsminister?",
    ])
    func questionsInOtherLanguagesStartASearch(question: String) {
        #expect(SearchIntent.needsSearch(question))
    }

    @Test(arguments: ["Comment vas-tu ?", "Wie geht es dir?", "你叫什么名字？", "Kannst du mir helfen?", "Merci beaucoup", "Où est mon rendez-vous ?"])
    func chatInOtherLanguagesStaysOnTheIPhone(question: String) {
        #expect(!SearchIntent.needsSearch(question))
    }

    @Test(arguments: [("日本の総理大臣は誰ですか", "ja"), ("Какая самая высокая гора в России?", "ru"), ("ke es la fotosintesis", "es"), ("Quina població té Olot?", "ca"), ("Who won the match?", "en")])
    func findsTheLanguage(question: String, code: String) {
        #expect(DeepLanguage.code(of: question, history: []) == code)
    }

    @Test func wikipediaWaitsWhenItIsAsked() async {
        let count = OSAllocatedUnfairLock(initialState: 0)
        let tool = WikipediaSearchTool { request in
            let attempt = count.withLock { $0 += 1; return $0 }
            let page = #"{"query":{"pages":[{"title":"Aneto","index":1,"fullurl":"https://es.wikipedia.org/wiki/Aneto","extract":"\#(Self.long)"}]}}"#
            return (Data(attempt == 1 ? "".utf8 : attempt == 2 ? #"{"error":{"code":"cirrussearch-too-busy-error"}}"#.utf8 : page.utf8), HTTPURLResponse(url: request.url!, statusCode: attempt == 1 ? 429 : 200, httpVersion: nil, headerFields: ["Retry-After": "0.01"])!)
        }
        #expect(await tool.sources("¿Cuánto mide el Aneto?", language: "es").map(\.title) == ["Aneto"])
    }

    @Test(arguments: [("¿Cuánto mide el Aneto?", "Aneto"), ("Quanto è lungo il Po?", "Po"), ("Türkiye'nin başkenti neresidir?", "Türkiye OR başkenti"), ("Qui est le maire de Lyon ?", "maire OR Lyon"), ("日本の総理大臣は誰ですか", "日本の総理大臣"), ("대한민국 대통령은 누구입니까", "대한민국 대통령")])
    func wikipediaGetsOnlyTheImportantWords(question: String, words: String) {
        #expect(WikipediaSearchTool.anyWords(in: question) == words)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["LIVE_SEARCH"] == "1"), arguments: ["services", "wikipedia"])
    func livePool(mode: String) async {
        let facts = [
            ("¿Quién ganó el Mundial de fútbol 2026?", "España|Spain"), ("¿Cuánto mide el Aneto?", #"3\.?404"#), ("¿Cuál es el salario mínimo en España en 2026?", #"1\.?221|1\.?184"#), ("Who won the 2026 Nobel Prize in Literature?", "Carson"), ("Qui est le maire de Lyon ?", "Doucet"),
            ("Wie hoch ist der Mindestlohn 2026 in Deutschland?", "13[,.]90"), ("Quanti abitanti ha Bologna?", "39"), ("Quem é o presidente de Portugal?", "Seguro"), ("Quina alçada té la Pica d’Estats?", #"3\.?14"#), ("日本の総理大臣は誰ですか", "高市|Takaichi"),
            ("대한민국 대통령은 누구입니까", "이재명|Lee Jae"), ("ما هي عاصمة أستراليا؟", "كانب|Canberra"), ("Какая самая высокая гора в России?", "Эльбрус|Elbrus"), ("Kto jest prezydentem Polski?", "Nawrock"), ("Wie is de premier van Nederland?", "Jetten"),
            ("¿Quién es el alcalde de Olot?", "Arbós|Berga"), ("¿Quién escribió Cien años de soledad?", "Márquez"), ("¿Cuándo cayó el Muro de Berlín?", "1989"), ("¿Cuántos habitantes tiene Girona?", #"10\d[.\s ]?\d{3}"#), ("¿Cuál es la capital de Kazajistán?", "Astan"),
            ("How tall is the Burj Khalifa?", "82[89]"), ("When was Marie Curie born?", "1867"), ("What is the boiling point of ethanol?", "78"), ("Who painted Guernica?", "Picasso"), ("Who is the CEO of Apple?", "Ternus|Cook"),
            ("Quand a été construite la tour Eiffel ?", "1889"), ("Qui a écrit Les Misérables ?", "Hugo"), ("Quelle est la capitale du Canada ?", "Ottawa"), ("Quelle est la population de Marseille ?", "8[6789]\\d"), ("Wer hat die Relativitätstheorie entwickelt?", "Einstein"),
            ("Wie hoch ist die Zugspitze?", "2962"), ("Chi ha dipinto la Gioconda?", "Leonardo"), ("Quanto è lungo il Po?", "652"), ("Qual é a capital da Austrália?", "Camberra|Canberra"), ("中国最长的河流是哪条", "长江|長江"),
            ("富士山の高さはいくらですか", "3,?776"), ("Kto napisał Pana Tadeusza?", "Mickiewicz"), ("Türkiye'nin başkenti neresidir?", "Ankara"), ("Vilken är Sveriges huvudstad?", "Stockholm"), ("Qui és el president de la Generalitat?", "Illa"),
        ]
        let tool = WebLookupTool(research: .live(services: mode == "services" ? SearchService.all : [], cache: SearchCache()))
        var right = 0
        for (question, answer) in facts {
            if mode == "wikipedia" { try? await Task.sleep(for: .seconds(1)) }
            let start = Date.now
            guard case .proposal(_, let apply) = await tool.step(["query": question], context: ToolContext(now: .now, calendar: .current, data: LivePhoneData.shared)) else { continue }
            let result = await apply()
            let fromWikipedia = result.sources.allSatisfy { $0.host()?.hasSuffix("wikipedia.org") == true }
            let good = result.text.range(of: answer, options: .regularExpression) != nil
            right += good ? 1 : 0
            print("POOL \(mode) \(good ? "OK" : "--") \(String(format: "%.1f", Date.now.timeIntervalSince(start))) s | \(fromWikipedia ? "WIKI" : "WEB") | \(question) | \(result.sources.compactMap { $0.host() })\(good ? "" : " | " + result.text.prefix(500).replacingOccurrences(of: "\n", with: " "))")
        }
        print("POOL \(mode) \(right) of \(facts.count) | limited: \(SearchService.all.filter { MCPConnector.isLimited($0.connection.endpoint) }.map { $0.connection.endpoint.host() ?? "" })")
        #expect(right >= (mode == "services" ? facts.count - 2 : facts.count * 2 / 3))
    }
}
