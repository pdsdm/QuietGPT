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

    static func keywords(in prompt: String, limit: Int = 6) -> String {
        let words = prompt.split(whereSeparator: { !$0.isLetter && !$0.isNumber && $0 != "-" }).map(String.init)
        let kept = words.enumerated().filter { index, word in
            if word.count == 2, index > 0, word.first?.isUppercase == true { return !stopWords.contains(ToolRouter.normalized(word)) }
            if word.allSatisfy(\.isNumber) { return word.count == 4 }
            guard word.count > 2 else { return false }
            return !stopWords.contains(ToolRouter.normalized(word))
        }.map(\.element)
        let text = (kept.isEmpty ? words : kept).prefix(limit).joined(separator: " ")
        return String(text.prefix(200))
    }

    static func name(in question: String) -> String? {
        let joiners: Set<String> = ["de", "del", "of", "the", "la", "el", "les", "i", "y", "and"]
        let words = question.split(whereSeparator: \.isWhitespace).map { $0.trimmingCharacters(in: .punctuationCharacters) }
        func isName(_ word: String) -> Bool {
            word.first?.isUppercase == true && !stopWords.contains(ToolRouter.normalized(word)) && offices(in: word + " de ").isEmpty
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

    private static let otherLanguages: Set<String> = ["nl", "sv", "da", "nb", "fi", "pl", "tr", "ru", "uk", "el", "ar", "he", "hi", "ja", "ko", "zh", "vi", "th", "ro", "cs", "hu"]
    private static let otherConfidence = 0.97

    private static func otherLanguage(of prompt: String) -> String? {
        guard prompt.count(where: \.isLetter) >= 8 else { return nil }
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(prompt)
        guard let (language, confidence) = recognizer.languageHypotheses(withMaximum: 1).first, confidence >= otherConfidence else { return nil }
        let code = String(language.rawValue.prefix(2))
        return otherLanguages.contains(code) ? code : nil
    }

    static func language(of prompt: String) -> String {
        if let other = otherLanguage(of: prompt) { return other }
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

    func page(titled title: String, language: String) async -> DeepSource? {
        async let facts = box(of: title, language: language)
        guard let page = try? await article(title, language: language), let link = page.fullurl, let extract = page.extract else { return nil }
        let body = Self.joined(SearchResults.filled(extract), box: await facts ?? "", title: page.title)
        return DeepText.sources(in: ToolHTTP.untrustedText("# \(page.title)\nURL: \(link)\n\n\(body)", limit: 60_000), limit: 40_000).first
    }

    private static let smallWords: Set<String> = [
        "mide", "miden", "escribio", "cayo", "painted", "born", "dipinto", "lungo", "ecrit", "entwickelt", "napisal", "gano", "won", "tall", "high", "made", "wrote",
        "qui", "est", "le", "la", "des", "quel", "quelle", "quels", "quelles", "combien", "quand", "ou", "comment", "pourquoi", "montant", "ete",
        "wer", "ist", "der", "die", "das", "wie", "hoch", "wann", "wo", "warum", "was", "viele", "hat", "den",
        "chi", "ha", "quanti", "quanto", "quante", "dove", "come", "vinto", "della", "quem", "quantos", "onde", "qual",
        "kto", "jest", "jaka", "jaki", "gdzie", "kiedy", "wat", "de", "van", "het", "een", "hoeveel", "vem", "ar", "vad", "kac", "kim", "nedir", "neresidir", "nerede",
        "кто", "какая", "какой", "какие", "самая", "самый", "где", "когда", "сколько", "в", "ما", "هي", "هو", "من", "كم", "متى", "أين",
    ]
    private static let denseTail = #"((は|が)?\s*(誰|何|どこ|いつ|いくら|なぜ|どう)|是?(谁|什么|哪|多少|几|怎么|为什么)|(은|는|이|가)?\s*(누구|무엇|뭐|어디|언제|얼마|몇|왜)).*$"#

    static func anyWords(in question: String) -> String {
        let question = question.replacingOccurrences(of: #"(?<=\p{L}{4})['’]\p{Ll}{1,4}\b"#, with: "", options: .regularExpression)
        let dense = question.replacingOccurrences(of: denseTail, with: "", options: .regularExpression)
        if dense != question, dense.count >= 2 { return dense }
        let words = keywords(in: question, limit: 10).split(separator: " ").map(String.init)
        let kept = words.filter { !smallWords.contains(ToolRouter.normalized($0)) }
        return (kept.isEmpty ? words : kept).prefix(7).joined(separator: " OR ")
    }

    static func ranked<Item>(_ items: [Item], title: (Item) -> String, for words: String) -> [Item] {
        let wanted = DeepText.stems(words)
        func score(_ item: Item) -> Double {
            let stems = DeepText.stems(title(item))
            let shared = Double(stems.intersection(wanted).count)
            return stems.isEmpty || wanted.isEmpty ? 0 : shared / Double(stems.count) + shared / Double(wanted.count)
        }
        return items.enumerated().sorted { left, right in
            let (first, second) = (score(left.element) - Double(left.offset) * 0.15, score(right.element) - Double(right.offset) * 0.15)
            return first == second ? left.offset < right.offset : first > second
        }.map(\.element)
    }

    private static let boxLimit = 1800
    private static let boxLine = 420

    static func joined(_ text: String, box: String, title: String) -> String {
        guard !box.isEmpty else { return text }
        var lines: [String] = []
        for fact in box.components(separatedBy: " · ") {
            if let last = lines.last, last.count + fact.count < boxLine { lines[lines.count - 1] = last + " · " + fact } else { lines.append("\(title): \(fact)") }
        }
        var parts = text.components(separatedBy: "\n")
        parts.insert(contentsOf: lines, at: min(1, parts.count))
        return parts.joined(separator: "\n")
    }

    static func box(in html: String) -> String {
        let page = html.replacingOccurrences(of: #"<(style|script|sup)\b[^>]*>[\s\S]*?</\1>"#, with: "", options: .regularExpression)
        guard let start = page.range(of: #"class="[^"]*(infobox|sinottico|infocaja|infoboks|bilgi)"#, options: [.regularExpression, .caseInsensitive]),
              let rows = try? NSRegularExpression(pattern: #"<tr\b[^>]*>([\s\S]*?)</tr>"#),
              let cells = try? NSRegularExpression(pattern: #"<t[hd]\b[^>]*>([\s\S]*?)</t[hd]>"#) else { return "" }
        let part = String(page[start.lowerBound...])
        var facts: [String] = []
        var size = 0
        for row in rows.matches(in: part, range: NSRange(part.startIndex..., in: part)) {
            guard let range = Range(row.range(at: 1), in: part) else { continue }
            let text = String(part[range])
            let values = cells.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { Range($0.range(at: 1), in: text).map { PageReader.plain(String(text[$0]).replacingOccurrences(of: "</li>", with: ", ")) } }.filter { !$0.isEmpty }
            guard !values.isEmpty, values.count <= 3 else { continue }
            let fact = String(values.joined(separator: ": ").prefix(120))
            guard fact.contains(where: \.isLetter), !facts.contains(fact) else { continue }
            guard size + fact.count <= boxLimit else { break }
            facts.append(fact)
            size += fact.count + 3
        }
        return facts.joined(separator: " · ")
    }

    private func box(of title: String, language: String) async -> String? {
        let found: Parsed? = try? await load(host: "\(language).wikipedia.org", items: [
            "action": "parse", "format": "json", "formatversion": "2", "page": title, "redirects": "1", "prop": "text", "section": "0", "disablelimitreport": "1",
        ])
        let text = found.map { Self.box(in: $0.parse.text) } ?? ""
        return text.isEmpty ? nil : text
    }

    private func intros(_ words: String, language: String) async -> [Response.Page] {
        let found: Response? = try? await load(host: "\(language).wikipedia.org", items: [
            "action": "query", "format": "json", "formatversion": "2",
            "generator": "search", "gsrsearch": words, "gsrlimit": "4",
            "prop": "extracts|info", "inprop": "url", "exintro": "1", "explaintext": "1", "exlimit": "4",
        ])
        return (found?.query?.pages ?? []).sorted { ($0.index ?? .max) < ($1.index ?? .max) }
    }

    static func misses(_ question: String, in sources: [DeepSource]) -> Bool {
        let words = question.split { !$0.isLetter }.dropFirst().filter { $0.count >= 4 && $0.first?.isUppercase == true && !stopWords.contains(ToolRouter.normalized(String($0))) }
        guard !words.isEmpty, words.count <= 4, language(of: question) != "de" else { return false }
        let text = ToolRouter.normalized(sources.prefix(2).map { $0.title + " " + $0.text }.joined(separator: " "))
        let titles = ToolRouter.normalized(sources.prefix(2).map(\.title).joined(separator: " "))
        return !words.allSatisfy { word in
            let stem = String(ToolRouter.normalized(String(word)).prefix(6))
            return titles.contains(stem) || text.components(separatedBy: stem).count > 3
        }
    }

    static func isAbout(_ question: String, _ source: DeepSource) -> Bool {
        let title = DeepText.stems(source.title)
        return title.intersection(DeepText.stems(question)).count * 2 > title.count && !misses(question, in: [source])
    }

    static func answers(_ question: String, with sources: [DeepSource]) -> Bool {
        let words = anyWords(in: question).replacingOccurrences(of: " OR ", with: " ")
        let wanted = DeepText.stems(words)
        guard !wanted.isEmpty, let first = sources.first, first.text.count >= 200 else { return false }
        guard sources.prefix(2).contains(where: { !DeepText.stems($0.title).isDisjoint(with: wanted) }) else { return false }
        guard !misses(question, in: sources) else { return false }
        let known = DeepText.stems(sources.prefix(2).map { $0.title + " " + $0.text }.joined(separator: " "))
        return Double(wanted.intersection(known).count) >= Double(wanted.count) * 0.7
    }

    func sources(_ query: String, language: String) async -> [DeepSource] {
        let any = Self.anyWords(in: query)
        let all = any.replacingOccurrences(of: " OR ", with: " ")
        var pages = await intros(all, language: language)
        if pages.count < 2, any != all, !Task.isCancelled {
            let known = Set(pages.map(\.title))
            pages += await intros(any, language: language).filter { !known.contains($0.title) }
        }
        pages = Self.ranked(pages, title: \.title, for: all)
        var boxes: [String: String] = [:]
        for index in pages.indices.prefix(2) where !Task.isCancelled {
            let title = pages[index].title
            async let full = try? article(title, language: language)
            async let box = box(of: title, language: language)
            if let full = await full { pages[index] = full }
            boxes[pages[index].title] = await box
        }
        return pages.compactMap { page in
            guard let link = page.fullurl, let extract = page.extract, !extract.isEmpty else { return nil }
            return DeepText.sources(in: ToolHTTP.untrustedText("# \(page.title)\nURL: \(link)\n\n\(Self.joined(SearchResults.filled(extract), box: boxes[page.title] ?? "", title: page.title))", limit: 40_000), limit: 20_000).first
        }
    }

    private func search(_ terms: String, question: String, language: String) async -> ToolResult {
        do {
            var pages: [Response.Page] = []
            if Self.years(in: question).isEmpty || Self.asksPopulation(question), let name = Self.name(in: question),
               let page = try await article(name, language: language),
               !Self.offices(in: question).isEmpty || Self.topics(of: question, title: page.title).isEmpty || !Self.passages(in: page.extract ?? "", question: question, title: page.title, limit: 1800).isEmpty {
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
        var chart: String?
        var exact = false
        for page in pages {
            guard let link = page.fullurl.flatMap(URL.init(string:)), link.scheme == "https", link.host()?.hasSuffix("wikipedia.org") == true,
                  let extract = page.extract, !extract.isEmpty else { continue }
            var block = "\(ToolHTTP.untrustedText(page.title, limit: 120))\n\(link.absoluteString)"
            var item: URL?
            var hasFigures = false
            if urls.isEmpty {
                if Self.asksPopulation(question), let id = page.pageprops?.wikibase_item, let figures = try? await population(of: id, question: question) {
                    block += "\n" + Self.summary(of: figures, question: question)
                    chart = Self.chart(of: figures, title: page.title, language: language)
                    hasFigures = true
                    exact = Self.years(in: question).allSatisfy { figures[$0] != nil }
                    item = URL(string: "https://www.wikidata.org/wiki/\(id)")
                }
                if let id = page.pageprops?.wikibase_item, let holders = try? await holders(of: id, question: question, language: language), !holders.isEmpty {
                    block += "\nWho holds the office now (Wikidata): \(holders.joined(separator: "; ")). Answer with the name."
                    exact = true
                    item = URL(string: "https://www.wikidata.org/wiki/\(id)")
                    hasFigures = true
                }
                let intro = extract.components(separatedBy: "\n==").first ?? extract
                let opening = String(intro.prefix(600))
                let rest = String(extract.dropFirst(opening.count))
                let passages = hasFigures ? "" : Self.passages(in: rest, question: question, title: page.title, limit: 1200)
                block += "\n" + ToolHTTP.untrustedText(passages.isEmpty && !hasFigures ? String(intro.prefix(2400)) : opening, limit: 2400)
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
        return ToolResult(text: text, summary: String(localized: "Found \(urls.count) open sources"), sources: urls, chart: chart, exact: exact)
    }

    private static let textLimit = 3800

    static func asksFacts(_ question: String) -> Bool {
        asksPopulation(question) || !offices(in: question).isEmpty
    }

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
        let asksDate = ToolRouter.normalized(question).range(of: #"\b(cuando|ano|fecha|quan|any|data|when|year|date)\b"#, options: .regularExpression) != nil
        let introEnd = article.range(of: "\n==")?.lowerBound ?? article.endIndex
        let introLines = article[..<introEnd].components(separatedBy: "\n").count
        var sentences: [(line: Int, text: String)] = []
        for (line, content) in article.components(separatedBy: "\n").enumerated() where !content.hasPrefix("==") {
            content.enumerateSubstrings(in: content.startIndex..., options: .bySentences) { sentence, _, _, _ in
                let text = sentence?.trimmingCharacters(in: .whitespaces) ?? ""
                if text.count >= 25 { sentences.append((line, String(text.prefix(400)))) }
            }
        }
        let scored = sentences.enumerated().compactMap { index, sentence -> (index: Int, score: Int, text: String, intro: Bool)? in
            let words = ToolRouter.normalized(sentence.text).split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            let matches = topics.filter { topic in words.contains { $0.hasPrefix(topic) } }.count
            guard matches > 0 else { return nil }
            let dated = dates.filter { date in words.contains { $0 == date } }.count
            return (index, matches * 2 + dated * 2 + (years(in: sentence.text).isEmpty ? 0 : asksDate ? 4 : 1) + (sentence.line < introLines ? 3 : 0), sentence.text, sentence.line < introLines)
        }
        let asksSize = !topics.isDisjoint(with: ["tall", "heigh", "altur", "mide"])
        let direct = scored.filter { $0.intro && (asksDate ? !years(in: $0.text).isEmpty : asksSize && $0.text.contains(where: \.isNumber)) }
        var kept: [(index: Int, text: String)] = []
        var count = 0
        for passage in (direct.isEmpty ? scored : direct).sorted(by: { ($0.score, $1.index) > ($1.score, $0.index) }) where count + passage.text.count + 1 <= limit {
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

    private func population(of item: String, question: String) async throws -> [Int: Int]? {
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
        return figures.filter { kept.contains($0.key) }
    }

    static func offices(in question: String) -> [(property: String, title: String)] {
        guard years(in: question).isEmpty else { return [] }
        let text = ToolRouter.normalized(question)
        func has(_ pattern: String) -> Bool { text.range(of: #"\b(\#(pattern))"#, options: .regularExpression) != nil }
        if has("ceo\\b|consejero delegado|director ejecutivo|conseller delegat") { return [("P169", "chief executive")] }
        if has("entrenador|entrenadora|coach|head coach") { return [("P286", "head coach")] }
        if has("alcald|batlle|mayor of") { return [("P6", "mayor or head of government")] }
        if has("president|primer ministr|prime minister|head of state|rey de|reina de|king of|queen of|rei d|jefe de") {
            return [("P35", "head of state"), ("P6", "head of government"), ("P488", "president or chair")]
        }
        return []
    }

    private func holders(of item: String, question: String, language: String) async throws -> [String] {
        var found: [(title: String, person: String, since: String?)] = []
        for office in Self.offices(in: question) where office.property != "P488" || found.isEmpty {
            guard let response: Claims = try? await load(host: "www.wikidata.org", items: [
                "action": "wbgetclaims", "format": "json", "entity": item, "property": office.property,
            ]) else { continue }
            let current = (response.claims?[office.property] ?? []).filter { $0.rank != "deprecated" && $0.qualifiers?["P582"] == nil }
            let claim = current.first { $0.rank == "preferred" } ?? current.max { ($0.start ?? "") < ($1.start ?? "") }
            guard let claim, let person = claim.mainsnak.datavalue?.value.id else { continue }
            found.append((office.title, person, claim.start.map { String($0.dropFirst().prefix(4)) }))
        }
        guard !found.isEmpty else { return [] }
        let labels: Entities = try await load(host: "www.wikidata.org", items: [
            "action": "wbgetentities", "format": "json", "ids": Set(found.map(\.person)).sorted().joined(separator: "|"),
            "props": "labels|descriptions", "languages": "\(language)|en|mul",
        ])
        let people = found.compactMap { office -> (text: String, description: String)? in
            let entity = labels.entities?[office.person]
            guard let names = entity?.labels, let name = (names[language] ?? names["en"] ?? names["mul"])?.value else { return nil }
            let described = entity?.descriptions?[language]?.value ?? ""
            return ("\(office.title): \(ToolHTTP.untrustedText(name, limit: 80))" + (office.since.map { " (since \($0))" } ?? ""), described)
        }
        let asked = Self.holding(people.map(\.description), question: question)
        return asked.map { [people[$0].text] } ?? people.map(\.text)
    }

    static func holding(_ descriptions: [String], question: String) -> Int? {
        func roles(_ text: String) -> Set<String> {
            let words = ToolRouter.normalized(text).split(whereSeparator: { !$0.isLetter })
            var found: Set<String> = []
            for word in words {
                if word.hasPrefix("president") { found.insert("president") }
                if word.hasPrefix("ministr") || word == "minister" { found.insert("minister") }
                if ["rey", "reina", "rei", "king", "queen", "monarca", "monarch"].contains(String(word)) { found.insert("king") }
            }
            return found
        }
        let asked = roles(question)
        let matches = descriptions.indices.filter { !roles(descriptions[$0]).isDisjoint(with: asked) }
        if matches.count == 1 { return matches[0] }
        guard !asked.isEmpty, descriptions.count > 1 else { return nil }
        let possible = descriptions.indices.filter { roles(descriptions[$0]).isEmpty || !roles(descriptions[$0]).isDisjoint(with: asked) }
        return possible.count == 1 ? possible[0] : nil
    }

    static func summary(of figures: [Int: Int], question: String) -> String {
        func line(_ year: Int) -> String { "\(year): \(grouped(figures[year] ?? 0))" }
        let known = figures.keys.sorted()
        guard let last = known.last else { return "" }
        var lines = ["Exact population by year (Wikidata): " + known.map(line).joined(separator: "; ") + "."]
        for year in years(in: question) where figures[year] == nil {
            let near = [known.last { $0 < year }, known.first { $0 > year }].compactMap(\.self).map(line).joined(separator: " and ")
            lines.append("There is no figure for \(year). The nearest years are \(near).")
        }
        lines.append("For now, use the latest figure: \(line(last)). Use these exact figures, not rounded ones. The app shows a chart of them, so do not write a chart or a table.")
        return lines.joined(separator: "\n")
    }

    private static func grouped(_ value: Int) -> String {
        value.formatted(.number.grouping(.automatic).locale(Locale(identifier: "fr_FR"))).map { $0.isNumber || $0 == "-" ? String($0) : " " }.joined()
    }

    private static let populationNames = ["es": "Población", "ca": "Població", "de": "Einwohner", "it": "Popolazione", "pt": "População"]

    static func chart(of figures: [Int: Int], title: String, language: String) -> String? {
        guard figures.count > 1 else { return nil }
        let years = figures.keys.sorted()
        let body: [String: Any] = [
            "type": "line",
            "title": "\(populationNames[language] ?? "Population"): \(String(title.prefix(80)))",
            "labels": years.map(String.init),
            "series": [["name": String(title.prefix(60)), "values": years.map { figures[$0] ?? 0 }] as [String: Any]],
            "note": "Wikidata",
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: body, options: [.sortedKeys, .withoutEscapingSlashes]) else { return nil }
        return "```chart\n\(String(decoding: data, as: UTF8.self))\n```"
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
        request.setValue("QuietGPT/1.0 (https://github.com/pdsdm/QuietGPT) iOS", forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        var (data, response) = try await fetch(request)
        for _ in 0..<Self.waits {
            guard let http = response as? HTTPURLResponse, http.statusCode == 429 || http.statusCode == 503 || Self.isBusy(data) else { break }
            let pause = http.value(forHTTPHeaderField: "Retry-After").flatMap(Double.init) ?? Self.busyWait
            guard pause > 0, pause <= Self.longestWait else { break }
            try await Task.sleep(for: .seconds(pause))
            (data, response) = try await fetch(request)
        }
        let status = (response as? HTTPURLResponse)?.statusCode
        if status == 429 { throw LoadError.limited }
        guard status == 200 else { throw LoadError.failed }
        return try JSONDecoder().decode(Value.self, from: data)
    }

    private static let waits = 4
    private static let longestWait = 8.0
    private static let busyWait = 1.5

    private static func isBusy(_ data: Data) -> Bool {
        data.count < 2000 && data.range(of: Data("too-busy".utf8)) != nil
    }

    private enum LoadError: Error {
        case limited, failed
    }

    private static var failed: ToolResult {
        ToolResult(text: "Wikipedia search failed. Tell the user you could not verify the information.", summary: String(localized: "Wikipedia search failed"), ok: false)
    }

    private struct Parsed: Decodable {
        struct Page: Decodable {
            let text: String
        }
        let parse: Page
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

    private struct Entities: Decodable {
        struct Entity: Decodable {
            let labels: [String: Label]?
            let descriptions: [String: Label]?

            init(from decoder: Decoder) throws {
                let container = try decoder.container(keyedBy: CodingKeys.self)
                labels = try? container.decodeIfPresent([String: Label].self, forKey: .labels)
                descriptions = try? container.decodeIfPresent([String: Label].self, forKey: .descriptions)
            }

            private enum CodingKeys: String, CodingKey {
                case labels, descriptions
            }
        }
        struct Label: Decodable {
            let value: String
        }
        let entities: [String: Entity]?
    }

    private struct Claims: Decodable {
        struct Claim: Decodable {
            let mainsnak: Snak
            let qualifiers: [String: [Snak]]?
            let rank: String?

            var start: String? { qualifiers?["P580"]?.first?.datavalue?.value.time }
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
            let id: String?

            init(from decoder: Decoder) throws {
                let container = try? decoder.container(keyedBy: CodingKeys.self)
                amount = try? container?.decodeIfPresent(String.self, forKey: .amount)
                time = try? container?.decodeIfPresent(String.self, forKey: .time)
                id = try? container?.decodeIfPresent(String.self, forKey: .id)
            }

            private enum CodingKeys: String, CodingKey {
                case amount, time, id
            }
        }
        let claims: [String: [Claim]]?
    }
}
