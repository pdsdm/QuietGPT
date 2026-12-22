import Foundation
import Testing
@testable import QuietGPT

struct FileSearchTests {
    private func words(_ ranges: [NSRange], in text: String) -> [String] {
        ranges.map { (text as NSString).substring(with: $0) }
    }

    @Test(arguments: [
        ("deposit", "Deposit and the deposit.", ["Deposit", "deposit"]),
        ("matricula", "La Matrícula es nueva", ["Matrícula"]),
        ("MATRÍCULA", "la matricula", ["matricula"]),
        ("one month", "keep one\nmonth of it", ["one\nmonth"]),
        ("one   month", "one month", ["one month"]),
        ("café", "a cafe\u{301} and a CAFÉ", ["cafe\u{301}", "CAFÉ"]),
    ])
    func matches(query: String, text: String, expected: [String]) {
        #expect(words(FileSearch.ranges(of: query, in: text), in: text) == expected)
    }

    @Test(arguments: ["", "   ", "wifi"])
    func noMatches(query: String) {
        #expect(FileSearch.ranges(of: query, in: "The deposit is here.").isEmpty)
    }

    @Test func numbersPagesAndCountsMatches() {
        let file = UUID()
        let hits = FileSearch.hits(for: "deposit", fileID: file, name: "Contract.pdf", pages: [
            "Deposit 1,880 €", "Nothing here", "A deposit. The deposit. Deposit.",
        ])

        #expect(hits.map(\.page) == [0, 2])
        #expect(hits.map(\.count) == [1, 3])
        #expect(hits.map(\.ordinal) == [0, 1])
        #expect(Set(hits.map(\.id)).count == 2)
    }

    @Test func fileNameGivesOneResultWithoutMatches() throws {
        let hits = FileSearch.hits(for: "bill", fileID: UUID(), name: "Electricity bill.pdf", pages: ["November energy", "Taxes"])

        let hit = try #require(hits.first)
        #expect(hits.count == 1)
        #expect(hit.page == 0)
        #expect(hit.count == 0)
        #expect(hit.snippet.text == "November energy")
        #expect(FileSearch.hits(for: "rent", fileID: UUID(), name: "Bill.pdf", pages: ["Taxes"]).isEmpty)
    }

    @Test func snippetIsCutAtWordsAndMarksEveryMatch() {
        let filler = String(repeating: "word ", count: 40)
        let snippet = FileSearch.snippet(of: "deposit", in: filler + "the deposit and\nthe Deposit " + filler)

        #expect(snippet.text.hasPrefix("…word "))
        #expect(snippet.text.hasSuffix("word…"))
        #expect(snippet.text.count <= FileSearch.length + 2)
        #expect(!snippet.text.contains("\n"))
        #expect(words(snippet.matches, in: snippet.text) == ["deposit", "Deposit"])
    }

    @Test func shortPagesAreNotCut() {
        let snippet = FileSearch.snippet(of: "rent", in: "  The rent is\n\n940 €.  ")

        #expect(snippet.text == "The rent is 940 €.")
        #expect(snippet.matches == [NSRange(location: 4, length: 4)])
    }

    @Test func snippetKeepsALongMatchWhole() {
        let long = String(repeating: "a", count: 150)
        let snippet = FileSearch.snippet(of: long, in: "start " + long + " end")

        #expect(words(snippet.matches, in: snippet.text) == [long])
    }

    @Test func findMatchesKeepThePage() {
        let matches = FileSearch.matches(of: "key", in: ["no", "Keys and key"])

        #expect(matches.map(\.page) == [1, 1])
        #expect(matches.map(\.range.location) == [0, 9])
    }
}

@MainActor
struct PageStoreTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)

    @Test func readsPDFPagesAndSearchesThem() async throws {
        let library = LocalLibrary(folder: folder)
        let file = try library.add(LibraryImport(name: "manual.pdf", data: SamplePDF.handbook, text: "Manual"))
        let store = PageStore()

        #expect(await store.pageCount(of: file, original: library.original(file)) == 3)
        let hits = await store.search("laundry", in: [(file, library.original(file))])

        #expect(hits.map(\.page) == [2])
        #expect(await store.thumbnail(of: file, original: library.original(file), page: 0, width: 90) != nil)
    }

    @Test func textFilesHaveOnePage() async throws {
        let library = LocalLibrary(folder: folder)
        let file = try library.add(LibraryImport(name: "notes.txt", data: Data("Cancel".utf8), text: "Cancel"))
        let store = PageStore()

        #expect(await store.pageCount(of: file, original: library.original(file)) == 1)
        #expect(await store.pages(of: file, original: library.original(file)) == ["Cancel"])
    }

    @Test func unreadableOriginalHasNoCountAndNoThumbnail() async {
        let file = LibraryFile(id: UUID(), name: "gone.pdf", text: "Kept text")
        let store = PageStore()
        let url = folder.appending(path: "missing")

        #expect(await store.pageCount(of: file, original: url) == nil)
        #expect(await store.thumbnail(of: file, original: url, page: 0, width: 90) == nil)
        #expect(await store.pages(of: file, original: url) == ["Kept text"])
    }
}
