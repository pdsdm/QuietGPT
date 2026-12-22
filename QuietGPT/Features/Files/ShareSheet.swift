import SwiftUI
import UIKit

struct SharedDocument: Identifiable {
    let id = UUID()
    let url: URL

    init(_ file: LibraryFile, in library: LocalLibrary) throws {
        let data = try Data(contentsOf: library.original(file), options: .mappedIfSafe)
        let folder = FileManager.default.temporaryDirectory.appending(path: "Shared-\(id.uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        url = folder.appending(path: Self.name(of: file, isPDF: DocumentReading.isPDF(data)))
        do {
            try data.write(to: url, options: [.atomic, .completeFileProtection])
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
    }

    static func name(of file: LibraryFile, isPDF: Bool) -> String {
        let name = file.name.replacingOccurrences(of: "/", with: "-")
        return isPDF && !name.lowercased().hasSuffix(".pdf") ? "\(name).pdf" : name
    }

    func remove() {
        try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let item: SharedDocument
    let onDone: () -> Void

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: [item.url], applicationActivities: nil)
        controller.completionWithItemsHandler = { _, _, _, _ in onDone() }
        return controller
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
