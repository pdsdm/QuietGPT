import Foundation
import Observation
import OSLog
import SwiftData

@MainActor
@Observable
final class ChatController {
    struct SendOptions: Equatable {
        var searchWeb = false
        var integration: Integration?
        var readLibrary = false
    }

    enum Phase: Equatable {
        case idle
        case thinking
        case streaming
    }

    private(set) var conversation: Conversation?
    private(set) var phase: Phase = .idle
    private(set) var streamingText = ""
    private(set) var streamingThought = ""
    private(set) var streamingTools: [ToolActivity] = []
    private(set) var proposals: [ToolProposal] = []
    private var waiting: CheckedContinuation<Bool, Never>?
    private(set) var readiness: TextReadiness = .ready
    var thoughtOpen = false
    private(set) var openThoughts: Set<UUID> = []
    var thinks = UserDefaults.standard.object(forKey: ChatController.thinksKey) as? Bool ?? true {
        didSet { UserDefaults.standard.set(thinks, forKey: Self.thinksKey) }
    }
    private(set) var completedReplies = 0
    private(set) var liveMetrics: ReplyMetrics?
    private(set) var lastMetrics: ReplyMetrics?
    private(set) var sendOptions: [UUID: SendOptions] = [:]
    var draft = ""

    private static let thinksKey = "chat.thinks"
    private static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "quietgpt", category: "chat")

    private let engine: ReplyEngine
    private var context: ModelContext?
    private var task: Task<Void, Never>?
    private var reply: (token: UUID, conversationID: UUID)?
    private var place: DocumentPlace?

    init(engine: ReplyEngine? = nil) {
        self.engine = engine ?? ReplyEngine()
    }

    var isResponding: Bool { phase != .idle }

    var canThink: Bool { engine.supportsThinking }

    var canSearchWeb: Bool { engine.supportsTools }

    var hasConversation: Bool {
        guard let conversation else { return false }
        return !conversation.messages.isEmpty
    }

    var canSend: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isResponding
    }

    func attach(_ context: ModelContext) {
        guard self.context == nil else { return }
        self.context = context
        engine.prepare()
    }

    func open(_ conversation: Conversation) {
        stop()
        self.conversation = conversation
    }

    func startNew() {
        stop()
        conversation = nil
        draft = ""
    }

    func show(_ request: String, answer: String, titled title: String) {
        guard let context else { return }
        stop()
        let conversation = makeConversation(titled: title, in: context)
        append(Message(role: .user, text: request), to: conversation)
        append(Message(role: .assistant, text: answer), to: conversation)
    }

    func start(_ prompt: String, titled title: String) {
        guard context != nil else { return }
        stop()
        if let reply, let conversation, conversation.id == reply.conversationID {
            finishReply(reply.token, in: conversation)
        }
        dropReply()
        conversation = nil
        send(prompt)
        conversation?.title = String(title.prefix(Conversation.titleLength))
        try? context?.save()
    }

    func send(_ suggestion: String? = nil, searchWeb: Bool = false, integration: Integration? = nil, readLibrary: Bool = false) {
        let prompt = (suggestion ?? draft).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty, !isResponding, let context else { return }

        let conversation = self.conversation ?? makeConversation(titled: prompt, in: context)
        let turns = conversation.orderedMessages.map { ChatTurn(role: $0.role, text: $0.text) }
        let history = turns.map { ChatTurn(role: $0.role, text: $0.role == .assistant ? DeepText.digest($0.text) : $0.text) }
        let message = Message(role: .user, text: prompt)
        sendOptions[message.id] = SendOptions(searchWeb: searchWeb, integration: integration, readLibrary: readLibrary)
        append(message, to: conversation)
        draft = ""
        streamingText = ""
        streamingThought = ""
        streamingTools = []
        thoughtOpen = false
        phase = .thinking
        readiness = engine.readiness
        liveMetrics = ReplyMetrics()

        let token = UUID()
        reply = (token, conversation.id)
        let library = LocalLibrary.shared
        let mentionedFiles = library.mentions(in: prompt)
        let previous = history.last(where: { $0.role == .user })?.text
        let usesFiles = !mentionedFiles.isEmpty || !library.mentions(in: previous ?? "").isEmpty
        let searches = searchWeb || (engine.supportsTools && Self.searchesAutomatically(prompt, integration: integration, readLibrary: readLibrary, usesFiles: usesFiles))
        let deep = engine.supportsTools && integration == nil && !readLibrary && !usesFiles ? DeepIntent.request(prompt, history: turns, autoSearch: Self.searchesOnItsOwn(), forceSearch: searchWeb) : nil
        let choice = integration ?? (searches ? .exa : nil)
        let connector = engine.supportsTools && deep == nil ? choice?.connection.map { MCPConnector(connection: $0) } : nil
        var options = TextOptions(thinking: thinks && canThink)
        options.localDocuments = library.context(for: prompt, previous: previous)
        let followUp = usesFiles ? nil : NewsFeedTool.followUp(prompt, previous: previous)
        let readsNews = choice == nil && !readLibrary && mentionedFiles.isEmpty && (followUp != nil || NewsFeedTool.requestsHeadlines(prompt))
        var refusal: String?
        if let deep {
            options.deep = deep
        } else if engine.supportsTools {
            if let native = choice?.nativeTool {
                options.tools = [native]
            } else if readsNews {
                options.tools = [NewsFeedTool(language: followUp == nil ? nil : previous.map(WikipediaSearchTool.language), search: NewsSearch.automatic)]
                options.directSearch = followUp ?? prompt
            } else if connector == nil, !readLibrary, mentionedFiles.isEmpty {
                let wanted = ToolRouter.tools(for: prompt)
                options.tools = AccessSwitches.offered(wanted)
                refusal = AccessSwitches.refused(wanted).map(AccessSwitches.refusal)
            }
            if choice?.id == Integration.exa.id {
                options.directSearch = prompt
                options.tools.append(NewsFeedTool.asksNews(prompt) ? NewsFeedTool(search: NewsSearch.live) : WikipediaSearchTool())
            }
            if !library.files.isEmpty, readLibrary || !mentionedFiles.isEmpty {
                options.tools.append(LibraryReadTool(files: library.files))
            }
        }
        if deep != nil || !options.tools.isEmpty || connector != nil {
            options.thinking = true
            options.onTool = { [weak self] activity in
                Task { @MainActor in
                    guard let self, self.reply?.token == token else { return }
                    self.streamingTools.append(activity)
                }
            }
            let searchOnly = choice?.id == Integration.exa.id
            options.confirm = { [weak self] proposals in
                if searchOnly, Self.isSearch(proposals) { return true }
                return await self?.ask(proposals, token: token) ?? false
            }
        }
        if options.thinking {
            options.onThought = { [weak self] thought in
                Task { @MainActor in
                    guard let self, self.reply?.token == token else { return }
                    self.readiness = .ready
                    self.streamingThought = thought
                }
            }
        }
        if let refusal {
            engine.forget(conversation.id)
            liveMetrics = nil
            streamingText = refusal
            finishReply(token, in: conversation)
            return
        }
        let maySearch = deep == nil && engine.supportsTools && options.tools.isEmpty && connector == nil && Self.retriesWithSearch(prompt, readLibrary: readLibrary, usesFiles: usesFiles)
        task = Task { [weak self, engine] in
            defer {
                if let connector { Task { await connector.close() } }
            }
            do {
                var requestOptions = options
                let found = await library.passages(for: prompt, previous: previous)
                if let found { requestOptions.localDocuments = found.context }
                if self?.reply?.token == token { self?.place = found?.place }
                if let connector {
                    if requestOptions.directSearch != nil {
                        requestOptions.tools += (try? await connector.tools()) ?? []
                    } else {
                        requestOptions.tools += try await connector.tools()
                    }
                }
                try Task.checkCancellation()
                let stream = engine.reply(to: prompt, in: conversation.id, history: history, options: requestOptions)
                for try await text in stream {
                    guard let self, self.reply?.token == token else { return }
                    if maySearch, SearchIntent.saysNoAccess(text) {
                        self.sendOptions[message.id] = SendOptions(searchWeb: true)
                        self.dropReply()
                        self.regenerate()
                        return
                    }
                    self.liveMetrics?.received(text)
                    if self.phase == .thinking { self.phase = .streaming }
                    self.readiness = .ready
                    self.streamingText = text
                }
                self?.finishReply(token, in: conversation)
            } catch is CancellationError {
                self?.finishReply(token, in: conversation)
            } catch let error as MCPConnectorError {
                self?.finishReply(token, in: conversation, fallback: error.localizedDescription)
            } catch {
                Self.logger.error("Reply failed: \(String(describing: error), privacy: .public)")
                self?.finishReply(token, in: conversation, fallback: ReplyEngine.message(for: error))
            }
        }
    }

    func askAboutDocument(_ question: String, documents: String, history: [ChatTurn] = []) -> AsyncThrowingStream<String, Error>? {
        guard !isResponding else { return nil }
        let id = UUID()
        var options = TextOptions()
        options.localDocuments = ToolHTTP.untrustedText(documents, limit: 4600)
        options.readsOneFile = true
        let replies = engine.reply(to: question, in: id, history: history, options: options)
        return AsyncThrowingStream { continuation in
            let task = Task { [engine] in
                defer { engine.forget(id) }
                do {
                    for try await text in replies {
                        continuation.yield(text)
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    #if DEBUG
    func simulateReplies(with text: String) {
        engine.simulatedReply = text
    }

    func simulateRequest(_ prompt: String, steps: [ToolActivity], proposals: [ToolProposal]) {
        guard let context else { return }
        let conversation = makeConversation(titled: prompt, in: context)
        append(Message(role: .user, text: prompt), to: conversation)
        streamingTools = steps
        phase = .thinking
        let token = UUID()
        reply = (token, conversation.id)
        task = Task {
            let allowed = await ask(proposals, token: token)
            streamingText = allowed ? "Done. It is in your calendar." : "I changed nothing."
            finishReply(token, in: conversation)
        }
    }
    #endif

    func stop() {
        answer(false)
        task?.cancel()
        task = nil
    }

    func answer(_ allowed: Bool) {
        let pending = waiting
        let blocked = proposals.contains { AccessSwitches.blocks($0.tool) }
        waiting = nil
        proposals = []
        pending?.resume(returning: allowed && !blocked)
    }

    nonisolated static func isSearch(_ proposals: [ToolProposal]) -> Bool {
        !proposals.isEmpty && proposals.allSatisfy { WebSearchTool.searchNames.contains($0.tool) }
    }

    nonisolated static func searchesOnItsOwn(defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: SettingsKey.autoSearch) as? Bool ?? true
    }

    nonisolated static func searchesAutomatically(_ prompt: String, integration: Integration?, readLibrary: Bool, usesFiles: Bool, defaults: UserDefaults = .standard) -> Bool {
        guard searchesOnItsOwn(defaults: defaults) else { return false }
        return integration == nil && !readLibrary && !usesFiles && SearchIntent.needsSearch(prompt)
    }

    nonisolated static func retriesWithSearch(_ prompt: String, readLibrary: Bool, usesFiles: Bool, defaults: UserDefaults = .standard) -> Bool {
        guard searchesOnItsOwn(defaults: defaults) else { return false }
        return !readLibrary && !usesFiles && SearchIntent.maySearch(prompt)
    }

    private func ask(_ proposals: [ToolProposal], token: UUID) async -> Bool {
        guard reply?.token == token else { return false }
        answer(false)
        return await withCheckedContinuation { continuation in
            waiting = continuation
            self.proposals = proposals
        }
    }

    func regenerate() {
        guard !isResponding, let conversation, let context else { return }
        let ordered = conversation.orderedMessages
        guard let lastUser = ordered.last(where: { $0.role == .user }) else { return }
        let prompt = lastUser.text
        let start = lastUser.createdAt
        let removed = ordered.filter { $0.createdAt >= start }
        conversation.messages.removeAll { message in removed.contains { $0.id == message.id } }
        for message in removed {
            context.delete(message)
        }
        try? context.save()
        engine.forget(conversation.id)
        let options = sendOptions.removeValue(forKey: lastUser.id) ?? SendOptions()
        send(prompt, searchWeb: options.searchWeb, integration: options.integration, readLibrary: options.readLibrary)
    }

    func delete(_ conversation: Conversation) {
        guard let context else { return }
        if conversation.id == reply?.conversationID {
            dropReply()
        }
        if conversation.id == self.conversation?.id {
            startNew()
        }
        engine.forget(conversation.id)
        context.delete(conversation)
        try? context.save()
    }

    func deleteAll() {
        guard let context else { return }
        dropReply()
        startNew()
        sendOptions = [:]
        engine.forgetAll()
        for conversation in (try? context.fetch(FetchDescriptor<Conversation>())) ?? [] {
            context.delete(conversation)
        }
        try? context.save()
    }

    private func dropReply() {
        answer(false)
        task?.cancel()
        task = nil
        reply = nil
        liveMetrics = nil
        streamingText = ""
        streamingThought = ""
        streamingTools = []
        phase = .idle
    }

    private func makeConversation(titled prompt: String, in context: ModelContext) -> Conversation {
        let title = prompt.split(whereSeparator: \.isNewline).first.map(String.init) ?? prompt
        let conversation = Conversation(title: String(title.prefix(Conversation.titleLength)))
        context.insert(conversation)
        self.conversation = conversation
        return conversation
    }

    private func append(_ message: Message, to conversation: Conversation) {
        message.conversation = conversation
        conversation.messages.append(message)
        conversation.updatedAt = message.createdAt
        try? context?.save()
    }

    private func finishReply(_ token: UUID, in conversation: Conversation, fallback: String? = nil) {
        guard reply?.token == token else { return }
        reply = nil
        answer(false)
        NetworkWatch.shared.scan()
        let text = streamingText.trimmingCharacters(in: .whitespacesAndNewlines)
        let final = text.isEmpty ? (fallback ?? "") : text
        let thought = streamingThought.trimmingCharacters(in: .whitespacesAndNewlines)
        if !final.isEmpty {
            let message = Message(role: .assistant, text: final, thought: thought.isEmpty ? nil : thought, tools: streamingTools, place: place)
            if thoughtOpen, message.thought != nil {
                openThoughts.insert(message.id)
            }
            append(message, to: conversation)
        }
        if var metrics = liveMetrics {
            metrics.finish()
            Self.logger.notice("Reply metrics: \(metrics.summary, privacy: .public)")
            lastMetrics = metrics
        }
        liveMetrics = nil
        streamingText = ""
        streamingThought = ""
        streamingTools = []
        phase = .idle
        task = nil
        completedReplies += 1
    }
}
