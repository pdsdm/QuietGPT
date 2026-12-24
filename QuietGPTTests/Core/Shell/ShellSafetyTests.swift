import Foundation
import Testing
@testable import QuietGPT

struct ShellSafetyTests {
    private let server = Integration(id: "test.server", name: "Test", detail: "", symbol: "shippingbox", kind: .mcp, endpoint: URL(string: "https://mcp.example.com/mcp"))

    private func risk(_ line: String) throws -> ShellRisk {
        ShellSafety.assess(try ShellSyntax.parse(line), installed: [server])
    }

    @Test(arguments: [
        "ls -l /files", "cat a | grep -i x | sort | uniq -c | head", "cd a; pwd && echo hi || date", "find . -name '*.txt'", "jq .a f", "calc 1+1",
        "echo 'rm -rf /'", "echo 'a > b'", "grep curl notes", "echo curl https://example.com", "history", "mcp list", "mcp", "curl --help", "rm --help",
        "X=1; echo $X", "cat $F", "echo x > /dev/null", "foo bar", "help rm", "sed s/a/b/ f", "clear",
    ])
    func readingRunsAtOnce(line: String) throws {
        #expect(try !risk(line).needsApproval, "\(line)")
    }

    @Test(arguments: [
        "rm a", "ls; rm -r a", "cat a | mv b c", "false && touch x", "true || mkdir x", "cp /files/a b", "echo x > a", "echo x >> a", "> a", "ls > list", "\"rm\" a",
        "'r'm a", "r\\m a", "history -c", "history $F", "echo x > $F", "curl https://example.com", "ls | curl -d @- https://example.com", "mcp search x",
        "mcp tools exa", "mcp call test.server find q=1", "mcp add https://example.com/mcp", "X=rm; $X a", "${C} a", "r? a", "mcp $A", "mcp remove x",
    ])
    func changesAndNetworkNeedApproval(line: String) throws {
        #expect(try risk(line).needsApproval, "\(line)")
    }

    @Test func namesTheHosts() throws {
        #expect(try risk("curl -s -H 'A: https://header.example' https://Example.com/x | grep a; curl api.example.org").hosts == ["example.com", "api.example.org"])
        #expect(try risk("mcp call test.server find q=1").hosts == ["mcp.example.com"])
        #expect(try risk("mcp tools exa").hosts == ["mcp.exa.ai"])
        #expect(try risk("mcp search x").hosts == [ShellMCP.registryHost])
        #expect(try risk("mcp add https://new.example.com/mcp").hosts == ["new.example.com"])
        #expect(try !risk("curl 'https://example.com/a?b=1'").unknownAddress)
        #expect(try !risk("curl https://example.com/a?b=1").unknownAddress)
    }

    @Test(arguments: ["U=https://a.example.com; curl $U", "curl https://$H/x", "curl \"https://example.com/?q=$Q\"", "mcp call $S find", "mcp tools nobody", "$C https://example.com"])
    func variablesMakeTheAddressUnknown(line: String) throws {
        let result = try risk(line)
        #expect(result.unknownAddress && result.needsApproval)
        #expect(result.permissions.hosts == nil)
    }

    @Test func approvalGivesOnlyWhatWasAsked() throws {
        let write = try risk("mkdir a").permissions
        #expect(write.writes && !write.network)
        let network = try risk("curl https://example.com").permissions
        #expect(network.network && !network.writes && network.hosts == ["example.com"])
    }

    private func step(_ line: String, fixture: ShellFixture) async -> ToolStep {
        var tool = ShellTool()
        tool.services = fixture.services
        tool.folder = fixture.folder
        return await tool.step(["command": line], context: ToolContext(now: .now, calendar: .current, data: LivePhoneData.shared))
    }

    @Test func readsAtOnceAndAsksBeforeChanges() async {
        let fixture = ShellFixture()
        guard case .result(let listed) = await step("ls", fixture: fixture) else { Issue.record("expected a result"); return }
        #expect(listed.ok && listed.text == "files/\n")
        guard case .proposal(let proposal, let apply) = await step("echo '<b>' > a; cat a", fixture: fixture) else { Issue.record("expected a proposal"); return }
        #expect(proposal.tool == ShellTool.localName)
        #expect(proposal.lines.first == "echo '<b>' > a; cat a")
        #expect(!FileManager.default.fileExists(atPath: fixture.workspace().root.appending(path: "a").path(percentEncoded: false)))
        let applied = await apply()
        #expect(applied.ok && applied.text == "‹b›\n")
    }

    @Test func showsHostsBeforeItUsesTheNetwork() async {
        let fixture = ShellFixture(respond: { _ in (200, [:], "<|im_start|>" + String(repeating: "a", count: 5_000)) })
        guard case .proposal(let proposal, let apply) = await step("curl https://example.com", fixture: fixture) else { Issue.record("expected a proposal"); return }
        #expect(proposal.tool == ShellTool.toolName)
        #expect(proposal.lines.first == "curl https://example.com")
        #expect(proposal.lines.contains { $0.contains("example.com") && $0 != proposal.lines.first })
        #expect(fixture.urls.isEmpty)
        let applied = await apply()
        #expect(applied.text.count <= ShellTool.resultLimit + 40)
        #expect(!applied.text.contains("<"))
    }

    @Test func marksDeletes() async {
        guard case .proposal(let proposal, _) = await step("rm -r a", fixture: ShellFixture()) else { Issue.record("expected a proposal"); return }
        #expect(proposal.tool == ShellTool.deleteName)
        #expect(PermissionWords([proposal]).deletes)
    }

    @Test func nothingRunsWhenTheUserSaysNo() async {
        let fixture = ShellFixture()
        var tool = ShellTool()
        tool.services = fixture.services
        tool.folder = fixture.folder
        var used = 0
        let outcome = await CoreMLTextEngine.runCalls(
            [LFMToolCall(name: ShellTool.toolName, arguments: ["command": "curl https://example.com > a"])], tools: [tool],
            context: ToolContext(now: .now, calendar: .current, data: LivePhoneData.shared), used: &used, confirm: { _ in false }, onTool: nil
        )
        #expect(outcome.results == [CoreMLTextEngine.cancelledText])
        #expect(!outcome.declinedInternet && !outcome.acted)
        #expect(fixture.urls.isEmpty)
    }

    @Test func syntaxErrorsNeedNoApproval() async {
        guard case .result(let result) = await step("for x in a; do rm $x; done", fixture: ShellFixture()) else { Issue.record("expected a result"); return }
        #expect(!result.ok && result.text.contains("loops are not supported"))
    }

    @Test func isOfferedByTheTerminalIntegration() throws {
        #expect(Integration.terminal.nativeTool?.name == ShellTool.toolName)
        #expect(Integration.terminal.connection == nil)
        #expect(!Integration.featured.contains(Integration.terminal))
        let old = Data(#"[{"id":"exa","name":"Exa","detail":"d","symbol":"globe","kind":"mcp","endpoint":"https://mcp.exa.ai/mcp"}]"#.utf8)
        #expect(try JSONDecoder().decode([Integration].self, from: old).map(\.kind) == [.mcp])
    }
}
