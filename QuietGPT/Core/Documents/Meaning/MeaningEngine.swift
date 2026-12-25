import Accelerate
import CoreML
import Foundation
import os

actor MeaningEngine {
    enum Kind: Int {
        case passage, question
    }

    private struct Manifest: Decodable {
        let length: Int
        let width: Int
        let rows: Int
        let start: Int32
        let end: Int32
    }

    static let shared = MeaningEngine(folder: Bundle.main.url(forResource: "granite-embed-app", withExtension: nil))

    private static let logger = Logger(subsystem: "QuietGPT", category: "meaning")

    private let folder: URL?
    private let units: MLComputeUnits
    private var parts: (manifest: Manifest, words: WordPieces, table: QuantizedTable, centers: [Float], encoder: MLModel, input: MLMultiArray, mask: MLMultiArray)?
    private var failed = false

    init(folder: URL?, units: MLComputeUnits = .cpuAndNeuralEngine) {
        self.folder = folder
        self.units = units
    }

    nonisolated var isPresent: Bool { folder != nil }

    func vectors(for text: String, kind: Kind) -> [[Float]] {
        guard load(), let parts else { return [] }
        let tokens = parts.words.encode(text)
        guard !tokens.isEmpty else { return [] }
        let room = parts.manifest.length - 2
        let windows = kind == .question ? [Array(tokens.prefix(room))] : stride(from: 0, to: tokens.count, by: room).map { Array(tokens[$0..<min(tokens.count, $0 + room)]) }
        return windows.compactMap { window in
            autoreleasepool { try? vector(for: [parts.manifest.start] + window + [parts.manifest.end], kind: kind) }
        }
    }

    private func vector(for tokens: [Int32], kind: Kind) throws -> [Float] {
        guard let parts else { return [] }
        let width = parts.manifest.width
        CoreMLArrays.clear(parts.input)
        CoreMLArrays.clear(parts.mask)
        var values: [Float16] = []
        values.reserveCapacity(tokens.count * width)
        var row = [Float](repeating: 0, count: width)
        for token in tokens {
            parts.table.read(token, into: &row)
            values.append(contentsOf: row.map(Float16.init))
        }
        CoreMLArrays.write(values, into: parts.input)
        CoreMLArrays.write([Float16](repeating: 1, count: tokens.count) + [Float16](repeating: 0, count: parts.manifest.length - tokens.count), into: parts.mask)
        let inputs = try MLDictionaryFeatureProvider(dictionary: ["embeddings": parts.input, "mask": parts.mask])
        guard let output = try parts.encoder.prediction(from: inputs).featureValue(for: "vector")?.multiArrayValue else { throw CocoaError(.featureUnsupported) }
        let raw = output.withUnsafeBufferPointer(ofType: Float16.self) { $0.prefix(width).map(Float.init) }
        let start = kind.rawValue * width
        return Self.unit(vDSP.subtract(Self.unit(raw), parts.centers[start..<start + width]))
    }

    static func unit(_ vector: [Float]) -> [Float] {
        let size = vDSP.sumOfSquares(vector).squareRoot()
        return size > 0 && size.isFinite ? vDSP.divide(vector, size) : [Float](repeating: 0, count: vector.count)
    }

    private func load() -> Bool {
        if parts != nil { return true }
        guard let folder, !failed else { return false }
        do {
            let start = ContinuousClock.now
            let manifest = try JSONDecoder().decode(Manifest.self, from: Data(contentsOf: folder.appending(path: "manifest.json")))
            let configuration = MLModelConfiguration()
            configuration.computeUnits = units
            let centers = try Data(contentsOf: folder.appending(path: "center.f32")).withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
            guard centers.count == manifest.width * 2 else { throw CocoaError(.fileReadCorruptFile) }
            parts = (
                manifest,
                try WordPieces(file: folder.appending(path: "words.bin")),
                try QuantizedTable(file: folder.appending(path: "table.q8"), scale: folder.appending(path: "table.scale"), rows: manifest.rows, width: manifest.width),
                centers,
                try MLModel(contentsOf: folder.appending(path: "Encoder.mlmodelc"), configuration: configuration),
                try CoreMLArrays.plain([1, manifest.length, manifest.width]),
                try CoreMLArrays.plain([1, manifest.length])
            )
            Self.logger.notice("Meaning engine loaded in \(start.duration(to: .now), privacy: .public)")
            return true
        } catch {
            failed = true
            Self.logger.error("Meaning engine failed: \(String(describing: error), privacy: .public)")
            return false
        }
    }
}
