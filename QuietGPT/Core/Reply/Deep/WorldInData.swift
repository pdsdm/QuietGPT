import Foundation

nonisolated struct WorldInData: Sendable {
    typealias Fetch = @Sendable (URLRequest) async throws -> (Data, URLResponse)
    typealias Ask = @Sendable (_ prompt: String, _ maxTokens: Int) async -> String

    struct Candidate: Decodable, Equatable, Sendable {
        let title: String
        let slug: String
        var subtitle: String?
        var source: String?
        let availableEntities: [String]
        let availableTabs: [String]
        let url: URL
    }

    struct Table: Equatable, Sendable {
        var columns: [String]
        var values: [String: [Int: [Double?]]]
    }

    struct Found: Equatable, Sendable {
        let chart: String
        let page: WorldBank.Page
    }

    static let name = "Our World in Data"
    private static let host = "ourworldindata.org"
    private static let from = 1990
    private static let oldest = 12
    private static let maximumSeries = 4

    let fetch: Fetch
    let ask: Ask
    let now: Date

    func chart(for question: String, language: String) async -> Found? {
        let places = WorldBank.places(in: question)
        let years = WorldBank.years(in: DeepIntent.plain(question)).filter { $0 <= currentYear }
        let from = min(years.min() ?? Self.from, currentYear - 10)
        if WorldBank.plan(for: question, now: now, earliest: 1000)?.indicators.map(\.code) == ["SP.POP.TOTL"] {
            return await population(question, places: places, from: from, language: language)
        }
        let words = await topic(question, language: language)
        guard !words.isEmpty, !Task.isCancelled else { return nil }
        let entities = places.map { Self.entity($0) }
        let hits = await search(words)
        let all = hits.filter { candidate in
            entities.isEmpty || entities.allSatisfy { Self.match($0, in: candidate.availableEntities) != nil }
        }
        var left = all
        for _ in 0..<Self.tries {
            guard let main = choose(left, question: question, words: words), !Task.isCancelled else { return nil }
            if let found = await chart(main, all: all, question: question, words: words, places: places, entities: entities, from: from, language: language) { return found }
            left.removeAll { $0 == main }
        }
        return nil
    }

    private static let tries = 3

    private func chart(_ main: Candidate, all: [Candidate], question: String, words: String, places: [WorldBank.Place], entities: [String], from: Int, language: String) async -> Found? {
        let family = entities.count > 1 ? [main] : Self.family(of: main, in: all, words: words)
        let continent = main.availableEntities.filter { Self.continents.contains($0.lowercased()) }
        let whole = main.availableEntities.contains("World") || continent.count != 1 ? "World" : continent[0]
        let chosen = entities.isEmpty ? [whole] : entities.compactMap { Self.match($0, in: main.availableEntities) }
        if entities.isEmpty, !main.availableEntities.contains(whole) { return await ranking(main, language: language) }
        let tables = await withTaskGroup(of: (Int, Table?).self) { group in
            for (index, item) in family.enumerated() { group.addTask { (index, await table(item, entities: chosen, from: from)) } }
            var found: [Int: Table] = [:]
            for await (index, table) in group { found[index] = table }
            return family.indices.compactMap { index in found[index].map { (family[index], $0) } }
        }
        guard let first = tables.first(where: { $0.0 == main }) else { return nil }
        var series: [(name: String, values: [Int: Double])] = []
        if tables.count > 1 {
            series = Self.joined(tables.compactMap { item, table in table.values[chosen[0]].map { (item.title, $0.compactMapValues { $0.first ?? nil }) } })
        } else {
            series = chosen.compactMap { entity in first.1.values[entity].map { (entity, $0.compactMapValues { $0.first ?? nil }) } }
        }
        let isFamily = tables.count > 1 && series.count > 1
        let shown = tables.first { $0.0.title == series.first?.name }?.0 ?? main
        if tables.count > 1, !isFamily { series = series.map { ("World", $0.values) } }
        return await draw(shown, question: question, series: series, isFamily: isFamily, places: places, language: language, whole: whole)
    }

    private func population(_ question: String, places: [WorldBank.Place], from: Int, language: String) async -> Found? {
        guard let url = URL(string: "https://\(Self.host)/grapher/population"), let indicator = WorldBankIndicator.find("SP.POP.TOTL") else { return nil }
        let entities = places.isEmpty ? ["World"] : places.map(Self.entity)
        let item = Candidate(title: "Population", slug: "population", availableEntities: entities, availableTabs: ["LineChart"], url: url)
        guard let table = await table(item, entities: entities, from: from) else { return nil }
        let series = entities.compactMap { entity in table.values[entity].map { (name: entity, values: $0.compactMapValues { $0.first ?? nil }) } }
        return await draw(item, question: question, series: series, isFamily: false, places: places, language: language, title: indicator.title(language), measure: indicator.unit(language))
    }

    private func topic(_ question: String, language: String) async -> String {
        let raw = await ask("Question: \(question)\n\nWrite the statistic that this question asks for as two to four English words, without the country. Examples:\nesperanza de vida en Japón = life expectancy\nconsumo de carne en Francia = meat consumption\nnúmero de tigres en el mundo = tiger population\nventas de coches = car sales\nWrite only the English words.", 16)
        let line = raw.components(separatedBy: "\n").first { !$0.trimmingCharacters(in: .whitespaces).isEmpty } ?? ""
        return Self.subject(line)
    }

    private static let regions: [String: [String: String]] = [
        "africa": ["es": "África", "ca": "Àfrica", "fr": "Afrique", "de": "Afrika"],
        "asia": ["es": "Asia", "ca": "Àsia", "fr": "Asie", "de": "Asien"],
        "europe": ["es": "Europa", "ca": "Europa", "fr": "Europe", "de": "Europa"],
    ]
    private static let continents: Set<String> = ["africa", "asia", "europe", "north america", "south america", "oceania"]

    static func subject(_ line: String) -> String {
        var words = DeepIntent.plain(line.components(separatedBy: "=").last ?? line).split(separator: " ").map(String.init)
        if let index = words.lastIndex(of: "in"), index > 0 {
            let tail = words[(index + 1)...].joined(separator: " ")
            if tail.hasSuffix("world") || continents.contains(tail) || !WorldBank.places(in: tail).isEmpty { words = Array(words[..<index]) }
        }
        let kept = words.filter { !["worldwide", "globally", "global", "africa", "asia", "europe", "oceania"].contains($0) }
        if !kept.isEmpty { words = kept }
        let text = words.prefix(6).joined(separator: " ")
        return text.count >= 3 ? text : ""
    }

    private func search(_ words: String) async -> [Candidate] {
        struct Reply: Decodable { let results: [Candidate] }
        var parts = URLComponents()
        parts.scheme = "https"
        parts.host = Self.host
        parts.path = "/api/search"
        parts.queryItems = [URLQueryItem(name: "q", value: words), URLQueryItem(name: "type", value: "charts"), URLQueryItem(name: "hitsPerPage", value: "10")]
        guard let url = parts.url, let data = await load(url), let reply = try? JSONDecoder().decode(Reply.self, from: data) else { return [] }
        var seen: Set<URL> = []
        return reply.results.filter { $0.url.host() == Self.host && $0.availableTabs.contains("LineChart") && seen.insert($0.url).inserted }
    }

    private func choose(_ candidates: [Candidate], question: String, words: String) -> Candidate? {
        let wanted = Self.keys(words)
        guard !wanted.isEmpty else { return nil }
        let fitting = candidates.filter { wanted.isSubset(of: Self.keys($0.title)) }
        return Self.best(of: fitting, wanted: wanted, question: question)
    }

    static func best(of list: [Candidate], wanted: Set<String>, question: String) -> Candidate? {
        let asksShare = DeepIntent.plain(question).range(of: #"\b(share|percent\w*|porcentaje|percentatge|proporcion|parte|per|por|tasa|rate)\b"#, options: .regularExpression) != nil
        let asked = Set(DeepIntent.plain(question).split(separator: " ").filter { $0.count >= 5 }.map { String($0.prefix(5)) })
        func cost(_ item: Candidate) -> Int {
            let isShare = item.title.range(of: #"(?i)\b(share|percentage|per [\d,]+|per person|per capita|ratio|vs\.?)\b"#, options: .regularExpression) != nil
            return keys(item.title).subtracting(wanted).filter { !asked.contains(String($0.prefix(5))) }.count + (isShare && !asksShare ? 4 : 0)
        }
        return list.enumerated().min { (cost($0.element), $0.offset) < (cost($1.element), $1.offset) }?.element
    }

    private static let species: [String: [String: String]] = [
        "black rhino": ["es": "Rinoceronte negro", "ca": "Rinoceront negre", "fr": "Rhinocéros noir", "de": "Spitzmaulnashorn"],
        "southern white rhino": ["es": "Rinoceronte blanco del sur", "ca": "Rinoceront blanc del sud", "fr": "Rhinocéros blanc du Sud", "de": "Südliches Breitmaulnashorn"],
        "northern white rhino": ["es": "Rinoceronte blanco del norte", "ca": "Rinoceront blanc del nord", "fr": "Rhinocéros blanc du Nord", "de": "Nördliches Breitmaulnashorn"],
        "indian rhino": ["es": "Rinoceronte indio", "ca": "Rinoceront de l'Índia", "fr": "Rhinocéros indien", "de": "Panzernashorn"],
        "javan rhino": ["es": "Rinoceronte de Java", "ca": "Rinoceront de Java", "fr": "Rhinocéros de Java", "de": "Java-Nashorn"],
        "sumatran rhino": ["es": "Rinoceronte de Sumatra", "ca": "Rinoceront de Sumatra", "fr": "Rhinocéros de Sumatra", "de": "Sumatra-Nashorn"]
    ]
    private static let aliases = ["sold": "sale", "supply": "consumption", "consumed": "consumption", "produced": "production", "tourism": "tourist", "vehicle": "car", "working": "work", "worked": "work", "died": "death"]
    private static let general: Set<String> = ["the", "of", "in", "and", "per", "by", "for", "a", "an", "number", "amount", "total", "population", "count", "rate", "share", "average", "annual", "yearly", "world", "global", "people", "person", "capita", "size", "quantity", "level", "from", "new", "arrival"]

    static func keys(_ text: String) -> Set<String> {
        var found: Set<String> = []
        for piece in DeepIntent.plain(text).split(separator: " ") where piece.count >= 3 {
            var word = String(piece)
            if word.count > 3, word.hasSuffix("s"), !word.hasSuffix("ss") { word.removeLast() }
            word = aliases[word] ?? word
            if !general.contains(word) { found.insert(String(word.prefix(7))) }
        }
        return found
    }

    static func family(of main: Candidate, in all: [Candidate], words: String) -> [Candidate] {
        let ending = main.title.split(separator: " ").suffix(2).joined(separator: " ").lowercased()
        let subject = keys(ending)
        let own = keys(main.title).subtracting(subject)
        guard main.title.split(separator: " ").count > 2, !own.isEmpty, own.isDisjoint(with: keys(words)), !subject.isEmpty, subject.isSubset(of: keys(words)) else { return [main] }
        let others = all.filter { $0 != main && $0.source != nil && $0.title.lowercased().hasSuffix(" " + ending) && $0.availableEntities.contains("World") }
        return [main] + others.prefix(5)
    }

    static func joined(_ lines: [(name: String, values: [Int: Double])]) -> [(name: String, values: [Int: Double])] {
        let sorted = lines.sorted { ($0.values.max { $0.key < $1.key }?.value ?? 0) > ($1.values.max { $0.key < $1.key }?.value ?? 0) }
        guard let first = sorted.first, let top = first.values.max(by: { $0.key < $1.key })?.value else { return [] }
        var years = Set(first.values.keys)
        var kept = [first]
        for line in sorted.dropFirst() where kept.count < maximumSeries {
            guard let latest = line.values.max(by: { $0.key < $1.key })?.value, latest * 100 >= top else { continue }
            let shared = years.intersection(line.values.keys)
            guard shared.count >= 4 else { continue }
            years = shared
            kept.append(line)
        }
        return kept.map { ($0.name, $0.values.filter { years.contains($0.key) }) }
    }

    private func table(_ item: Candidate, entities: [String], from: Int) async -> Table? {
        guard let url = Self.address(item.url, entities: entities, time: "\(from)..latest"), let data = await load(url) else { return nil }
        return Self.parse(String(decoding: data, as: UTF8.self))
    }

    private func ranking(_ item: Candidate, language: String) async -> Found? {
        guard let url = Self.address(item.url, entities: [], time: "latest"), let data = await load(url), let table = Self.parse(String(decoding: data, as: UTF8.self), countriesOnly: true) else { return nil }
        let year = table.values.values.flatMap(\.keys).max() ?? 0
        let rows = table.values.compactMap { place, years in (years[year]?.first ?? nil).map { (place, $0) } }.sorted { $0.1 > $1.1 }.prefix(8)
        guard rows.count >= 3, year >= currentYear - Self.oldest else { return nil }
        let title = await translated([item.title], language: language)[0]
        return finish(item, title: "\(title), \(year)", type: "bar", labels: rows.map(\.0), series: [(title, rows.map(\.1))], unit: nil, year: year, language: language)
    }

    private func draw(_ item: Candidate, question: String, series: [(name: String, values: [Int: Double])], isFamily: Bool, places: [WorldBank.Place], language: String, title: String? = nil, measure: String? = nil, whole: String = "World") async -> Found? {
        guard let first = series.first else { return nil }
        let all = series.dropFirst().reduce(Set(first.values.keys)) { $0.intersection($1.values.keys) }.sorted()
        let years = Self.spread(all)
        guard years.count >= 4, let start = years.first, let last = years.last, last >= currentYear - Self.oldest else { return nil }
        let words = title != nil && !isFamily ? [title ?? ""] : await translated(isFamily ? series.map { $0.name.split(separator: " ").dropLast().joined(separator: " ") } : [item.title], language: language)
        let names = isFamily ? words : places.isEmpty ? [Self.regions[whole.lowercased()]?[language] ?? (whole == "World" ? WorldBank.Place(code: "1W").name(language) : whole)] : places.map { $0.name(language) }
        guard names.count == series.count, Set(names).count == names.count else { return nil }
        let shown = isFamily ? question.prefix(1).uppercased() + question.dropFirst() : "\(words[0]): \(names.joined(separator: ", "))"
        var measured = measure
        if measured == nil { measured = await unit(item) }
        return finish(item, title: "\(shown), \(start)–\(last)", type: "line", labels: years.map(String.init), series: zip(names, series).map { name, line in (name, years.compactMap { line.values[$0] }) }, unit: measured, year: last, language: language, isFamily: isFamily)
    }

    static func spread(_ years: [Int]) -> [Int] {
        let step = max(1, Int((Double(years.count) / 38).rounded(.up)))
        guard step > 1 else { return years }
        var places = years.indices.filter { (years.count - 1 - $0) % step == 0 || $0 == 0 }
        if places.count > 2, (places[1] - places[0]) * 2 <= step { places.remove(at: 1) }
        return places.map { years[$0] }
    }

    private func finish(_ item: Candidate, title: String, type: String, labels: [String], series: [(name: String, values: [Double])], unit: String?, year: Int, language: String, isFamily: Bool = false) -> Found? {
        let rounded = series.map { (name: String($0.name.prefix(60)), values: $0.values.map { value in abs(value) >= 1000 ? value.rounded() : (value * 100).rounded() / 100 }) }
        let place = String(item.slug.prefix(80))
        let note = switch language {
        case "es": "Fuente: \(Self.name) (\(place)). Último dato: \(year)."
        case "ca": "Font: \(Self.name) (\(place)). Última dada: \(year)."
        case "fr": "Source : \(Self.name) (\(place)). Dernière donnée : \(year)."
        case "de": "Quelle: \(Self.name) (\(place)). Letzter Wert: \(year)."
        default: "Source: \(Self.name) (\(place)). Latest data: \(year)."
        }
        let part = switch language {
        case "es": "Solo especies con datos de los mismos años. "
        case "ca": "Només espècies amb dades dels mateixos anys. "
        case "fr": "Seulement les espèces avec des données des mêmes années. "
        case "de": "Nur Arten mit Daten aus denselben Jahren. "
        default: "Only species with data for the same years. "
        }
        guard let chart = DeepCharts.block(type: type, title: String(title.prefix(120)), unit: unit, labels: labels, series: rounded, note: (isFamily ? part : "") + note) else { return nil }
        return Found(chart: chart, page: WorldBank.Page(url: item.url, title: "\(Self.name): \(item.title)"))
    }

    private func translated(_ lines: [String], language: String) async -> [String] {
        guard language != "en" else { return lines }
        var found: [String] = []
        for line in lines {
            if let known = Self.species[line.lowercased()]?[language] {
                found.append(known)
                continue
            }
            let raw = await ask("Translate to \(DeepLanguage.name(language)): \(line)\n\nWrite only the translation.", 30)
            let first = raw.components(separatedBy: "\n").first { !$0.trimmingCharacters(in: .whitespaces).isEmpty } ?? ""
            let text = first.trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: "*\"“”.")))
            guard !text.isEmpty, text.count <= line.count * 2 + 20, text.contains("(") == line.contains("("), !text.contains("\"") else { return lines }
            found.append(text.prefix(1).uppercased() + text.dropFirst())
        }
        return found
    }

    private func unit(_ item: Candidate) async -> String? {
        struct Meta: Decodable {
            struct Column: Decodable {
                var unit: String?
                var shortUnit: String?
            }
            let columns: [String: Column]
        }
        guard let url = Self.address(item.url, entities: [], time: nil, kind: ".metadata.json"), let data = await load(url), let meta = try? JSONDecoder().decode(Meta.self, from: data), meta.columns.count == 1, let column = meta.columns.first?.value else { return nil }
        let unit = [column.shortUnit, column.unit].compactMap { $0 }.first { !$0.isEmpty && $0.count <= 12 }
        return unit.flatMap { ["%", "$", "€", "kg", "g", "t", "km", "°C", "TWh", "kWh"].contains($0) ? $0 : nil }
    }

    private var currentYear: Int { Calendar(identifier: .gregorian).component(.year, from: now) }

    static func address(_ page: URL, entities: [String], time: String?, kind: String = ".csv") -> URL? {
        guard var parts = URLComponents(url: page, resolvingAgainstBaseURL: false), parts.host == host, parts.path.hasPrefix("/grapher/") || parts.path.hasPrefix("/explorers/") else { return nil }
        parts.path += kind
        var items = (parts.queryItems ?? []).filter { !["tab", "country", "time", "csvType"].contains($0.name) }
        items.append(URLQueryItem(name: "useColumnShortNames", value: "true"))
        if let time { items += [URLQueryItem(name: "csvType", value: "filtered"), URLQueryItem(name: "tab", value: "chart"), URLQueryItem(name: "time", value: time)] }
        if time == "latest" { items = items.map { $0.name == "tab" ? URLQueryItem(name: "tab", value: "map") : $0 } }
        if !entities.isEmpty { items.append(URLQueryItem(name: "country", value: "~" + entities.joined(separator: "~"))) }
        parts.queryItems = items
        return parts.url
    }

    static func parse(_ text: String, countriesOnly: Bool = false) -> Table? {
        let lines = text.split(whereSeparator: \.isNewline).map(cells)
        guard let header = lines.first, header.count >= 4, header[0].lowercased() == "entity", header[2].lowercased() == "year" else { return nil }
        var values: [String: [Int: [Double?]]] = [:]
        for row in lines.dropFirst() where row.count == header.count {
            guard let year = Int(row[2]), !countriesOnly || (row[1].count == 3 && row[1].allSatisfy(\.isLetter)) else { continue }
            let numbers = row.dropFirst(3).map { Double($0) }
            if numbers.first.flatMap({ $0 })?.isFinite == true { values[row[0], default: [:]][year] = Array(numbers) }
        }
        return values.isEmpty ? nil : Table(columns: Array(header.dropFirst(3)), values: values)
    }

    private static func cells(_ line: Substring) -> [String] {
        var found = [""]
        var quoted = false
        for character in line {
            if character == "\"" { quoted.toggle() } else if character == ",", !quoted { found.append("") } else { found[found.count - 1].append(character) }
        }
        return found
    }

    private static let entityNames = ["EU": "European Union (27)", "1W": "World", "TR": "Turkey", "CD": "Democratic Republic of Congo", "CI": "Cote d'Ivoire", "BA": "Bosnia and Herzegovina", "HK": "Hong Kong", "MM": "Myanmar", "PS": "Palestine", "SZ": "Eswatini"]

    static func entity(_ place: WorldBank.Place) -> String {
        entityNames[place.code] ?? Locale(identifier: "en").localizedString(forRegionCode: place.code) ?? place.code
    }

    private static func match(_ entity: String, in list: [String]) -> String? {
        list.first { DeepIntent.plain($0) == DeepIntent.plain(entity) }
    }

    private func load(_ url: URL) async -> Data? {
        var request = URLRequest(url: url, timeoutInterval: 8)
        request.setValue("application/json, text/csv", forHTTPHeaderField: "Accept")
        guard !Task.isCancelled, let (data, response) = try? await fetch(request), (response as? HTTPURLResponse)?.statusCode == 200, data.count <= 2_000_000 else { return nil }
        return data
    }
}
