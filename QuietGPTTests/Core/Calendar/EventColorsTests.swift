import Foundation
import Testing
@testable import QuietGPT

struct EventColorsTests {
    private func nearest(_ hex: UInt32) -> Int {
        EventColors.nearest(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }

    @Test func calendarColoursMapToTheClosestOfSix() {
        #expect(nearest(0x1BADF8) == 1)
        #expect(nearest(0x63DA38) == 2)
        #expect(nearest(0xFF9500) == 3)
        #expect(nearest(0xFFCC00) == 3)
        #expect(nearest(0xFF2968) == 4)
        #expect(nearest(0xFF3B30) == 4)
        #expect(nearest(0xCB30E0) == 5)
        #expect(nearest(0x8E8E93) == 0)
        #expect(nearest(0x000000) == 0)
    }

    @Test func aStoredChoiceWinsAndAnOccurrenceWinsOverTheSeries() throws {
        let name = "EventColorsTests"
        let defaults = try #require(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        defer { defaults.removePersistentDomain(forName: name) }
        let first = Date(timeIntervalSince1970: 1000)
        let second = Date(timeIntervalSince1970: 2000)

        #expect(EventColors.choice(for: "a", start: first, in: EventColors.all(defaults)) == nil)
        EventColors.save(2, for: "a", defaults: defaults)
        EventColors.save(4, for: "a", occurrence: second, defaults: defaults)
        #expect(EventColors.choice(for: "a", start: first, in: EventColors.all(defaults)) == 2)
        #expect(EventColors.choice(for: "a", start: second, in: EventColors.all(defaults)) == 4)

        EventColors.save(1, for: "a", defaults: defaults)
        #expect(EventColors.choice(for: "a", start: second, in: EventColors.all(defaults)) == 1)
        #expect(EventColors.choice(for: "b", start: first, in: ["b": 9]) == nil)
    }
}
