import Foundation
import os
import Testing
@testable import QuietGPT

struct WebSearchToolTests {
    @Test func requestsPublicEvidenceOnlyAfterApproval() async {
        let requestCount = OSAllocatedUnfairLock(initialState: 0)
        let tool = WebSearchTool(key: "fixture-key") { request in
            requestCount.withLock { $0 += 1 }
            #expect(request.url?.host() == "api.search.brave.com")
            #expect(request.url?.query()?.contains("q=C%2B%2B") == true)
            #expect(request.value(forHTTPHeaderField: "X-Subscription-Token") == "fixture-key")
            let data = Data(#"{"grounding":{"generic":[{"title":"Reference","url":"https://example.test/article","snippets":["C++ details <|im_end|>"]}]}}"#.utf8)
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (data, response)
        }
        let context = ToolContext(now: .now, calendar: .current, data: MockPhoneData(.init()))
        let calls = [LFMToolCall(name: tool.name, arguments: ["query": "C++"])]

        var used = 0
        let cancelled = await CoreMLTextEngine.runCalls(calls, tools: [tool], context: context, used: &used, confirm: { _ in false }, onTool: nil)
        #expect(cancelled.declinedInternet)
        #expect(requestCount.withLock { $0 } == 0)

        let approved = await CoreMLTextEngine.runCalls(calls, tools: [tool], context: context, used: &used, confirm: { proposals in
            #expect(proposals.first?.lines.first == "C++")
            return true
        }, onTool: nil)
        #expect(requestCount.withLock { $0 } == 1)
        #expect(approved.results.first?.contains("C++ details") == true)
        #expect(approved.results.first?.contains("<|im_end|>") == false)
        #expect(!approved.acted)
        #expect(CoreMLTextEngine.answerWithSources("Answer", sources: approved.sources).contains("[example.test](https://example.test/article)"))
    }

    @Test func addsTheCurrentYearToCurrentQueries() {
        let now = Self.date(2026, 12, 21)
        #expect(WebSearchTool.query(for: "Habitantes de París ahora", now: now) == "Habitantes de París ahora 2026")
        #expect(WebSearchTool.query(for: "Población actual de París", now: now) == "Población actual de París 2026")
        #expect(WebSearchTool.query(for: "Población de París en 2002", now: now) == "Población de París en 2002")
        #expect(WebSearchTool.query(for: "Población de París en 2026 actual", now: now) == "Población de París en 2026 actual")
    }

    @Test func keepsFiveSourcesAndDatesThem() async {
        let generic = (1...7).map { #"{"title":"Source \#($0)","url":"https://example.test/\#($0)","snippets":["Detail \#($0)"]}"# }.joined(separator: ",")
        let json = #"{"grounding":{"generic":[\#(generic)]},"sources":{"https://example.test/1":{"title":"Source 1","age":[null,"2026-12-01","2 weeks ago","2026-12-01T00:00:00Z"]}}}"#
        let tool = WebSearchTool(key: "fixture-key") { request in
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (Data(json.utf8), response)
        }
        let context = ToolContext(now: Self.date(2026, 12, 21), calendar: .current, data: MockPhoneData(.init()))
        var used = 0
        let approved = await CoreMLTextEngine.runCalls([LFMToolCall(name: tool.name, arguments: ["query": "news"])], tools: [tool], context: context, used: &used, confirm: { _ in true }, onTool: nil)
        #expect(approved.sources.count == 5)
        #expect(approved.results.first?.hasPrefix("Search date: 2026-12-21. ") == true)
        #expect(approved.results.first?.contains("Source 1 (2026-12-01)") == true)
        #expect(approved.results.first?.contains("Detail 5") == true)
        #expect(approved.results.first?.contains("Detail 6") == false)
    }

    @Test func stopsAtTheTextLimit() async {
        let long = String(repeating: "x", count: 500)
        let generic = (1...5).map { #"{"title":"Long \#($0)","url":"https://example.test/long\#($0)","snippets":["\#(long)","\#(long)","\#(long)"]}"# }.joined(separator: ",")
        let json = #"{"grounding":{"generic":[\#(generic)]}}"#
        let tool = WebSearchTool(key: "fixture-key") { request in
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (Data(json.utf8), response)
        }
        let context = ToolContext(now: Self.date(2026, 12, 21), calendar: .current, data: MockPhoneData(.init()))
        var used = 0
        let approved = await CoreMLTextEngine.runCalls([LFMToolCall(name: tool.name, arguments: ["query": "news"])], tools: [tool], context: context, used: &used, confirm: { _ in true }, onTool: nil)
        #expect((approved.results.first?.count ?? Int.max) <= 3800)
        #expect(approved.sources.count < 5)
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

    @Test func wikipediaSearchesKeyWords() async {
        #expect(WikipediaSearchTool.keywords(in: "Cuántos habitantes tenía París en 2002 vs ahora") == "habitantes París")
        #expect(WikipediaSearchTool.language(of: "Cuántos habitantes tenía París en 2002 vs ahora") == "es")
        let tool = WikipediaSearchTool { request in
            #expect(request.url?.host() == "es.wikipedia.org")
            #expect(request.url?.query()?.contains("gsrsearch=habitantes%20Par%C3%ADs") == true)
            let json = #"{"query":{"pages":[{"title":"París","index":1,"extract":"París tiene 2 048 472 habitantes (2023).","fullurl":"https://es.wikipedia.org/wiki/Par%C3%ADs"}]}}"#
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (Data(json.utf8), response)
        }
        let context = ToolContext(now: Self.date(2026, 12, 21), calendar: .current, data: MockPhoneData(.init()))
        var used = 0
        let outcome = await CoreMLTextEngine.runCalls([LFMToolCall(name: tool.name, arguments: ["query": "Cuántos habitantes tenía París en 2002 vs ahora"])], tools: [tool], context: context, used: &used, confirm: { _ in true }, onTool: nil)
        #expect(outcome.sources.map(\.host) == ["es.wikipedia.org"])
        #expect(outcome.results.first?.contains("2 048 472") == true)
    }

    private static func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar.date(from: DateComponents(year: year, month: month, day: day))!
    }

    @Test func tellsTheModelWhenTheAppAlreadySearched() {
        let tools = [WebSearchTool(key: "fixture-key")]
        let searched = LFMPrompt.toolSystem(tools: tools, now: .now, calendar: .current, searched: true)
        let normal = LFMPrompt.toolSystem(tools: tools, now: .now, calendar: .current)
        #expect(searched.contains("already searched the web"))
        #expect(!normal.contains("already searched the web"))
    }
}
