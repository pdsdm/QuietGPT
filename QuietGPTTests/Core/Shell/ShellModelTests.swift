import Foundation
import Testing
@testable import QuietGPT

@MainActor
struct ShellModelTests {
    private func model(_ fixture: ShellFixture) -> ShellModel {
        ShellModel(workspace: fixture.workspace(), services: fixture.services)
    }

    @Test func suggestsCommandNames() {
        let model = model(ShellFixture())
        model.input = "c"
        #expect(model.suggestions == ["cd", "cat", "cut", "cp", "calc", "curl", "clear"])
        model.input = "ls | gr"
        #expect(model.suggestions == ["grep"])
        model.complete("grep")
        #expect(model.input == "ls | grep ")
        #expect(model.suggestions.isEmpty)
    }

    @Test func runsAndRecallsLines() async {
        let fixture = ShellFixture()
        let model = model(fixture)
        for line in ["mkdir a", "cd a", "pwd"] {
            model.input = line
            model.submit()
            await model.finished()
        }
        #expect(model.directory == "/a")
        #expect(model.entries.last?.outputText == "/a\n")
        #expect(model.entries.last?.promptLine == "/a $ pwd")
        model.input = "draft"
        model.recallOlder()
        model.recallOlder()
        #expect(model.input == "cd a")
        model.recallNewer()
        model.recallNewer()
        #expect(model.input == "draft")
        #expect(ShellHistory(workspace: fixture.workspace()).lines() == ["mkdir a", "cd a", "pwd"])
        model.input = "clear"
        model.submit()
        await model.finished()
        #expect(model.entries.isEmpty)
    }

    @Test func stopsARun() async {
        var fixture = ShellFixture()
        fixture.services.fetch = { _ in
            try await Task.sleep(for: .seconds(30))
            throw URLError(.timedOut)
        }
        let model = model(fixture)
        model.input = "curl https://example.com"
        model.submit()
        #expect(model.isRunning)
        try? await Task.sleep(for: .milliseconds(100))
        model.stop()
        await model.finished()
        #expect(!model.isRunning)
        #expect(model.entries.last?.outputText.contains("stopped") == true)
    }
}
