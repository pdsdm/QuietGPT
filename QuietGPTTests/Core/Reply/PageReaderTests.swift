import Foundation
import os
import Testing
@testable import QuietGPT

struct PageReaderTests {
    private static let story = "The council voted on Monday after a long debate about the city budget, and the mayor said that the plan protects libraries &amp; schools."
    private static let html = """
    <html><head><title>Council votes on budget | City News</title><meta property="article:published_time" content="2026-12-21T10:00:00Z"/><script>var a = "<p>not a real paragraph, only text inside of a script tag for the page</p>";</script></head>
    <body><nav><p>Home, sport, weather and many other links that nobody wants to read here</p></nav>
    <article><h1>Council votes on budget</h1><p>\(story)</p><p>Vecinos de Espa&ntilde;a y M&#233;xico siguieron la sesi&oacute;n desde la calle durante m&aacute;s de tres horas de debate.</p>
    <p>Opponents promised another plan before Christmas, because they reject the new tax on package deliveries.</p><p>The final vote happens on Wednesday in the full council, and the mayor can still change some parts of the plan.</p>
    <table><caption>Budget by year</caption><tr><th>Year</th><th>Budget</th></tr><tr><td>2023</td><td>16.1</td></tr><tr><td>2024</td><td>16.7</td></tr><tr><td>2025</td><td>17.1</td></tr><tr><td>2026</td><td>17.6</td></tr></table></article></body></html>
    """

    @Test func readsTheArticleAndItsTables() {
        let source = PageReader.source(Self.html, url: URL(string: "https://news.example.com/a")!, limit: 8000)
        #expect(source?.title == "Council votes on budget")
        #expect(source?.text.contains("protects libraries & schools") == true)
        #expect(source?.text.contains("España y México siguieron la sesión") == true)
        #expect(source?.text.contains("nobody wants") == false)
        #expect(source?.text.contains("script tag") == false)
        #expect(source?.date != nil)
        #expect(source?.tables.contains("| 2026 | 17.6 |") == true)
        #expect(SourceTable.all(in: source?.tables ?? "").first?.rows.count == 4)
    }

    @Test(arguments: ["http://example.com/a", "https://localhost/a", "https://192.168.1.1/a", "https://printer.local/a", "https://user@example.com/a", "https://example.com:8443/a"])
    func privateAddressesAreNotOpened(link: String) {
        #expect(!PageReader.isPublic(URL(string: link)!))
    }

    @Test func aRedirectToAPrivateAddressStops() async {
        let hosts = OSAllocatedUnfairLock(initialState: [String]())
        let reader = PageReader { request in
            hosts.withLock { $0.append(request.url?.host() ?? "") }
            return (Data(), HTTPURLResponse(url: request.url!, statusCode: 302, httpVersion: nil, headerFields: ["Location": "https://192.168.1.1/admin"])!)
        }
        #expect(await reader.read(URL(string: "https://example.com/a")!) == nil)
        #expect(hosts.withLock { $0 } == ["example.com"])
    }

    @Test func aDailyLimitStopsTheCalls() async {
        let count = OSAllocatedUnfairLock(initialState: 0)
        let endpoint = URL(string: "https://limit.example.com/mcp")!
        let connector = MCPConnector(connection: MCPConnection(endpoint: endpoint, token: nil, allowedTools: [])) { request in
            count.withLock { $0 += 1 }
            return (Data(), HTTPURLResponse(url: request.url!, statusCode: 429, httpVersion: nil, headerFields: ["Retry-After": "21395"])!)
        }
        _ = try? await connector.tools()
        _ = try? await connector.tools()
        #expect(count.withLock { $0 } == 1)
        #expect(MCPConnector.isLimited(endpoint))
    }

    @Test func moreNewsKeepsTheSameStories() {
        let history = [
            ChatTurn(role: .user, text: "Give me the most recent news from Chicago from yesterday"),
            ChatTurn(role: .assistant, text: "## [Teen shot \\[update\\]](https://a.com/1)\n\n*a.com*\n\nText.\n\n## [Budget vote](https://b.com/2)\n\nText.\n\n### Sources\n\n1. [Budget vote](https://b.com/2) · b.com"),
        ]
        let request = DeepIntent.request("pero dame mas info", history: history, autoSearch: true)
        #expect(request?.stories.map(\.title) == ["Teen shot [update]", "Budget vote"])
        #expect(request?.language == "es")
    }
}
