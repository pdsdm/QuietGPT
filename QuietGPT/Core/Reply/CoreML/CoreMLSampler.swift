import Accelerate
import Foundation

nonisolated struct SplitMix64: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

nonisolated struct CoreMLSampler {
    var penalty: Float = 1.1
    var penaltyWindow = 64
    var topK = 50
    var topP: Float = 0.95
    var minP: Float = 0.05
    var temperature: Float = 0.1
    var random: SplitMix64

    init(seed: UInt64 = UInt64.random(in: 0...UInt64.max)) {
        random = SplitMix64(seed: seed)
    }

    static func argmax(_ logits: UnsafeBufferPointer<Float>) -> Int32 {
        var best = 0
        for i in 1..<logits.count where logits[i] > logits[best] {
            best = i
        }
        return Int32(best)
    }

    func penalize(_ logits: UnsafeMutableBufferPointer<Float>, recent: ArraySlice<Int32>) {
        guard penalty != 1 else { return }
        for token in Set(recent.suffix(penaltyWindow)) {
            let i = Int(token)
            guard i >= 0, i < logits.count else { continue }
            logits[i] = logits[i] > 0 ? logits[i] / penalty : logits[i] * penalty
        }
    }

    static func top(_ logits: UnsafeBufferPointer<Float>, count: Int) -> [(token: Int32, logit: Float)] {
        let block = 256
        var top: [(token: Int32, logit: Float)] = []
        top.reserveCapacity(count + 1)
        var start = 0
        while start < logits.count {
            let size = min(block, logits.count - start)
            var best: Float = 0
            vDSP_maxv(logits.baseAddress! + start, 1, &best, vDSP_Length(size))
            if top.count < count || best > top[top.count - 1].logit {
                for index in start..<start + size {
                    let value = logits[index]
                    guard top.count < count || value > top[top.count - 1].logit else { continue }
                    var place = top.count
                    while place > 0, top[place - 1].logit < value { place -= 1 }
                    top.insert((Int32(index), value), at: place)
                    if top.count > count { top.removeLast() }
                }
            }
            start += size
        }
        return top
    }

    mutating func sample(_ logits: UnsafeMutableBufferPointer<Float>, recent: ArraySlice<Int32>) -> Int32 {
        penalize(logits, recent: recent)
        guard temperature > 0 else { return Self.argmax(UnsafeBufferPointer(logits)) }
        let top = Self.top(UnsafeBufferPointer(logits), count: topK)
        let best = top[0].logit
        let weights = top.map { exp($0.logit - best) }
        let total = weights.reduce(0, +)
        var cumulative: Float = 0
        var keep = top.count
        for (i, weight) in weights.enumerated() {
            cumulative += weight / total
            if cumulative >= topP {
                keep = i + 1
                break
            }
        }
        let floor = best + log(minP)
        let kept = top.prefix(keep).filter { $0.logit >= floor }
        let candidates = kept.isEmpty ? [top[0]] : Array(kept)
        let scaled = candidates.map { exp(($0.logit - best) / temperature) }
        let sum = scaled.reduce(0, +)
        var target = Float(Double(random.next() >> 11) / Double(1 << 53)) * sum
        for (i, weight) in scaled.enumerated() {
            target -= weight
            if target < 0 {
                return candidates[i].token
            }
        }
        return candidates[candidates.count - 1].token
    }
}
