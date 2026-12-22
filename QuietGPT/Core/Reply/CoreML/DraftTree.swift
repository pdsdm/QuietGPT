import Foundation

nonisolated struct DraftTree: Equatable, Sendable {
    private(set) var tokens: [Int32]
    private(set) var parents: [Int]
    private(set) var depths: [Int]

    init(root: Int32) {
        tokens = [root]
        parents = [-1]
        depths = [0]
    }

    init(chain: [Int32]) {
        tokens = chain
        parents = chain.indices.map { $0 - 1 }
        depths = Array(chain.indices)
    }

    var count: Int { tokens.count }

    mutating func add(_ token: Int32, under parent: Int) -> Int {
        tokens.append(token)
        parents.append(parent)
        depths.append(depths[parent] + 1)
        return tokens.count - 1
    }

    func child(of node: Int, token: Int32) -> Int? {
        guard node + 1 < count else { return nil }
        return (node + 1..<count).first { parents[$0] == node && tokens[$0] == token }
    }

    func path(to node: Int) -> [Int] {
        var path: [Int] = []
        var current = node
        while current >= 0 {
            path.append(current)
            current = parents[current]
        }
        return path.reversed()
    }

    static func grow(root: Int32, nodes: Int, depth: Int, options: (_ token: Int32, _ depth: Int) -> [(token: Int32, score: Float)]) -> DraftTree {
        var tree = DraftTree(root: root)
        var open: [(score: Float, token: Int32, parent: Int)] = []
        var node = 0
        var score: Float = 0
        while true {
            if tree.depths[node] < depth {
                let found = options(tree.tokens[node], tree.depths[node] + 1)
                if let best = found.map(\.score).max() {
                    let total = log(found.reduce(Float(0)) { $0 + exp($1.score - best) }) + best
                    open += found.map { (score + $0.score - total, $0.token, node) }
                }
            }
            guard tree.count <= nodes, let next = open.indices.max(by: { open[$0].score < open[$1].score }) else { break }
            let chosen = open[next]
            open[next] = open[open.count - 1]
            open.removeLast()
            node = tree.add(chosen.token, under: chosen.parent)
            score = chosen.score
        }
        return tree
    }
}
