import Accelerate
import Foundation
import os

nonisolated struct MeaningHit: Equatable, Sendable {
    let fileID: UUID
    let passage: Passage
    let score: Float
}

actor MeaningIndex {
    static let shared = MeaningIndex(engine: .shared)

    static let folderName = "Meaning"
    private static let version = 1
    private static let wordWeight: Float = 0.2
    private static let shortest = 12
    private static let logger = Logger(subsystem: "QuietGPT", category: "meaning")

    private struct Saved: Codable {
        let version: Int
        let passages: [Passage]
        let owners: [Int]
        let vectors: Data
    }

    private struct Entry {
        let passages: [Passage]
        let owners: [Int]
        let vectors: [Float]
        let terms: [Set<String>]
    }

    private let engine: MeaningEngine
    private var entries: [UUID: Entry] = [:]
    private var wanted: Set<UUID> = []

    init(engine: MeaningEngine) {
        self.engine = engine
    }

    func sync(_ files: [(file: LibraryFile, original: URL)]) async {
        guard engine.isPresent else { return }
        wanted = Set(files.map(\.file.id))
        entries = entries.filter { wanted.contains($0.key) }
        for item in files where entries[item.file.id] == nil {
            guard !Task.isCancelled else { return }
            let id = item.file.id
            let target = Self.url(for: id, beside: item.original)
            if let saved = Self.read(target) {
                entries[id] = saved
                continue
            }
            let start = ContinuousClock.now
            let pages = await PageStore.shared.pages(of: item.file, original: item.original)
            guard let made = await make(pages), wanted.contains(id), !Task.isCancelled else { continue }
            guard FileManager.default.fileExists(atPath: item.original.path) else { continue }
            entries[id] = made
            Self.write(made, to: target)
            Self.logger.notice("Indexed \(made.passages.count) passages, \(made.owners.count) vectors in \(start.duration(to: .now), privacy: .public)")
        }
    }

    func forget(_ id: UUID, original: URL) {
        wanted.remove(id)
        entries[id] = nil
        try? FileManager.default.removeItem(at: Self.url(for: id, beside: original))
    }

    func forgetAll() {
        wanted = []
        entries = [:]
    }

    func search(_ question: String, in files: Set<UUID>? = nil, floor: Float, limit: Int) async -> [MeaningHit] {
        guard entries.keys.contains(where: { files?.contains($0) ?? true }), let vector = await engine.vectors(for: question, kind: .question).first else { return [] }
        let searched = entries.filter { files?.contains($0.key) ?? true }
        let words = Set(PassageIndex.terms(in: question))
        let rarity = Self.rarity(of: words, in: searched.values.flatMap(\.terms))
        let total = rarity.values.reduce(0, +)
        var hits: [MeaningHit] = []
        for (id, entry) in searched {
            let scores = Self.scores(vector, entry.vectors)
            var best = [Float](repeating: -1, count: entry.passages.count)
            for (window, owner) in entry.owners.enumerated() {
                best[owner] = max(best[owner], scores[window])
            }
            for (index, passage) in entry.passages.enumerated() {
                let shared = total > 0 ? entry.terms[index].intersection(words).reduce(0) { $0 + (rarity[$1] ?? 0) } / total : 0
                let score = best[index] + Self.wordWeight * shared
                if score >= floor { hits.append(MeaningHit(fileID: id, passage: passage, score: score)) }
            }
        }
        hits.sort { $0.score > $1.score }
        guard let top = hits.first?.score else { return [] }
        return hits.prefix(limit).filter { $0.score >= top * 0.5 }
    }

    func best(_ evidence: AnswerEvidence, question: String) async -> (place: Int, marks: [FindMatch])? {
        var claims: [[Float]] = []
        for claim in evidence.claims {
            claims += await engine.vectors(for: AnswerEvidence.meaningText(of: claim, question: question), kind: .question).prefix(1)
        }
        var sentences: [[Float]] = []
        for sentence in evidence.sentences where !claims.isEmpty {
            sentences += await engine.vectors(for: sentence.text, kind: .passage).prefix(1)
        }
        return evidence.best(claimVectors: claims, sentenceVectors: sentences)
    }

    private func make(_ pages: [String]) async -> Entry? {
        let passages = PassageIndex.passages(in: pages).filter { $0.text.count >= Self.shortest }
        var owners: [Int] = []
        var vectors: [Float] = []
        for (index, passage) in passages.enumerated() {
            guard !Task.isCancelled else { return nil }
            let made = await engine.vectors(for: passage.text, kind: .passage)
            guard !made.isEmpty else { return nil }
            owners += [Int](repeating: index, count: made.count)
            vectors += made.flatMap { $0 }
        }
        return Self.entry(passages, owners, vectors)
    }

    private static func entry(_ passages: [Passage], _ owners: [Int], _ vectors: [Float]) -> Entry {
        Entry(passages: passages, owners: owners, vectors: vectors, terms: passages.map { Set(PassageIndex.terms(in: $0.text)) })
    }

    private static func rarity(of words: Set<String>, in passages: [Set<String>]) -> [String: Float] {
        words.reduce(into: [:]) { result, word in
            let count = Float(passages.count { $0.contains(word) })
            result[word] = log(1 + (Float(passages.count) - count + 0.5) / (count + 0.5))
        }
    }

    private static func scores(_ vector: [Float], _ rows: [Float]) -> [Float] {
        let count = rows.count / vector.count
        guard count > 0 else { return [] }
        var scores = [Float](repeating: 0, count: count)
        vDSP_mmul(rows, 1, vector, 1, &scores, 1, vDSP_Length(count), 1, vDSP_Length(vector.count))
        return scores
    }

    private static func url(for id: UUID, beside original: URL) -> URL {
        original.deletingLastPathComponent().appending(path: folderName, directoryHint: .isDirectory).appending(path: id.uuidString)
    }

    private static func read(_ url: URL) -> Entry? {
        guard let data = try? Data(contentsOf: url), let saved = try? PropertyListDecoder().decode(Saved.self, from: data), saved.version == version else { return nil }
        let vectors = saved.vectors.withUnsafeBytes { $0.bindMemory(to: Float16.self).map(Float.init) }
        guard saved.owners.allSatisfy(saved.passages.indices.contains), saved.owners.isEmpty ? vectors.isEmpty : vectors.count.isMultiple(of: saved.owners.count) else { return nil }
        return entry(saved.passages, saved.owners, vectors)
    }

    private static func write(_ entry: Entry, to url: URL) {
        let vectors = entry.vectors.map(Float16.init).withUnsafeBytes { Data($0) }
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.protectionKey: FileProtectionType.complete])
            try encoder.encode(Saved(version: version, passages: entry.passages, owners: entry.owners, vectors: vectors)).write(to: url, options: [.atomic, .completeFileProtection])
        } catch {
            logger.error("Index not saved: \(String(describing: error), privacy: .public)")
        }
    }
}
