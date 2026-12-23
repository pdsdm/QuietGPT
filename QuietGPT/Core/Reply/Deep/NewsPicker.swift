import Foundation

nonisolated struct NewsPicker: Sendable {
    struct Candidate: Equatable, Sendable {
        var title: String
        let url: URL
        let date: Date
        var detail: String
        var rank: Int
        var text = ""

        var host: String { (url.host() ?? "").replacingOccurrences(of: "www.", with: "") }
    }

    let topics: [String]
    let calendar: Calendar
    let now: Date

    private static func compile(_ pattern: String) -> NSRegularExpression? {
        try? NSRegularExpression(pattern: pattern, options: .caseInsensitive)
    }

    private static let digest = compile(#"^(first thing|up first|the rundown|good (morning|evening)|buenos dias|bon dia)\b|\b(daily|morning|evening|weekly) [a-z]+ (brief|briefing|digest|roundup|recap)\b|\bup first from\b|\b(today s (top )?(headlines|news|stories)|headlines (for|of|from)|(top|main|latest|local|breaking|evening|morning) (headlines|stories)|(daily|weekly|morning|evening|news|nightly) (brief|briefing|briefs|roundup|round up|recap|digest|bulletin|wrap|update|rundown|headlines|news podcast)|(early|morning|evening) edition|live updates latest news|quick hits|in brief|news in brief|en breve|roundup|newsletter|podcast|week in (review|pictures|photos)|(photos|pictures|images) of the (day|week)|front pages?|full (episode|show|broadcast)|(news|noticias) (at|a las) \d+|\d ?(am|pm) news|watch live|live (tv|stream|news|radio)|live now|news quiz|crossword|horoscopes?|lottery|obituaries|things to (do|know)|what to know today|and other [a-z]+ news|legible news|titulares (de|del)|titulars (de|del)|(noticias|noticies) (de|d|del) (hoy|avui|dia)|(ultimas|principales|darreres|principals) (noticias|noticies)|resumen (de|del) (la |las )?(dia|semana|noticias|jornada)|resum (de|del) (la |les )?(dia|setmana|noticies)|portadas?|boletin|telediario|telenoticies|informativos?|horoscopo|loteria|programa completo|emision en directo|tv en directo|revista de prensa|(photo )?gallery|galeria de (fotos|imagenes)|nachrichten (am|des|von)|revue de presse|que (hacer|fer) (en|a|al|este|aquest)|agenda (de|del|cultural))\b"#)
    private static let running = compile(#"\b(live( updates?)?|updates|latest|en directo|en vivo|en directe|minuto a minuto|ultima hora|liveblog|video|fotos|photos|opinion|editorial|letters?|analysis|column)\b"#)
    private static let sectionPath = compile(#"/(tags?|topics?|temas?|sections?|seccion(es)?|category|categories|categorias?|authors?|autor(es)?|search|buscar|live-?tv|watch|livestream|live-stream|podcasts?|newsletters?|programas?|schedule|events?|eventos?|agenda|hub|archives?|hemeroteca|page=?\d*|photos?|gallery|galleries|games?|scores?|matches|shop|deals)(/|$)"#)
    private static let blockedHosts: Set<String> = ["youtube.com", "m.youtube.com", "youtu.be", "facebook.com", "instagram.com", "x.com", "twitter.com", "tiktok.com", "reddit.com", "linkedin.com", "pinterest.com", "spotify.com", "open.spotify.com", "podcasts.apple.com", "news.google.com", "t.me", "threads.net", "issuu.com", "legiblenews.com", "wikipedia.org"]
    private static let calendarWords: Set<String> = ["january", "february", "march", "april", "may", "june", "july", "august", "september", "october", "november", "december", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday", "enero", "febrero", "marzo", "abril", "mayo", "junio", "julio", "agosto", "septiembre", "octubre", "noviembre", "diciembre", "lunes", "martes", "miercoles", "jueves", "viernes", "sabado", "domingo", "gener", "febrer", "marc", "maig", "juny", "juliol", "agost", "setembre", "octubre", "novembre", "desembre", "dilluns", "dimarts", "dimecres", "dijous", "divendres", "dissabte", "diumenge", "daily", "today", "yesterday", "tonight", "hoy", "ayer", "avui", "ahir", "week", "semana", "setmana", "news", "noticias", "noticies", "headlines", "titulares", "titulars", "nachrichten", "actualites", "actualidad", "actualitat", "latest", "breaking", "local", "live", "directo", "home", "homepage", "portada", "world", "stories", "updates", "update", "video", "videos", "online", "newspaper", "diario", "diari", "the", "and", "for", "from", "with", "del", "las", "los", "les", "der", "die"]
    private static let aliases: [Set<String>] = [
        ["ai", "ia", "artificial", "openai", "chatgpt"], ["nyc", "york", "manhattan", "brooklyn"], ["usa", "us", "eeuu", "eua", "american", "americans"],
        ["uk", "britain", "british"], ["eu", "ue", "european", "europea", "europeo", "brussels", "bruselas"],
    ]

    private static func has(_ expression: NSRegularExpression?, _ text: String) -> Bool {
        expression?.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    private static func words(_ text: String) -> [String] {
        ToolRouter.normalized(text).split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    static func title(_ raw: String) -> String {
        let parts = raw.components(separatedBy: " | ").flatMap { $0.components(separatedBy: " • ") }.map { $0.trimmingCharacters(in: .whitespaces) }
        guard let first = parts.first else { return raw }
        let main = words(first).count >= 4 ? first : parts.max { words($0).count < words($1).count } ?? first
        let cleaned = DeepText.cleanTitle(main)
        let publisher = #"\s+[-–—]\s+(?=[^-–—]*(?:News|Times|Post|Chicago|CNN|BBC|Reuters|Guardian|Diario|Peri[oó]dico|Noticias|Not[ií]cies|\.com|\.es|\.cat|\.org|\.net|TV|Radio)\b)[^–—]{2,45}$"#
        let short = cleaned.replacingOccurrences(of: publisher, with: "", options: .regularExpression)
        return words(short).count >= 4 ? short : cleaned
    }

    static func detail(_ body: String, title: String) -> String {
        let heading = DeepText.stems(title)
        let lines = body.components(separatedBy: "\n").filter { line in
            guard line.range(of: #"(?i)^(by |por |per )?.{0,40}\b(published|updated|publicado|actualizado|publicat|actualitzat|posted)\b.{0,12}\d"#, options: .regularExpression) == nil else { return false }
            if line.count < 160, line.range(of: #"\d{1,2}[./]\d{1,2}[./]\d{4}\D{1,3}\d{1,2}:\d{2}"#, options: .regularExpression) != nil { return false }
            let stems = DeepText.stems(line)
            return line.count > title.count + 60 || Double(stems.intersection(heading).count) < Double(max(1, stems.count)) * 0.6
        }
        return NewsFeedTool.shortened(lines.joined(separator: " "), limit: 600)
    }

    func isArticle(title: String, url: URL) -> Bool {
        let host = (url.host() ?? "").lowercased().replacingOccurrences(of: "www.", with: "")
        guard url.scheme == "https", !host.isEmpty, url.user == nil, !Self.blockedHosts.contains(host), !host.hasSuffix(".wikipedia.org") else { return false }
        let path = url.path().lowercased()
        let parts = path.split(separator: "/").map(String.init)
        guard let last = parts.last, !Self.has(Self.sectionPath, path) else { return false }
        let slug = last.replacingOccurrences(of: #"\.(html?|php|aspx?|amp)$"#, with: "", options: .regularExpression)
        let slugWords = slug.split { $0 == "-" || $0 == "_" }.filter { $0.contains(where: \.isLetter) }
        let named = slugWords.count >= 4
        let numbered = parts.contains { part in part.range(of: #"\d{6,}|(?=[a-z]*\d)(?=\d*[a-z])[a-z0-9]{9,}"#, options: .regularExpression) != nil }
        guard named || numbered || (slugWords.count >= 2 && parts.count >= 3) else { return false }
        let plain = Self.words(title).joined(separator: " ")
        guard !Self.has(Self.digest, plain) else { return false }
        let hostName = host.replacingOccurrences(of: ".", with: "")
        let content = Self.words(title).filter { word in
            word.count > 2 && !word.allSatisfy(\.isNumber) && !Self.calendarWords.contains(word) && !topics.contains(word) && !hostName.contains(word)
        }
        let dated = title.range(of: #"\b20\d\d\b"#, options: .regularExpression) != nil && !Set(Self.words(title)).isDisjoint(with: Self.calendarWords)
        return Self.words(title).count >= 4 && content.count >= (dated ? 3 : 2)
    }

    func relevance(_ candidate: Candidate) -> Double {
        guard !topics.isEmpty else { return 1 }
        let title = Set(Self.words(NewsFeedTool.withClub(candidate.title)))
        let words = title.union(Self.words(NewsFeedTool.withClub(candidate.text))).union(Self.words(NewsFeedTool.withClub(candidate.detail))).union(Self.words(candidate.url.path()))
        func holds(_ topic: String, in words: Set<String>) -> Bool {
            if let alias = Self.aliases.first(where: { $0.contains(topic) || (topic.hasPrefix("artificia") && $0.contains("ai")) }), !alias.isDisjoint(with: words) { return true }
            return topic.count < 4 ? words.contains(topic) : words.contains { $0.hasPrefix(topic.prefix(6)) }
        }
        let share = Double(topics.count { holds($0, in: words) }) / Double(topics.count)
        return share + (topics.contains { holds($0, in: title) } ? 0.25 : 0)
    }

    func published(_ date: Date, url: URL) -> Date {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = .gmt
        func noon(_ parts: DateComponents) -> Date? {
            guard let year = parts.year, let month = parts.month, let day = parts.day, (1...12).contains(month), (1...31).contains(day) else { return nil }
            return calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12)).map { value in
                calendar.isDate(value, inSameDayAs: now) ? min(value, now) : value
            }
        }
        let path = url.path()
        if let range = path.range(of: #"(?<=[/_-])20\d\d([/-]?)[01]\d\1[0-3]\d(?!\d)"#, options: .regularExpression) {
            let digits = path[range].filter(\.isNumber)
            let parts = DateComponents(year: Int(digits.prefix(4)), month: Int(digits.dropFirst(4).prefix(2)), day: Int(digits.suffix(2)))
            if let written = noon(parts), abs(written.timeIntervalSince(date)) > 2 * 86400, written <= now { return written }
        }
        return date.timeIntervalSince1970.truncatingRemainder(dividingBy: 86400) == 0 ? noon(utc.dateComponents([.year, .month, .day], from: date)) ?? date : date
    }

    private func stems(_ text: String) -> Set<String> {
        let ignored = Set(topics.map { String($0.prefix(6)) }).union(Self.calendarWords.map { String($0.prefix(6)) }).union(["says", "said", "after", "about", "over", "this", "that", "have", "into", "tras", "para", "como", "sobre", "entre", "desde", "their", "will", "were", "been", "their", "than", "when", "what", "amid"])
        return DeepText.stems(text).subtracting(ignored)
    }

    func sameEvent(_ left: Candidate, _ right: Candidate) -> Bool {
        let titles = (stems(left.title), stems(right.title))
        let shared = titles.0.intersection(titles.1).count
        let smaller = min(titles.0.count, titles.1.count)
        guard smaller > 0 else { return left.title == right.title }
        if shared >= 2, Double(shared) / Double(smaller) >= 0.5 { return true }
        func covered(_ title: Set<String>, by other: Candidate) -> Double {
            Double(title.intersection(stems(other.title + " " + other.text.prefix(900))).count) / Double(max(1, title.count))
        }
        let pair = (covered(titles.0, by: right), covered(titles.1, by: left))
        return shared >= 1 && smaller >= 3 && (pair.0 + pair.1 >= 1 || max(pair.0, pair.1) >= 0.7)
    }

    private func quality(_ candidate: Candidate) -> Double {
        let running = Self.has(Self.running, Self.words(candidate.title).joined(separator: " ")) || candidate.url.path().contains("/live")
        return relevance(candidate) + (candidate.text.count >= 400 ? 0.5 : 0) - (running ? 1 : 0) - Double(candidate.rank) * 0.03
    }

    func pick(_ candidates: [Candidate], count: Int) -> [Candidate] {
        var groups: [[Candidate]] = []
        for candidate in candidates.sorted(by: { ($0.rank, $0.url.absoluteString) < ($1.rank, $1.url.absoluteString) }) {
            if let index = groups.firstIndex(where: { group in group.contains { $0.url == candidate.url || sameEvent($0, candidate) } }) {
                groups[index].append(candidate)
            } else {
                groups.append([candidate])
            }
        }
        let ranked = groups.compactMap { group -> (best: Candidate, score: Double)? in
            guard let best = group.max(by: { quality($0) < quality($1) }) else { return nil }
            let hosts = Set(group.map(\.host)).count
            return (best, quality(best) + 0.4 * log2(Double(min(hosts, 6))))
        }.sorted { $0.score > $1.score }.map(\.best)
        var hosts: [String: Int] = [:]
        var first: [Candidate] = []
        var later: [Candidate] = []
        for candidate in ranked {
            hosts[candidate.host, default: 0] += 1
            if hosts[candidate.host, default: 0] <= 2 { first.append(candidate) } else { later.append(candidate) }
        }
        return Array((first + later).prefix(count))
    }
}
