import Foundation

nonisolated struct DeepFacts {
    static let support = 0.45

    private let material: String
    private let stems: Set<String>
    private let words: Set<String>
    private let tokens: [String]
    private let strict: Bool
    private let now: Date
    private let calendar: Calendar

    init(material: String, strict: Bool, now: Date, calendar: Calendar) {
        self.material = material
        self.strict = strict
        self.now = now
        self.calendar = calendar
        tokens = Self.tokens(material)
        words = Set(tokens)
        stems = Self.stems(material)
    }

    func checked(_ text: String, minimum: Int = 5) -> String {
        text.components(separatedBy: "\n\n").compactMap { paragraph -> String? in
            let kept = DeepText.sentences(paragraph).map(withRightDay).filter { !accusesWrongly($0) && (!strict || isSupported($0)) }
            let result = kept.joined(separator: " ")
            return DeepText.words(result) < minimum ? nil : result
        }.joined(separator: "\n\n")
    }

    private static let guess = #"\d\s*(%|por ciento|percent|per cent)|\b20[2-9]\d\b|(?i)\b(según|segons|according to|selon|laut) (un|una|el|la|los|las|the|a|an|le|une|els|les)?\s*(estudio|informe|encuesta|datos|estudi|enquesta|study|report|survey|data|étude|rapport|studie|bericht)"#

    static func withoutGuesses(_ text: String) -> String {
        guard text.range(of: guess, options: .regularExpression) != nil else { return text }
        return DeepText.sentences(text).filter { $0.range(of: guess, options: .regularExpression) == nil }.joined(separator: " ")
    }

    func isSupported(_ sentence: String) -> Bool {
        let own = Self.stems(sentence)
        if own.count >= 3, Double(own.intersection(stems).count) / Double(own.count) < Self.support { return false }
        return Self.names(in: sentence).allSatisfy { name in Self.tokens(name).allSatisfy { words.contains($0) || $0.count < 3 } }
    }

    func strangers(in sentence: String) -> Int {
        Self.names(in: sentence).count { name in !Self.tokens(name).allSatisfy { words.contains($0) || $0.count < 3 } }
    }

    private func subject(of sentence: String) -> String? {
        guard let word = sentence.split(whereSeparator: \.isWhitespace).first?.trimmingCharacters(in: CharacterSet.alphanumerics.inverted), word.count >= 3, word.first?.isUppercase == true else { return nil }
        let pattern = "[\\p{Ll},] " + NSRegularExpression.escapedPattern(for: word) + "\\b"
        guard !Self.openers.contains(ToolRouter.normalized(word)), material.range(of: pattern, options: .regularExpression) != nil else { return nil }
        return Self.tokens(word).last
    }

    private static let harm = #"^(shot|shoot\w*|kill\w*|murder\w*|stabb\w*|rap(e|ed|ist)|attack\w*|assault\w*|abus\w*|brib\w*|stole|steal\w*|fraud\w*|arrest\w*|convict\w*|guilty|indict\w*|charged|accused|dispar\w*|balead\w*|mato|mata\w*|asesin\w*|apunal\w*|viol(o|ado|ada|ador|acion)|agred\w*|ataca\w*|ataco|abuso|abusado|sobor\w*|robo|robado|robaron|estaf\w*|deten(ido|ida|idos|idas)|arrestad\w*|conden(o|a|aron|ad\w*)|pena|penas|procesad\w*|sentenciad\w*|sentenced|prosecuted|jailed|admit\w*|confess\w*|offen[cs]es?|crimes?|threaten\w*|admitio|admite|confeso|confiesa|delitos?|amenaz\w*|culpable\w*|imputad\w*|acusad\w*|matar|mort|mata|detingu\w*|condemnat\w*)$"#

    func accusesWrongly(_ sentence: String) -> Bool {
        let own = Self.tokens(sentence)
        let names = Set(Self.names(in: sentence).flatMap(Self.tokens).filter { $0.count >= 3 })
        if let subject = subject(of: sentence), let deed = own.prefix(14).dropFirst().first(where: { $0.range(of: Self.harm, options: .regularExpression) != nil }) {
            let isTold = tokens.indices.contains(where: { index in
                guard tokens[index] == subject else { return false }
                return tokens[(index + 1)..<max(index + 1, min(tokens.count, index + 11))].contains { $0.hasPrefix(deed.prefix(4)) }
            })
            if !isTold { return true }
        }
        guard !names.isEmpty else { return false }
        for (place, word) in own.enumerated() where word.range(of: Self.harm, options: .regularExpression) != nil {
            let near = (max(0, place - 4)..<min(own.count, place + 5)).filter { names.contains(own[$0]) }
            guard let closest = near.min(by: { abs($0 - place) < abs($1 - place) }) else { continue }
            let before = closest < place
            let stem = word.prefix(4)
            let isTold = tokens.indices.contains(where: { index in
                guard tokens[index] == own[closest] else { return false }
                let range = before ? (index + 1)..<max(index + 1, min(tokens.count, index + 9)) : max(0, index - 8)..<index
                return tokens[range].contains { $0.hasPrefix(stem) }
            })
            if !isTold { return true }
        }
        return false
    }

    private static let weekdays: [[String]] = [
        ["sunday", "domingo", "diumenge"], ["monday", "lunes", "dilluns"], ["tuesday", "martes", "dimarts"], ["wednesday", "miercoles", "dimecres"],
        ["thursday", "jueves", "dijous"], ["friday", "viernes", "divendres"], ["saturday", "sabado", "dissabte"],
    ]
    private static let months: [[String]] = [
        ["january", "enero", "gener"], ["february", "febrero", "febrer"], ["march", "marzo", "marc"], ["april", "abril"], ["may", "mayo", "maig"], ["june", "junio", "juny"],
        ["july", "julio", "juliol"], ["august", "agosto", "agost"], ["september", "septiembre", "setembre"], ["october", "octubre"], ["november", "noviembre", "novembre"], ["december", "diciembre", "desembre"],
    ]
    private static let day = #"(?i)\b(sunday|monday|tuesday|wednesday|thursday|friday|saturday|domingo|lunes|martes|mi[eé]rcoles|jueves|viernes|s[aá]bado|diumenge|dilluns|dimarts|dimecres|dijous|divendres|dissabte),?\s+(?:(\p{L}+)\s+(\d{1,2})(?:st|nd|rd|th)?|(\d{1,2})\s+(?:de\s+|d['’])?(\p{L}+))(?:,?\s+(?:de\s+|del\s+)?(\d{4}))?\b"#

    func withRightDay(_ sentence: String) -> String {
        guard let pattern = try? NSRegularExpression(pattern: Self.day) else { return sentence }
        var text = sentence
        for match in pattern.matches(in: sentence, range: NSRange(sentence.startIndex..., in: sentence)).reversed() {
            func part(_ index: Int) -> String? { Range(match.range(at: index), in: sentence).map { String(sentence[$0]) } }
            guard let name = part(1), let weekday = Self.weekdays.firstIndex(where: { $0.contains(ToolRouter.normalized(name)) }),
                  let monthName = part(2) ?? part(5), let month = Self.months.firstIndex(where: { $0.contains(ToolRouter.normalized(monthName)) }),
                  let number = (part(3) ?? part(4)).flatMap(Int.init),
                  let range = Range(match.range, in: sentence), let nameRange = Range(match.range(at: 1), in: sentence) else { continue }
            let year = part(6).flatMap(Int.init) ?? calendar.component(.year, from: now)
            guard let date = calendar.date(from: DateComponents(year: year, month: month + 1, day: number)), calendar.component(.weekday, from: date) != weekday + 1 else { continue }
            if words.contains(ToolRouter.normalized(name)) {
                text.replaceSubrange(range, with: name)
            } else {
                let rest = sentence[nameRange.upperBound..<range.upperBound].drop { $0 == "," || $0.isWhitespace }
                text.replaceSubrange(range, with: rest)
            }
        }
        return text
    }

    static func names(in sentence: String) -> [String] {
        let pieces = sentence.split(whereSeparator: \.isWhitespace).map(String.init)
        var found: [String] = []
        for (index, piece) in pieces.enumerated() {
            let word = piece.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
            guard word.count(where: \.isLetter) >= 3, word.first?.isUppercase == true else { continue }
            if index == 0 {
                let next = pieces.dropFirst().first?.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
                guard next?.first?.isUppercase == true, !openers.contains(ToolRouter.normalized(word)) else { continue }
            }
            let normal = ToolRouter.normalized(word)
            guard !weekdays.contains(where: { $0.contains(normal) }), !months.contains(where: { $0.contains(normal) }) else { continue }
            found.append(word)
        }
        return found
    }

    private static let openers: Set<String> = ["the", "this", "that", "these", "in", "on", "at", "after", "before", "when", "while", "for", "from", "with", "under", "both", "los", "las", "una", "este", "esta", "segun", "tras", "para", "por", "con", "cuando", "els", "les", "aquest", "aquesta", "per", "amb", "when", "since", "although", "mientras", "aunque", "desde", "during", "durante"]

    private static func tokens(_ text: String) -> [String] {
        ToolRouter.normalized(text).split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    private static func stems(_ text: String) -> Set<String> {
        Set(tokens(text).filter { $0.count >= 5 && $0.contains(where: \.isLetter) }.map { String($0.prefix(5)) })
    }
}
