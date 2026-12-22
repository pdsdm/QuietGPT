import Foundation

final class BaselineChat {
    struct Answer {
        var text = ""
        var thought = ""
        var tools: [ToolActivity] = []
        var searches: [String] = []
        var route = ""
        var failure: String?
    }

    var offline = false
    private let engine = ReplyEngine(engine: CoreMLTextEngine())
    private let id = UUID()

    func answer(_ prompt: String, history: [ChatTurn], searchWeb: Bool = false) async -> Answer {
        if offline, searchWeb || SearchIntent.needsSearch(prompt) || NewsFeedTool.requestsHeadlines(prompt) || NewsFeedTool.followUp(prompt, previous: history.last { $0.role == .user }?.text) != nil {
            return Answer(route: "skipped", failure: "needs a search")
        }
        let previous = history.last { $0.role == .user }?.text
        let needsSearch = searchWeb || SearchIntent.needsSearch(prompt)
        let choice: Integration? = needsSearch ? .exa : nil
        let connector = choice?.connection.map { MCPConnector(connection: $0) }
        var options = TextOptions(thinking: true)
        options.data = MockPhoneData()
        let followUp = NewsFeedTool.followUp(prompt, previous: previous)
        let readsNews = choice == nil && (followUp != nil || NewsFeedTool.requestsHeadlines(prompt))
        var result = Answer()
        if readsNews {
            options.tools = [NewsFeedTool(language: followUp == nil ? nil : previous.map(WikipediaSearchTool.language), search: NewsSearch.automatic)]
            options.directSearch = followUp ?? prompt
            result.route = "news"
        } else if choice == nil {
            options.tools = AccessSwitches.offered(ToolRouter.tools(for: prompt))
            result.route = options.tools.isEmpty ? "plain" : "tools"
        } else {
            options.directSearch = prompt
            options.tools.append(NewsFeedTool.asksNews(prompt) ? NewsFeedTool(search: NewsSearch.live) : WikipediaSearchTool())
            result.route = searchWeb ? "retry search" : "search"
        }
        if let query = options.directSearch { result.searches.append(query) }
        let log = Recorder()
        if !options.tools.isEmpty || connector != nil {
            options.onTool = { log.add($0) }
            options.confirm = { _ in true }
        }
        options.onThought = { log.think($0) }
        let maySearch = options.tools.isEmpty && connector == nil && SearchIntent.maySearch(prompt)
        do {
            if let connector { options.tools += (try? await connector.tools()) ?? [] }
            for try await text in engine.reply(to: prompt, in: id, history: history, options: options) {
                if maySearch, SearchIntent.saysNoAccess(text) {
                    engine.forget(id)
                    return await answer(prompt, history: history, searchWeb: true)
                }
                result.text = text
            }
        } catch {
            result.failure = String(describing: error)
            if result.text.isEmpty { result.text = ReplyEngine.message(for: error) }
        }
        if let connector { await connector.close() }
        result.text = result.text.trimmingCharacters(in: .whitespacesAndNewlines)
        result.thought = log.thought
        result.tools = log.tools
        return result
    }
}

nonisolated final class Recorder: @unchecked Sendable {
    private let lock = NSLock()
    private var activities: [ToolActivity] = []
    private var lastThought = ""

    func add(_ activity: ToolActivity) {
        lock.withLock { activities.append(activity) }
    }

    func think(_ thought: String) {
        lock.withLock { lastThought = thought }
    }

    var tools: [ToolActivity] { lock.withLock { activities } }
    var thought: String { lock.withLock { lastThought } }
}
