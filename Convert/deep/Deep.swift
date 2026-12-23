import Foundation

enum DeepBench {
    #if DEEP
    static let available = true
    #else
    static let available = false
    #endif

    static func answer(_ request: DeepRequest, runner: PassRunner, settings: PassSettings, now: Date) async throws -> (text: String, tools: [ToolActivity]) {
        #if DEEP
        let log = Recorder()
        let writer = DeepWriter(
            research: research(),
            now: now,
            calendar: .current,
            pass: { pass, yield in
                var settings = settings
                if pass.exact {
                    settings.temperature = 0
                    settings.penalty = 1
                }
                return try await runner.run(system: pass.system, prompt: pass.prompt, maxTokens: pass.maxTokens, settings: settings, stopsLoops: true, yield: yield).text
            },
            onStep: { log.add($0) }
        )
        let text = try await writer.answer(request, yield: { _ in })
        return (text, log.tools)
        #else
        throw TextEngineError.notReady
        #endif
    }

    static func research() -> DeepResearch {
        #if DEEP_LIVE
        DeepResearch.live()
        #else
        DeepResearch(
            search: { query, objective in
                await sources("web_search_exa", ["query": query, "objective": objective, "numResults": "6"])
            },
            read: { urls in
                var found: [DeepSource] = []
                for url in urls {
                    found += await sources("web_fetch_exa", ["urls": url.absoluteString, "maxCharacters": "6000"])
                }
                return found
            },
            stories: { question, language, now in
                let topics = NewsFeedTool.topics(in: question)
                let found = await NewsSearch.live(NewsSearch.query(topics: topics, language: language, now: now))
                return DeepStories(stories: found.headlines.prefix(6).compactMap { headline in
                    URL(string: headline.link).map { DeepStory(title: headline.title, url: $0, date: headline.date, detail: headline.detail) }
                }, onTopic: !found.headlines.isEmpty)
            },
            charts: { _, _, _ in [] }
        )
        #endif
    }

    nonisolated static func sources(_ name: String, _ arguments: [String: String]) async -> [DeepSource] {
        guard let exa = Integration.exa.connection else { return [] }
        let connector = MCPConnector(connection: MCPConnection(endpoint: exa.endpoint, token: nil, allowedTools: [name]))
        var found: [DeepSource] = []
        if let tool = try? await connector.tools().first,
           let result = try? await connector.call(tool.remoteName, arguments: arguments, parameters: tool.parameters, limit: 60_000), result.ok {
            found = DeepText.sources(in: result.text)
        }
        await connector.close()
        return found
    }
}
