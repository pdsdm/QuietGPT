import Accelerate
import CoreML
import Foundation

nonisolated final class CoreMLDrafter {
    struct Memory {
        fileprivate let positions: [Int]
        fileprivate let rows: [Float16]
    }

    static let remembered = 128
    static let choices = 16

    private let spec: CoreMLBundle.Draft
    private let model: MLModel
    private let hidden: Int
    private let headDim: Int
    private let before: QuantizedTable
    private let after: QuantizedTable
    private let inverse: [Float]
    private let input: MLMultiArray
    private let taps: [MLMultiArray]
    private let cosRows: MLMultiArray
    private let sinRows: MLMultiArray
    private let cosBlock: MLMultiArray
    private let sinBlock: MLMultiArray
    private let mask: MLMultiArray
    private let keys: [MLMultiArray]
    private let values: [MLMultiArray]
    private var cachedPositions: [Int]
    private var waiting: [Int] = []
    private var waitingRows: [Float16] = []
    private var recentPositions: [Int] = []
    private var recentRows: [Float16] = []
    private var output: MLMultiArray?
    private var select: MLMultiArray?

    init(spec: CoreMLBundle.Draft, model: MLModel, bundle: CoreMLBundle, folder: URL) throws {
        self.spec = spec
        self.model = model
        hidden = bundle.spec.hiddenSize
        headDim = bundle.spec.headDim
        let vocab = bundle.embedding.vocab
        before = try QuantizedTable(file: folder.appending(path: spec.before), scale: folder.appending(path: spec.beforeScale), rows: vocab, width: spec.rank)
        after = try QuantizedTable(file: folder.appending(path: spec.after), scale: folder.appending(path: spec.afterScale), rows: vocab, width: spec.rank)
        inverse = CoreMLMath.inverseFrequencies(theta: spec.theta, partial: 1, headDim: headDim)
        input = try CoreMLArrays.plain([1, spec.width, hidden])
        taps = try spec.taps.map { [hidden] _ in try CoreMLArrays.plain([1, spec.rows, hidden]) }
        cosRows = try CoreMLArrays.plain([1, spec.rows, headDim])
        sinRows = try CoreMLArrays.plain([1, spec.rows, headDim])
        cosBlock = try CoreMLArrays.plain([1, spec.width, headDim])
        sinBlock = try CoreMLArrays.plain([1, spec.width, headDim])
        mask = try CoreMLArrays.plain([1, 1, spec.width, spec.cache + spec.rows + spec.width])
        let heads = bundle.spec.numKvHeads
        keys = try (0..<spec.layers).map { [headDim] _ in try CoreMLArrays.surface(heads: heads, rows: spec.cache, width: headDim) }
        values = try (0..<spec.layers).map { [headDim] _ in try CoreMLArrays.surface(heads: heads, rows: spec.cache, width: headDim) }
        cachedPositions = Array(repeating: -1, count: spec.cache)
    }

    var depth: Int { spec.width - 1 }

    var memory: Memory {
        Memory(positions: recentPositions, rows: recentRows)
    }

    func reset() {
        cachedPositions = Array(repeating: -1, count: spec.cache)
        waiting = []
        waitingRows = []
        recentPositions = []
        recentRows = []
    }

    func restore(_ memory: Memory) {
        reset()
        waiting = memory.positions
        waitingRows = memory.rows
        recentPositions = memory.positions
        recentRows = memory.rows
    }

    func remember(_ outputs: [Int: MLMultiArray], rows: [Int], from position: Int) {
        let kept = rows.suffix(Self.remembered)
        let start = position + rows.count - kept.count
        let size = hidden * spec.taps.count
        var added = [Float16](repeating: 0, count: kept.count * size)
        added.withUnsafeMutableBufferPointer { target in
            for (index, row) in kept.enumerated() {
                for (t, tap) in spec.taps.enumerated() {
                    guard let array = outputs[tap] else { continue }
                    CoreMLArrays.readRow(array, row: row, into: target.baseAddress! + index * size + t * hidden)
                }
            }
        }
        let positions = Array(start..<start + kept.count)
        Self.append(positions, added, to: &waiting, &waitingRows, size: size)
        Self.append(positions, added, to: &recentPositions, &recentRows, size: size)
    }

    private static func append(_ positions: [Int], _ rows: [Float16], to target: inout [Int], _ targetRows: inout [Float16], size: Int) {
        target += positions
        targetRows += rows
        let extra = target.count - remembered
        if extra > 0 {
            target.removeFirst(extra)
            targetRows.removeFirst(extra * size)
        }
    }

    func run(anchor: Int32, at position: Int, embedding: QuantizedTable, timer: (() throws -> MLFeatureProvider) throws -> MLFeatureProvider) throws -> MLMultiArray {
        var row = [Float](repeating: 0, count: hidden)
        for index in 0..<spec.width {
            if index < 2 { embedding.read(index == 0 ? anchor : spec.maskToken, into: &row) }
            CoreMLArrays.write(row, row: index, into: input)
        }
        let block = CoreMLMath.rope(inverse: inverse, positions: Array(position..<position + spec.width))
        CoreMLArrays.write(block.cos, into: cosBlock)
        CoreMLArrays.write(block.sin, into: sinBlock)
        repeat {
            try pass(timer: timer)
        } while !waiting.isEmpty
        guard let output else { throw TextEngineError.failed }
        return output
    }

    private func pass(timer: (() throws -> MLFeatureProvider) throws -> MLFeatureProvider) throws {
        let count = min(spec.rows, waiting.count)
        let positions = Array(waiting.prefix(count))
        let size = hidden * spec.taps.count
        for (t, array) in taps.enumerated() {
            array.withUnsafeMutableBufferPointer(ofType: Float16.self) { target, strides in
                waitingRows.withUnsafeBufferPointer { source in
                    for r in 0..<count {
                        let from = source.baseAddress! + r * size + t * hidden
                        let to = target.baseAddress! + r * strides[1]
                        for i in 0..<hidden {
                            to[i * strides[2]] = from[i]
                        }
                    }
                }
            }
        }
        let context = CoreMLMath.rope(inverse: inverse, positions: positions + Array(repeating: 0, count: spec.rows - count))
        CoreMLArrays.write(context.cos, into: cosRows)
        CoreMLArrays.write(context.sin, into: sinRows)
        let width = spec.cache + spec.rows + spec.width
        let line = (0..<width).map { column -> Float16 in
            if column < spec.cache { return cachedPositions[column] >= 0 ? 0 : CoreMLMath.maskedValue }
            return column < spec.cache + spec.rows && column - spec.cache >= count ? CoreMLMath.maskedValue : 0
        }
        CoreMLArrays.write(Array(repeating: line, count: spec.width).flatMap { $0 }, into: mask)
        var features = [
            "hidden": input, "cos_c": cosRows, "sin_c": sinRows, "cos_b": cosBlock, "sin_b": sinBlock, "mask": mask,
        ].mapValues { MLFeatureValue(multiArray: $0) }
        for (t, tap) in spec.taps.enumerated() {
            features["tap_\(tap)"] = MLFeatureValue(multiArray: taps[t])
        }
        for layer in 0..<spec.layers {
            features["k_\(layer)"] = MLFeatureValue(multiArray: keys[layer])
            features["v_\(layer)"] = MLFeatureValue(multiArray: values[layer])
        }
        let provider = try MLDictionaryFeatureProvider(dictionary: features)
        let result = try timer { try model.prediction(from: provider) }
        let pairs = positions.enumerated().map { (from: $0.offset, to: $0.element % spec.cache) }
        for layer in 0..<spec.layers {
            guard let k = result.featureValue(for: "k_\(layer)_out")?.multiArrayValue, let v = result.featureValue(for: "v_\(layer)_out")?.multiArrayValue else { throw TextEngineError.failed }
            CoreMLArrays.copyRows(k, into: keys[layer], pairs: pairs)
            CoreMLArrays.copyRows(v, into: values[layer], pairs: pairs)
        }
        for position in positions {
            cachedPositions[position % spec.cache] = position
        }
        waiting.removeFirst(count)
        waitingRows.removeFirst(count * size)
        output = result.featureValue(for: "hidden_out")?.multiArrayValue
        select = result.featureValue(for: "select")?.multiArrayValue
    }

    func tree(root: Int32, nodes: Int, best: (_ row: Int) -> [(token: Int32, logit: Float)]) -> DraftTree {
        var found: [Int: [(token: Int32, logit: Float)]] = [:]
        var factors: [Int: [Float]] = [:]
        var successors: [Int: [Float]] = [:]
        var left = [Float](repeating: 0, count: spec.rank)
        return DraftTree.grow(root: root, nodes: nodes, depth: depth) { token, depth in
            if found[depth] == nil {
                let list = best(depth)
                found[depth] = list
                var rows = [Float](repeating: 0, count: list.count * spec.rank)
                rows.withUnsafeMutableBufferPointer { target in
                    for (index, item) in list.enumerated() {
                        after.read(item.token, into: target.baseAddress! + index * spec.rank)
                    }
                }
                successors[depth] = rows
                var factor = [Float](repeating: 0, count: spec.rank)
                if let select { CoreMLArrays.floats(select, row: depth, into: &factor) }
                factors[depth] = factor
            }
            guard let list = found[depth], let factor = factors[depth], let rows = successors[depth] else { return [] }
            before.read(token, into: &left)
            vDSP_vmul(left, 1, factor, 1, &left, 1, vDSP_Length(spec.rank))
            var scores = [Float](repeating: 0, count: list.count)
            vDSP_mmul(rows, 1, left, 1, &scores, 1, vDSP_Length(list.count), 1, vDSP_Length(spec.rank))
            return zip(list, scores).map { (token: $0.token, score: $0.logit + $1) }
        }
    }
}
