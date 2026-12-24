import Foundation
import Observation
import UIKit

@MainActor
@Observable
final class ShellModel {
    struct Entry: Identifiable {
        let id = UUID()
        let directory: String
        let command: String
        var output: [ShellOutput.Piece] = []

        var promptLine: String { "\(directory) $ \(command)" }
        var outputText: String { output.map(\.text).joined() }
        var transcript: String { outputText.isEmpty ? promptLine : promptLine + "\n" + outputText }
    }

    private static let maximumEntries = 100

    var input = ""
    private(set) var entries: [Entry] = []
    private(set) var directory = "/"
    private(set) var isRunning = false

    private let workspace: ShellWorkspace
    private let services: ShellServices
    private let history: ShellHistory
    private var shell: Shell?
    private var task: Task<Void, Never>?
    private var lines: [String]
    private var position: Int?
    private var unsent = ""

    init(workspace: ShellWorkspace? = nil, services: ShellServices = ShellServices()) {
        let workspace = workspace ?? ShellWorkspace(files: LocalLibrary.shared.files)
        self.workspace = workspace
        self.services = services
        history = ShellHistory(workspace: workspace)
        lines = history.lines()
    }

    var transcript: String {
        entries.map(\.transcript).joined(separator: "\n")
    }

    var suggestions: [String] {
        let segment = input.split(omittingEmptySubsequences: false, whereSeparator: { "|;&".contains($0) }).last ?? ""
        let word = segment.drop(while: \.isWhitespace)
        guard !word.contains(where: \.isWhitespace) else { return [] }
        return ShellCatalog.names.filter { $0.hasPrefix(word) && $0 != String(word) }
    }

    func complete(_ name: String) {
        let word = input.reversed().prefix { !$0.isWhitespace && !"|;&".contains($0) }.count
        input = String(input.dropLast(word)) + name + " "
    }

    var canRecallOlder: Bool { !lines.isEmpty && position != 0 }
    var canRecallNewer: Bool { position != nil }

    func recallOlder() {
        guard canRecallOlder else { return }
        if position == nil { unsent = input }
        let next = (position ?? lines.count) - 1
        position = next
        input = lines[next]
    }

    func recallNewer() {
        guard let current = position else { return }
        if current + 1 < lines.count {
            position = current + 1
            input = lines[current + 1]
        } else {
            position = nil
            input = unsent
        }
    }

    func submit() {
        let line = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !line.isEmpty, !isRunning else { return }
        input = ""
        position = nil
        history.add(line)
        lines = history.lines()
        let shell = shell ?? Shell(workspace: workspace, services: services, history: history)
        self.shell = shell
        entries.append(Entry(directory: directory, command: line))
        entries = Array(entries.suffix(Self.maximumEntries))
        let id = entries[entries.count - 1].id
        isRunning = true
        task = Task {
            let output = await shell.run(line)
            directory = await shell.directory
            lines = history.lines()
            if output.clears { entries.removeAll { $0.id != id } }
            if let index = entries.firstIndex(where: { $0.id == id }) {
                entries[index].output = output.pieces
                if output.clears, output.pieces.isEmpty { entries.remove(at: index) }
            }
            isRunning = false
            let spoken = output.text.isEmpty ? String(localized: "Command finished") : String(output.text.prefix(300))
            UIAccessibility.post(notification: .announcement, argument: spoken)
        }
    }

    func finished() async {
        await task?.value
    }

    func stop() {
        task?.cancel()
    }
}
