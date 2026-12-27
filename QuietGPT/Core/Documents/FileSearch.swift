import Foundation

nonisolated struct Snippet: Equatable, Sendable {
    let text: String
    let matches: [NSRange]
}

nonisolated struct FindMatch: Codable, Hashable, Sendable {
    let page: Int
    let range: NSRange
}

nonisolated struct SearchHit: Equatable, Identifiable, Sendable {
    let fileID: UUID
    let name: String
    let page: Int
    let count: Int
    let ordinal: Int
    let snippet: Snippet
    var place: DocumentPlace?

    var id: String { "\(fileID.uuidString)/\(page)/\(place?.location ?? -1)" }
}

nonisolated enum FileSearch {
    static let lead = 34
    static let length = 110

    static func normalized(_ query: String) -> String {
        query.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    static func ranges(of query: String, in text: String) -> [NSRange] {
        let needle = normalized(query)
        guard !needle.isEmpty else { return [] }
        let collapsed = Collapsed(text)
        return found(needle, in: collapsed.text).map(collapsed.original)
    }

    static func matches(of query: String, in pages: [String]) -> [FindMatch] {
        pages.enumerated().flatMap { page, text in
            ranges(of: query, in: text).map { FindMatch(page: page, range: $0) }
        }
    }

    static func snippet(of query: String, in text: String) -> Snippet {
        let needle = normalized(query)
        let whole = Collapsed(text).text.trimmingCharacters(in: .whitespaces) as NSString
        let first = found(needle, in: whole as String).first
        var start = max(0, (first?.location ?? 0) - lead)
        if start > 0, let first {
            let space = whole.range(of: " ", range: NSRange(location: start, length: first.location - start))
            if space.location != NSNotFound { start = NSMaxRange(space) }
        }
        var end = min(whole.length, max(start + length, first.map(NSMaxRange) ?? 0))
        if end < whole.length {
            let floor = max(start, first.map(NSMaxRange) ?? start)
            let space = whole.range(of: " ", options: .backwards, range: NSRange(location: floor, length: end - floor))
            if space.location != NSNotFound { end = space.location }
        }
        var cut = ""
        if end > start {
            cut = whole.substring(with: whole.rangeOfComposedCharacterSequences(for: NSRange(location: start, length: end - start)))
        }
        if start > 0 { cut = "…" + cut }
        if end < whole.length { cut += "…" }
        return Snippet(text: cut, matches: found(needle, in: cut))
    }

    static func hits(for query: String, fileID: UUID, name: String, pages: [String]) -> [SearchHit] {
        let needle = normalized(query)
        guard !needle.isEmpty else { return [] }
        var hits: [SearchHit] = []
        var ordinal = 0
        for (page, text) in pages.enumerated() {
            let count = ranges(of: needle, in: text).count
            guard count > 0 else { continue }
            hits.append(SearchHit(fileID: fileID, name: name, page: page, count: count, ordinal: ordinal, snippet: snippet(of: needle, in: text)))
            ordinal += count
        }
        if hits.isEmpty, !found(needle, in: name).isEmpty {
            hits.append(SearchHit(fileID: fileID, name: name, page: 0, count: 0, ordinal: 0, snippet: snippet(of: needle, in: pages.first ?? "")))
        }
        return hits
    }

    static func related(_ meant: [MeaningHit], besides hits: [SearchHit], names: [UUID: String]) -> [SearchHit] {
        let known = Set(hits.filter { $0.count > 0 }.map { "\($0.fileID)/\($0.page)" })
        return meant.compactMap { hit in
            guard let name = names[hit.fileID], !known.contains("\(hit.fileID)/\(hit.passage.page)") else { return nil }
            return SearchHit(fileID: hit.fileID, name: name, page: hit.passage.page, count: 0, ordinal: 0, snippet: snippet(of: "", in: hit.passage.text), place: DocumentPlace(fileID: hit.fileID, passage: hit.passage))
        }
    }

    private static func found(_ needle: String, in text: String) -> [NSRange] {
        let whole = text as NSString
        var ranges: [NSRange] = []
        var from = 0
        while !needle.isEmpty, from < whole.length {
            let range = whole.range(of: needle, options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], range: NSRange(location: from, length: whole.length - from))
            guard range.location != NSNotFound, range.length > 0 else { break }
            ranges.append(range)
            from = NSMaxRange(range)
        }
        return ranges
    }

    private struct Collapsed {
        let text: String
        private let offsets: [Int]

        init(_ source: String) {
            var units: [UInt16] = []
            var offsets: [Int] = []
            var spaced = false
            for (offset, unit) in source.utf16.enumerated() {
                let blank = Unicode.Scalar(unit)?.properties.isWhitespace == true
                if blank && spaced { continue }
                spaced = blank
                units.append(blank ? 32 : unit)
                offsets.append(offset)
            }
            text = String(decoding: units, as: UTF16.self)
            self.offsets = offsets
        }

        func original(_ range: NSRange) -> NSRange {
            let start = offsets[range.location]
            return NSRange(location: start, length: offsets[NSMaxRange(range) - 1] + 1 - start)
        }
    }
}
