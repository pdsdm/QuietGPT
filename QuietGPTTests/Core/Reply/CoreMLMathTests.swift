import Foundation
import Testing
@testable import QuietGPT

struct CoreMLMathTests {
    @Test func keepsTheWholeChatWhenItFits() {
        #expect(CoreMLMath.droppedTurns(turns: 6) { _ in true } == 0)
    }

    @Test func dropsTheOldestTurnsInPairs() {
        var asked: [Int] = []
        let dropped = CoreMLMath.droppedTurns(turns: 6) { dropped in
            asked.append(dropped)
            return dropped >= 4
        }
        #expect(dropped == 4)
        #expect(asked == [0, 2, 4])
    }

    @Test func givesUpWhenEvenTheLastTurnIsTooLong() {
        #expect(CoreMLMath.droppedTurns(turns: 5) { _ in false } == nil)
        #expect(CoreMLMath.droppedTurns(turns: 0) { _ in false } == nil)
    }

    @Test func slidingMaskMatchesTheConverter() {
        let mask = CoreMLMath.mask(sliding: true, length: 4, rows: 2, pos: 5, window: 3, tree: DraftTree(chain: [1, 2]))
        #expect(Self.allowed(mask) == [1, 0, 0, 1, 1, 0, 1, 0, 0, 0, 1, 1])
    }

    @Test func fullMaskMatchesTheConverter() {
        let one = CoreMLMath.mask(sliding: false, length: 6, rows: 1, pos: 3, window: 0, tree: DraftTree(chain: [1]))
        #expect(Self.allowed(one) == [1, 1, 1, 0, 0, 0, 1])
        let first = CoreMLMath.mask(sliding: false, length: 6, rows: 3, pos: 0, window: 0, tree: DraftTree(chain: [1, 2, 3]))
        #expect(Self.allowed(first) == [0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1])
    }

    @Test func branchesDoNotSeeEachOther() {
        var tree = DraftTree(root: 1)
        _ = tree.add(2, under: 0)
        _ = tree.add(3, under: 0)
        let mask = CoreMLMath.mask(sliding: false, length: 1, rows: 4, pos: 1, window: 0, tree: tree)
        #expect(Self.allowed(mask) == [1, 1, 0, 0, 0, 1, 1, 1, 0, 0, 1, 1, 0, 1, 0, 0, 0, 0, 0, 1])
    }

    @Test func convolutionReadsTheBranchAndThenTheState() {
        var tree = DraftTree(root: 1)
        _ = tree.add(2, under: 0)
        _ = tree.add(3, under: 0)
        let gather = CoreMLMath.gather(tree: tree, rows: 4, kernel: 3)
        let sources = (0..<12).map { column in (0..<6).filter { gather[$0 * 12 + column] == 1 } }
        #expect(sources == [[0], [1], [2], [1], [2], [3], [1], [2], [4], [], [], []])
    }

    @Test func treeFindsTheTokenOnItsBranch() {
        var tree = DraftTree(root: 1)
        let a = tree.add(2, under: 0)
        let b = tree.add(3, under: 0)
        let c = tree.add(2, under: b)
        #expect(tree.child(of: 0, token: 2) == a)
        #expect(tree.child(of: b, token: 2) == c)
        #expect(tree.child(of: a, token: 2) == nil)
        #expect(tree.path(to: c) == [0, b, c])
        #expect(tree.depths == [0, 1, 1, 2])
    }

    @Test func treeTakesTheLikelyBranchesFirst() {
        let tree = DraftTree.grow(root: 0, nodes: 3, depth: 2) { token, _ in
            token == 0 ? [(token: Int32(1), score: Float(5)), (token: Int32(2), score: Float(4))] : [(token: token * 10, score: Float(3)), (token: token * 10 + 1, score: Float(0))]
        }
        #expect(tree.tokens == [0, 1, 10, 2])
        #expect(tree.parents == [-1, 0, 1, 0])
    }

    @Test func ringRowsWrapAroundTheCache() {
        #expect(CoreMLMath.cacheRow(position: 257, length: 256) == 1)
        #expect(CoreMLMath.cachedPosition(row: 1, pos: 258, length: 256) == 257)
        #expect(CoreMLMath.cachedPosition(row: 2, pos: 258, length: 256) == 2)
        #expect(CoreMLMath.cachedPosition(row: 0, pos: 0, length: 256) == -1)
    }

    @Test func ropeMatchesTheConverter() {
        let inverse = CoreMLMath.inverseFrequencies(theta: 10000, partial: 1, headDim: 4)
        #expect(inverse == [1, Float(0.01)])
        let (cosines, sines) = CoreMLMath.rope(inverse: inverse, positions: [3])
        #expect(cosines.map(Float.init) == [-0.990234375, 0.99951171875, -0.990234375, 0.99951171875])
        #expect(sines.map(Float.init) == [0.14111328125, 0.029998779296875, 0.14111328125, 0.029998779296875])
    }

    @Test func partialRopeLeavesTheLastAnglesAtZero() {
        let inverse = CoreMLMath.inverseFrequencies(theta: 1_000_000, partial: 0.5, headDim: 8)
        #expect(inverse.count == 4)
        #expect(inverse[2] == 0 && inverse[3] == 0)
    }

    @Test func greedySamplerTakesTheBestToken() {
        var logits: [Float] = [0.5, 3, 1, 2.9]
        var sampler = CoreMLSampler(seed: 1)
        sampler.temperature = 0
        sampler.penalty = 1
        #expect(logits.withUnsafeMutableBufferPointer { sampler.sample($0, recent: []) } == 1)
    }

    @Test func penaltyCanMoveTheBestToken() {
        var logits: [Float] = [0.5, 3, 1, 2.9]
        var sampler = CoreMLSampler(seed: 1)
        sampler.temperature = 0
        #expect(logits.withUnsafeMutableBufferPointer { sampler.sample($0, recent: [1]) } == 3)
    }

    @Test func samplingStaysInTheTopTokens() {
        var sampler = CoreMLSampler(seed: 7)
        for _ in 0..<50 {
            var logits = (0..<1000).map { Float($0 % 97) }
            let token = logits.withUnsafeMutableBufferPointer { sampler.sample($0, recent: []) }
            #expect(Int(token) % 97 == 96)
        }
    }

    private static func allowed(_ mask: [Float16]) -> [Int] {
        mask.map { $0 == 0 ? 1 : 0 }
    }
}
