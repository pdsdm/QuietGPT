import Foundation
import os

nonisolated struct DeepWriter: Sendable {
    typealias Pass = @Sendable (DeepPass, @escaping @Sendable (String) -> Void) async throws -> String

    let research: DeepResearch
    let now: Date
    let calendar: Calendar
    let pass: Pass
    let onStep: @Sendable (ToolActivity) -> Void

    private struct Draft {
        var parts: [String] = []
        var said: [Set<String>] = []
        var used: Set<String> = []
        var urls: [URL] = []

        var text: String { parts.joined(separator: "\n\n") }

        mutating func cite(_ found: [URL]) {
            for url in found where !urls.contains(url) { urls.append(url) }
        }
    }

    static let minimumWords = 45
    static let thinPage = 1500
    static let usualStories = 5
    static let newsWords = 1200
    static let sectionSearches = 2
    static let briefSourceCount = 3
    static let briefStories = 4
    static let briefMinimum = 20
    static let explainMinimum = 40
    static let chartChecks = 15
    static let requestedChartChecks = 120
    static let recentSeconds = 45.0 * 86_400

    func answer(_ request: DeepRequest, yield: @escaping @Sendable (String) -> Void) async throws -> String {
        let request = await spelled(request)
        guard request.extended else { return try await brief(request, yield: yield) }
        if request.kind == .news, let text = try await news(request, yield: yield) { return text }
        return try await topic(request, yield: yield)
    }

    private func brief(_ request: DeepRequest, yield: @escaping @Sendable (String) -> Void) async throws -> String {
        var stories = DeepStories()
        if request.kind == .news {
            stories = request.stories.isEmpty ? await research.stories(request.question, request.language, now) : DeepStories(stories: request.stories)
            try Task.checkCancellation()
            if !stories.stories.isEmpty {
                onStep(ToolActivity(tool: NewsFeedTool.toolName, summary: String(localized: "Read \(stories.stories.count) headlines"), ok: true))
            }
            let subject = NewsFeedTool.topics(in: NewsWindow.read(request.question, now: now, calendar: calendar).topicText)
            let asksList = subject.isEmpty || !stories.onTopic || NewsFeedTool.requestedCount(in: request.question) != NewsFeedTool.defaultCount
            if request.told.isEmpty, asksList, !stories.stories.isEmpty { return headlines(stories, request) }
        }
        let isNews = !stories.stories.isEmpty
        let searching = Task { [stories] in isNews ? await storySources(stories.stories, request) : await briefSources(request) }
        defer { searching.cancel() }
        let isStatistic = request.quick && WorldBank.plan(for: request.question, now: now) != nil
        let drawsFirst = (request.chart || isStatistic) && !DeepIntent.asksReason(request.question)
        if drawsFirst, let text = await officialChart(request, opens: request.chart) {
            yield(text)
            return text
        }
        let sources = await searching.value
        try Task.checkCancellation()
        if isNews, sources.isEmpty, request.told == request.question, let story = stories.stories.first {
            return DeepLanguage.unread(request.language) + "\n\n**[\(NewsFeedTool.plain(story.title))](\(CoreMLTextEngine.linkDestination(story.url)))**"
        }
        if request.searches, sources.isEmpty, !isNews, !request.chart, SearchIntent.needsToday(request.question), WorldBank.plan(for: request.question, now: now) == nil {
            return DeepLanguage.unsearched(request.language)
        }
        if request.searches, !isNews { report(sources, about: nil) }

        let page = OSAllocatedUnfairLock<WorldBank.Page?>(initialState: nil)
        let drawn = OSAllocatedUnfairLock<[String]?>(initialState: request.searches && !isNews ? nil : [])
        let charts = Task {
            guard request.searches, !isNews else { return }
            var blocks = await research.charts(request.question, request.language, sources)
            if blocks.isEmpty, request.chart, !drawsFirst, !Task.isCancelled, let found = await openChart(request) {
                page.withLock { $0 = found.page }
                blocks = [found.chart]
            }
            if blocks.isEmpty, request.chart, !Task.isCancelled {
                blocks = await research.charts(request.question, request.language, await research.read(sources.map(\.url)))
            }
            page.withLock { $0 = $0 ?? blocks.first.flatMap { WorldBank.page(for: $0, question: request.question, language: request.language) } }
            drawn.withLock { [blocks] in $0 = blocks }
        }
        defer { charts.cancel() }
        let checks = request.chart ? Self.requestedChartChecks : Self.chartChecks
        for _ in 0..<checks where drawn.withLock({ $0 == nil }) { try await Task.sleep(for: .milliseconds(100)) }

        var found = DeepText.passages(for: request.question, question: request.question, in: sources, used: [], limit: DeepPrompt.briefPassageLimit, prefersAmounts: SearchIntent.asksFigure(request.question))
        if isNews { found = (ToolHTTP.untrustedText(sources.map(dated).joined(separator: "\n\n"), limit: 3600), [], sources.map(\.url)) }
        let isArticle = !isNews && !request.chart && !sources.isEmpty && sources.allSatisfy { $0.host.hasSuffix("wikipedia.org") }
        if isArticle {
            let article = Encyclopedia.material(sources, question: request.question, limit: request.quick ? DeepPrompt.briefPassageLimit : DeepPrompt.passageLimit)
            found = (article.text, [], article.urls)
        }
        let facts = DeepCharts.facts(in: Array((drawn.withLock { $0 } ?? []).prefix(1)))
        let material = [facts, found.text].filter { !$0.isEmpty }.joined(separator: "\n\n")
        let prompt = isNews
            ? DeepPrompt.briefNews(request.question, material: material, told: request.told, language: request.language)
            : request.chart
            ? DeepPrompt.chart(request.question, material: material, hasChart: !facts.isEmpty, language: request.language)
            : request.quick
            ? DeepPrompt.fact(request.question, material: material, language: request.language)
            : explains(request)
            ? DeepPrompt.explain(request.question, material: material, told: request.told, language: request.language)
            : DeepPrompt.brief(request.question, material: material, told: request.told, language: request.language)
        var draft = Draft()
        let picture = (request.chart ? drawn.withLock { $0?.first } : nil).map { request.table ? DeepCharts.table($0, language: request.language) ?? $0 : $0 }
        if request.chart {
            draft.parts.append(picture ?? DeepLanguage.noChart(request.language))
        }
        if let missing = drawn.withLock({ $0?.first }).flatMap({ WorldBank.missingYear(in: request.question, chart: $0) }) {
            draft.parts.append(DeepLanguage.noYear(missing.asked, last: missing.last, request.language))
        }
        if !draft.parts.isEmpty { yield(draft.text) }
        let head = draft.text
        let written = try await writeBrief(prompt, material: material, request: request) { yield(head.isEmpty ? $0 : head + "\n\n" + $0) }
        guard written != nil || picture != nil else { throw TextEngineError.failed }
        if let written { draft.parts.append(written) }
        for _ in 0..<Self.chartChecks where drawn.withLock({ $0 == nil }) { try await Task.sleep(for: .milliseconds(100)) }
        let shown = drawn.withLock { $0?.first }
        if let page = page.withLock({ $0 }), shown != nil, !request.chart || picture != nil { draft.cite([page.url]) }
        draft.cite(found.urls)
        if let shown, !request.chart || picture != nil {
            if !request.chart { draft.parts.append(shown) }
            onStep(ToolActivity(tool: "chart", summary: String(localized: "Added \(1) charts"), ok: true))
        }
        if sources.isEmpty {
            draft.parts.append("*\(DeepLanguage.offline(request.language))*")
        } else if request.searches, research.isLimited() {
            draft.parts.append("*\(DeepLanguage.limited(request.language))*")
        }
        var titles = Dictionary(sources.map { ($0.url, $0.title) }, uniquingKeysWith: { first, _ in first })
        if let page = page.withLock({ $0 }) { titles[page.url] = page.title }
        return finished(draft, titles: titles, language: request.language)
    }

    private func officialChart(_ request: DeepRequest, opens: Bool) async -> String? {
        var block = await research.charts(request.question, request.language, []).first
        var page = block.flatMap { WorldBank.page(for: $0, question: request.question, language: request.language) }
        if block == nil, opens || DeepIntent.plain(request.question).contains("viv"), !Task.isCancelled, let found = await openChart(request) { (block, page) = (found.chart, found.page) }
        guard let block, let page, let summary = DeepSummary.text(block, language: request.language) else { return nil }
        onStep(ToolActivity(tool: "chart", summary: String(localized: "Added \(1) charts"), ok: true))
        var draft = Draft()
        if let missing = WorldBank.missingYear(in: request.question, chart: block) { draft.parts.append(DeepLanguage.noYear(missing.asked, last: missing.last, request.language)) }
        draft.parts.append(request.table ? DeepCharts.table(block, language: request.language) ?? block : block)
        draft.parts.append(summary)
        draft.cite([page.url])
        return finished(draft, titles: [page.url: page.title], language: request.language)
    }

    private func openChart(_ request: DeepRequest) async -> WorldInData.Found? {
        guard let load = research.load else { return nil }
        let data = WorldInData(fetch: load, ask: { prompt, tokens in
            let work = DeepPass(system: "You are a precise assistant. You write only what the user asks for.", prompt: prompt, maxTokens: tokens, exact: true)
            let raw = try? await steady(work) { _ in }
            return LFMPrompt.clean(raw ?? "", thinking: false, final: true)
        }, now: now)
        return await data.chart(for: request.question, language: request.language)
    }

    private func spelled(_ request: DeepRequest) async -> DeepRequest {
        guard request.rough else { return request }
        var fixed = request
        fixed.question = await Spelling.checked(request.question, language: request.language)
        return fixed
    }

    private func briefSources(_ request: DeepRequest) async -> [DeepSource] {
        guard request.searches else { return [] }
        let told = request.told
        func new(_ found: [DeepSource]) -> [DeepSource] { told.isEmpty ? found : found.filter { !told.contains(CoreMLTextEngine.linkDestination($0.url)) } }
        if request.reference || (research.isLimited() && !request.chart) {
            let articles = await articles(request)
            let fresh = new(articles)
            if !articles.isEmpty, !fresh.isEmpty || research.isLimited() { return fresh.isEmpty ? articles : fresh }
            if Task.isCancelled { return [] }
        }
        let isStatus = DeepIntent.asksStatus(request.question)
        var query = String(request.question.prefix(300)) + (request.told.isEmpty ? "" : ": details and background")
        let isFigure = request.chart || SearchIntent.asksFigure(request.question) || WorldBank.plan(for: request.question, now: now) != nil
        if isFigure, !isStatus { query += " \(calendar.component(.year, from: now))" }
        if isStatus {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: request.language)
            formatter.calendar = calendar
            formatter.timeZone = calendar.timeZone
            formatter.setLocalizedDateFormatFromTemplate("MMMMyyyy")
            query += " " + formatter.string(from: now)
        }
        var sources = await research.search(query, isStatus ? "The newest news articles about this, from the last weeks. Prefer quality press." : "Pages that answer this directly, with causes, figures, dates and names. Prefer encyclopedias, official sources and quality press.")
        if research.isLimited() {
            let wanted = DeepText.stems(request.question)
            sources.removeAll { DeepText.stems($0.title).isDisjoint(with: wanted) }
        }
        if isStatus, !isFigure {
            let recent = sources.filter { source in source.date.map { now.timeIntervalSince($0) < Self.recentSeconds } ?? false }
            if !recent.isEmpty { sources = recent.sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) } }
        }
        if !request.told.isEmpty {
            let fresh = sources.filter { !request.told.contains(CoreMLTextEngine.linkDestination($0.url)) }
            if !fresh.isEmpty { sources = fresh }
        }
        return Array(sources.prefix(Self.briefSourceCount))
    }

    private func articles(_ request: DeepRequest) async -> [DeepSource] {
        guard request.searches, let load = research.load else { return [] }
        let book = Encyclopedia(fetch: load, ask: { system, prompt, tokens in
            let raw = try? await steady(DeepPass(system: system, prompt: prompt, maxTokens: tokens, exact: true)) { _ in }
            return raw ?? ""
        })
        return await book.sources(for: request.question, language: request.language)
    }

    private func storySources(_ stories: [DeepStory], _ request: DeepRequest) async -> [DeepSource] {
        let chosen = Array(stories.prefix(Self.briefStories))
        let goesDeeper = !request.told.isEmpty
        let thin = chosen.filter { goesDeeper || $0.detail.count < 120 }.prefix(2).map(\.url)
        let pages = request.searches && !thin.isEmpty ? await research.read(thin) : []
        return chosen.compactMap { story in
            let page = pages.first { $0.url.host() == story.url.host() && $0.url.path() == story.url.path() }
            let text = page.map { DeepText.passages(for: story.title, question: story.title, in: [$0], used: [], limit: goesDeeper ? 1600 : 700, perSource: 6).text } ?? story.detail
            return text.isEmpty && goesDeeper ? nil : DeepSource(title: story.title, url: story.url, date: story.date, text: text)
        }
    }

    private func dated(_ source: DeepSource) -> String {
        let style = Date.FormatStyle(date: .long, time: .omitted, locale: Locale(identifier: "en_US"), calendar: calendar, timeZone: calendar.timeZone)
        return "Story: \(source.title)\(source.date.map { " (published \($0.formatted(style)))" } ?? "")\n\(source.text)"
    }

    private func headlines(_ stories: DeepStories, _ request: DeepRequest) -> String {
        let asked = NewsFeedTool.requestedCount(in: request.question)
        let count = asked == NewsFeedTool.defaultCount ? Self.usualStories : asked
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: request.language)
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.setLocalizedDateFormatFromTemplate("dMMMHHmm")
        let items = stories.stories.prefix(count).map { story in
            let host = (story.url.host() ?? "").replacingOccurrences(of: "www.", with: "")
            let line = [host, story.date.map(formatter.string(from:)) ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
            let detail = NewsFeedTool.plain(NewsFeedTool.shortened(DeepText.sentences(story.detail).first ?? "", limit: 180))
            return ["**[\(NewsFeedTool.plain(story.title))](\(CoreMLTextEngine.linkDestination(story.url)))**", detail, "*\(line)*"].filter { !$0.isEmpty }.joined(separator: "\n\n")
        }
        return ((stories.onTopic ? [] : [DeepLanguage.noNews(request.language)]) + items).joined(separator: "\n\n")
    }

    private func writeBrief(_ prompt: String, material: String, request: DeepRequest, yield: @escaping @Sendable (String) -> Void) async throws -> String? {
        let system = DeepPrompt.briefSystem(language: request.language, now: now, calendar: calendar)
        let limit = explains(request) ? 5 : 3
        var best = ""
        let live = DeepLiveText(language: request.language, yield: yield)
        for attempt in 0..<2 {
            live.begin(attempt: attempt)
            let words = attempt == 0 ? prompt : prompt + "\n\nWrite only in \(DeepLanguage.name(request.language))." + (request.quick ? " Start with the sentence in bold." : "")
            let raw = try await steady(DeepPass(system: system, prompt: words, maxTokens: request.quick ? DeepPrompt.factTokens : explains(request) ? DeepPrompt.explainTokens : DeepPrompt.briefTokens)) { text in
                let (prose, points) = DeepText.outline(LFMPrompt.clean(text, thinking: false, final: false), limit: limit, keepsLead: request.quick)
                live.show(DeepText.joined(prose: prose, points: points))
            }
            let clean = LFMPrompt.clean(raw, thinking: false, final: true)
            var (prose, points) = DeepText.outline(clean, limit: limit, keepsLead: request.quick)
            if points.count > 1, let last = points.last?.last, !".!?…)”\"".contains(last), points.dropLast().allSatisfy({ $0.hasSuffix(".") }) { points.removeLast() }
            let plain = DeepText.joined(prose: prose, points: points)
            prose = polished(prose, material: material, request: request, minimum: request.quick ? 1 : 5)
            if points.isEmpty, let last = prose.popLast() { prose.append(DeepText.ended(last)) }
            points = polished(points, material: material, request: request, minimum: 2)
            var said: [Set<String>] = []
            if !request.told.isEmpty { _ = DeepText.withoutRepeats(request.told, earlier: &said) }
            let fresh = { (parts: [String]) in parts.compactMap { part -> String? in
                let text = DeepText.withoutRepeats(part, earlier: &said)
                return text.isEmpty ? nil : text
            } }
            let text = DeepText.withLocalNumbers(DeepText.joined(prose: fresh(prose).map(DeepText.evenBold).filter { $0.contains(where: { $0.isLetter || $0.isNumber }) }.map(DeepText.tightBold), points: fresh(points).map(DeepText.evenBold)), language: request.language)
            guard !TextLanguage.differs(plain, from: request.language) else { continue }
            if DeepText.words(text) > DeepText.words(best) { best = text }
            if request.quick ? !prose.isEmpty : DeepText.words(best) >= (explains(request) && !material.isEmpty ? Self.explainMinimum : Self.briefMinimum) { break }
        }
        return best.isEmpty ? nil : best
    }

    private func explains(_ request: DeepRequest) -> Bool {
        request.kind == .topic && !request.chart && !request.quick && !SearchIntent.asksFigure(request.question) && WorldBank.plan(for: request.question, now: now) == nil
    }

    private func polished(_ parts: [String], material: String, request: DeepRequest, minimum: Int) -> [String] {
        let strict = (request.kind == .news || request.reference) && !TextLanguage.differs(material, from: request.language)
        let facts = DeepFacts(material: material + (request.reference ? "\n" + request.question : ""), strict: strict, now: now, calendar: calendar)
        let open = DeepFacts(material: material, strict: false, now: now, calendar: calendar)
        return parts.enumerated().compactMap { index, part in
            var text = DeepText.withoutTalk(part)
            if material.isEmpty { text = DeepFacts.withoutGuesses(text) }
            let isLead = index == 0 && part.hasPrefix("**") && request.kind == .topic
            let isKnown = isLead && !SearchIntent.needsToday(request.question) && facts.strangers(in: part) == 0
            let leads = strict && request.reference && isLead && facts.strangers(in: part) <= 1
            if !material.isEmpty { text = (leads ? open : facts).checked(checked(text, material: material, question: request.question, claims: !isKnown), minimum: minimum) }
            return text.isEmpty ? nil : text
        }
    }

    private func topic(_ request: DeepRequest, yield: @escaping @Sendable (String) -> Void) async throws -> String {
        var draft = Draft()
        let startsLimited = request.searches && research.isLimited()
        var sources = startsLimited ? await articles(request) : []
        if request.searches, sources.isEmpty { sources = await research.search(request.question, "Pages that explain this in depth, with causes, figures, dates and names. Prefer encyclopedias, official sources and quality press.") }
        try Task.checkCancellation()
        if !startsLimited, research.isLimited() {
            let articles = await articles(request)
            if !articles.isEmpty { sources = articles }
        }
        if research.isLimited(), sources.contains(where: { !$0.host.hasSuffix("wikipedia.org") }) {
            let wanted = DeepText.stems(request.question)
            sources.removeAll { DeepText.stems($0.title).isDisjoint(with: wanted) }
            if let best = sources.map({ DeepText.stems($0.title).intersection(wanted).count }).max() {
                sources.removeAll { DeepText.stems($0.title).intersection(wanted).count < best }
            }
        }
        if request.searches { report(sources, about: nil) }
        let drawn = OSAllocatedUnfairLock(initialState: [String]())
        let facts = OSAllocatedUnfairLock<String?>(initialState: nil)
        let reading = Task { [sources] in request.searches && !research.isLimited() ? await research.read(sources.prefix(4).map(\.url)) : [] }
        defer { reading.cancel() }
        let charts = Task { [sources] in
            defer { facts.withLock { $0 = $0 ?? "" } }
            guard request.searches else { return }
            let pages = await reading.value
            guard !Task.isCancelled else { return }
            let blocks = await research.charts(request.question, request.language, pages + sources)
            drawn.withLock { $0 = blocks }
            facts.withLock { $0 = DeepCharts.facts(in: blocks) }
            if !blocks.isEmpty { onStep(ToolActivity(tool: "chart", summary: String(localized: "Added \(blocks.count) charts"), ok: true)) }
        }
        defer { charts.cancel() }

        for _ in 0..<40 where facts.withLock({ $0 == nil }) { try await Task.sleep(for: .milliseconds(100)) }
        func withFacts(_ text: String) -> String {
            [facts.withLock { $0 } ?? "", text].filter { !$0.isEmpty }.joined(separator: "\n\n")
        }
        var first = DeepText.passages(for: request.question, question: request.question, in: sources, used: [], limit: DeepPrompt.passageLimit)
        first.text = withFacts(first.text)
        if let opening = try await write(DeepPrompt.opening(request.question, material: first.text, language: request.language), tokens: DeepPrompt.openingTokens, minimum: 15, material: first.text, title: "", request: request, draft: &draft, yield: yield) {
            draft.parts.append(opening)
            draft.cite(first.urls)
            yield(draft.text)
        }
        place(drawn, in: &draft, yield: yield)

        let isThin = !sources.isEmpty && Set(sources.map(\.host)).count == 1
        let count = isThin ? 3 : sources.isEmpty ? 4 : 5
        let titles = try await outline(request, sources: sources, count: count)
        let pages = await reading.value
        sources = pages + sources.filter { source in !pages.contains { $0.url == source.url } }
        let weakest = Set(titles.indices.sorted { DeepText.coverage(of: titles[$0], in: sources) < DeepText.coverage(of: titles[$1], in: sources) }.prefix(Self.sectionSearches))
        func search(for index: Int) -> Task<[DeepSource], Never> {
            weakest.contains(index) ? extra(titles[index], request) : Task { [] }
        }
        var next = search(for: 0)
        defer { next.cancel() }
        for (index, title) in titles.enumerated() {
            var fresh = await next.value
            if research.isLimited() { fresh.removeAll { DeepText.stems($0.title).isDisjoint(with: DeepText.stems(request.question)) } }
            try Task.checkCancellation()
            if !fresh.isEmpty { report(fresh, about: title) }
            if index + 1 < titles.count { next = search(for: index + 1) }
            let known = Set(sources.map(\.url))
            let pool = fresh + sources
            var found = DeepText.passages(for: title, question: request.question, in: pool, used: draft.used, limit: DeepPrompt.passageLimit)
            found.text = withFacts(found.text)
            sources += fresh.filter { !known.contains($0.url) }
            let others = titles.enumerated().filter { $0.offset != index }.map(\.element)
            let prompt = DeepPrompt.section(title, question: request.question, others: others, material: found.text, language: request.language)
            guard let body = try await write(prompt, tokens: DeepPrompt.reportTokens, minimum: Self.minimumWords, material: found.text, title: title, heading: "## \(title)", request: request, draft: &draft, yield: yield) else {
                yield(draft.text)
                continue
            }
            draft.parts += ["## \(title)", body]
            draft.used.formUnion(found.keys)
            draft.cite(found.urls)
            place(drawn, in: &draft, yield: yield)
            yield(draft.text)
        }
        await charts.value
        while place(drawn, in: &draft, yield: yield) {}
        guard !draft.parts.isEmpty else { throw TextEngineError.failed }
        if sources.isEmpty {
            draft.parts.append("*\(DeepLanguage.offline(request.language))*")
        } else if request.searches, research.isLimited() {
            draft.parts.append("*\(DeepLanguage.limited(request.language))*")
        }
        return finished(draft, titles: Dictionary(sources.map { ($0.url, $0.title) }, uniquingKeysWith: { first, _ in first }), language: request.language)
    }

    private func news(_ request: DeepRequest, yield: @escaping @Sendable (String) -> Void) async throws -> String? {
        let goesDeeper = !request.stories.isEmpty
        let found = goesDeeper ? DeepStories(stories: Array(request.stories.prefix(3))) : await research.stories(request.question, request.language, now)
        try Task.checkCancellation()
        guard !found.stories.isEmpty else { return nil }
        onStep(ToolActivity(tool: NewsFeedTool.toolName, summary: String(localized: "Read \(found.stories.count) headlines"), ok: true))
        var draft = Draft()
        if !found.onTopic {
            draft.parts.append(DeepLanguage.noNews(request.language))
            yield(draft.text)
        }
        let articles = Task { request.searches ? await research.read(found.stories.map(\.url)) : [] }
        defer { articles.cancel() }
        if goesDeeper { _ = DeepText.withoutRepeats(request.told, earlier: &draft.said) }
        var titles: [URL: String] = [:]
        let pages = await articles.value
        func page(of story: DeepStory) -> DeepSource? {
            pages.first { $0.url.host() == story.url.host() && $0.url.path() == story.url.path() }
        }
        let thin = found.stories.indices.filter { goesDeeper || (page(of: found.stories[$0])?.text.count ?? 0) < Self.thinPage }.prefix(goesDeeper ? 3 : 2)
        func background(_ index: Int) -> Task<[DeepSource], Never> {
            thin.contains(index) ? extra(found.stories[index].title + (goesDeeper ? " background" : ""), request, joined: false) : Task { [] }
        }
        var next = background(0)
        defer { next.cancel() }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: request.language)
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.setLocalizedDateFormatFromTemplate("dMMMMHHmm")
        let dayFormatter = DateFormatter()
        dayFormatter.locale = formatter.locale
        dayFormatter.calendar = calendar
        dayFormatter.timeZone = calendar.timeZone
        dayFormatter.setLocalizedDateFormatFromTemplate("EEEEdMMMMyyyy")
        for (index, story) in found.stories.enumerated() {
            if index >= Self.usualStories, found.stories.count == DeepNews.defaultCount, DeepText.words(draft.text) >= Self.newsWords { break }
            let around = await next.value
            try Task.checkCancellation()
            if index + 1 < found.stories.count { next = background(index + 1) }
            let own = page(of: story).map { [$0] } ?? []
            let related = around.filter { source in source.url != story.url && Self.isRelated(source, to: story) }
            if !own.isEmpty || !related.isEmpty { report(own + related, about: story.title) }
            let pool = own + related.prefix(3)
            for source in pool { titles[source.url] = source.title }
            titles[story.url] = story.title
            var material = DeepText.passages(for: story.title, question: story.title, in: Array(pool), used: [], limit: DeepPrompt.passageLimit, perSource: own.isEmpty ? 4 : 9)
            if material.text.count < 200, story.detail.count >= 60 { material.text = ToolHTTP.untrustedText(story.detail, limit: 900) }
            let date = story.date.map(formatter.string(from:)) ?? ""
            let day = story.date.map(dayFormatter.string(from:)) ?? ""
            let publisher = (story.url.host() ?? "").replacingOccurrences(of: "www.", with: "")
            let heading = "## [\(NewsFeedTool.plain(story.title))](\(CoreMLTextEngine.linkDestination(story.url)))\n\n*\([publisher, date].filter { !$0.isEmpty }.joined(separator: " · "))*"
            var body: String?
            if material.text.count >= 200 {
                let prompt = goesDeeper ? DeepPrompt.deeper(story.title, material: material.text, language: request.language) : DeepPrompt.story(story.title, date: day, material: material.text, language: request.language)
                body = try await write(prompt, tokens: DeepPrompt.sectionTokens, minimum: DeepPrompt.storySize(material.text).minimum, material: material.text + "\n" + story.title + "\n" + publisher + "\n" + day, title: story.title, heading: heading, request: request, draft: &draft, yield: yield)
            }
            draft.parts.append(heading)
            if let body {
                draft.parts.append(body)
                draft.cite(material.urls)
            } else if !story.detail.isEmpty {
                draft.parts.append(NewsFeedTool.plain(story.detail))
            }
            draft.cite([story.url])
            yield(draft.text)
        }
        return finished(draft, titles: titles, language: request.language)
    }

    private static func isRelated(_ source: DeepSource, to story: DeepStory) -> Bool {
        let wanted = DeepText.stems(story.title)
        guard !wanted.isEmpty else { return false }
        if let left = source.date, let right = story.date, abs(left.timeIntervalSince(right)) > 120 * 86_400 { return false }
        return DeepText.stems(source.title + " " + source.text.prefix(1500)).intersection(wanted).count * 2 >= wanted.count
    }

    private func outline(_ request: DeepRequest, sources: [DeepSource], count: Int) async throws -> [String] {
        let material = DeepText.passages(for: request.question, question: request.question, in: sources, used: [], limit: 2600, perSource: 2).text
        let prompt = DeepPrompt.outline(request.question, material: material, language: request.language, count: count, avoiding: request.covered)
        let raw = try await steady(DeepPass(system: DeepPrompt.system(language: request.language, now: now, calendar: calendar), prompt: prompt, maxTokens: DeepPrompt.outlineTokens)) { _ in }
        var titles = DeepPrompt.titles(in: raw, count: count, avoiding: request.covered, question: request.question)
        if titles.count < 3 {
            let known = Set((request.covered + titles).map { $0.lowercased() })
            titles += DeepLanguage.sections(request.language).filter { !known.contains($0.lowercased()) }.prefix(count - titles.count)
        }
        return titles
    }

    private func write(_ prompt: String, tokens: Int, minimum: Int, material: String, title: String, heading: String? = nil, request: DeepRequest, draft: inout Draft, yield: @escaping @Sendable (String) -> Void) async throws -> String? {
        let head = [draft.text, heading ?? ""].filter { !$0.isEmpty }.joined(separator: "\n\n")
        if heading != nil { yield(head) }
        let system = DeepPrompt.system(language: request.language, now: now, calendar: calendar)
        var best: (text: String, said: [Set<String>])?
        let live = DeepLiveText(language: request.language) { yield(head.isEmpty ? $0 : head + "\n\n" + $0) }
        for attempt in 0..<2 {
            live.begin(attempt: attempt)
            let words = attempt == 0 ? prompt : prompt + "\n\nWrite only in \(DeepLanguage.name(request.language))."
            let raw = try await steady(DeepPass(system: system, prompt: words, maxTokens: tokens)) { text in
                live.show(DeepText.prose(LFMPrompt.clean(text, thinking: false, final: false)))
            }
            var said = draft.said
            var text = DeepText.withoutTitle(DeepText.prose(LFMPrompt.clean(raw, thinking: false, final: true)), title)
            let original = text
            text = DeepText.withoutTalk(DeepText.ended(text))
            if !material.isEmpty {
                text = checked(text, material: material, question: request.question)
                let strict = !TextLanguage.differs(material, from: request.language)
                text = DeepFacts(material: material, strict: strict, now: now, calendar: calendar).checked(text)
            }
            text = DeepText.withoutOrphans(DeepText.withoutRepeats(text, earlier: &said), original: original)
            let isRight = !TextLanguage.differs(text, from: request.language)
            if isRight, DeepText.words(text) > best.map({ DeepText.words($0.text) }) ?? 0 { best = (text, said) }
            if isRight, DeepText.words(text) >= minimum { break }
        }
        guard let best, DeepText.words(best.text) >= min(minimum, 20) else { return nil }
        draft.said = best.said
        return best.text
    }

    private func checked(_ text: String, material: String, question: String, claims: Bool = true) -> String {
        let whole = SourceCheck(sources: material, question: question, now: now, calendar: calendar)
        let check = claims ? whole : whole.withoutClaims()
        return text.components(separatedBy: "\n\n").compactMap { paragraph in
            let result = check.checked(paragraph)
            return result.count > paragraph.count ? nil : result
        }.joined(separator: "\n\n")
    }

    private func steady(_ work: DeepPass, progress: @escaping @Sendable (String) -> Void) async throws -> String {
        for _ in 0..<8 {
            try Task.checkCancellation()
            do {
                return try await pass(work, progress)
            } catch DeepError.paused {
                continue
            }
        }
        throw DeepError.paused
    }

    private func extra(_ title: String, _ request: DeepRequest, joined: Bool = true) -> Task<[DeepSource], Never> {
        Task {
            guard request.searches, !research.isLimited() else { return [] }
            let query = joined ? "\(request.question.prefix(240)): \(title)" : title
            return await research.search(query, "Pages with facts, figures, reasons and background about exactly this. Prefer quality press, encyclopedias and official sources.")
        }
    }

    private func report(_ sources: [DeepSource], about title: String?) {
        guard !sources.isEmpty else {
            onStep(ToolActivity(tool: "web_search", summary: research.isLimited() ? String(localized: "Search limit reached") : String(localized: "No sources found"), ok: false))
            return
        }
        let count = Set(sources.map(\.host)).count
        let summary = title.map { String(localized: "\(count) sources: \($0)") } ?? String(localized: "Read \(count) sources")
        onStep(ToolActivity(tool: "web_search", summary: summary, ok: true))
    }

    @discardableResult
    private func place(_ drawn: OSAllocatedUnfairLock<[String]>, in draft: inout Draft, yield: @Sendable (String) -> Void) -> Bool {
        guard let picture = drawn.withLock({ $0.isEmpty ? nil : $0.removeFirst() }) else { return false }
        draft.parts.append(picture)
        yield(draft.text)
        return true
    }

    private func finished(_ draft: Draft, titles: [URL: String], language: String) -> String {
        var hosts: [String: Int] = [:]
        let links = draft.urls.compactMap { url -> String? in
            let host = (url.host() ?? "").replacingOccurrences(of: "www.", with: "")
            hosts[host, default: 0] += 1
            guard hosts[host, default: 0] <= 2 else { return nil }
            let title = NewsFeedTool.plain(NewsFeedTool.shortened(titles[url] ?? host, limit: 80))
            return "[\(title)](\(CoreMLTextEngine.linkDestination(url))) · \(host)"
        }.prefix(8)
        guard !links.isEmpty else { return draft.text }
        let list = links.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n")
        return draft.text + "\n\n### \(DeepLanguage.sources(language))\n\n" + list
    }
}
