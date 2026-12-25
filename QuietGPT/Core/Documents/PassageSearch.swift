import Foundation

nonisolated struct Passage: Codable, Equatable, Sendable {
    let page: Int
    let range: NSRange
    let text: String
}

nonisolated struct PassageIndex: Sendable {
    private static let targetCharacters = 220
    private static let maximumCharacters = 400
    private static let paragraphCharacters = 60
    private static let longestLine = 600

    let passages: [Passage]
    private let terms: [[String: Int]]
    private let lengths: [Int]
    private let frequencies: [String: Int]
    private let averageLength: Double

    init(pages: [String]) {
        passages = Self.passages(in: pages)
        var terms: [[String: Int]] = []
        var lengths: [Int] = []
        var frequencies: [String: Int] = [:]
        for passage in passages {
            let words = Self.terms(in: passage.text)
            let counts = words.reduce(into: [String: Int]()) { $0[$1, default: 0] += 1 }
            terms.append(counts)
            lengths.append(words.count)
            for term in counts.keys {
                frequencies[term, default: 0] += 1
            }
        }
        self.terms = terms
        self.lengths = lengths
        self.frequencies = frequencies
        averageLength = max(1, Double(lengths.reduce(0, +)) / Double(max(1, lengths.count)))
    }

    static func passages(in pages: [String]) -> [Passage] {
        pages.enumerated().flatMap { split($0.element, page: $0.offset) }
    }

    func search(_ question: String, limit: Int = 5) -> [Passage] {
        let query = Set(Self.terms(in: question))
        guard !query.isEmpty else { return [] }
        let needed = query.count < 5 ? (query.count + 1) / 2 : (query.count + 2) / 3
        var scored: [(index: Int, score: Double)] = []
        for index in passages.indices {
            var score = 0.0
            var matched = 0
            for term in query {
                guard let count = terms[index][term], let frequency = frequencies[term] else { continue }
                matched += 1
                let rarity = log(1 + (Double(passages.count - frequency) + 0.5) / (Double(frequency) + 0.5))
                let length = 0.25 + 0.75 * Double(lengths[index]) / averageLength
                let weight = Self.vagueTerms.contains(term) ? 0.3 : 1
                score += weight * rarity * Double(count) * 2.2 / (Double(count) + 1.2 * length)
            }
            guard matched >= needed else { continue }
            scored.append((index, score * Double(matched) / Double(query.count)))
        }
        scored.sort { $0.score == $1.score ? $0.index < $1.index : $0.score > $1.score }
        guard let best = scored.first?.score else { return [] }
        return scored.prefix(limit).filter { $0.score >= best * 0.4 }.map { passages[$0.index] }
    }

    static func asksOverview(_ question: String) -> Bool {
        question.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
            .range(of: #"\b(resum\w*|summar\w*|overview|main points|key points|puntos (clave|principales)|punts (clau|principals)|(de|sobre) que (va|trata|es)|de que tracta|what is (this|it|the (file|document|pdf)) about|what('s| is) this)\b"#, options: .regularExpression) != nil
    }

    func reading(_ found: [Passage], limit: Int, numbered: Bool) -> String {
        let whole = passages.reduce(0) { $0 + $1.text.count + 1 }
        if whole <= limit { return Self.text(passages, numbered: numbered) }
        var chosen: Set<Int> = []
        var count = 0
        func add(_ index: Int) {
            guard passages.indices.contains(index), !chosen.contains(index), count + passages[index].text.count < limit else { return }
            chosen.insert(index)
            count += passages[index].text.count + 1
        }
        add(0)
        let hits = found.compactMap { passages.firstIndex(of: $0) }
        hits.forEach(add)
        for hit in hits {
            add(hit + 1)
            add(hit - 1)
        }
        if hits.isEmpty {
            let average = max(1, whole / passages.count)
            let wanted = max(1, limit / average)
            for step in 0..<wanted {
                add(step * passages.count / wanted)
            }
        }
        return Self.text(chosen.sorted().map { passages[$0] }, numbered: numbered)
    }

    private static func text(_ passages: [Passage], numbered: Bool) -> String {
        var lines: [String] = []
        var page: Int?
        for passage in passages {
            if numbered, page != passage.page {
                lines.append("Page \(passage.page + 1):")
                page = passage.page
            }
            lines.append(passage.text)
        }
        return lines.joined(separator: "\n")
    }

    static func excerpt(_ passages: [Passage], limit: Int, numbered: Bool) -> String {
        var parts: [String] = []
        var count = 0
        for passage in passages {
            let part = numbered ? "Page \(passage.page + 1): \(passage.text)" : passage.text
            guard parts.isEmpty || count + part.count <= limit else { break }
            parts.append(part)
            count += part.count + 1
        }
        return String(parts.joined(separator: "\n").prefix(limit))
    }

    static func split(_ text: String, page: Int) -> [Passage] {
        let whole = text as NSString
        var lines: [NSRange] = []
        whole.enumerateSubstrings(in: NSRange(location: 0, length: whole.length), options: [.byLines, .substringNotRequired]) { _, range, _, _ in
            lines += range.length > longestLine ? sentences(in: range, of: whole) : [range]
        }
        let widest = lines.map(\.length).max() ?? 0
        var passages: [Passage] = []
        var open: [String] = []
        var start = 0
        var end = 0

        func close() {
            let joined = joined(open)
            open = []
            guard !joined.isEmpty else { return }
            passages.append(Passage(page: page, range: NSRange(location: start, length: end - start), text: joined))
        }

        for range in lines {
            let line = whole.substring(with: range).trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else {
                close()
                continue
            }
            let heading = Double(range.length) < Double(widest) * 0.6 && line.first?.isUppercase == true && !endsSentence(line)
            if heading, end - start >= paragraphCharacters, open.last.map(endsSentence) == true {
                close()
            }
            if open.isEmpty { start = range.location }
            open.append(line)
            end = NSMaxRange(range)
            let length = end - start
            let short = Double(range.length) < Double(widest) * 0.85
            let full = length >= maximumCharacters && !line.hasSuffix("-")
            if full || endsSentence(line) && (length >= targetCharacters || short && length >= paragraphCharacters) {
                close()
            }
        }
        close()
        return passages
    }

    private static func sentences(in line: NSRange, of whole: NSString) -> [NSRange] {
        var parts: [NSRange] = []
        whole.enumerateSubstrings(in: line, options: [.bySentences, .substringNotRequired]) { _, range, _, _ in
            var rest = range
            while rest.length > longestLine {
                let space = whole.range(of: " ", options: .backwards, range: NSRange(location: rest.location, length: maximumCharacters))
                let end = space.location == NSNotFound || space.location == rest.location ? NSMaxRange(whole.rangeOfComposedCharacterSequence(at: rest.location + maximumCharacters - 1)) : NSMaxRange(space)
                parts.append(NSRange(location: rest.location, length: end - rest.location))
                rest = NSRange(location: end, length: NSMaxRange(rest) - end)
            }
            if rest.length > 0 { parts.append(rest) }
        }
        return parts.isEmpty ? [line] : parts
    }

    private static func endsSentence(_ line: String) -> Bool {
        line.last.map { ".!?".contains($0) } ?? false
    }

    static func joined(_ lines: [String]) -> String {
        var result = ""
        for line in lines {
            if result.isEmpty {
                result = line
            } else if result.last == "-" || result.last == "\u{AD}", result.dropLast().last?.isLetter == true, line.first?.isLowercase == true {
                result.removeLast()
                result += line
            } else {
                result += " " + line
            }
        }
        return result.replacingOccurrences(of: "\u{AD}", with: "")
    }

    static func terms(in text: String) -> [String] {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: nil)
            .lowercased()
            .replacingOccurrences(of: "·", with: "")
            .split { !$0.isLetter && !$0.isNumber }
            .compactMap { part in
                let word = String(part)
                guard word.count > 1 || word.first?.isNumber == true, !stopWords.contains(word) else { return nil }
                return stem(word)
            }
    }

    private static func stem(_ word: String) -> String {
        guard word.first?.isNumber != true else { return word }
        var stem = word
        if stem.count > 3, stem.hasSuffix("s") { stem.removeLast() }
        if stem.count > 4, stem.hasSuffix("r") { stem.removeLast() }
        if stem.count > 3, let last = stem.last, "aeo".contains(last) { stem.removeLast() }
        return String(stem.prefix(5))
    }

    private static let vagueTerms: Set<String> = ["hor", "hour", "time"]

    private static let stopWords: Set<String> = Set("""
    a al algo algun alguna algunos ante antes aqui asi aun cada como con contra cual cuales cualquier cuando cuanto cuanta cuantos cuantas de del desde donde dos el ella ellos en entre era es esa ese eso esta estan este esto estos estoy fue ha hace hacer hago hay he la las le les lo los mas me mi mis mucho muy nada ni no nos o os otra otro para pero poco por porque puede pueden puedo que quien quienes se sea segun ser si sin sobre solo son soy su sus tambien tan tanto te tengo tiene tienen toda todo todos tu tus un una unas uno unos vale valen cuesta cuestan y ya yo oye hola favor porfa gracias dime di decir dice dicen pone ponen ver veo mira mirar buscar busco encontrar encuentro aparece sale habla hablan explica indica menciona dar dan quiero quiere necesito saber sabes documento archivo fichero pdf pagina parte apartado texto informacion
    the an and or of to in on at is are was were be been am do does did can could should would will may might must have has had i you he she it we they them his her its our their my your this that these those there here what which who whom whose where when why how much many about for from with without by as if then than so not please hey tell say says said show find see look read mention mentions mentioned explain explains me us get got need want know document file page section text information any some
    els les uns unes dels als amb per que quin quina quins quines quan quant quanta quants quantes on com es son esta estan hi ha hem han puc pots pot podem veure trobar trobo diu posa surt parla explica tinc te tenim meu meva teu teva seu seva aquest aquesta aquests aquestes aixo allo perque pero mes molt poc tot tota tots totes sense sobre entre fins des si no ni o i jo tu ell ella nosaltres vosaltres ells us ens em et li vull cal saber digues dir costa costen val valen document arxiu fitxer pagina apartat informacio
    """.split(whereSeparator: \.isWhitespace).map(String.init))
}
