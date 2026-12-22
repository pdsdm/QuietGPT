import Foundation

nonisolated struct SourceNumber: Equatable, Sendable {
    let key: String
    let coefficients: [Double]
    let scales: [Double]

    var isPlain: Bool { scales.contains(1) }
    var amounts: [Double] { coefficients.flatMap { value in scales.map { value * $0 } } }

    private static let number = try? NSRegularExpression(pattern: #"\d{1,3}(?:[.,]\d{3})+[.,]\d{1,2}(?!\d)|\d{1,3}(?:[ \u00A0\u202F\u2009]\d{3})+(?!\d)(?:[.,]\d{1,2}(?!\d))?|\d{1,3}(?:[.,]\d{3})+(?!\d)|\d+(?:[.,]\d+)?"#)
    private static let link = #"^\s*(?:a|y|e|i|o|u|to|and|or|et|und|bis|hasta|[-–—,])\s*(?:US\$|[$€£])?\s*$"#
    private static let words: [(pattern: String, scale: Double, comma: Bool?)] = [
        (#"(?:mil|mille) mil[l·]*i?on|(?:miles|milers) (?:de|d) mil[l·]*i?on|milhares de milhoes|thousand million|millardo?s?\b|milliards?\b|milliarden?\b|miliard[ios]?\b|mil milhoes"#, 1e9, true),
        (#"bill?iones\b|billon\b|bilions?\b|bilio\b|billionen\b|bilioni\b"#, 1e12, true),
        (#"trillones\b|trillon\b"#, 1e18, true),
        (#"bilhoes\b|bilhao\b"#, 1e9, true),
        (#"trilhoes\b|trilhao\b"#, 1e12, true),
        (#"trillions?\b"#, 1e12, false),
        (#"billions?\b"#, 1e9, nil),
        (#"millones\b|millon\b|mil[·l]?l?ions\b(?<!millions)|milio\b|millionen\b|milioni\b|milione\b|milhoes\b|milhao\b"#, 1e6, true),
        (#"millions?\b"#, 1e6, nil),
        (#"thousands?\b"#, 1e3, false),
        (#"milliers\b|mille\b|tausend\b|mila\b|milers\b|miles\b|mil\b"#, 1e3, true),
    ]

    static func all(in text: String, comma: Bool?, language: String, scales header: [Double] = []) -> [Self] {
        guard let number else { return [] }
        let ranges = number.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { Range($0.range, in: text) }
        var result: [Self] = []
        var following: [Double]?
        for (index, range) in ranges.enumerated().reversed() {
            let token = String(text[range])
            let after = String(text[range.upperBound...].prefix(40))
            let found = scale(after: after, token: token, language: language)
            let style = comma ?? found?.comma ?? (language != "en")
            var scales = found?.scales ?? [1]
            if found == nil, let following, index + 1 < ranges.count, String(text[range.upperBound..<ranges[index + 1].lowerBound]).range(of: link, options: [.regularExpression, .caseInsensitive]) != nil {
                scales += following.filter { $0 != 1 }
            } else if found == nil, !header.isEmpty, token.count != 4 {
                scales += header
            }
            following = scales.contains { $0 != 1 } && (found != nil || following != nil) ? scales : nil
            let isPlain = scales.contains(1)
            result.append(Self(key: key(token), coefficients: readings(token, comma: style, both: isPlain), scales: scales))
        }
        return result.reversed()
    }

    static func headerScales(in text: String) -> [Double] {
        let plain = ToolRouter.normalized(text)
        let marks: [(String, Double)] = [
            (#"\(\s*(in |en |x )?(thousands|miles|milers|milliers|tausend|000s?)\b[^)]{0,24}\)|\bin thousands\b|\ben miles de (?!mill)"#, 1e3),
            (#"\(\s*(in |en )?([a-z$€£]{1,4} )?(millions?|millones|milions|millionen)\b[^)]{0,24}\)|\bin millions\b|\ben millones de\b"#, 1e6),
            (#"\(\s*(in |en )?([a-z$€£]{1,4} )?(billions?|miles de millones|milliards)\b[^)]{0,24}\)|\bin billions\b|\ben miles de millones\b"#, 1e9),
        ]
        return marks.filter { plain.range(of: $0.0, options: .regularExpression) != nil }.map(\.1)
    }

    private static func scale(after text: String, token: String, language: String) -> (scales: [Double], comma: Bool?)? {
        if let short = text.firstMatch(of: /^\s?(bn|mn|tn|M|B|K|k|T)(?![\p{L}\d])/) {
            let values: [String: Double] = ["bn": 1e9, "mn": 1e6, "tn": 1e12, "M": 1e6, "B": 1e9, "K": 1e3, "k": 1e3, "T": 1e12]
            let value = values[String(short.1)] ?? 1
            return (short.1.count == 2 ? [value] : [1, value], nil)
        }
        let plain = ToolRouter.normalized(text)
        guard let start = plain.range(of: #"^(?:[\s*\-]|\u00A0|\u202F)*"#, options: .regularExpression) else { return nil }
        let rest = plain[start.upperBound...]
        for word in words {
            guard rest.range(of: "^(?:\(word.pattern))", options: .regularExpression) != nil else { continue }
            var value = word.scale
            if word.scale == 1e9, word.comma == nil, language == "fr" || language == "de" { value = 1e12 }
            let looksLikeYear = value == 1e3 && token.count == 4 && Int(token).map { (1500...2100).contains($0) } == true
            return (looksLikeYear ? [1, value] : [value], word.comma)
        }
        return nil
    }

    private static func key(_ token: String) -> String {
        if token.range(of: #"^\d{1,3}(?:[^\d]\d{3})+$"#, options: .regularExpression) != nil { return token.filter(\.isNumber) }
        guard let last = token.lastIndex(where: { !$0.isNumber }) else { return token }
        return token[..<last].filter(\.isNumber) + "." + token[token.index(after: last)...]
    }

    private static func readings(_ token: String, comma: Bool, both: Bool) -> [Double] {
        guard let key = Double(key(token)) else { return [] }
        guard token.range(of: #"^\d{1,3}[.,]\d{3}$"#, options: .regularExpression) != nil,
              let decimal = Double(token.replacingOccurrences(of: ",", with: ".")) else { return [key] }
        if token.hasPrefix("0") { return [decimal] }
        if both { return [key, decimal] }
        return token.contains(",") == comma ? [decimal] : [key]
    }
}
