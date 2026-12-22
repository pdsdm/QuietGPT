import Foundation

nonisolated struct SpaceUsage: Sendable, Equatable {
    var app: Int64 = 0
    var files: Int64 = 0
    var chats: Int64 = 0

    struct Places: Sendable {
        var app: [URL]
        var files: [URL]
        var chats: [URL]
    }

    static func measure(_ places: Places) -> SpaceUsage {
        SpaceUsage(app: size(of: places.app), files: size(of: places.files), chats: size(of: places.chats))
    }

    static func size(of places: [URL]) -> Int64 {
        places.reduce(0) { $0 + size(of: $1) }
    }

    private static func size(of place: URL) -> Int64 {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .totalFileAllocatedSizeKey]
        func bytes(_ url: URL) -> Int64 {
            guard let values = try? url.resourceValues(forKeys: keys), values.isRegularFile == true else { return 0 }
            return Int64(values.totalFileAllocatedSize ?? 0)
        }
        guard let inside = FileManager.default.enumerator(at: place, includingPropertiesForKeys: Array(keys)) else {
            return bytes(place)
        }
        var total = bytes(place)
        for case let url as URL in inside {
            total += bytes(url)
        }
        return total
    }

    static func text(_ bytes: Int64, locale: Locale = .current) -> String {
        let style = ByteCountFormatStyle(style: .file, allowedUnits: bytes == 0 ? .mb : .all, spellsOutZero: false, locale: locale)
        return bytes.formatted(style)
    }

    static func widths(_ values: [Int64], total: Double, gap: Double = 3, minimum: Double = 6) -> [Double] {
        guard !values.isEmpty else { return [] }
        let room = max(0, total - gap * Double(values.count - 1))
        var small: Set<Int> = []
        while true {
            let large = values.indices.filter { !small.contains($0) }
            let sum = large.reduce(0.0) { $0 + Double(values[$1]) }
            let left = max(0, room - minimum * Double(small.count))
            let widths = values.indices.map { index in
                if small.contains(index) { return minimum }
                return sum > 0 ? left * Double(values[index]) / sum : left / Double(large.count)
            }
            let tooSmall = large.filter { widths[$0] < minimum }
            if tooSmall.isEmpty || tooSmall.count == large.count { return widths }
            small.formUnion(tooSmall)
        }
    }
}
