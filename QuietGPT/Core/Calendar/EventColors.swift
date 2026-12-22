import Foundation

nonisolated enum EventColors {
    static let key = "eventColors"
    static let count = 6

    private static let hues: [(index: Int, degrees: Double)] = [(1, 212), (2, 141), (3, 39), (4, 4), (5, 263)]

    static func nearest(red: Double, green: Double, blue: Double) -> Int {
        let high = max(red, green, blue)
        let low = min(red, green, blue)
        let delta = high - low
        guard high > 0, delta / high >= 0.2 else { return 0 }
        var hue: Double
        if high == red {
            hue = (green - blue) / delta
        } else if high == green {
            hue = (blue - red) / delta + 2
        } else {
            hue = (red - green) / delta + 4
        }
        hue = (hue * 60 + 360).truncatingRemainder(dividingBy: 360)
        func distance(_ other: Double) -> Double {
            min(abs(hue - other), 360 - abs(hue - other))
        }
        return hues.min { distance($0.degrees) < distance($1.degrees) }?.index ?? 0
    }

    static func all(_ defaults: UserDefaults = .standard) -> [String: Int] {
        guard let data = defaults.data(forKey: key), let map = try? JSONDecoder().decode([String: Int].self, from: data) else { return [:] }
        return map
    }

    static func occurrenceKey(_ identifier: String, _ occurrence: Date) -> String {
        identifier + "|" + String(Int(occurrence.timeIntervalSince1970))
    }

    static func choice(for identifier: String, start: Date, in map: [String: Int]) -> Int? {
        let found = map[occurrenceKey(identifier, start)] ?? map[identifier]
        return found.flatMap { (0..<count).contains($0) ? $0 : nil }
    }

    static func save(_ color: Int, for identifier: String, occurrence: Date? = nil, defaults: UserDefaults = .standard) {
        var map = all(defaults)
        if let occurrence {
            map[occurrenceKey(identifier, occurrence)] = color
        } else {
            map = map.filter { !$0.key.hasPrefix(identifier + "|") }
            map[identifier] = color
        }
        defaults.set(try? JSONEncoder().encode(map), forKey: key)
    }
}
