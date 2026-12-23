import Foundation

nonisolated enum DeepText {
    static func stems(_ text: String) -> Set<String> {
        Set(ToolRouter.normalized(text).split { !$0.isLetter && !$0.isNumber }.flatMap { word -> [String] in
            guard word.unicodeScalars.contains(where: isDense) else { return word.count >= 4 ? [String(word.prefix(6))] : [] }
            return zip(word, word.dropFirst()).map { String([$0, $1]) }
        })
    }

    private static func isDense(_ scalar: Unicode.Scalar) -> Bool {
        (0x3040...0x30FF).contains(scalar.value) || (0x3400...0x9FFF).contains(scalar.value) || (0xAC00...0xD7AF).contains(scalar.value)
    }

    static func words(_ text: String) -> Int {
        text.split(whereSeparator: \.isWhitespace).count
    }

    static func sentences(_ text: String) -> [String] {
        var found: [String] = []
        text.enumerateSubstrings(in: text.startIndex..., options: .bySentences) { sentence, _, _, _ in
            let value = sentence?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !value.isEmpty else { return }
            if let last = found.last, last.range(of: #"\b(EE|Sr|Sra|Dr|Dra|aprox|núm|St|Mr|Mrs|Ms)\.$"#, options: .regularExpression) != nil {
                found[found.count - 1] = last + " " + value
            } else {
                found.append(value)
            }
        }
        return found
    }

    static func withLocalNumbers(_ text: String, language: String) -> String {
        guard ["es", "ca", "de"].contains(language) else { return text }
        var result = text
        for pattern in [#"(?<![\d.,])\d{1,3}(?:,\d{3}){2,}(?![\d.,]*\d)"#, #"(?<![\d.,])[1-9]\d{0,2},\d{3}(?![\d.,]*\d)(?!\s*(?:%|millones|milions|Millionen|mil\b|billones))"#] {
            while let range = result.range(of: pattern, options: .regularExpression) {
                result.replaceSubrange(range, with: result[range].replacingOccurrences(of: ",", with: "."))
            }
        }
        return result.replacingOccurrences(of: #"(?<![\d.,])(\d{1,3})\.(\d{1,2})(?=\s*(?:%|puntos|punts|millones|milions|Millionen|millions|°C|€|kg\b|litros|litres))"#, with: "$1,$2", options: .regularExpression)
    }

    static func sources(in text: String, limit: Int = 6000) -> [DeepSource] {
        entries(in: text).compactMap { entry in
            let lines = entry.components(separatedBy: "\n")
            func value(_ key: String) -> String? {
                lines.first { $0.hasPrefix(key + ": ") }.map { String($0.dropFirst(key.count + 2)).trimmingCharacters(in: .whitespaces) }
            }
            guard let link = value("URL"), let url = URL(string: link), url.scheme == "https", url.host() != nil, url.user == nil else { return nil }
            let heading = lines.first { $0.hasPrefix("# ") }.map { String($0.dropFirst(2)) }
            let title = cleanTitle(value("Title").flatMap { $0 == "N/A" ? nil : $0 } ?? heading ?? "")
            let start = lines.firstIndex { line in !["# ", "URL: ", "Published: ", "Author: ", "Highlights:", "Title: "].contains { line.hasPrefix($0) } } ?? lines.count
            let body = body(lines.dropFirst(start), title: title)
            guard !title.isEmpty, body.count >= 120 else { return nil }
            let tables = entry.contains("|") ? lines.dropFirst(start).joined(separator: "\n") : ""
            return DeepSource(title: title, url: url, date: value("Published").flatMap(date), text: String(body.prefix(limit)), tables: tables)
        }
    }

    private static let entryStart = try? NSRegularExpression(pattern: #"^(?:Title: |# ).*\nURL: \S"#, options: .anchorsMatchLines)

    private static func entries(in text: String) -> [String] {
        let starts = (entryStart?.matches(in: text, range: NSRange(text.startIndex..., in: text)) ?? []).compactMap { Range($0.range, in: text)?.lowerBound }
        return zip(starts, starts.dropFirst() + [text.endIndex]).map { String(text[$0..<$1]) }
    }

    static func date(_ text: String) -> Date? {
        (try? Date(text, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
            ?? (try? Date(text, strategy: .iso8601))
            ?? (try? Date(text, strategy: Date.ISO8601FormatStyle().year().month().day()))
    }

    static func cleanTitle(_ title: String) -> String {
        let parts = title.components(separatedBy: " | ")
        let name = parts.first ?? title
        let first = words(name) < 2 ? parts.dropFirst().first { words($0) >= 4 } ?? name : name
        let cut = first.replacingOccurrences(of: #"\s+[-–—]\s+[^-–—]{2,32}$"#, with: "", options: .regularExpression)
        return (cut.split(separator: " ").count >= 4 ? cut : first).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static let noise = #"(?i)\b(cookies?|newsletter|suscr[ií]b|subscribe|sign up|log ?in|inicia sesi[oó]n|advertisement|publicidad|all rights reserved|derechos reservados|read more|leer m[aá]s|click here|follow us|s[ií]guenos|share this|compartir en|javascript|your browser|privacy policy|getty images|whatsapp|download the app|©)|\bweb_fetch_exa\b|^Error fetching "#

    private static func body(_ lines: ArraySlice<String>, title: String) -> String {
        var seen: Set<String> = []
        return lines.compactMap { line -> String? in
            var text = line.replacingOccurrences(of: #"!\[[^\]]*\]\([^)]*\)"#, with: "", options: .regularExpression)
                .replacingOccurrences(of: #"\[([^\]]*)\]\([^)]*\)"#, with: "$1", options: .regularExpression)
                .replacingOccurrences(of: #"https?://\S+"#, with: "", options: .regularExpression)
                .replacingOccurrences(of: #"[<‹]/?[a-zA-Z][^<>‹›]*[>›]"#, with: "", options: .regularExpression)
                .replacingOccurrences(of: #"\[\d+\]|[*_`]+"#, with: "", options: .regularExpression)
                .replacingOccurrences(of: #"^[\s>#•|-]+"#, with: "", options: .regularExpression)
            text = text.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
            guard text.count >= 50, text.range(of: noise, options: .regularExpression) == nil, seen.insert(text).inserted else { return nil }
            return text
        }.joined(separator: "\n")
    }

    private static let amount = #"(?i)\d[\d.,\u{00A0}]*\s?(€|\$|£|euros?|d[oó]lar(es)?|usd|eur)(?!\p{L})|[€$£]\s?\d"#

    static func passages(for topic: String, question: String, in sources: [DeepSource], used: Set<String>, limit: Int, perSource: Int = 4, prefersAmounts: Bool = false) -> (text: String, keys: [String], urls: [URL]) {
        let wanted = stems(topic)
        let general = stems(question)
        var pieces: [(source: Int, order: Int, text: String, stems: Set<String>)] = []
        for (index, source) in sources.enumerated() {
            for (order, paragraph) in source.text.components(separatedBy: "\n").flatMap({ split($0) }).enumerated() {
                pieces.append((index, order, paragraph, stems(paragraph)))
            }
        }
        var frequency: [String: Int] = [:]
        for piece in pieces { for stem in piece.stems { frequency[stem, default: 0] += 1 } }
        let count = Double(max(1, pieces.count))
        func weight(_ stem: String) -> Double { log(1 + count / Double(frequency[stem] ?? 1)) }
        let scored = pieces.map { piece -> (piece: (source: Int, order: Int, text: String, stems: Set<String>), score: Double) in
            var score = piece.stems.intersection(wanted).map(weight).reduce(0, +) * 2 + piece.stems.intersection(general).map(weight).reduce(0, +)
            score += piece.order == 0 ? 1 : 0
            if prefersAmounts, piece.text.range(of: amount, options: .regularExpression) != nil { score += 8 }
            score -= Double(piece.source) * 0.25
            if used.contains(piece.text) { score = score * 0.3 - 2 }
            return (piece, score)
        }.sorted { $0.score > $1.score }
        var kept: [(source: Int, order: Int, text: String)] = []
        var size = 0
        var each: [Int: Int] = [:]
        for item in scored where size < limit {
            guard each[item.piece.source, default: 0] < perSource, size + item.piece.text.count <= limit else { continue }
            guard !kept.contains(where: { similar(stems($0.text), item.piece.stems) >= 0.7 }) else { continue }
            kept.append((item.piece.source, item.piece.order, item.piece.text))
            each[item.piece.source, default: 0] += 1
            size += item.piece.text.count
        }
        let groups = Dictionary(grouping: kept, by: \.source).sorted { $0.key < $1.key }
        let text = groups.map { index, items in
            "\(sources[index].host):\n" + items.sorted { $0.order < $1.order }.map(\.text).joined(separator: "\n")
        }.joined(separator: "\n\n")
        return (ToolHTTP.untrustedText(text, limit: limit + 600), kept.map(\.text), groups.map { sources[$0.key].url })
    }

    private static func split(_ paragraph: String) -> [String] {
        guard paragraph.count > 600 else { return [paragraph] }
        var parts: [String] = []
        var current = ""
        for sentence in sentences(paragraph) {
            if !current.isEmpty, current.count + sentence.count > 500 {
                parts.append(current)
                current = ""
            }
            current += (current.isEmpty ? "" : " ") + sentence.prefix(500)
        }
        if !current.isEmpty { parts.append(current) }
        return parts
    }

    static func coverage(of title: String, in sources: [DeepSource]) -> Double {
        let wanted = stems(title)
        guard !wanted.isEmpty else { return 1 }
        let pieces = sources.flatMap { $0.text.components(separatedBy: "\n") }
        let scores = pieces.map { Double(stems($0).intersection(wanted).count) / Double(wanted.count) }.sorted(by: >).prefix(4)
        return scores.reduce(0, +) / 4
    }

    static func similar(_ left: Set<String>, _ right: Set<String>) -> Double {
        let smaller = min(left.count, right.count)
        guard smaller >= 4 else { return left == right && !left.isEmpty ? 1 : 0 }
        return Double(left.intersection(right).count) / Double(smaller)
    }

    static func loops(_ text: String) -> Bool {
        let words = text.split(whereSeparator: \.isWhitespace)
        guard words.count >= 60 else { return false }
        let tail = words.suffix(12)
        let head = words.dropLast(12).suffix(160)
        guard head.count >= 12 else { return false }
        let list = Array(head)
        let end = Array(tail)
        return (0...(list.count - 12)).contains { Array(list[$0..<($0 + 12)]) == end }
    }

    static func prose(_ text: String) -> String {
        var paragraphs: [String] = []
        var run: [String] = []
        func close() {
            guard !run.isEmpty else { return }
            paragraphs.append(run.joined(separator: " "))
            run = []
        }
        for line in text.components(separatedBy: "\n") {
            var trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("```") {
                if run.isEmpty || !(run.last?.hasSuffix(":") ?? false) { close() }
                continue
            }
            if trimmed.range(of: #"^(#{1,6}\s|[-*_=]{3,}$|\|)"#, options: .regularExpression) != nil || trimmed.range(of: #"^\*\*[^*]{1,90}\*\*:?$"#, options: .regularExpression) != nil {
                close()
                continue
            }
            if let marker = trimmed.range(of: #"^(?:[-*•▪◦]|\d{1,2}[.)])\s+"#, options: .regularExpression) {
                trimmed = String(trimmed[marker.upperBound...])
                if let last = trimmed.last, !".!?:;…\"”»)".contains(last) { trimmed += "." }
                run.append(trimmed)
                if run.map(\.count).reduce(0, +) > 550 { close() }
            } else {
                close()
                paragraphs.append(trimmed)
            }
        }
        close()
        return paragraphs.joined(separator: "\n\n")
    }

    static func outline(_ text: String, limit: Int = 3, keepsLead: Bool = false) -> (prose: [String], points: [String]) {
        var prose: [String] = []
        var points: [String] = []
        for line in text.components(separatedBy: "\n") {
            let trimmed = tightBold(line.trimmingCharacters(in: .whitespaces))
            if trimmed.count < 3 || trimmed.range(of: #"^(#{1,6}\s|[-*_=]{3,}$|\||```)"#, options: .regularExpression) != nil { continue }
            let isLead = keepsLead && prose.isEmpty && points.isEmpty && !trimmed.hasSuffix(":") && !trimmed.hasSuffix(":**")
            if !isLead, trimmed.range(of: #"^\*\*[^*]{1,89}[^*.!]\*\*:?$"#, options: .regularExpression) != nil { continue }
            if let marker = trimmed.range(of: #"^(?:[-*•▪◦]|\d{1,2}[.)])\s+"#, options: .regularExpression) {
                points.append(tightBold(String(trimmed[marker.upperBound...])).replacingOccurrences(of: #"^(\*\*[^*]+(?:\*\*:|:\*\*))\s*[-–•]\s+"#, with: "$1 ", options: .regularExpression))
            } else {
                prose.append(trimmed)
            }
        }
        return (Array(prose.prefix(4)), Array(points.prefix(limit)))
    }

    static func evenBold(_ text: String) -> String {
        (text.components(separatedBy: "**").count - 1).isMultiple(of: 2) ? text : text.replacingOccurrences(of: "**", with: "").trimmingCharacters(in: .whitespaces)
    }

    static func tightBold(_ text: String) -> String {
        guard text.hasPrefix("**"), let end = text.range(of: "**", range: text.index(text.startIndex, offsetBy: 2)..<text.endIndex) else { return text }
        let inner = text[text.index(text.startIndex, offsetBy: 2)..<end.lowerBound].trimmingCharacters(in: .whitespaces)
        return inner.isEmpty ? text : "**\(inner)**\(text[end.upperBound...])"
    }

    static func joined(prose: [String], points: [String]) -> String {
        (prose + [points.map { "- " + $0 }.joined(separator: "\n")]).filter { !$0.isEmpty }.joined(separator: "\n\n")
    }

    static func withoutRepeats(_ text: String, earlier: inout [Set<String>]) -> String {
        text.components(separatedBy: "\n\n").compactMap { paragraph -> String? in
            let kept = sentences(paragraph).filter { sentence in
                let stems = stems(sentence)
                guard stems.count >= 4 else { return true }
                if earlier.contains(where: { similar($0, stems) >= 0.8 && min($0.count, stems.count) * 2 >= max($0.count, stems.count) }) { return false }
                earlier.append(stems)
                return true
            }
            return kept.isEmpty ? nil : kept.joined(separator: " ")
        }.joined(separator: "\n\n")
    }

    private static let talk = #"(?i)\b(the|this|these|provided|el|la|los|las|este|esta|segun el|según el|aquest|aquesta)\s+(provided\s+)?(material|sources? (say|says|do|does|provided)|section|sección|secció|article (explains|says)|art[ií]culo (explica|dice)|texto proporcionado|material proporcionado|fuentes (no|dicen|indican))\b|\b(as an ai|como (ia|inteligencia artificial))\b"#

    private static let figure = #"\b((el|la|los|las|the|els|les) )?(gr[aàá]fic[oa]s?|figuras?|tablas?|cuadros?|figures?|charts?|tables?|graph|taula)( (\d+|de barras|de l[ií]neas))\b|\b(the|this|el|la) (bar |line )?(chart|graph|gr[aá]fic[oa]) (shows?|muestra|indica)\b"#
    private static let summing = #"(?i)^(en resumen|est[oa]s puntos|these points|en conjunto|en conclusi[oó]n|en definitiva|en resum|en conclusi[oó]|in summary|in conclusion|to sum up|overall)\b"#
    private static let site = #"(?i)^(?:en|seg[uú]n|segons|according to|on|los datos|the data|data)\b[^.,;]{0,50}?\b[a-z][a-z0-9-]{1,40}(?:\.[a-z]{2,12}){1,2}\b(?:,\s*|\s(?:[\p{L}]+\s){0,4}?(?:que|that)\s)"#

    private static func withoutSite(_ sentence: String) -> String {
        guard let range = sentence.range(of: site, options: .regularExpression) else { return sentence }
        let rest = sentence[range.upperBound...]
        return words(String(rest)) < 4 ? sentence : rest.prefix(1).uppercased() + rest.dropFirst()
    }

    static func withoutTalk(_ text: String) -> String {
        text.replacingOccurrences(of: #"(?i)[;,]\s*el texto (?:menciona|indica|dice|explica)[^.*]*"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"(?i)\bel texto (?:menciona|indica|dice|explica) que\s+"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"(?i)\s*\([^()]{0,30}\bmaterial(es|s)?\b[^()]{0,12}\)"#, with: "", options: .regularExpression).components(separatedBy: "\n\n").compactMap { paragraph -> String? in
            let kept = sentences(paragraph).filter { sentence in
                ![talk, "(?i)" + figure, summing].contains { sentence.range(of: $0, options: .regularExpression) != nil }
            }.map(withoutSite)
            return kept.isEmpty ? nil : kept.joined(separator: " ")
        }.joined(separator: "\n\n")
    }

    private static let pointer = #"(?i)^(these|those|this|it|they|such|he|she|however|instead|therefore|estos|estas|esos|esas|esto|este|esta|ello|ellos|ellas|dichos|dichas|sin embargo|además|por eso|aquests|aquestes|això|aquest|aquesta|a més)\b"#

    static func withoutOrphans(_ text: String, original: String) -> String {
        let before = sentences(original)
        return text.components(separatedBy: "\n\n").enumerated().compactMap { index, paragraph -> String? in
            var kept = sentences(paragraph)
            while let first = kept.first, first.range(of: pointer, options: .regularExpression) != nil {
                let place = before.firstIndex(of: first)
                let lostLead = place.map { $0 > 0 && !text.contains(before[$0 - 1]) } ?? false
                guard lostLead || (index == 0 && place == 0) || (kept.count == 1 && words(first) < 14) else { break }
                kept.removeFirst()
            }
            return kept.isEmpty ? nil : kept.joined(separator: " ")
        }.joined(separator: "\n\n")
    }

    static func withoutTitle(_ text: String, _ title: String) -> String {
        guard !title.isEmpty, let end = text.range(of: "\n\n") else { return text }
        let first = text[..<end.lowerBound].trimmingCharacters(in: CharacterSet(charactersIn: "*#:. "))
        return first.caseInsensitiveCompare(title) == .orderedSame ? String(text[end.upperBound...]) : text
    }

    static func ended(_ text: String) -> String {
        guard let last = text.last, !".!?…\"”»)".contains(last),
              let end = text.lastIndex(where: { ".!?".contains($0) }) else { return text }
        return String(text[...end])
    }

    static func digest(_ text: String, limit: Int = 2200) -> String {
        guard text.count > limit else { return text }
        var kept: [String] = []
        var afterTitle = true
        for paragraph in text.components(separatedBy: "\n\n") {
            if paragraph.hasPrefix("#") {
                if DeepLanguage.isSourcesTitle(paragraph.drop { $0 == "#" || $0 == " " }.description) { break }
                kept.append(paragraph)
                afterTitle = true
            } else if afterTitle {
                kept.append(sentences(paragraph).prefix(2).joined(separator: " "))
                afterTitle = false
            }
        }
        return String(kept.joined(separator: "\n\n").prefix(limit))
    }
}
