import Foundation

nonisolated final class WordPieces: @unchecked Sendable {
    private static let pattern = try! NSRegularExpression(pattern: #"[^\r\n\p{L}\p{N}]?[\p{Lu}\p{Lt}\p{Lm}\p{Lo}\p{M}]*[\p{Ll}\p{Lm}\p{Lo}\p{M}]+(?i:'s|'t|'re|'ve|'m|'ll|'d)?|[^\r\n\p{L}\p{N}]?[\p{Lu}\p{Lt}\p{Lm}\p{Lo}\p{M}]+[\p{Ll}\p{Lm}\p{Lo}\p{M}]*(?i:'s|'t|'re|'ve|'m|'ll|'d)?|\p{N}{1,3}| ?[^\s\p{L}\p{N}]+[\r\n/]*|\s*[\r\n]+|\s+(?!\S)|\s+"#)
    private static let longestWord = 256

    private let data: NSData
    private let wordCount: Int
    private let mergeCount: Int
    private let keys: UnsafePointer<UInt64>
    private let ranks: UnsafePointer<UInt32>
    private let results: UnsafePointer<UInt32>
    private let offsets: UnsafePointer<UInt32>
    private let numbers: UnsafePointer<UInt32>
    private let letters: UnsafePointer<UInt8>

    init(file: URL) throws {
        data = try NSData(contentsOf: file, options: .alwaysMapped)
        guard data.length > 16 else { throw CocoaError(.fileReadCorruptFile) }
        let header = data.bytes.assumingMemoryBound(to: UInt32.self)
        guard header[0] == 0x4452_5751 else { throw CocoaError(.fileReadCorruptFile) }
        wordCount = Int(header[1])
        mergeCount = Int(header[2])
        guard data.length == 16 + mergeCount * 16 + wordCount * 8 + 4 + Int(header[3]) else { throw CocoaError(.fileReadCorruptFile) }
        keys = (data.bytes + 16).assumingMemoryBound(to: UInt64.self)
        ranks = (data.bytes + 16 + mergeCount * 8).assumingMemoryBound(to: UInt32.self)
        results = ranks + mergeCount
        offsets = results + mergeCount
        numbers = offsets + wordCount + 1
        letters = UnsafeRawPointer(numbers + wordCount).assumingMemoryBound(to: UInt8.self)
    }

    func encode(_ text: String) -> [Int32] {
        let whole = text as NSString
        var tokens: [Int32] = []
        Self.pattern.enumerateMatches(in: text, range: NSRange(location: 0, length: whole.length)) { match, _, _ in
            guard let match else { return }
            let bytes = Array(whole.substring(with: match.range).utf8)
            for start in stride(from: 0, to: bytes.count, by: Self.longestWord) {
                append(bytes[start..<min(bytes.count, start + Self.longestWord)], to: &tokens)
            }
        }
        return tokens
    }

    private func append(_ bytes: ArraySlice<UInt8>, to tokens: inout [Int32]) {
        if let number = number(of: bytes) {
            tokens.append(Int32(number))
            return
        }
        var parts = bytes.indices.compactMap { number(of: bytes[$0...$0]) }
        while parts.count > 1 {
            var best: (rank: UInt32, at: Int, result: UInt32)?
            for index in 0..<parts.count - 1 {
                guard let merge = merge(parts[index], parts[index + 1]), merge.rank < best?.rank ?? .max else { continue }
                best = (merge.rank, index, merge.result)
            }
            guard let best else { break }
            parts[best.at] = best.result
            parts.remove(at: best.at + 1)
        }
        tokens += parts.map(Int32.init)
    }

    private func merge(_ left: UInt32, _ right: UInt32) -> (rank: UInt32, result: UInt32)? {
        let key = UInt64(left) << 32 | UInt64(right)
        var low = 0
        var high = mergeCount
        while low < high {
            let middle = (low + high) / 2
            if keys[middle] < key { low = middle + 1 } else { high = middle }
        }
        return low < mergeCount && keys[low] == key ? (ranks[low], results[low]) : nil
    }

    private func number(of word: ArraySlice<UInt8>) -> UInt32? {
        word.withUnsafeBufferPointer { word in
            var low = 0
            var high = wordCount
            while low < high {
                let middle = (low + high) / 2
                let order = compare(middle, word)
                if order == 0 { return numbers[middle] }
                if order < 0 { low = middle + 1 } else { high = middle }
            }
            return nil
        }
    }

    private func compare(_ index: Int, _ word: UnsafeBufferPointer<UInt8>) -> Int {
        let start = Int(offsets[index])
        let count = Int(offsets[index + 1]) - start
        let order = memcmp(letters + start, word.baseAddress!, min(count, word.count))
        return order == 0 ? count - word.count : Int(order)
    }
}
