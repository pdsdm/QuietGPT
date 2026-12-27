import Foundation
import Observation

@MainActor
@Observable
final class DocumentReader {
    private static let readingCharacters = 4000
    private static let rememberedTurns = 4

    let file: LibraryFile
    var question = ""
    private(set) var matches: [Passage] = []
    private(set) var current = 0
    private(set) var marks: [FindMatch] = []
    private(set) var reveals = 0
    private(set) var asked = ""
    private(set) var answer = ""
    private(set) var notice: String?
    private(set) var isAnswering = false
    private var turns: [ChatTurn] = []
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
        marks = place.marks ?? []
        current = 0
    }

    func ask(library: LocalLibrary, controller: ChatController?, numbersPages: Bool) {
        guard canAsk else { return }
        let prompt = question.trimmingCharacters(in: .whitespacesAndNewlines)
        question = ""
        asked = prompt
        task?.cancel()
        matches = []
        marks = []
        current = 0
        answer = ""
        notice = nil
        isAnswering = true
        let url = library.original(file)
        task = Task { [file] in
            let index = await PassageLibrary.shared.index(id: file.id, original: url, text: file.text)
            var found = PassageIndex.asksOverview(prompt) ? [] : index.search(prompt)
            if found.isEmpty, !PassageIndex.asksOverview(prompt), let earlier = turns.last(where: { $0.role == .user })?.text {
                found = index.search("\(earlier) \(prompt)")
            }
            if found.isEmpty, !PassageIndex.asksOverview(prompt) {
                found = await library.meant(prompt, in: file)
            }
            guard !Task.isCancelled else { return }
            matches = found
            defer {
                if !Task.isCancelled { isAnswering = false }
            }
            guard !index.passages.isEmpty else {
                notice = String(localized: "I can't find this in the document.")
                return
            }
            let reading = index.reading(found, limit: Self.readingCharacters, numbered: numbersPages)
            guard let replies = controller?.askAboutDocument(prompt, documents: "\(file.name):\n\(reading)", history: turns) else {
                notice = String(localized: "I'm still answering in your chat. Try again soon.")
                return
            }
            do {
                for try await text in replies {
                    guard !Task.isCancelled else { return }
                    answer = text
                }
                guard !Task.isCancelled, !answer.isEmpty else { return }
                turns = (turns + [ChatTurn(role: .user, text: prompt), ChatTurn(role: .assistant, text: answer)]).suffix(Self.rememberedTurns)
                let places = found.map { DocumentPlace(fileID: file.id, passage: $0) }
                let place = await library.evidence(for: answer, question: prompt, in: places)
                guard !Task.isCancelled, let place else { return }
                marks = place.marks ?? []
                current = places.firstIndex { $0.range == place.range && $0.page == place.page } ?? current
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
        turns = []
        matches = []
        marks = []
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
