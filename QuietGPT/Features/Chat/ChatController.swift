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
    var pdfFailure: String?

    private static let thinksKey = "chat.thinks"
    private static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "quietgpt", category: "chat")

    private let engine: ReplyEngine
    private var context: ModelContext?
    private var task: Task<Void, Never>?
    private var reply: (token: UUID, conversationID: UUID)?
    private var place: DocumentPlace?
    private let library: LocalLibrary

    init(engine: ReplyEngine? = nil, library: LocalLibrary? = nil) {
        self.engine = engine ?? ReplyEngine()
        self.library = library ?? .shared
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
        if PDFRequest.detect(prompt) == .previous {
            answerWithPDF(prompt, in: conversation)
            return
        }
        let question = PDFRequest.question(in: prompt)
        let turns = conversation.orderedMessages.map { ChatTurn(role: $0.role, text: $0.text) }
        let history = turns.map { ChatTurn(role: $0.role, text: $0.role == .assistant ? DeepText.digest($0.text) : $0.text) }
        let query = DeepIntent.contextual(question, history: turns)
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
        let looksFirst = !searchWeb && integration == nil && !readLibrary && !library.files.isEmpty && PDFRequest.detect(prompt) == nil && SearchIntent.looksInFilesFirst(question) && library.selected(for: prompt, previous: history.last { $0.role == .user }?.text).isEmpty
        let respond = { [weak self] (recalled: LocalLibrary.Reading?) in
            guard let self, self.reply?.token == token else { return }
            self.respond(to: message, prompt: prompt, question: question, query: query, turns: turns, history: history, in: conversation, token: token, asked: SendOptions(searchWeb: searchWeb, integration: integration, readLibrary: readLibrary), recalled: recalled)
        }
        guard looksFirst else {
            respond(nil)
            return
        }
        task = Task { [weak self, library] in
            let recalled = await library.recall(question, asked: false)
            if Task.isCancelled {
                self?.finishReply(token, in: conversation)
            } else {
                respond(recalled)
            }
        }
    }

    private func respond(to message: Message, prompt: String, question: String, query: String, turns: [ChatTurn], history: [ChatTurn], in conversation: Conversation, token: UUID, asked: SendOptions, recalled: LocalLibrary.Reading?) {
        let library = library
        let searchWeb = asked.searchWeb
        let integration = asked.integration
        let readLibrary = asked.readLibrary
        let mentionedFiles = library.mentions(in: prompt)
        let previous = history.last(where: { $0.role == .user })?.text
        let usesFiles = !mentionedFiles.isEmpty || !library.mentions(in: previous ?? "").isEmpty
        let searches = searchWeb || (recalled == nil && engine.supportsTools && Self.searchesAutomatically(query, integration: integration, readLibrary: readLibrary, usesFiles: usesFiles))
        let choosesWeb = integration?.id == Integration.exa.id
        let deep = recalled == nil && engine.supportsTools && (integration == nil || choosesWeb) && !readLibrary && !usesFiles ? Self.deepRequest(prompt, history: turns, searchWeb: searchWeb || choosesWeb) : nil
        let choice = integration ?? (searches ? .exa : nil)
        let connector = engine.supportsTools && deep == nil && choice?.id != Integration.exa.id ? choice?.connection.map { MCPConnector(connection: $0) } : nil
        var options = TextOptions(thinking: thinks && canThink)
        options.localDocuments = library.context(for: prompt, previous: previous)
        let followUp = usesFiles ? nil : NewsFeedTool.followUp(prompt, previous: previous)
        let readsNews = recalled == nil && choice == nil && !readLibrary && mentionedFiles.isEmpty && (followUp != nil || NewsFeedTool.requestsHeadlines(prompt))
        var refusal: String?
        if let deep {
            options.deep = deep
        } else if engine.supportsTools {
            if let native = choice?.nativeTool {
                options.tools = [native]
            } else if readsNews {
                options.tools = [NewsFeedTool(language: followUp == nil ? nil : previous.map(WikipediaSearchTool.language), search: NewsSearch.automatic)]
                options.directSearch = followUp ?? question
            } else if connector == nil, !readLibrary, mentionedFiles.isEmpty {
                let wanted = ToolRouter.tools(for: prompt)
                options.tools = AccessSwitches.offered(wanted)
                refusal = AccessSwitches.refused(wanted).map(AccessSwitches.refusal)
            }
            if choice?.id == Integration.exa.id {
                options.directSearch = query
                options.tools += NewsFeedTool.asksNews(query) ? [NewsFeedTool(search: NewsSearch.live), WebLookupTool()] : [WebLookupTool(), WikipediaSearchTool()]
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
        let recalls = readLibrary && mentionedFiles.isEmpty || deep == nil && choice == nil && !readsNews && !usesFiles && options.tools.isEmpty
        task = Task { [weak self, engine] in
            defer {
                if let connector { Task { await connector.close() } }
            }
            do {
                var requestOptions = options
                let found = await library.passages(for: prompt, previous: previous)
                if let found { requestOptions.localDocuments = found.context }
                var recalled = recalled
                if recalled == nil, found == nil, recalls { recalled = await library.recall(question, asked: readLibrary) }
                if let recalled { requestOptions.localDocuments = recalled.context }
                let places = found?.places ?? recalled?.places ?? []
                if self?.reply?.token == token { self?.place = places.first }
                let maySearch = maySearch && recalled == nil
                if let connector {
                    if requestOptions.directSearch != nil {
                        requestOptions.tools += (try? await connector.tools(for: query)) ?? []
                    } else {
                        requestOptions.tools += try await connector.tools(for: query)
                    }
                }
                try Task.checkCancellation()
                var held: String?
                let stream = engine.reply(to: question, in: conversation.id, history: history, options: requestOptions)
                for try await text in stream {
                    guard let self, self.reply?.token == token else { return }
                    if maySearch, self.streamingText.isEmpty, SearchIntent.saysNoAccess(text) {
                        self.sendOptions[message.id] = SendOptions(searchWeb: true)
                        self.dropReply()
                        self.regenerate()
                        return
                    }
                    self.liveMetrics?.received(text)
                    held = maySearch && text.count < SearchIntent.settledCharacters ? text : nil
                    if held != nil { continue }
                    if self.phase == .thinking { self.phase = .streaming }
                    self.readiness = .ready
                    self.streamingText = text
                }
                if let held, let self, self.reply?.token == token { self.streamingText = held }
                let message = self?.finishReply(token, in: conversation, completed: !Task.isCancelled)
                if let message, !places.isEmpty { self?.markSource(of: message, in: conversation, question: question, places: places, library: library) }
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

    @discardableResult
    func makePDF(of message: Message) throws -> LibraryFile {
        if let file = pdf(of: message) { return file }
        let source = pdfSource(of: message)
        let file = try pdf(of: source) ?? library.add(pdfImport(of: source))
        source.pdfID = file.id
        message.pdfID = file.id
        try context?.save()
        return file
    }

    func pdf(of message: Message) -> LibraryFile? {
        message.pdfID.flatMap { id in library.files.first { $0.id == id } }
    }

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

    nonisolated static func deepRequest(_ prompt: String, history: [ChatTurn], searchWeb: Bool, defaults: UserDefaults = .standard) -> DeepRequest? {
        let autoSearch = searchesOnItsOwn(defaults: defaults)
        if let request = DeepIntent.request(prompt, history: history, autoSearch: autoSearch, forceSearch: searchWeb) { return request }
        guard case .topic(let topic) = PDFRequest.detect(prompt) else { return nil }
        return DeepRequest(kind: .topic, question: topic, language: DeepLanguage.code(of: prompt, history: []), searches: searchWeb || (autoSearch && DeepIntent.mayLeave(topic)), extended: true)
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

    private func prompt(for message: Message) -> Message? {
        message.conversation?.orderedMessages.last { $0.role == .user && $0.createdAt <= message.createdAt }
    }

    private func pdfSource(of message: Message) -> Message {
        guard let prompt = prompt(for: message), PDFRequest.detect(prompt.text) == .previous else { return message }
        return lastAnswer(before: prompt) ?? message
    }

    private func lastAnswer(before message: Message) -> Message? {
        message.conversation?.orderedMessages.last { answer in
            guard answer.role == .assistant, answer.createdAt < message.createdAt, let prompt = prompt(for: answer) else { return false }
            return PDFRequest.detect(prompt.text) != .previous
        }
    }

    private func pdfImport(of message: Message) -> LibraryImport {
        let prompt = prompt(for: message).map { DeepIntent.subject(of: PDFRequest.question(in: $0.text)) }
        let title = ArticlePDF.title(in: message.text) ?? ArticlePDF.title(from: prompt ?? message.conversation?.title ?? "")
        let names = Set(library.files.map { $0.name.lowercased() })
        return LibraryImport(
            name: ArticlePDF.fileName(for: title) { names.contains($0.lowercased()) },
            data: ArticlePDF.data(title: title, markdown: message.text, date: message.createdAt),
            text: String(ArticlePDF.plainText(title: title, markdown: message.text).prefix(100_000))
        )
    }

    private func answerWithPDF(_ prompt: String, in conversation: Conversation) {
        let request = Message(role: .user, text: prompt)
        append(request, to: conversation)
        draft = ""
        engine.forget(conversation.id)
        guard let source = lastAnswer(before: request) else {
            append(Message(role: .assistant, text: String(localized: "There is no answer to put in a PDF yet. Ask me for a topic, for example “Make a PDF about black holes”.")), to: conversation)
            completedReplies += 1
            return
        }
        do {
            let file = try makePDF(of: source)
            let reply = Message(role: .assistant, text: String(localized: "Your PDF is ready. It is also in your files."))
            reply.pdfID = file.id
            append(reply, to: conversation)
        } catch {
            append(Message(role: .assistant, text: String(localized: "I couldn't make the PDF. \(error.localizedDescription)")), to: conversation)
        }
        completedReplies += 1
    }

    private func makeRequestedPDF(of message: Message) {
        guard let prompt = prompt(for: message), case .topic = PDFRequest.detect(prompt.text),
              !PDFRequest.isRefusal(message.text), !engine.isNotice(message.text) else { return }
        do {
            try makePDF(of: message)
        } catch {
            pdfFailure = error.localizedDescription
        }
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

    private func markSource(of message: Message, in conversation: Conversation, question: String, places: [DocumentPlace], library: LocalLibrary) {
        let id = message.id
        let answer = message.text
        Task { [weak self] in
            guard let place = await library.evidence(for: answer, question: question, in: places), conversation.modelContext != nil, let message = conversation.messages.first(where: { $0.id == id }) else { return }
            message.place = place
            try? self?.context?.save()
        }
    }

    @discardableResult
    private func finishReply(_ token: UUID, in conversation: Conversation, fallback: String? = nil, completed: Bool = false) -> Message? {
        guard reply?.token == token else { return nil }
        var added: Message?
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
            added = message
            if completed { makeRequestedPDF(of: message) }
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
        return added
    }
}
