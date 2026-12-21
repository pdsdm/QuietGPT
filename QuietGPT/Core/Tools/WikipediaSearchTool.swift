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
            guard word.count > 2, !word.allSatisfy(\.isNumber) else { return false }
            return !stopWords.contains(ToolRouter.normalized(word))
        }
        let text = (kept.isEmpty ? words : kept).prefix(6).joined(separator: " ")
        return String(text.prefix(200))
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
            await search(terms, language: Self.language(of: query))
        }
    }

    private func search(_ terms: String, language: String) async -> ToolResult {
        var endpoint = URLComponents()
        endpoint.scheme = "https"
        endpoint.host = "\(language).wikipedia.org"
        endpoint.path = "/w/api.php"
        endpoint.queryItems = [
            URLQueryItem(name: "action", value: "query"),
            URLQueryItem(name: "format", value: "json"),
            URLQueryItem(name: "formatversion", value: "2"),
            URLQueryItem(name: "generator", value: "search"),
            URLQueryItem(name: "gsrsearch", value: terms),
            URLQueryItem(name: "gsrlimit", value: "3"),
            URLQueryItem(name: "prop", value: "extracts|info"),
            URLQueryItem(name: "inprop", value: "url"),
            URLQueryItem(name: "exintro", value: "1"),
            URLQueryItem(name: "explaintext", value: "1"),
            URLQueryItem(name: "exlimit", value: "3"),
        ]
        guard let url = endpoint.url else { return Self.failed }
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue("QuietGPT/1.0 (iOS app)", forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        do {
            let (data, response) = try await fetch(request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                  let decoded = try? JSONDecoder().decode(Response.self, from: data)
            else { return Self.failed }
            let pages = (decoded.query?.pages ?? []).sorted { ($0.index ?? .max) < ($1.index ?? .max) }
            var text = "Wikipedia (\(language)) articles. Give the year of each figure."
            var urls: [URL] = []
            for page in pages {
                guard let link = page.fullurl.flatMap(URL.init(string:)), link.scheme == "https", link.host()?.hasSuffix("wikipedia.org") == true,
                      let extract = page.extract, !extract.isEmpty else { continue }
                let block = "\(ToolHTTP.untrustedText(page.title, limit: 120))\n\(link.absoluteString)\n\(ToolHTTP.untrustedText(extract, limit: 1800))"
                guard text.count + 2 + block.count <= 3800 else { break }
                text += "\n\n" + block
                urls.append(link)
            }
            guard !urls.isEmpty else {
                return ToolResult(text: "Wikipedia had no article for these words. Tell the user what remains unverified.", summary: String(localized: "No sources found"), ok: false)
            }
            return ToolResult(text: text, summary: String(localized: "Found \(urls.count) Wikipedia articles"), sources: urls)
        } catch {
            return Self.failed
        }
    }

    private static var failed: ToolResult {
        ToolResult(text: "Wikipedia search failed. Tell the user you could not verify the information.", summary: String(localized: "Wikipedia search failed"), ok: false)
    }

    private struct Response: Decodable {
        struct Query: Decodable {
            let pages: [Page]?
        }
        struct Page: Decodable {
            let title: String
            let index: Int?
            let extract: String?
            let fullurl: String?
        }
        let query: Query?
    }
}
