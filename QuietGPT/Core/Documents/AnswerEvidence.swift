import Accelerate
import Foundation

nonisolated struct AnswerEvidence: Sendable {
    struct Sentence: Equatable, Sendable {
        let fileID: UUID
        let place: Int
        let page: Int
        let range: NSRange
        let text: String
    }

    private static let floor: Float = 0.3
    private static let clear: Float = 0.4
    private static let nearlyEqual: Float = 0.85
    private static let shortClaim = 80
    private static let mostClaims = 12
    private static let mostMarks = 6

    let sentences: [Sentence]
    let claims: [String]

    init(answer: String, places: [DocumentPlace], pages: [UUID: [String]]) {
        claims = Array(Self.claims(in: answer).prefix(Self.mostClaims))
        sentences = places.enumerated().flatMap { index, place -> [Sentence] in
            guard let texts = pages[place.fileID], texts.indices.contains(place.page) else { return [] }
            return Self.sentences(in: place.range, of: texts[place.page]).map {
                Sentence(fileID: place.fileID, place: index, page: place.page, range: $0.range, text: $0.text)
            }
        }
    }

    static func meaningText(of claim: String, question: String) -> String {
        claim.count < shortClaim ? "\(question) \(claim)" : claim
    }

    func best(claimVectors: [[Float]] = [], sentenceVectors: [[Float]] = []) -> (place: Int, marks: [FindMatch])? {
        let words = sentences.map { Set(PassageIndex.terms(in: $0.text)) }
        let measured = claimVectors.count == claims.count && sentenceVectors.count == sentences.count
        var chosen: [Int: Float] = [:]
        for (index, claim) in claims.enumerated() {
            let wanted = Set(PassageIndex.terms(in: claim))
            guard !wanted.isEmpty else { continue }
            let scores = sentences.indices.map { row -> Float in
                let shared = Self.likeness(wanted, words[row])
                guard measured, claimVectors[index].count == sentenceVectors[row].count else { return shared }
                return max(0, vDSP.dot(claimVectors[index], sentenceVectors[row])) * 0.6 + shared * 0.6
            }
            guard let row = scores.indices.max(by: { scores[$0] < scores[$1] }), scores[row] >= Self.floor else { continue }
            let rivals = scores.indices.filter { $0 != row && scores[$0] >= scores[row] * Self.nearlyEqual }
            guard scores[row] >= Self.clear || rivals.isEmpty else { continue }
            chosen[row] = max(chosen[row] ?? 0, scores[row])
        }
        guard !chosen.isEmpty else { return nil }
        let files = chosen.reduce(into: [UUID: Float]()) { $0[sentences[$1.key].fileID, default: 0] += $1.value }
        guard let file = files.max(by: { $0.value < $1.value })?.key else { return nil }
        let kept = chosen.filter { sentences[$0.key].fileID == file }
        let totals = kept.reduce(into: [Int: Float]()) { $0[sentences[$1.key].place, default: 0] += $1.value }
        guard let place = totals.max(by: { $0.value == $1.value ? $0.key > $1.key : $0.value < $1.value })?.key else { return nil }
        let marks = kept.sorted { $0.value > $1.value }.prefix(Self.mostMarks).map { sentences[$0.key] }
        return (place, marks.map { FindMatch(page: $0.page, range: $0.range) })
    }

    static func claims(in answer: String) -> [String] {
        let plain = answer
            .replacingOccurrences(of: #"[*`#>|]+"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"(?m)^\s*(?:[-•]|\d+[.)])\s+"#, with: "", options: .regularExpression)
        var claims: [String] = []
        plain.enumerateSubstrings(in: plain.startIndex..., options: .bySentences) { part, _, _, _ in
            let claim = (part ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !PassageIndex.terms(in: claim).isEmpty { claims.append(claim) }
        }
        return claims
    }

    static func sentences(in range: NSRange, of page: String) -> [(range: NSRange, text: String)] {
        let whole = page as NSString
        guard range.length > 0, range.location >= 0, NSMaxRange(range) <= whole.length else { return [] }
        var lines: [NSRange] = []
        var widest = 0
        whole.enumerateSubstrings(in: NSRange(location: 0, length: whole.length), options: [.byLines, .substringNotRequired]) { _, line, _, _ in
            widest = max(widest, line.length)
            let shared = NSIntersectionRange(line, range)
            if shared.length > 0 { lines.append(shared) }
        }
        var blocks: [NSRange] = []
        var isOpen = false
        for line in lines {
            if isOpen, let last = blocks.last {
                blocks[blocks.count - 1] = NSUnionRange(last, line)
            } else {
                blocks.append(line)
            }
            isOpen = Double(line.length) >= Double(widest) * 0.75
        }
        return blocks.flatMap { block -> [(range: NSRange, text: String)] in
            let flat = whole.substring(with: block).replacingOccurrences(of: #"[\r\n]"#, with: " ", options: .regularExpression) as NSString
            var parts: [(range: NSRange, text: String)] = []
            flat.enumerateSubstrings(in: NSRange(location: 0, length: flat.length), options: .bySentences) { part, found, _, _ in
                let text = (part ?? "").trimmingCharacters(in: .whitespaces)
                guard !isTitle(text), !PassageIndex.terms(in: text).isEmpty else { return }
                let start = flat.rangeOfCharacter(from: .whitespaces.inverted, range: found).location
                parts.append((NSRange(location: block.location + start, length: (text as NSString).length), text))
            }
            return parts
        }
    }

    private static func isTitle(_ text: String) -> Bool {
        text.split(separator: " ").count <= 5 && !text.contains { ".!?:;,".contains($0) || $0.isNumber }
    }

    private static func likeness(_ claim: Set<String>, _ sentence: Set<String>) -> Float {
        let weight = { (words: Set<String>) in words.reduce(Float(0)) { $0 + ($1.first?.isNumber == true ? 2 : 1) } }
        let size = (weight(claim) * weight(sentence)).squareRoot()
        return size > 0 ? weight(claim.intersection(sentence)) / size : 0
    }
}
