import Foundation
import Observation

@MainActor
@Observable
final class DocumentReader {
    private static let excerptCharacters = 1800

    let file: LibraryFile
    var question = ""
    private(set) var matches: [Passage] = []
    private(set) var current = 0
    private(set) var reveals = 0
    private(set) var asked = ""
    private(set) var answer = ""
    private(set) var notice: String?
    private(set) var isAnswering = false
    private var task: Task<Void, Never>?

    init(file: LibraryFile) {
        self.file = file
    }

    var match: Passage? {
        matches.indices.contains(current) ? matches[current] : nil
    }

    var canAsk: Bool {
        !question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isAnswering
    }

    func show(_ place: DocumentPlace) {
        matches = [Passage(page: place.page, range: place.range, text: "")]
        current = 0
    }

    func ask(library: LocalLibrary, controller: ChatController?, numbersPages: Bool) {
        guard canAsk else { return }
        let prompt = question.trimmingCharacters(in: .whitespacesAndNewlines)
        question = ""
        asked = prompt
        task?.cancel()
        matches = []
        current = 0
        answer = ""
        notice = nil
        isAnswering = true
        let url = library.original(file)
        task = Task { [file] in
            let found = await PassageLibrary.shared.index(id: file.id, original: url, text: file.text).search(prompt)
            guard !Task.isCancelled else { return }
            matches = found
            defer {
                if !Task.isCancelled { isAnswering = false }
            }
            guard !found.isEmpty else {
                notice = String(localized: "I can't find this in the document.")
                return
            }
            let excerpt = PassageIndex.excerpt(found, limit: Self.excerptCharacters, numbered: numbersPages)
            guard let replies = controller?.askAboutDocument(prompt, documents: "\(file.name):\n\(excerpt)") else {
                notice = String(localized: "I'm still answering in your chat. Try again soon.")
                return
            }
            do {
                for try await text in replies {
                    guard !Task.isCancelled else { return }
                    answer = text
                }
            } catch {
                guard !Task.isCancelled else { return }
                notice = ReplyEngine.message(for: error)
            }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
        isAnswering = false
    }

    func close() {
        stop()
        matches = []
        current = 0
        asked = ""
        answer = ""
        notice = nil
    }

    func reveal() {
        reveals += 1
    }

    func step(_ offset: Int) {
        guard !matches.isEmpty else { return }
        current = (current + offset + matches.count) % matches.count
    }
}
