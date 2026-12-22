import Foundation

nonisolated enum CoreMLMath {
    static let maskedValue = Float16(-65504)

    static func droppedTurns(turns: Int, fits: (Int) throws -> Bool) rethrows -> Int? {
        var dropped = 0
        while try !fits(dropped) {
            guard dropped + 2 <= turns else { return nil }
            dropped += 2
        }
        return dropped
    }

    static func inverseFrequencies(theta: Double, partial: Double, headDim: Int) -> [Float] {
        let angles = Int(partial * Double(headDim)) / 2
        return (0..<headDim / 2).map { i in
            i < angles ? Float(1.0 / pow(theta, Double(2 * i) / Double(headDim))) : 0
        }
    }

    static func rope(inverse: [Float], positions: [Int]) -> (cos: [Float16], sin: [Float16]) {
        let half = inverse.count
        let width = half * 2
        var cosines = [Float16](repeating: 0, count: positions.count * width)
        var sines = [Float16](repeating: 0, count: positions.count * width)
        for (t, position) in positions.enumerated() {
            for j in 0..<half {
                let angle = Float(position) * inverse[j]
                let c = Float16(cos(angle))
                let s = Float16(sin(angle))
                cosines[t * width + j] = c
                cosines[t * width + half + j] = c
                sines[t * width + j] = s
                sines[t * width + half + j] = s
            }
        }
        return (cosines, sines)
    }

    static func cachedPosition(row: Int, pos: Int, length: Int) -> Int {
        guard pos > 0 else { return -1 }
        let offset = (pos - 1 - row) % length
        return pos - 1 - (offset < 0 ? offset + length : offset)
    }

    static func cacheRow(position: Int, length: Int) -> Int {
        position % length
    }

    static func mask(sliding: Bool, length: Int, rows: Int, pos: Int, window: Int, tree: DraftTree) -> [Float16] {
        let width = length + rows
        var values = [Float16](repeating: maskedValue, count: rows * width)
        let past = (0..<length).map { cachedPosition(row: $0, pos: pos, length: length) }
        values.withUnsafeMutableBufferPointer { target in
            for row in 0..<rows {
                let base = row * width
                guard row < tree.count else {
                    target[base + length + row] = 0
                    continue
                }
                let floor = sliding ? max(0, pos + tree.depths[row] - (window - 1)) : 0
                for r in 0..<length where past[r] >= floor {
                    target[base + r] = 0
                }
                var node = row
                while node >= 0 {
                    if pos + tree.depths[node] >= floor {
                        target[base + length + node] = 0
                    }
                    node = tree.parents[node]
                }
            }
        }
        return values
    }

    static func gather(tree: DraftTree, rows: Int, kernel: Int) -> [Float16] {
        let state = kernel - 1
        let columns = kernel * rows
        var values = [Float16](repeating: 0, count: (state + rows) * columns)
        for row in 0..<tree.count {
            var node = row
            var before = 0
            for tap in stride(from: state, through: 0, by: -1) {
                let source = node >= 0 ? state + node : state - before
                values[source * columns + row * kernel + tap] = 1
                if node >= 0 {
                    node = tree.parents[node]
                }
                if node < 0 {
                    before += 1
                }
            }
        }
        return values
    }
}
