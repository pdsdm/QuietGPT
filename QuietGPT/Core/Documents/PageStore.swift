import PDFKit
import UIKit

nonisolated final class ThumbnailCache: @unchecked Sendable {
    static let shared = ThumbnailCache()

    private let images = NSCache<NSString, UIImage>()

    init() {
        images.totalCostLimit = 40_000_000
    }

    func image(id: UUID, page: Int, width: Int) -> UIImage? {
        images.object(forKey: key(id, page, width))
    }

    func store(_ image: UIImage, id: UUID, page: Int, width: Int) {
        let cost = Int(image.size.width * image.scale * image.size.height * image.scale) * 4
        images.setObject(image, forKey: key(id, page, width), cost: cost)
    }

    func removeAll() {
        images.removeAllObjects()
    }

    private func key(_ id: UUID, _ page: Int, _ width: Int) -> NSString {
        "\(id.uuidString)/\(page)/\(width)" as NSString
    }
}

actor PageStore {
    static let shared = PageStore()

    static let paper: CGFloat = 1.414
    private static let resultLimit = 100

    private var texts: [UUID: [String]] = [:]
    private var document: (id: UUID, value: PDFDocument)?

    func pages(of file: LibraryFile, original: URL) -> [String] {
        read(file, original: original) ?? [file.text]
    }

    func pageCount(of file: LibraryFile, original: URL) -> Int? {
        read(file, original: original)?.count
    }

    func search(_ query: String, in files: [(file: LibraryFile, original: URL)]) -> [SearchHit] {
        var hits: [SearchHit] = []
        for entry in files {
            guard !Task.isCancelled, hits.count < Self.resultLimit else { break }
            hits += FileSearch.hits(for: query, fileID: entry.file.id, name: entry.file.name, pages: pages(of: entry.file, original: entry.original))
        }
        return Array(hits.prefix(Self.resultLimit))
    }

    func thumbnail(of file: LibraryFile, original: URL, page: Int, width: Int) -> UIImage? {
        if let found = ThumbnailCache.shared.image(id: file.id, page: page, width: width) { return found }
        guard !Task.isCancelled, let data = try? Data(contentsOf: original, options: .mappedIfSafe) else { return nil }
        let size = CGSize(width: CGFloat(width), height: (CGFloat(width) * Self.paper).rounded())
        let image: UIImage
        if DocumentReading.isPDF(data) {
            if document?.id != file.id {
                document = PDFDocument(data: data).map { (file.id, $0) }
            }
            guard document?.id == file.id, let sheet = document?.value.page(at: page) else { return nil }
            image = sheet.thumbnail(of: size, for: .cropBox)
        } else {
            image = Self.draw(file.text, size: size)
        }
        ThumbnailCache.shared.store(image, id: file.id, page: page, width: width)
        return image
    }

    func forget(_ id: UUID) {
        texts[id] = nil
        if document?.id == id { document = nil }
        ThumbnailCache.shared.removeAll()
    }

    func forgetAll() {
        texts = [:]
        document = nil
        ThumbnailCache.shared.removeAll()
    }

    private func read(_ file: LibraryFile, original: URL) -> [String]? {
        if let found = texts[file.id] { return found }
        guard let data = try? Data(contentsOf: original, options: .mappedIfSafe) else { return nil }
        let pages = DocumentReading.isPDF(data) ? DocumentReading.pages(of: data) : [file.text]
        guard !pages.isEmpty else { return nil }
        texts[file.id] = pages
        return pages
    }

    private static func draw(_ text: String, size: CGSize) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            let scale = size.width / 595
            context.cgContext.scaleBy(x: scale, y: scale)
            let style = NSMutableParagraphStyle()
            style.lineSpacing = 6
            (String(text.prefix(3000)) as NSString).draw(
                with: CGRect(x: 58, y: 60, width: 479, height: 720),
                options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
                attributes: [.font: UIFont.systemFont(ofSize: 17), .foregroundColor: UIColor(white: 0.04, alpha: 1), .paragraphStyle: style],
                context: nil
            )
        }
    }
}
