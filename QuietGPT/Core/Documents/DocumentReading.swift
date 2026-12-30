import Foundation
import PDFKit

nonisolated struct DocumentPlace: Codable, Hashable, Sendable {
    let fileID: UUID
    let page: Int
    let location: Int
    let length: Int
    var marks: [FindMatch]?

    var range: NSRange { NSRange(location: location, length: length) }

    init(fileID: UUID, passage: Passage) {
        self.fileID = fileID
        page = passage.page
        location = passage.range.location
        length = passage.range.length
    }

    init(fileID: UUID) {
        self.fileID = fileID
        page = 0
        location = 0
        length = 0
    }

    var marksText: Bool { length > 0 }
}

nonisolated enum DocumentReading {
    static func isPDF(_ data: Data) -> Bool {
        data.prefix(1024).range(of: Data("%PDF".utf8)) != nil
    }

    static func pages(of data: Data) -> [String] {
        guard let document = PDFDocument(data: data), !document.isLocked else { return [] }
        return (0..<document.pageCount).map { index in
            autoreleasepool { document.page(at: index)?.string ?? "" }
        }
    }

    static func isPageNumber(_ line: String?) -> Bool {
        line?.range(of: #"^[\s\-–—|]*(p\.|page|p[aá]g(ina|\.)?)?\s*\d{1,4}(\s*(/|of|de)\s*\d{1,4})?[\s\-–—|.]*$"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    static func box(on page: PDFPage, range: NSRange) -> CGRect? {
        guard NSMaxRange(range) <= (page.string as NSString?)?.length ?? 0, let selection = page.selection(for: range) else { return nil }
        var parts = selection.selectionsByLine().filter { !$0.bounds(for: page).isEmpty }
        while parts.count > 1, isPageNumber(parts.last?.string) { parts.removeLast() }
        let lines = parts.map { $0.bounds(for: page) }
        guard let first = lines.first else { return nil }
        let box = lines.dropFirst().reduce(first) { $0.union($1) }
            .insetBy(dx: -6, dy: -5)
            .intersection(page.bounds(for: .cropBox))
        return box.isEmpty ? nil : box
    }
}

actor PassageLibrary {
    static let shared = PassageLibrary()

    private static let capacity = 3
    private var cached: [(id: UUID, index: PassageIndex)] = []

    func index(id: UUID, original: URL, text: String) -> PassageIndex {
        if let found = cached.first(where: { $0.id == id }) { return found.index }
        let data = try? Data(contentsOf: original, options: .mappedIfSafe)
        let pages: [String] = if let data, DocumentReading.isPDF(data) { DocumentReading.pages(of: data) } else { [text] }
        let index = PassageIndex(pages: pages)
        guard !index.passages.isEmpty else { return index }
        cached = [(id, index)] + cached.prefix(Self.capacity - 1)
        return index
    }
}
