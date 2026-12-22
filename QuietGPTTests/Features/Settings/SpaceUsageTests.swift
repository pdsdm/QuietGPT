import Foundation
import Testing
@testable import QuietGPT

struct SpaceUsageTests {
    private let english = Locale(identifier: "en_US")

    @Test func formatsSizes() {
        #expect(SpaceUsage.text(0, locale: english) == "0 MB")
        #expect(SpaceUsage.text(2_000_000, locale: english) == "2 MB")
        #expect(SpaceUsage.text(38_000_000, locale: english) == "38 MB")
        #expect(SpaceUsage.text(1_300_000_000, locale: english) == "1.3 GB")
    }

    @Test func smallPartsStayVisible() {
        let widths = SpaceUsage.widths([1_300_000_000, 38_000_000, 0], total: 350)
        #expect(widths[1] >= 6)
        #expect(widths[2] == 6)
        #expect(abs(widths.reduce(0, +) - 344) < 0.001)
    }

    @Test func sharesTheWidth() {
        #expect(SpaceUsage.widths([2, 1, 1], total: 406) == [200, 100, 100])
    }

    @Test func emptyPartsSplitTheWidth() {
        #expect(SpaceUsage.widths([0, 0, 0], total: 306) == [100, 100, 100])
    }

    @Test func countsFilesInFolders() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        let inner = folder.appending(path: "inner", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: inner, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try Data(repeating: 1, count: 100_000).write(to: folder.appending(path: "a"))
        try Data(repeating: 1, count: 100_000).write(to: inner.appending(path: "b"))
        #expect(SpaceUsage.size(of: [folder]) >= 200_000)
        #expect(SpaceUsage.size(of: [inner.appending(path: "b")]) >= 100_000)
        #expect(SpaceUsage.size(of: [folder.appending(path: "missing")]) == 0)
    }
}
