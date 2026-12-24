import Foundation

nonisolated struct ShellLimits: Sendable {
    var fileBytes = 1_000_000
    var totalBytes = 20_000_000
    var entries = 2_000
    var pipeCharacters = 2_000_000
    var outputCharacters = 60_000
    var time: Duration = .seconds(20)
    var responseBytes = 1_000_000
}

nonisolated struct ShellPath: Equatable, Sendable {
    var components: [String] = []

    static let root = ShellPath()

    var text: String { "/" + components.joined(separator: "/") }
    var name: String { components.last ?? "/" }
    var isInFiles: Bool { components.first?.lowercased() == "files" }
    var parent: ShellPath { ShellPath(components: Array(components.dropLast())) }

    func appending(_ name: String) -> ShellPath { ShellPath(components: components + [name]) }

    func contains(_ other: ShellPath) -> Bool {
        other.components.count >= components.count
            && zip(components, other.components).allSatisfy { $0.caseInsensitiveCompare($1) == .orderedSame }
    }
}

nonisolated struct ShellFile: Sendable {
    let name: String
    let text: String
}

nonisolated enum ShellNode: Equatable, Sendable {
    case file(bytes: Int, modified: Date?)
    case directory
    case missing
}

nonisolated struct ShellWorkspace: Sendable {
    static var folder: URL { URL.applicationSupportDirectory.appending(path: "Shell", directoryHint: .isDirectory) }

    static func deleteAll(folder: URL = folder) {
        try? FileManager.default.removeItem(at: folder)
    }

    let folder: URL
    let limits: ShellLimits
    private let library: [ShellFile]

    var root: URL { folder.appending(path: "workspace", directoryHint: .isDirectory) }
    var historyURL: URL { folder.appending(path: "history.json") }

    init(folder: URL = ShellWorkspace.folder, files: [LibraryFile] = [], limits: ShellLimits = ShellLimits()) {
        self.folder = folder
        self.limits = limits
        var names: Set<String> = []
        library = files.map { file in
            let base = file.name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: "\0", with: "")
            var name = [".", "..", ""].contains(base) ? "file" : base
            var suffix = 2
            while !names.insert(name.lowercased()).inserted {
                name = "\(base) (\(suffix))"
                suffix += 1
            }
            return ShellFile(name: name, text: file.text)
        }
    }

    func prepare() throws {
        var directory = folder
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        for url in [folder, root] {
            try FileManager.default.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: url.path)
        }
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try directory.setResourceValues(values)
    }

    func path(_ text: String, from current: ShellPath) throws -> ShellPath {
        guard !text.isEmpty else { throw ShellError("No such file or directory") }
        guard !text.contains("\0") else { throw ShellError("Invalid file name") }
        var path = text.hasPrefix("/") ? ShellPath.root : current
        for component in text.split(separator: "/") {
            switch component {
            case ".": continue
            case "..": path.components = Array(path.components.dropLast())
            default:
                guard component.utf8.count <= 200 else { throw ShellError("File name too long") }
                path.components.append(String(component))
            }
            guard path.components.count <= 32 else { throw ShellError("Path too deep") }
        }
        if path.isInFiles { path.components[0] = "files" }
        return path
    }

    func url(_ path: ShellPath) throws -> URL {
        guard !path.isInFiles else { throw ShellError("Read-only file system") }
        var url = root
        for component in path.components {
            guard component != "..", component != ".", !component.contains("/") else { throw ShellError("Permission denied") }
            url.append(path: component)
            if Self.type(of: url) == .typeSymbolicLink { throw ShellError("Permission denied: symbolic links are not followed") }
        }
        return url
    }

    private static func type(of url: URL) -> FileAttributeType? {
        var path = url.path(percentEncoded: false)
        while path.count > 1, path.hasSuffix("/") { path.removeLast() }
        return (try? FileManager.default.attributesOfItem(atPath: path))?[.type] as? FileAttributeType
    }

    private func libraryFile(_ path: ShellPath) -> ShellFile? {
        guard path.isInFiles, path.components.count == 2 else { return nil }
        return library.first { $0.name.caseInsensitiveCompare(path.components[1]) == .orderedSame }
    }

    func node(_ path: ShellPath) throws -> ShellNode {
        if path.isInFiles {
            if path.components.count == 1 { return .directory }
            return libraryFile(path).map { .file(bytes: $0.text.utf8.count, modified: nil) } ?? .missing
        }
        let url = try url(path)
        if path.components.isEmpty { return .directory }
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path(percentEncoded: false)) else { return .missing }
        if attributes[.type] as? FileAttributeType == .typeDirectory { return .directory }
        return .file(bytes: attributes[.size] as? Int ?? 0, modified: attributes[.modificationDate] as? Date)
    }

    func list(_ path: ShellPath) throws -> [String] {
        if path.isInFiles {
            guard path.components.count == 1 else { throw ShellError("Not a directory") }
            return library.map(\.name).sorted()
        }
        let url = try url(path)
        var names = (try? FileManager.default.contentsOfDirectory(atPath: url.path(percentEncoded: false))) ?? []
        if path.components.isEmpty {
            names.removeAll { $0.lowercased() == "files" }
            names.append("files")
        }
        return names.sorted()
    }

    func read(_ path: ShellPath) throws -> String {
        switch try node(path) {
        case .missing: throw ShellError("No such file or directory")
        case .directory: throw ShellError("Is a directory")
        case .file(let bytes, _):
            if let file = libraryFile(path) { return file.text }
            guard bytes <= limits.fileBytes else { throw ShellError("File too large") }
            guard let data = try? Data(contentsOf: url(path)) else { throw ShellError("Cannot read the file") }
            return String(decoding: data, as: UTF8.self)
        }
    }

    func usage() -> (bytes: Int, entries: Int) {
        var bytes = 0
        var entries = 0
        let keys: [URLResourceKey] = [.fileSizeKey, .isRegularFileKey]
        let items = FileManager.default.enumerator(at: root, includingPropertiesForKeys: keys)
        while let url = items?.nextObject() as? URL {
            entries += 1
            let values = try? url.resourceValues(forKeys: Set(keys))
            if values?.isRegularFile == true { bytes += values?.fileSize ?? 0 }
        }
        return (bytes, entries)
    }

    func checkWritable(_ path: ShellPath) throws {
        guard !path.isInFiles else { throw ShellError("Read-only file system") }
        guard !path.components.isEmpty else { throw ShellError("Is a directory") }
        _ = try url(path)
        guard try node(path.parent) == .directory else { throw ShellError("No such file or directory") }
        guard try node(path) != .directory else { throw ShellError("Is a directory") }
    }

    func write(_ text: String, to path: ShellPath, append: Bool = false) throws {
        try prepare()
        try checkWritable(path)
        var data = Data()
        var previous = 0
        var isNew = true
        if case .file(let bytes, _) = try node(path) {
            isNew = false
            previous = bytes
            if append { data = (try? Data(contentsOf: url(path))) ?? Data() }
        }
        data.append(contentsOf: text.utf8)
        try store(data, at: path, replacing: previous, isNew: isNew)
    }

    private func store(_ data: Data, at path: ShellPath, replacing previous: Int, isNew: Bool) throws {
        guard data.count <= limits.fileBytes else { throw ShellError("File too large (limit \(limits.fileBytes) bytes)") }
        let used = usage()
        guard used.bytes - previous + data.count <= limits.totalBytes else { throw ShellError("No space left in the Terminal workspace") }
        guard !isNew || used.entries < limits.entries else { throw ShellError("Too many files in the Terminal workspace") }
        do {
            try data.write(to: url(path), options: [.atomic, .completeFileProtection])
        } catch {
            throw ShellError("Cannot write the file")
        }
    }

    func makeDirectory(_ path: ShellPath, parents: Bool) throws {
        try prepare()
        guard !path.isInFiles else { throw ShellError("Read-only file system") }
        if parents {
            var current = ShellPath.root
            for component in path.components {
                current = current.appending(component)
                if try node(current) != .directory { try makeDirectory(current, parents: false) }
            }
            return
        }
        guard try node(path) == .missing else { throw ShellError("File exists") }
        guard try node(path.parent) == .directory else { throw ShellError("No such file or directory") }
        guard usage().entries < limits.entries else { throw ShellError("Too many files in the Terminal workspace") }
        do {
            try FileManager.default.createDirectory(at: url(path), withIntermediateDirectories: false, attributes: [.protectionKey: FileProtectionType.complete])
        } catch {
            throw ShellError("Cannot create the folder")
        }
    }

    func remove(_ path: ShellPath, recursive: Bool) throws {
        guard !path.isInFiles else { throw ShellError("Read-only file system") }
        guard !path.components.isEmpty else { throw ShellError("Cannot remove the root folder") }
        let url = try url(path.parent).appending(path: path.name, directoryHint: .notDirectory)
        if Self.type(of: url) != .typeSymbolicLink {
            switch try node(path) {
            case .missing: throw ShellError("No such file or directory")
            case .directory where !recursive: throw ShellError("Is a directory")
            default: break
            }
        }
        do {
            try FileManager.default.removeItem(at: url)
        } catch {
            throw ShellError("Cannot remove")
        }
    }

    func destination(_ target: ShellPath, for source: ShellPath) throws -> ShellPath {
        try node(target) == .directory ? target.appending(source.name) : target
    }

    func copy(_ source: ShellPath, to target: ShellPath, recursive: Bool) throws {
        try prepare()
        let target = try destination(target, for: source)
        guard !target.isInFiles else { throw ShellError("Read-only file system") }
        switch try node(source) {
        case .missing:
            throw ShellError("No such file or directory")
        case .file(let bytes, _):
            guard source != target else { throw ShellError("Source and destination are the same file") }
            guard bytes <= limits.fileBytes else { throw ShellError("File too large") }
            try checkWritable(target)
            let data = source.isInFiles ? Data(try read(source).utf8) : try Data(contentsOf: url(source))
            var previous = 0
            var isNew = true
            if case .file(let size, _) = try node(target) {
                previous = size
                isNew = false
            }
            try store(data, at: target, replacing: previous, isNew: isNew)
        case .directory:
            guard recursive else { throw ShellError("Is a directory, use -r") }
            guard !source.contains(target) else { throw ShellError("Cannot copy a folder into itself") }
            if try node(target) == .missing { try makeDirectory(target, parents: false) }
            guard try node(target) == .directory else { throw ShellError("Not a directory") }
            for name in try list(source) where !(source.components.isEmpty && name == "files") {
                try Task.checkCancellation()
                try copy(source.appending(name), to: target.appending(name), recursive: true)
            }
        }
    }

    func move(_ source: ShellPath, to target: ShellPath) throws {
        let target = try destination(target, for: source)
        guard !source.isInFiles, !target.isInFiles else { throw ShellError("Read-only file system") }
        guard !source.components.isEmpty else { throw ShellError("Cannot move the root folder") }
        guard try node(source) != .missing else { throw ShellError("No such file or directory") }
        if source == target { return }
        guard !source.contains(target) || source.components.count == target.components.count else { throw ShellError("Cannot move a folder into itself") }
        guard try node(target.parent) == .directory else { throw ShellError("No such file or directory") }
        if try node(source) == .directory, case .file = try node(target), source.text.lowercased() != target.text.lowercased() {
            throw ShellError("Not a directory")
        }
        let from = try url(source)
        let to = try url(target)
        do {
            if case .file = try node(target), source.text.lowercased() != target.text.lowercased() {
                try FileManager.default.removeItem(at: to)
            }
            try FileManager.default.moveItem(at: from, to: to)
        } catch {
            throw ShellError("Cannot move")
        }
    }
}

nonisolated struct ShellHistory: Sendable {
    static let maximum = 200
    let workspace: ShellWorkspace

    func lines() -> [String] {
        (try? JSONDecoder().decode([String].self, from: Data(contentsOf: workspace.historyURL))) ?? []
    }

    func add(_ line: String) {
        var saved = lines()
        if saved.last != line { saved.append(line) }
        save(Array(saved.suffix(Self.maximum)))
    }

    func clear() {
        try? FileManager.default.removeItem(at: workspace.historyURL)
    }

    private func save(_ lines: [String]) {
        guard (try? workspace.prepare()) != nil, let data = try? JSONEncoder().encode(lines) else { return }
        try? data.write(to: workspace.historyURL, options: [.atomic, .completeFileProtection])
    }
}
