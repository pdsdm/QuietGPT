import Foundation
import os
@testable import QuietGPT

struct ShellFixture {
    let folder = FileManager.default.temporaryDirectory.appending(path: "shell-tests-\(UUID().uuidString)", directoryHint: .isDirectory)
    let requests = OSAllocatedUnfairLock(initialState: [URLRequest]())
    var services = ShellServices()

    init(respond: (@Sendable (URLRequest) async throws -> (Int, [String: String], String))? = nil, addresses: [String] = ["93.184.216.34"], installed: [Integration] = []) {
        let requests = requests
        let fetch: @Sendable (URLRequest) async throws -> (Data, URLResponse) = { request in
            requests.withLock { $0.append(request) }
            let (status, headers, body) = try await respond?(request) ?? (200, [:], "ok")
            return (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: headers)!)
        }
        services.fetch = fetch
        services.mcpFetch = fetch
        services.resolve = { _ in addresses }
        services.servers = { installed }
        services.addServer = { _ in }
        services.files = { [] }
        services.now = { Date(timeIntervalSince1970: 1_800_000_000) }
    }

    func workspace(files: [LibraryFile] = [], limits: ShellLimits = ShellLimits()) -> ShellWorkspace {
        ShellWorkspace(folder: folder, files: files, limits: limits)
    }

    func shell(files: [LibraryFile] = [], limits: ShellLimits = ShellLimits(), permissions: ShellPermissions = .all) -> Shell {
        let workspace = workspace(files: files, limits: limits)
        return Shell(workspace: workspace, services: services, permissions: permissions, history: ShellHistory(workspace: workspace))
    }

    var urls: [String] { requests.withLock { $0.compactMap { $0.url?.absoluteString } } }

    static func file(_ name: String, _ text: String) -> LibraryFile {
        LibraryFile(id: UUID(), name: name, text: text)
    }
}
