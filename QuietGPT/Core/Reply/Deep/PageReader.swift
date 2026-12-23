import Foundation

nonisolated struct PageReader: Sendable {
    let fetch: DeepResearch.Fetch
    var limit = 8000
    var timeout: TimeInterval = 8

    func read(_ urls: [URL]) async -> [DeepSource] {
        await withTaskGroup(of: (Int, DeepSource?).self) { group in
            for (index, url) in urls.prefix(6).enumerated() { group.addTask { (index, await read(url)) } }
            var found: [(Int, DeepSource)] = []
            for await (index, source) in group { if let source { found.append((index, source)) } }
            return found.sorted { $0.0 < $1.0 }.map(\.1)
        }
    }

    func read(_ url: URL) async -> DeepSource? {
        var address = url
        for _ in 0..<4 {
            guard Self.isPublic(address), !Task.isCancelled else { return nil }
            var request = URLRequest(url: address, timeoutInterval: timeout)
            request.setValue("text/html", forHTTPHeaderField: "Accept")
            guard let (data, response) = try? await fetch(request), let http = response as? HTTPURLResponse else { return nil }
            if (300..<400).contains(http.statusCode), let place = http.value(forHTTPHeaderField: "Location"), let next = URL(string: place, relativeTo: address)?.absoluteURL {
                address = next
                continue
            }
            guard http.statusCode == 200, data.count <= 5_000_000, (http.value(forHTTPHeaderField: "Content-Type") ?? "text/html").contains("html") else { return nil }
            let html = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) ?? ""
            return Self.source(html, url: url, limit: limit).flatMap { DeepWeb.isReadable($0) ? $0 : nil }
        }
        return nil
    }

    static func isPublic(_ url: URL) -> Bool {
        guard url.scheme == "https", url.user == nil, url.port == nil || url.port == 443, let host = url.host()?.lowercased() else { return false }
        return host.contains(".") && !host.contains(":") && !host.hasSuffix(".local") && !host.hasSuffix(".internal") && host.split(separator: ".").last?.allSatisfy(\.isLetter) == true
    }

    static func source(_ html: String, url: URL, limit: Int) -> DeepSource? {
        let title = meta("og:title", in: html) ?? first(#"<title[^>]*>([\s\S]*?)</title>"#, in: html) ?? ""
        let date = (meta("article:published_time", in: html) ?? first(#""datePublished"\s*:\s*"([^"]+)""#, in: html)).flatMap { DeepText.date($0) ?? DeepText.date(String($0.prefix(10))) }
        var page = html
        for tag in ["script", "style", "noscript", "svg", "nav", "header", "footer", "aside", "form", "button", "figure"] {
            page = page.replacingOccurrences(of: "<\(tag)\\b[^>]*>[\\s\\S]*?</\(tag)>", with: "\n", options: [.regularExpression, .caseInsensitive])
        }
        page = page.replacingOccurrences(of: #"<!--[\s\S]*?-->"#, with: "", options: .regularExpression)
        let article = matches(#"<article\b[^>]*>([\s\S]*?)</article>"#, in: page).max { $0.count < $1.count }
        let lines = [article, page].compactMap { $0 }.lazy.map(lines).first { $0.filter { !$0.hasPrefix("|") }.map(\.count).reduce(0, +) >= 400 } ?? lines(page)
        let markdown = "# \(plain(title))\nURL: \(url.absoluteString)\n\n" + lines.joined(separator: "\n")
        guard var source = DeepText.sources(in: markdown, limit: limit).first else { return nil }
        source.date = date
        return source
    }

    private static func lines(_ html: String) -> [String] {
        matches(#"(<(?:p|h[1-4]|li|blockquote)\b[^>]*>[\s\S]*?</(?:p|h[1-4]|li|blockquote)>|<table\b[^>]*>[\s\S]*?</table>)"#, in: html).flatMap { block -> [String] in
            if block.range(of: "^<table", options: [.regularExpression, .caseInsensitive]) != nil { return table(block) }
            let text = plain(block)
            guard !text.isEmpty else { return [] }
            return [block.range(of: "^<h", options: [.regularExpression, .caseInsensitive]) == nil ? text : "\n## " + text]
        }
    }

    private static func table(_ html: String) -> [String] {
        let rows = matches(#"<tr\b[^>]*>([\s\S]*?)</tr>"#, in: html).map { row in
            matches(#"<t[hd]\b[^>]*>([\s\S]*?)</t[hd]>"#, in: row).map { plain($0).replacingOccurrences(of: "|", with: "/") }
        }.filter { !$0.isEmpty }
        guard rows.count >= 4, let width = rows.first?.count, width >= 2 else { return [] }
        let caption = first(#"<caption\b[^>]*>([\s\S]*?)</caption>"#, in: html).map { ["## " + plain($0)] } ?? []
        let text = rows.map { "| " + $0.joined(separator: " | ") + " |" }
        return caption + [text[0], "|" + String(repeating: "---|", count: width)] + text.dropFirst() + [""]
    }

    private static func meta(_ name: String, in html: String) -> String? {
        first("<meta[^>]*(?:property|name)=[\"']\(name)[\"'][^>]*content=\"([^\"]*)\"", in: html) ?? first("<meta[^>]*content=\"([^\"]*)\"[^>]*(?:property|name)=[\"']\(name)[\"']", in: html)
    }

    private static func first(_ pattern: String, in text: String) -> String? { matches(pattern, in: text).first }

    private static func matches(_ pattern: String, in text: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { return [] }
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { Range($0.range(at: 1), in: text).map { String(text[$0]) } }
    }

    static func plain(_ html: String) -> String {
        var text = html.replacingOccurrences(of: #"<br\s*/?>"#, with: " ", options: [.regularExpression, .caseInsensitive]).replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        for (entity, value) in ["&nbsp;": " ", "&quot;": "\"", "&apos;": "'", "&lt;": "‹", "&gt;": "›", "&ldquo;": "“", "&rdquo;": "”", "&lsquo;": "‘", "&rsquo;": "’", "&ndash;": "–", "&mdash;": "—", "&hellip;": "…", "&euro;": "€", "&laquo;": "«", "&raquo;": "»", "&iquest;": "¿", "&iexcl;": "¡"] {
            text = text.replacingOccurrences(of: entity, with: value)
        }
        for match in ((try? NSRegularExpression(pattern: "&#(x?)([0-9a-fA-F]{1,6});|&([a-zA-Z])(acute|grave|circ|uml|tilde|cedil);"))?.matches(in: text, range: NSRange(text.startIndex..., in: text)) ?? []).reversed() {
            guard let range = Range(match.range, in: text) else { continue }
            if let digits = Range(match.range(at: 2), in: text), let hex = Range(match.range(at: 1), in: text) {
                guard let code = UInt32(text[digits], radix: text[hex].isEmpty ? 10 : 16), let scalar = Unicode.Scalar(code) else { continue }
                text.replaceSubrange(range, with: String(Character(scalar)))
            } else if let letter = Range(match.range(at: 3), in: text), let kind = Range(match.range(at: 4), in: text) {
                let mark = ["acute": "\u{301}", "grave": "\u{300}", "circ": "\u{302}", "uml": "\u{308}", "tilde": "\u{303}", "cedil": "\u{327}"][String(text[kind])] ?? ""
                text.replaceSubrange(range, with: (String(text[letter]) + mark).precomposedStringWithCanonicalMapping)
            }
        }
        return text.replacingOccurrences(of: "&amp;", with: "&").replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
    }
}
