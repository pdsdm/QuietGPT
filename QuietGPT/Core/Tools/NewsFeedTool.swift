import Foundation

nonisolated struct NewsFeedTool: AssistantTool {
    static let toolName = "news_headlines"
    let name = Self.toolName
    let description = "Read today's headlines from public news feeds."
    let parameters = [ToolParameter(name: "query", type: "string", description: "The topic of the news.")]
    let tier = ToolTier.internet

    struct Headline: Equatable, Sendable {
        var title = ""
        var link = ""
        var detail = ""
        var date: Date?
    }

    private static let feeds: [String: [String]] = [
        "es": ["https://feeds.elpais.com/mrss-s/pages/ep/site/elpais.com/portada", "https://e00-elmundo.uecdn.es/elmundo/rss/portada.xml", "https://feeds.bbci.co.uk/mundo/rss.xml", "https://rss.dw.com/xml/rss-sp-all"],
        "en": ["https://feeds.bbci.co.uk/news/rss.xml", "https://feeds.bbci.co.uk/news/technology/rss.xml", "https://rss.dw.com/xml/rss-en-all"],
        "fr": ["https://www.franceinfo.fr/titres.rss", "https://www.france24.com/fr/rss"],
        "de": ["https://www.tagesschau.de/infoservices/alle-meldungen-100~rss2.xml"],
    ]
    private static let sections: [(words: Set<String>, feeds: [String: [String]])] = [
        (["espana", "espanya", "espanolas", "espanoles", "nacional", "nacionales"], [
            "es": ["https://e00-elmundo.uecdn.es/elmundo/rss/espana.xml", "https://feeds.elpais.com/mrss-s/pages/ep/site/elpais.com/section/espana/portada"],
        ]),
        (["tecnologia", "tecnologicas", "tecnologiques", "tecnologico", "tech", "technology"], [
            "es": ["https://www.xataka.com/feedburner.xml", "https://feeds.elpais.com/mrss-s/pages/ep/site/elpais.com/section/tecnologia/portada"],
            "en": ["https://feeds.arstechnica.com/arstechnica/index", "https://feeds.bbci.co.uk/news/technology/rss.xml"],
        ]),
    ]
    private static let headlineWords = #"\b(noticia|noticias|titulares|news|headlines|noticies|titulars|nouvelles|actualites|nachrichten|schlagzeilen)\b|\b(what s|what is|whats) (happening|going on|new)\b.*\b(today|now|this week)\b|\bque (esta )?pasa(ndo)?\b.*\b(hoy|ahora|esta semana)\b|\bque ha pasado hoy\b|\bque (esta )?passa(nt)?\b.*\b(avui|ara|aquesta setmana)\b|\bponme al dia\b|\bposa m al dia\b|\bcatch me up\b"#
    private static let otherUse = #"\b(write|rewrite|draft|compose|translate|escribe|escribeme|redacta|reescribe|traduce|escriu|redacta|tradueix|how (do|does|to|can|did)|why|explain|history of|como|por que|explica|explicame|historia de|per que|newspaper|poem|poema|ideas|(have|got|some|the) news that|i (have|got|ve got) (some |great |big )?news|tengo (una |unas )?noticias?|tinc (una |unes )?notici(a|es))\b"#
    private static let followUpStart = #"^\W*(ok(ay)?|vale|now|ahora|ara)?\W*(and|y|i|et|und|what about|how about|que tal|now|ahora|ara)( (in|from|about|for|of|at|en|de|del|desde|sobre|a|sur|aus|uber))*\s+"#
    private static let personalNews = #"\b(my|mi|mis|meu|meva|meus|meves|bad news|good news|fake news|malas noticias|buenas noticias|noticias falsas|males noticies|bones noticies)\b"#
    private static let newsWords = #"\b(noticia|noticias|novedades|titulares|actualidad|que ha pasado|que pasa hoy|news|headlines|what happened today|noticies|titulars|novetats|actualites|nouvelles|infos|nachrichten|schlagzeilen)\b"#

    static let defaultCount = 6
    static let maximumCount = 10
    private static let enough = 4
    private static let numberWords = ["one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10, "una": 1, "dos": 2, "tres": 3, "cuatro": 4, "cinco": 5, "seis": 6, "siete": 7, "ocho": 8, "nueve": 9, "diez": 10]
    private static let countNumber = #"(\d{1,3}|two|three|four|five|six|seven|eight|nine|ten|dos|tres|cuatro|cinco|seis|siete|ocho|nueve|diez)"#
    private static let countRequest = #"\btop \#(countNumber)\b|\b\#(countNumber)(?: (?!de\b|del\b|of\b)[a-z]+){0,2} (?:noticias|titulares|news|headlines|noticies|titulars)\b"#

    private let count: Int?
    private let language: String?
    private let search: NewsSearch.Search?
    private let fetch: @Sendable (URLRequest) async throws -> (Data, URLResponse)

    init(count: Int? = nil, language: String? = nil, search: NewsSearch.Search? = nil, fetch: @escaping @Sendable (URLRequest) async throws -> (Data, URLResponse) = { try await ToolHTTP.load($0) }) {
        self.count = count
        self.language = language
        self.search = search
        self.fetch = fetch
    }

    static func requestedCount(in query: String) -> Int {
        let text = ToolRouter.normalized(query)
        guard let expression = try? NSRegularExpression(pattern: countRequest),
              let match = expression.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = (1..<match.numberOfRanges).lazy.compactMap({ Range(match.range(at: $0), in: text) }).first,
              let number = Int(text[range]) ?? numberWords[String(text[range])]
        else { return defaultCount }
        return min(max(number, 1), maximumCount)
    }

    static func asksNews(_ prompt: String) -> Bool {
        ToolRouter.normalized(prompt).range(of: newsWords, options: .regularExpression) != nil
    }

    static func requestsHeadlines(_ prompt: String) -> Bool {
        let text = ToolRouter.normalized(prompt)
        guard text.count <= 160, !ToolRouter.needsTools(prompt) else { return false }
        func has(_ pattern: String) -> Bool { text.range(of: pattern, options: .regularExpression) != nil }
        return !has(personalNews) && !has(otherUse) && has(headlineWords)
    }

    static func followUp(_ prompt: String, previous: String?) -> String? {
        guard let previous, requestsHeadlines(previous), prompt.count <= 60, !ToolRouter.needsTools(prompt) else { return nil }
        let text = prompt.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        guard let start = text.range(of: followUpStart, options: [.regularExpression, .caseInsensitive]) else { return nil }
        let subject = text[start.upperBound...]
        guard !subject.isEmpty, subject.split(separator: " ").count <= 4, ToolRouter.normalized(String(subject)).range(of: personalNews, options: .regularExpression) == nil else { return nil }
        return "news: \(subject)"
    }

    static func selection(for query: String, language: String) -> (feeds: [String], topics: [String], section: Bool) {
        let topics = topics(in: query)
        let code = language == "ca" ? "es" : language
        if let section = sections.first(where: { !$0.words.isDisjoint(with: topics) }), let feeds = section.feeds[code] {
            return (feeds, topics.filter { !section.words.contains($0) && $0 != "sector" }, true)
        }
        return (feeds[code] ?? feeds["en"] ?? [], topics, false)
    }

    func step(_ arguments: [String: String], context: ToolContext) async -> ToolStep {
        let query = arguments["query"] ?? ""
        let proposal = ToolProposal(tool: name, title: String(localized: "Read news headlines"), lines: [search == nil ? String(localized: "Your question is not sent. The app reads public news feeds.") : String(localized: "The app reads public news feeds. It can send the topic to web search services.")])
        return .proposal(proposal) {
            await read(query, now: context.now)
        }
    }

    private func read(_ query: String, now: Date) async -> ToolResult {
        let language = language ?? WikipediaSearchTool.language(of: query)
        let count = min(max(count ?? Self.requestedCount(in: query), 1), Self.maximumCount)
        let (feeds, topics, section) = Self.selection(for: query, language: language)
        let found = await Self.load(feeds, fetch: fetch)
        let recent = found.map { list in
            list.filter { headline in headline.date.map { now.timeIntervalSince($0) < 3 * 86400 } ?? false }
        }
        let all = recent.flatMap(\.self)
        var matches = all.filter { Self.matches($0, topics: topics) }.sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
        if !topics.isEmpty, Self.unique(matches).count < min(count, Self.enough), let search {
            let web = await search(NewsSearch.query(topics: topics, language: language, now: now))
            matches += web.headlines.filter { headline in headline.date.map { abs(now.timeIntervalSince($0)) < 3 * 86400 } ?? false }
            if matches.isEmpty, !web.text.isEmpty {
                return ToolResult(text: web.text, summary: String(localized: "Searched the web"), sources: WebSearchTool.links(in: web.text))
            }
        }
        guard !all.isEmpty || !matches.isEmpty else {
            return ToolResult(text: "The news feeds did not answer. Tell the user you could not read today's news.", summary: String(localized: "News feeds failed"), ok: false)
        }
        let chosen: [Headline]
        var text: String
        if !matches.isEmpty {
            chosen = Array(Self.unique(matches).prefix(count))
            text = "Recent news about the topic. List each one with its date and publisher."
        } else {
            let mixed = (0..<count).flatMap { row in recent.compactMap { $0.indices.contains(row) ? $0[row] : nil } }
            chosen = Array(Self.unique(mixed).prefix(count))
            text = topics.isEmpty
                ? "The main news now. List each one with its date and publisher."
                : "There is no recent news about the topic in these feeds. Say this first. Then list these main headlines."
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: language)
        formatter.setLocalizedDateFormatFromTemplate("dMMMHHmm")
        var urls: [URL] = []
        var items: [String] = []
        for headline in chosen {
            guard let link = URL(string: headline.link), link.scheme == "https", let host = link.host(), !urls.contains(link) else { continue }
            let date = headline.date.map(formatter.string(from:)) ?? ""
            let publisher = host.replacingOccurrences(of: "www.", with: "")
            let title = ToolHTTP.untrustedText(headline.title, limit: 200)
            let detail = ToolHTTP.untrustedText(Self.shortened(headline.detail, limit: 200), limit: 300)
            text += "\n\n\(title) (\(publisher), \(date))\n\(detail)"
            items.append("**[\(Self.plain(title))](\(CoreMLTextEngine.linkDestination(link)))**\n\(publisher) · \(date)" + (detail.isEmpty ? "" : "\n\n\(Self.plain(detail))"))
            urls.append(link)
        }
        let phrases = Self.phrases[language] ?? Self.phrases["en"] ?? ["", "", ""]
        let intro = !matches.isEmpty || (section && topics.isEmpty) ? phrases[1] : topics.isEmpty ? phrases[0] : phrases[2]
        return ToolResult(text: text, summary: String(localized: "Read \(urls.count) headlines"), ok: !matches.isEmpty || topics.isEmpty, sources: urls, answer: ([intro] + items).joined(separator: "\n\n"))
    }

    private static let phrases = [
        "en": ["These are the main headlines now:", "These are the recent headlines on this topic:", "I found no recent news on this topic. These are the main headlines:"],
        "es": ["Estos son los titulares principales ahora:", "Estos son los titulares recientes sobre este tema:", "No he encontrado noticias recientes sobre este tema. Estos son los titulares principales:"],
        "ca": ["Aquests són els titulars principals ara:", "Aquests són els titulars recents sobre aquest tema:", "No he trobat notícies recents sobre aquest tema. Aquests són els titulars principals:"],
        "fr": ["Voici les principaux titres du moment :", "Voici les titres récents sur ce sujet :", "Je n'ai pas trouvé d'actualité récente sur ce sujet. Voici les principaux titres :"],
        "de": ["Das sind die wichtigsten Schlagzeilen:", "Das sind die neuesten Schlagzeilen zu diesem Thema:", "Ich habe keine aktuellen Nachrichten zu diesem Thema gefunden. Das sind die wichtigsten Schlagzeilen:"],
    ]

    private static func unique(_ headlines: [Headline]) -> [Headline] {
        var links: Set<String> = []
        return headlines.filter { links.insert($0.link).inserted }
    }

    static func shortened(_ text: String, limit: Int) -> String {
        guard text.count > limit else { return text }
        let start = text.prefix(limit)
        if let end = start.lastIndex(where: { ".!?".contains($0) }), start.distance(from: start.startIndex, to: end) >= limit / 2 {
            return String(start[...end])
        }
        let words = start.lastIndex(where: \.isWhitespace).map { start[..<$0] } ?? start
        return words.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ",;:"))) + "…"
    }

    static func plain(_ text: String) -> String {
        text.replacingOccurrences(of: #"([*_`\[\]|#])"#, with: #"\\$1"#, options: .regularExpression)
    }

    static func topics(in query: String) -> [String] {
        let general: Set<String> = ["mundo", "world", "importantes", "principales", "ultimas", "ultima", "recientes", "main", "top", "important", "interesting", "most", "recent", "recently", "story", "stories", "article", "articles", "relevantes", "destacadas", "interesantes", "semana", "week", "pasado", "happened", "mon", "darreres", "quelles", "quels", "sont", "les", "des", "aujourd", "hui", "dernieres", "monde", "jour", "was", "sind", "die", "der", "das", "gibt", "es", "heute", "welt", "neuesten", "aktuellen", "items", "give", "next", "please", "want", "tell", "show", "see", "read", "hear", "get", "can", "could", "would", "you", "like", "find", "any", "some", "there", "okay", "also", "happening", "going", "whats", "right", "breaking", "local", "every", "all", "catch", "quiero", "quisiera", "puedes", "podrias", "dar", "darme", "dame", "decir", "decirme", "dime", "cuentame", "muestrame", "ensename", "ponme", "pon", "busca", "buscame", "leer", "ver", "resumen", "resume", "resumeme", "siguientes", "proximas", "nuevas", "todas", "pasa", "pasando", "esta", "favor", "vull", "pots", "podries", "dona", "donam", "digues", "mostra", "totes", "passa", "aquesta", "setmana", "voila", "donne", "moi", "gib", "mir", "zeig"]
        let short = query.split { !$0.isLetter }.map(String.init).filter { $0.count == 2 && $0 == $0.uppercased() }.map(ToolRouter.normalized)
        let words = ToolRouter.normalized(WikipediaSearchTool.keywords(in: query, limit: 24)).split(separator: " ").map(String.init)
        let long = words.filter { $0.count > 2 && !asksNews($0) && !general.contains($0) && numberWords[$0] == nil && !$0.allSatisfy(\.isNumber) }
        return Array((short + long).map { $0 == "barca" ? "fcbarcelona" : $0 }.prefix(6))
    }

    static func withClub(_ text: String) -> String {
        text.replacingOccurrences(of: #"(?i)barça|\bf\.?c\.? barcelona\b"#, with: "fcbarcelona", options: .regularExpression)
    }

    static func matches(_ headline: Headline, topics: [String]) -> Bool {
        guard !topics.isEmpty else { return false }
        let words = ToolRouter.normalized(withClub(headline.title + " " + headline.detail)).split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
        if topics.contains(where: { $0.hasPrefix("artificia") }), words.contains(where: { ["ia", "ai", "openai", "chatgpt"].contains($0) }) { return true }
        return topics.allSatisfy { topic in words.contains { topic.count < 3 ? $0 == topic : $0.hasPrefix(topic.prefix(6)) } }
    }

    static func load(_ feeds: [String], fetch: @escaping @Sendable (URLRequest) async throws -> (Data, URLResponse)) async -> [[Headline]] {
        await withTaskGroup(of: (Int, [Headline]).self) { group in
            for (index, feed) in feeds.enumerated() {
                group.addTask { (index, await load(feed, fetch: fetch)) }
            }
            var lists: [(Int, [Headline])] = []
            for await list in group { lists.append(list) }
            return lists.sorted { $0.0 < $1.0 }.map(\.1)
        }
    }

    private static func load(_ feed: String, fetch: @Sendable (URLRequest) async throws -> (Data, URLResponse)) async -> [Headline] {
        guard let url = URL(string: feed) else { return [] }
        var request = URLRequest(url: url, timeoutInterval: 10)
        request.setValue("QuietGPT/1.0 (iOS app)", forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await fetch(request), (response as? HTTPURLResponse)?.statusCode == 200, data.count <= 2_000_000 else { return [] }
        return parse(data)
    }

    static func parse(_ data: Data) -> [Headline] {
        let reader = FeedReader()
        let parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        parser.delegate = reader
        parser.parse()
        return reader.headlines
    }

    private final class FeedReader: NSObject, XMLParserDelegate {
        var headlines: [Headline] = []
        private var current: Headline?
        private var text = ""
        private let formatter: DateFormatter = {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
            return formatter
        }()

        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) {
            if name == "item" { current = Headline() }
            text = ""
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            text += string
        }

        func parser(_ parser: XMLParser, foundCDATA block: Data) {
            text += String(decoding: block, as: UTF8.self)
        }

        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            let value = text.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines)
            switch name {
            case "title": current?.title = value
            case "link": current?.link = value
            case "description": current?.detail = value.replacingOccurrences(of: #"(&nbsp;|\s)+(Leer)?$"#, with: "", options: .regularExpression)
            case "pubDate": current?.date = formatter.date(from: value)
            case "item":
                if let current, !current.title.isEmpty { headlines.append(current) }
                current = nil
            default: break
            }
            text = ""
        }
    }
}
