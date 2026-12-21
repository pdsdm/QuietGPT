import Foundation
import NaturalLanguage

nonisolated struct WikipediaSearchTool: AssistantTool {
    static let toolName = "wikipedia_search"
    let name = Self.toolName
    let description = "Search Wikipedia for public facts. Send a few public key words."
    let parameters = [ToolParameter(name: "query", type: "string", description: "Public key words, such as a place, a person or a topic.")]
    let tier = ToolTier.internet

    private let fetch: @Sendable (URLRequest) async throws -> (Data, URLResponse)

    init(fetch: @escaping @Sendable (URLRequest) async throws -> (Data, URLResponse) = { try await ToolHTTP.load($0) }) {
        self.fetch = fetch
    }

    private static let languages: Set<String> = ["es", "en", "ca", "fr", "de", "it", "pt"]
    private static let stopWords: Set<String> = [
        "what", "which", "who", "whom", "when", "where", "why", "how", "many", "much", "the", "and", "was", "were", "are", "is", "did", "does", "have", "has", "had", "now", "today", "current", "currently", "latest", "this", "that", "with", "from", "for", "about", "versus", "than", "there", "their", "its",
        "que", "cual", "cuales", "quien", "quienes", "cuando", "donde", "como", "cuanto", "cuanta", "cuantos", "cuantas", "tenia", "tenian", "tiene", "tienen", "habia", "hay", "era", "eran", "fue", "es", "son", "esta", "estan", "ahora", "hoy", "actual", "actualmente", "entre", "para", "por", "con", "sin", "los", "las", "del", "una", "uno", "unos", "unas", "sobre", "dia", "frente",
        "quin", "quina", "quins", "quines", "quan", "quant", "quanta", "quants", "quantes", "te", "tenen", "ara", "avui", "actualment", "amb", "dels", "les", "els", "per",
    ]

    static func keywords(in prompt: String) -> String {
        let words = prompt.split(whereSeparator: { !$0.isLetter && !$0.isNumber && $0 != "-" }).map(String.init)
        let kept = words.filter { word in
            if word.allSatisfy(\.isNumber) { return word.count == 4 }
            guard word.count > 2 else { return false }
            return !stopWords.contains(ToolRouter.normalized(word))
        }
        let text = (kept.isEmpty ? words : kept).prefix(6).joined(separator: " ")
        return String(text.prefix(200))
    }

    static func name(in question: String) -> String? {
        let joiners: Set<String> = ["de", "del", "of", "the", "la", "el", "les", "i", "y", "and"]
        let words = question.split(whereSeparator: \.isWhitespace).map { $0.trimmingCharacters(in: .punctuationCharacters) }
        func isName(_ word: String) -> Bool {
            word.first?.isUppercase == true && !stopWords.contains(ToolRouter.normalized(word))
        }
        var names: [String] = []
        var current: [String] = []
        func close() {
            while let last = current.last, joiners.contains(last) { current.removeLast() }
            if !current.isEmpty { names.append(current.joined(separator: " ")) }
            current = []
        }
        for word in words.dropFirst() {
            if isName(word) || (!current.isEmpty && joiners.contains(word)) {
                current.append(word)
            } else {
                close()
            }
        }
        close()
        if let longest = names.max(by: { $0.count < $1.count }) { return longest }
        return words.first.flatMap { isName($0) ? $0 : nil }
    }

    static func language(of prompt: String) -> String {
        let recognizer = NLLanguageRecognizer()
        recognizer.languageConstraints = languages.map { NLLanguage($0) }
        recognizer.processString(prompt)
        let code = recognizer.dominantLanguage?.rawValue ?? "en"
        return languages.contains(code) ? code : "en"
    }

    func step(_ arguments: [String: String], context: ToolContext) async -> ToolStep {
        let query = arguments["query"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !query.isEmpty, query.count <= 400 else {
            return .result(ToolResult(text: "Use a public search query of 1–400 characters.", summary: String(localized: "Invalid search query"), ok: false))
        }
        let terms = Self.keywords(in: query)
        let proposal = ToolProposal(tool: name, title: String(localized: "Search Wikipedia"), lines: [terms, String(localized: "These words will be sent to Wikipedia.")])
        return .proposal(proposal) {
            await search(terms, question: query, language: Self.language(of: query))
        }
    }

    private func search(_ terms: String, question: String, language: String) async -> ToolResult {
        do {
            var pages: [Response.Page] = []
            if Self.years(in: question).isEmpty || Self.asksPopulation(question), let name = Self.name(in: question),
               let page = try await article(name, language: language),
               Self.topics(of: question, title: page.title).isEmpty || !Self.passages(in: page.extract ?? "", question: question, title: page.title, limit: 1800).isEmpty {
                pages = [page]
            }
            if pages.isEmpty {
                let found: Response = try await load(host: "\(language).wikipedia.org", items: [
                    "action": "query", "format": "json", "formatversion": "2",
                    "generator": "search", "gsrsearch": terms, "gsrlimit": "3",
                    "prop": "extracts|info|pageprops", "inprop": "url", "ppprop": "wikibase_item",
                    "exintro": "1", "explaintext": "1", "exlimit": "3",
                ])
                pages = (found.query?.pages ?? []).sorted { ($0.index ?? .max) < ($1.index ?? .max) }
                if let first = pages.first, let full = try await article(first.title, language: language) {
                    pages[0] = full
                }
            }
            return await answer(pages, question: question, language: language)
        } catch LoadError.limited {
            return ToolResult(text: "Wikipedia asks for a pause between searches. Tell the user to try again in one minute.", summary: String(localized: "Search limit reached"), ok: false)
        } catch {
            return Self.failed
        }
    }

    private func answer(_ pages: [Response.Page], question: String, language: String) async -> ToolResult {
        var text = "Wikipedia (\(language)) articles. Give the year of each figure. If the year the user asks for is not here, say so and use the nearest year."
        var urls: [URL] = []
        for page in pages {
            guard let link = page.fullurl.flatMap(URL.init(string:)), link.scheme == "https", link.host()?.hasSuffix("wikipedia.org") == true,
                  let extract = page.extract, !extract.isEmpty else { continue }
            var block = "\(ToolHTTP.untrustedText(page.title, limit: 120))\n\(link.absoluteString)"
            var item: URL?
            if urls.isEmpty {
                if Self.asksPopulation(question), let id = page.pageprops?.wikibase_item, let figures = try? await population(of: id, question: question) {
                    block += "\nPopulation by year (Wikidata): \(figures)"
                    item = URL(string: "https://www.wikidata.org/wiki/\(id)")
                }
                let intro = extract.components(separatedBy: "\n==").first ?? extract
                let opening = String(intro.prefix(600))
                let rest = String(extract.dropFirst(opening.count))
                let passages = Self.passages(in: rest, question: question, title: page.title, limit: 2000)
                block += "\n" + ToolHTTP.untrustedText(passages.isEmpty ? String(intro.prefix(2400)) : opening, limit: 2400)
                if !passages.isEmpty { block += "\n" + ToolHTTP.untrustedText(passages, limit: 2000) }
            } else {
                block += "\n" + ToolHTTP.untrustedText(extract, limit: 400)
            }
            guard text.count + 2 + block.count <= Self.textLimit else { break }
            text += "\n\n" + block
            urls.append(link)
            if let item { urls.append(item) }
        }
        guard !urls.isEmpty else {
            return ToolResult(text: "Wikipedia had no article for these words. Tell the user what remains unverified.", summary: String(localized: "No sources found"), ok: false)
        }
        return ToolResult(text: text, summary: String(localized: "Found \(urls.count) open sources"), sources: urls)
    }

    private static let textLimit = 3800

    static func asksPopulation(_ question: String) -> Bool {
        ToolRouter.normalized(question).range(of: #"\b(habitant|poblaci|population|inhabitant|how many people|cuanta gente|quanta gent)"#, options: .regularExpression) != nil
    }

    private static func years(in text: String) -> [Int] {
        text.split(whereSeparator: { !$0.isNumber }).filter { $0.count == 4 }.compactMap { Int($0) }
    }

    private static let families: [[String]] = [
        ["habit", "pobla", "popul", "inhab"],
        ["gano", "ganad", "campe", "vence", "winne", "won", "champ", "guany"],
        ["funda", "creac", "found", "estab", "creat"],
        ["alto", "altur", "mide", "tall", "heigh", "alcad", "metro"],
        ["murio", "falle", "died", "death", "muert", "morir", "mori"],
        ["nacio", "nacid", "born", "birth", "naixe", "nasci"],
    ]

    private static func topics(of question: String, title: String) -> Set<String> {
        let titleWords = Set(ToolRouter.normalized(title).split(whereSeparator: { !$0.isLetter }).map(String.init))
        var stems = ToolRouter.normalized(keywords(in: question)).split(separator: " ").map(String.init)
            .filter { !titleWords.contains($0) && !$0.allSatisfy(\.isNumber) }.map { String($0.prefix(5)) }
        for family in families where stems.contains(where: { stem in family.contains { stem.hasPrefix($0) || $0.hasPrefix(stem) } }) {
            stems += family
        }
        return Set(stems)
    }

    static func passages(in article: String, question: String, title: String, limit: Int) -> String {
        let topics = topics(of: question, title: title)
        guard !topics.isEmpty else { return "" }
        let dates = Set(years(in: question).map(String.init))
        let introEnd = article.range(of: "\n==")?.lowerBound ?? article.endIndex
        let introLines = article[..<introEnd].components(separatedBy: "\n").count
        var sentences: [(line: Int, text: String)] = []
        for (line, content) in article.components(separatedBy: "\n").enumerated() where !content.hasPrefix("==") {
            content.enumerateSubstrings(in: content.startIndex..., options: .bySentences) { sentence, _, _, _ in
                let text = sentence?.trimmingCharacters(in: .whitespaces) ?? ""
                if text.count >= 25 { sentences.append((line, String(text.prefix(400)))) }
            }
        }
        let scored = sentences.enumerated().compactMap { index, sentence -> (index: Int, score: Int, text: String)? in
            let words = ToolRouter.normalized(sentence.text).split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            let matches = topics.filter { topic in words.contains { $0.hasPrefix(topic) } }.count
            guard matches > 0 else { return nil }
            let dated = dates.filter { date in words.contains { $0 == date } }.count
            return (index, matches * 2 + dated * 2 + (years(in: sentence.text).isEmpty ? 0 : 1) + (sentence.line < introLines ? 3 : 0), sentence.text)
        }
        var kept: [(index: Int, text: String)] = []
        var count = 0
        for passage in scored.sorted(by: { ($0.score, $1.index) > ($1.score, $0.index) }) where count + passage.text.count + 1 <= limit {
            kept.append((passage.index, passage.text))
            count += passage.text.count + 1
        }
        return kept.sorted { $0.index < $1.index }.map(\.text).joined(separator: "\n")
    }

    private func article(_ title: String, language: String) async throws -> Response.Page? {
        let response: Response = try await load(host: "\(language).wikipedia.org", items: [
            "action": "query", "format": "json", "formatversion": "2", "titles": title, "redirects": "1",
            "prop": "extracts|info|pageprops", "inprop": "url", "explaintext": "1", "exlimit": "1",
        ])
        guard let page = response.query?.pages?.first, page.extract?.isEmpty == false, page.pageprops?.disambiguation == nil else { return nil }
        return page
    }

    private func population(of item: String, question: String) async throws -> String? {
        let response: Claims = try await load(host: "www.wikidata.org", items: [
            "action": "wbgetclaims", "format": "json", "entity": item, "property": "P1082",
        ])
        var figures: [Int: Int] = [:]
        for claim in response.claims?["P1082"] ?? [] where claim.rank != "deprecated" {
            guard let amount = claim.mainsnak.datavalue?.value.amount.flatMap({ Int($0) }),
                  let time = claim.qualifiers?["P585"]?.first?.datavalue?.value.time, time.hasPrefix("+"),
                  let year = Int(time.dropFirst().prefix(4)) else { continue }
            figures[year] = amount
        }
        var kept = Set(figures.keys.sorted().suffix(8))
        for year in Self.years(in: question) {
            kept.formUnion(figures.keys.sorted { (abs($0 - year), $0) < (abs($1 - year), $1) }.prefix(2))
        }
        guard !kept.isEmpty else { return nil }
        return kept.sorted().map { "\($0): \(figures[$0] ?? 0)" }.joined(separator: "; ")
    }

    private func load<Value: Decodable>(host: String, items: KeyValuePairs<String, String>) async throws -> Value {
        var endpoint = URLComponents()
        endpoint.scheme = "https"
        endpoint.host = host
        endpoint.path = "/w/api.php"
        endpoint.queryItems = items.map { URLQueryItem(name: $0.key, value: $0.value) }
        endpoint.percentEncodedQuery = endpoint.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        guard let url = endpoint.url else { throw LoadError.failed }
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue("QuietGPT/1.0 (iOS app)", forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await fetch(request)
        let status = (response as? HTTPURLResponse)?.statusCode
        if status == 429 { throw LoadError.limited }
        guard status == 200 else { throw LoadError.failed }
        return try JSONDecoder().decode(Value.self, from: data)
    }

    private enum LoadError: Error {
        case limited, failed
    }

    private static var failed: ToolResult {
        ToolResult(text: "Wikipedia search failed. Tell the user you could not verify the information.", summary: String(localized: "Wikipedia search failed"), ok: false)
    }

    private struct Response: Decodable {
        struct Query: Decodable {
            let pages: [Page]?
        }
        struct Page: Decodable {
            struct Properties: Decodable {
                let wikibase_item: String?
                let disambiguation: String?
            }
            let title: String
            let index: Int?
            let extract: String?
            let fullurl: String?
            let pageprops: Properties?
        }
        let query: Query?
    }

    private struct Claims: Decodable {
        struct Claim: Decodable {
            let mainsnak: Snak
            let qualifiers: [String: [Snak]]?
            let rank: String?
        }
        struct Snak: Decodable {
            let datavalue: DataValue?
        }
        struct DataValue: Decodable {
            let value: Value
        }
        struct Value: Decodable {
            let amount: String?
            let time: String?

            init(from decoder: Decoder) throws {
                let container = try? decoder.container(keyedBy: CodingKeys.self)
                amount = try? container?.decodeIfPresent(String.self, forKey: .amount)
                time = try? container?.decodeIfPresent(String.self, forKey: .time)
            }

            private enum CodingKeys: String, CodingKey {
                case amount, time
            }
        }
        let claims: [String: [Claim]]?
    }
}
