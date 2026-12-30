import Foundation
import Observation
import PDFKit
import UniformTypeIdentifiers

nonisolated struct LibraryFile: Codable, Hashable, Identifiable, Sendable {
    let id: UUID
    let name: String
    let text: String

    var mention: String {
        name.contains(where: \.isWhitespace) ? "@\"\(name)\"" : "@\(name)"
    }

    func excerpt(for query: String, limit: Int) -> String {
        guard text.count > limit else { return text }
        let keywords = query.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).filter { $0.count >= 4 }.map(String.init)
        let paragraphs = text.split(whereSeparator: \.isNewline).map(String.init)
        let matches = paragraphs.filter { line in
            keywords.contains { line.localizedCaseInsensitiveContains($0) }
        }
        guard !matches.isEmpty else { return String(text.prefix(limit)) }
        return String((String(text.prefix(limit / 3)) + "\n…\n" + matches.joined(separator: "\n")).prefix(limit))
    }
}

nonisolated enum LibraryImportError: LocalizedError {
    case tooLarge, unreadable

    var errorDescription: String? {
        switch self {
        case .tooLarge: String(localized: "Choose a file smaller than 15 MB.")
        case .unreadable: String(localized: "This file has no readable text. Try a text-based PDF or a text file.")
        }
    }
}

nonisolated struct LibraryImport: Sendable {
    let name: String
    let data: Data
    let text: String

    static var types: [UTType] {
        [.pdf, .plainText, .commaSeparatedText, .json, .rtf] + [UTType(filenameExtension: "md")].compactMap { $0 }
    }

    static func read(_ url: URL) throws -> Self {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let maximumBytes = 15_000_000
        let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard size <= maximumBytes else { throw LibraryImportError.tooLarge }
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        guard data.count <= maximumBytes else { throw LibraryImportError.tooLarge }
        let text: String?
        switch url.pathExtension.lowercased() {
        case "pdf": text = PDFDocument(data: data)?.string
        case "rtf": text = try? NSAttributedString(data: data, options: [.documentType: NSAttributedString.DocumentType.rtf], documentAttributes: nil).string
        default: text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .utf16)
        }
        guard let text = text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else {
            throw LibraryImportError.unreadable
        }
        return LibraryImport(name: url.lastPathComponent, data: data, text: String(text.prefix(100_000)))
    }
}

@MainActor
@Observable
final class LocalLibrary {
    static let shared = LocalLibrary(folder: .applicationSupportDirectory.appending(path: "LocalFiles", directoryHint: .isDirectory))

    private struct Index: Codable {
        var files: [LibraryFile] = []
        var profileID: UUID?
    }

    private static let askedFloor: Float = 0.15
    private static let personalFloor: Float = 0.22
    private static let generalFloor: Float = 0.4
    private static let nameBonus: Float = 0.15
    private static let careerTitle = #"(?<![\p{L}])(cv|curriculum|resume|lebenslauf)(?![\p{L}])"#
    private static let sameTopic: Float = 0.78

    private let folder: URL
    private let meaning: MeaningIndex
    private var index = Index()
    private var indexURL: URL { folder.appending(path: "index.json") }

    init(folder: URL, meaning: MeaningIndex = .shared) {
        self.folder = folder
        self.meaning = meaning
        if let data = try? Data(contentsOf: indexURL), let saved = try? JSONDecoder().decode(Index.self, from: data) {
            index = saved
        }
    }

    var files: [LibraryFile] { index.files }
    var profileID: UUID? { index.profileID }

    @discardableResult
    func add(_ input: LibraryImport) throws -> LibraryFile {
        let knownNames = Set(files.map { $0.name.lowercased() })
        let base = input.name.replacingOccurrences(of: "\"", with: "’").components(separatedBy: .newlines).joined(separator: " ")
        var name = base
        var suffix = 2
        while knownNames.contains(name.lowercased()) {
            name = "\(base) (\(suffix))"
            suffix += 1
        }
        let file = LibraryFile(id: UUID(), name: name, text: input.text)
        let url = original(file)
        try prepare()
        try input.data.write(to: url, options: [.atomic, .completeFileProtection])
        var updated = index
        updated.files.insert(file, at: 0)
        do {
            try save(updated)
        } catch {
            try? FileManager.default.removeItem(at: url)
            throw error
        }
        return file
    }

    func toggleProfile(_ file: LibraryFile) throws {
        var updated = index
        updated.profileID = profileID == file.id ? nil : file.id
        try save(updated)
    }

    func remove(_ file: LibraryFile) throws {
        var updated = index
        updated.files.removeAll { $0.id == file.id }
        if updated.profileID == file.id { updated.profileID = nil }
        try save(updated)
        let url = original(file)
        try? FileManager.default.removeItem(at: url)
        Task {
            await PageStore.shared.forget(file.id)
            await meaning.forget(file.id, original: url)
        }
    }

    func removeAll() {
        guard !FileManager.default.fileExists(atPath: folder.path) || (try? FileManager.default.removeItem(at: folder)) != nil else { return }
        index = Index()
        Task {
            await PageStore.shared.forgetAll()
            await meaning.forgetAll()
        }
    }

    func mentions(in text: String) -> [LibraryFile] {
        files.filter { file in
            let pattern = #"(?<![\p{L}\p{N}_])"# + NSRegularExpression.escapedPattern(for: file.mention) + #"(?![\p{L}\p{N}_])"#
            return text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
        }
    }

    func selected(for prompt: String, previous: String?) -> [LibraryFile] {
        let explicit = mentions(in: prompt)
        return Array((explicit.isEmpty ? mentions(in: previous ?? "") : explicit).prefix(3))
    }

    func context(for prompt: String, previous: String?, excerpts: [UUID: String] = [:]) -> String {
        let selected = selected(for: prompt, previous: previous)
        var parts = selected.map { file in
            "\(file.name):\n\(excerpts[file.id] ?? file.excerpt(for: prompt, limit: 1150))"
        }
        if let profile = files.first(where: { $0.id == profileID }), !selected.contains(profile) {
            parts.append("User profile — \(profile.name):\n\(profile.excerpt(for: prompt, limit: 1400))")
        }
        return ToolHTTP.untrustedText(parts.joined(separator: "\n\n"), limit: 4400)
    }

    func passages(for prompt: String, previous: String?) async -> (context: String, places: [DocumentPlace])? {
        let files = selected(for: prompt, previous: previous)
        let question = files.reduce(prompt) { $0.replacingOccurrences(of: $1.mention, with: " ", options: .caseInsensitive) }
        var excerpts: [UUID: String] = [:]
        var places: [DocumentPlace] = []
        for file in files {
            let url = original(file)
            guard let data = try? Data(contentsOf: url, options: .mappedIfSafe), DocumentReading.isPDF(data) else { continue }
            var found = await PassageLibrary.shared.index(id: file.id, original: url, text: file.text).search(question)
            if found.isEmpty { found = await meant(question, in: file) }
            guard !found.isEmpty else { continue }
            if SearchIntent.asksAmount(question) { found.insert(contentsOf: await meaning.linked(to: found, in: file.id), at: 1) }
            excerpts[file.id] = PassageIndex.excerpt(found, limit: 1150, numbered: true)
            places += found.map { DocumentPlace(fileID: file.id, passage: $0) }
        }
        guard !excerpts.isEmpty else { return nil }
        for (id, passages) in await periodLines(for: question, in: places) {
            excerpts[id] = PassageIndex.excerpt(passages, limit: 1150, numbered: true)
        }
        for (id, notes) in await yearNotes(for: question, in: places) {
            excerpts[id] = notes + "\n" + (excerpts[id] ?? "")
        }
        return (context(for: prompt, previous: previous, excerpts: excerpts), places)
    }

    typealias Reading = (context: String, places: [DocumentPlace])

    func recall(_ question: String, asked: Bool) async -> Reading? {
        let floor = asked ? Self.askedFloor : SearchIntent.mayBeInFiles(question) ? Self.personalFloor : Self.generalFloor
        let career = SearchIntent.asksCareer(question)
        let found = await meaning.search(career ? question + " Experience" : question, in: Set(files.map(\.id)), floor: career ? floor - Self.nameBonus : floor, limit: 6)
        var hits = focused(found, question: question).filter { $0.score >= floor }
        guard let best = hits.first else { return nil }
        let known = hits.filter { $0.fileID == best.fileID }.map(\.passage)
        let linked = SearchIntent.asksAmount(question) ? await meaning.linked(to: known, in: best.fileID) : []
        hits.insert(contentsOf: linked.map { MeaningHit(fileID: best.fileID, passage: $0, score: best.score) }, at: 1)
        var order: [UUID] = []
        for hit in hits where !order.contains(hit.fileID) { order.append(hit.fileID) }
        let places = hits.map { DocumentPlace(fileID: $0.fileID, passage: $0.passage) }
        let notes = await yearNotes(for: question, in: places)
        let lined = await periodLines(for: question, in: places)
        var parts = order.prefix(3).compactMap { id -> String? in
            guard let file = files.first(where: { $0.id == id }) else { return nil }
            let passages = lined[id] ?? hits.filter { $0.fileID == id }.map(\.passage)
            let years = notes[id].map { $0 + "\n" } ?? ""
            return "\(file.name):\n\(years)\(PassageIndex.excerpt(passages, limit: 1150, numbered: true))"
        }
        if let profile = files.first(where: { $0.id == profileID }), !order.prefix(3).contains(profile.id) {
            parts.append("User profile — \(profile.name):\n\(profile.excerpt(for: question, limit: 900))")
        }
        return (ToolHTTP.untrustedText(parts.joined(separator: "\n\n"), limit: 4400), places)
    }

    private func periodLines(for question: String, in places: [DocumentPlace]) async -> [UUID: [Passage]] {
        guard SearchIntent.asksCareer(question) || !YearSpans.asked(in: question).isEmpty else { return [:] }
        var passages: [UUID: [Passage]] = [:]
        for place in places {
            guard let file = files.first(where: { $0.id == place.fileID }) else { continue }
            let pages = await PageStore.shared.pages(of: file, original: original(file))
            guard pages.indices.contains(place.page) else { continue }
            let page = pages[place.page] as NSString
            let text = page.substring(with: NSIntersectionRange(place.range, NSRange(location: 0, length: page.length)))
            let kept = YearSpans.spans(in: text).isEmpty ? PassageIndex.joined(text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }) : text
            passages[file.id, default: []].append(Passage(page: place.page, range: place.range, text: kept))
        }
        return passages
    }

    private func yearNotes(for question: String, in places: [DocumentPlace]) async -> [UUID: String] {
        let years = YearSpans.asked(in: question)
        let current = years.isEmpty && SearchIntent.asksCurrentJob(question)
        guard current || !years.isEmpty else { return [:] }
        var notes: [UUID: [String]] = [:]
        for place in places {
            guard let file = files.first(where: { $0.id == place.fileID }) else { continue }
            let pages = await PageStore.shared.pages(of: file, original: original(file))
            guard pages.indices.contains(place.page) else { continue }
            let page = pages[place.page] as NSString
            let range = NSIntersectionRange(place.range, NSRange(location: 0, length: page.length))
            let lines = page.substring(with: range).components(separatedBy: .newlines)
            for note in current ? YearSpans.current(in: lines) : YearSpans.notes(for: years, in: lines) where notes[file.id]?.contains(note) != true {
                notes[file.id, default: []].append(note)
            }
        }
        return notes.mapValues { $0.prefix(3).joined(separator: "\n") }
    }

    func evidence(for answer: String, question: String, in places: [DocumentPlace]) async -> DocumentPlace? {
        var pages: [UUID: [String]] = [:]
        for id in Set(places.map(\.fileID)) {
            guard let file = files.first(where: { $0.id == id }) else { continue }
            pages[id] = await PageStore.shared.pages(of: file, original: original(file))
        }
        let evidence = AnswerEvidence(answer: answer, places: places, pages: pages)
        guard !evidence.sentences.isEmpty, !evidence.claims.isEmpty, let best = await meaning.best(evidence, question: question) else { return nil }
        var place = places[best.place]
        place.marks = best.marks
        return place
    }

    func meant(_ question: String, in file: LibraryFile) async -> [Passage] {
        await meaning.search(question, in: [file.id], floor: Self.askedFloor, limit: 4).map(\.passage)
    }

    private func focused(_ hits: [MeaningHit], question: String) -> [MeaningHit] {
        let words = PassageIndex.terms(in: question).filter { $0.count >= 4 }
        let career = SearchIntent.asksCareer(question)
        let named = Set(files.filter { file in
            career && file.title.range(of: Self.careerTitle, options: [.regularExpression, .caseInsensitive, .diacriticInsensitive]) != nil || PassageIndex.terms(in: file.title).contains { part in
                part.count >= 4 && words.contains { $0.hasPrefix(part) || part.hasPrefix($0) }
            }
        }.map(\.id))
        let ranked = hits.map { hit in
            named.contains(hit.fileID) ? MeaningHit(fileID: hit.fileID, passage: hit.passage, score: hit.score + Self.nameBonus) : hit
        }.sorted { $0.score > $1.score }
        guard let top = ranked.first?.score, !SearchIntent.comparesFiles(question) else { return ranked }
        let kept = Set(ranked.filter { $0.score >= top * Self.sameTopic }.map(\.fileID))
        return ranked.filter { kept.contains($0.fileID) }
    }

    func related(to query: String, besides hits: [SearchHit]) async -> [SearchHit] {
        guard query.count >= 3 else { return [] }
        let meant = await meaning.search(query, in: Set(files.map(\.id)), floor: Self.askedFloor, limit: 8)
        return FileSearch.related(meant, besides: hits, names: Dictionary(uniqueKeysWithValues: files.map { ($0.id, $0.name) }))
    }

    func sync() async {
        await meaning.sync(files.map { (file: $0, original: original($0)) })
    }

    func original(_ file: LibraryFile) -> URL {
        folder.appending(path: file.id.uuidString)
    }

    private func prepare() throws {
        var directory = folder
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: directory.path)
        var options = URLResourceValues()
        options.isExcludedFromBackup = true
        try directory.setResourceValues(options)
    }

    private func save(_ updated: Index) throws {
        try prepare()
        try JSONEncoder().encode(updated).write(to: indexURL, options: [.atomic, .completeFileProtection])
        index = updated
    }
}

nonisolated struct LibraryReadTool: AssistantTool {
    let files: [LibraryFile]
    let name = "read_local_file"
    let description = "Read a local document by exact name. A blank name lists the files available on this iPhone."
    let parameters = [
        ToolParameter(name: "name", type: "string", description: "Exact filename, or leave empty to list files", required: false),
        ToolParameter(name: "query", type: "string", description: "Topic or detail to locate inside the file", required: false),
    ]
    let tier = ToolTier.read

    func step(_ arguments: [String: String], context: ToolContext) async -> ToolStep {
        guard let name = arguments["name"], !name.isEmpty else {
            return .result(ToolResult(text: ToolHTTP.untrustedText(files.map(\.name).joined(separator: "\n"), limit: 2400), summary: String(localized: "Listed local files")))
        }
        guard let file = files.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) else {
            return .result(ToolResult(text: "There is no file with that name. List the available files first.", summary: String(localized: "File not found"), ok: false))
        }
        let excerpt = file.excerpt(for: arguments["query"] ?? "", limit: 2200)
        return .result(ToolResult(text: ToolHTTP.untrustedText(excerpt, limit: 2200), summary: file.name))
    }
}
