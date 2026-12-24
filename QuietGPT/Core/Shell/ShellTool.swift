import Foundation

nonisolated struct ShellTool: AssistantTool {
    static let toolName = "run_command"
    static let localName = "run_command_local"
    static let deleteName = "run_command_delete"
    static let resultLimit = 1_800

    var services = ShellServices()
    var folder = ShellWorkspace.folder

    let name = ShellTool.toolName
    let description = "Run one command line in the Terminal on this iPhone. Commands: ls cat grep head tail wc sort sed jq calc date mkdir cp rm curl mcp. The user's files are in /files. Examples: ls /files | grep -i pdf ; calc 12*7 ; curl -s https://api.github.com/zen"
    let parameters = [ToolParameter(name: "command", type: "string", description: "The command line")]
    let tier = ToolTier.read

    func step(_ arguments: [String: String], context: ToolContext) async -> ToolStep {
        let line = arguments["command"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !line.isEmpty else {
            return .result(ToolResult(text: "Provide a command.", summary: String(localized: "Invalid tool call"), ok: false))
        }
        let pipelines: [ShellPipeline]
        do {
            pipelines = try ShellSyntax.parse(line)
        } catch {
            let message = (error as? ShellError)?.message ?? "syntax error"
            return .result(ToolResult(text: ToolHTTP.untrustedText("shell: \(message)", limit: Self.resultLimit), summary: Self.summary(line), ok: false))
        }
        let risk = ShellSafety.assess(pipelines, installed: await services.servers())
        guard risk.needsApproval else {
            return .result(await run(line, permissions: .readOnly))
        }
        let tool = risk.network ? Self.toolName : risk.deletes ? Self.deleteName : Self.localName
        let proposal = ToolProposal(tool: tool, title: String(localized: "Run Terminal command"), lines: [line] + Self.effects(risk))
        return .proposal(proposal) {
            await run(line, permissions: risk.permissions)
        }
    }

    static func effects(_ risk: ShellRisk) -> [String] {
        var lines: [String] = []
        if risk.writes { lines.append(risk.deletes ? String(localized: "Deletes or moves files in Terminal") : String(localized: "Changes data in Terminal")) }
        if risk.network {
            if !risk.hosts.isEmpty { lines.append(String(localized: "Connects to \(risk.hosts.joined(separator: ", "))")) }
            if risk.unknownAddress { lines.append(String(localized: "Can connect to an address that is not known before it runs")) }
            if risk.sendsData { lines.append(String(localized: "Sends data from this command")) }
        }
        return lines
    }

    private static func summary(_ line: String) -> String {
        line.count > 60 ? String(line.prefix(60)) + "…" : line
    }

    private func run(_ line: String, permissions: ShellPermissions) async -> ToolResult {
        let workspace = ShellWorkspace(folder: folder, files: await services.files())
        let shell = Shell(workspace: workspace, services: services, permissions: permissions)
        let output = await shell.run(line)
        var text = output.text
        if output.status != 0 { text += "\nexit status \(output.status)" }
        if text.isEmpty { text = "Done. The command printed nothing." }
        if text.count > Self.resultLimit { text = String(text.prefix(Self.resultLimit)) + "\n[result shortened]" }
        let ok = output.status == 0 || !output.standard.isEmpty
        return ToolResult(text: ToolHTTP.untrustedText(text, limit: Self.resultLimit + 40), summary: Self.summary(line), ok: ok)
    }
}
