import Foundation
import os
import Testing
@testable import QuietGPT

struct ShellNetworkTests {
    @Test(arguments: [
        "http://example.com", "ftp://example.com", "file:///etc/passwd", "https://localhost", "https://LOCALHOST./x", "https://printer.local",
        "https://api.internal", "https://router", "https://127.0.0.1", "https://127.1", "https://2130706433", "https://0x7f.0.0.1", "https://0177.0.0.1",
        "https://0.0.0.0", "https://10.0.0.8", "https://172.16.0.1", "https://172.31.255.255", "https://192.168.1.1", "https://169.254.169.254",
        "https://100.64.0.1", "https://224.0.0.1", "https://[::1]", "https://[::]", "https://[fe80::1]", "https://[fd00::1]", "https://[::ffff:127.0.0.1]",
        "https://[64:ff9b::a00:1]", "https://[2002:7f00:1::]", "https://user:pass@example.com", "https://%31%32%37.0.0.1", "https://",
    ])
    func refusesUnsafeAddresses(address: String) async {
        let fixture = ShellFixture()
        let result = await fixture.shell().run("curl '\(address)'")
        #expect(result.status != 0, "\(address)")
        #expect(fixture.urls.isEmpty, "\(address) \(fixture.urls)")
    }

    @Test(arguments: ["https://example.com/a?q=1", "example.com", "https://8.8.8.8", "https://172.32.0.1", "https://[2606:4700::1111]", "https://[64:ff9b::808:808]"])
    func allowsPublicAddresses(address: String) async {
        let fixture = ShellFixture()
        let result = await fixture.shell().run("curl '\(address)'")
        #expect(result.standard == "ok", "\(result.errors)")
        #expect(fixture.urls.first?.hasPrefix("https://") == true)
    }

    @Test(arguments: [["127.0.0.1"], ["93.184.216.34", "192.168.0.2"], ["::1"], ["fe80::1%en0"], []])
    func refusesNamesThatPointToPrivateAddresses(addresses: [String]) async {
        let fixture = ShellFixture(addresses: addresses)
        let result = await fixture.shell().run("curl https://rebind.example.com")
        #expect(result.status != 0)
        #expect(fixture.urls.isEmpty)
    }

    @Test(arguments: ["https://127.0.0.1/admin", "http://example.com/plain", "https://localhost/x", "//192.168.0.1/"])
    func refusesUnsafeRedirects(location: String) async {
        let fixture = ShellFixture(respond: { _ in (302, ["Location": location], "") })
        let result = await fixture.shell().run("curl -L https://example.com")
        #expect(result.status != 0)
        #expect(fixture.urls == ["https://example.com"])
    }

    @Test func followsRedirectsOnlyWhenAsked() async {
        let fixture = ShellFixture(respond: { request in
            request.url?.path() == "/next" ? (200, [:], "there") : (302, ["Location": "/next"], "")
        })
        let stays = await fixture.shell().run("curl https://example.com")
        #expect(stays.errors.contains("use -L"))
        let follows = await fixture.shell().run("curl -sL https://example.com")
        #expect(follows.standard == "there")
        #expect(fixture.urls.count == 3)
    }

    @Test func stopsAfterFiveRedirects() async {
        let fixture = ShellFixture(respond: { _ in (302, ["Location": "/again"], "") })
        let result = await fixture.shell().run("curl -L https://example.com")
        #expect(result.errors.contains("too many redirects"))
        #expect(fixture.urls.count == 6)
    }

    @Test func dropsHeadersWhenTheHostChanges() async {
        let fixture = ShellFixture(respond: { request in
            request.url?.host() == "a.example.com" ? (307, ["Location": "https://b.example.com/"], "") : (200, [:], "done")
        })
        _ = await fixture.shell().run("curl -L -H 'Authorization: Bearer abc' https://a.example.com")
        let requests = fixture.requests.withLock { $0 }
        #expect(requests.first?.value(forHTTPHeaderField: "Authorization") == "Bearer abc")
        #expect(requests.last?.value(forHTTPHeaderField: "Authorization") == nil)
    }

    @Test func postsDataWithoutCookiesOrCredentials() async {
        let fixture = ShellFixture()
        _ = await fixture.shell().run("echo from=pipe | curl -s -H 'X-Test: 1' -d a=1 -d @- https://example.com")
        let request = fixture.requests.withLock { $0.first }
        #expect(request?.httpMethod == "POST")
        #expect(request?.httpBody.map { String(decoding: $0, as: UTF8.self) } == "a=1&from=pipe")
        #expect(request?.value(forHTTPHeaderField: "X-Test") == "1")
        #expect(request?.value(forHTTPHeaderField: "Authorization") == nil)
        #expect(request?.value(forHTTPHeaderField: "Cookie") == nil)
        #expect(request?.httpShouldHandleCookies == false)
    }

    @Test(arguments: ["curl -H 'Cookie: a=1' https://example.com", "curl -H 'Host: other' https://example.com", "curl -X DELETE https://example.com", "curl -o f https://example.com", "curl https://a.example.com https://b.example.com", "curl"])
    func refusesUnsupportedOptions(line: String) async {
        let fixture = ShellFixture()
        let result = await fixture.shell().run(line)
        #expect(result.status != 0)
        #expect(fixture.urls.isEmpty)
    }

    @Test func pipesAResponseAndStaysSilentOnErrors() async {
        let fixture = ShellFixture(respond: { _ in (200, [:], #"{"name":"x"}"#) })
        let piped = await fixture.shell().run("curl -s https://example.com | jq -r .name")
        #expect(piped.standard == "x\n")
        let silent = await fixture.shell().run("curl -s https://localhost")
        #expect(silent.text.isEmpty && silent.status != 0)
    }

    @Test func refusesLargeResponses() async {
        let fixture = ShellFixture(respond: { _ in (200, [:], String(repeating: "a", count: 2_000)) })
        var limits = ShellLimits()
        limits.responseBytes = 1_000
        let result = await fixture.shell(limits: limits).run("curl https://example.com")
        #expect(result.errors.contains("too large"))
    }

    @Test func readOnlyRunsCannotUseTheNetworkOrWrite() async {
        let fixture = ShellFixture()
        let shell = fixture.shell(permissions: .readOnly)
        for line in ["curl https://example.com", "mcp search trains", "mcp tools exa", "echo x > a", "mkdir a", "touch a", "rm a", "cp a b", "mv a b", "history -c", "X=rm; $X a", "mcp add https://example.com/mcp"] {
            let result = await shell.run(line)
            #expect(result.status != 0, "\(line)")
        }
        #expect(fixture.urls.isEmpty)
    }

    @Test func onlyContactsApprovedHosts() async {
        let fixture = ShellFixture(respond: { _ in (302, ["Location": "https://other.example.org/"], "") })
        let permissions = ShellPermissions(writes: false, network: true, hosts: ["example.com"])
        let result = await fixture.shell(permissions: permissions).run("curl -L https://example.com")
        #expect(result.errors.contains("other.example.org is not an approved address"))
        #expect(fixture.urls == ["https://example.com"])
    }

    private static func mcpServer(_ request: URLRequest) async throws -> (Int, [String: String], String) {
        let body = try JSONSerialization.jsonObject(with: request.httpBody ?? Data()) as? [String: Any] ?? [:]
        let id = body["id"] as? String ?? ""
        let result: String
        switch body["method"] as? String {
        case "initialize": result = #"{"protocolVersion":"2025-11-25"}"#
        case "tools/list": result = #"{"tools":[{"name":"find","description":"Find things","inputSchema":{"type":"object","properties":{"q":{"type":"string"}},"required":["q"]}}]}"#
        case "tools/call": result = #"{"content":[{"type":"text","text":"found <it>"}]}"#
        default: return (202, [:], "")
        }
        return (200, ["Content-Type": "application/json"], "{\"jsonrpc\":\"2.0\",\"id\":\"\(id)\",\"result\":\(result)}")
    }

    private static let server = Integration(id: "test.server", name: "Test", detail: "", symbol: "shippingbox", kind: .mcp, endpoint: URL(string: "https://mcp.example.com/mcp"))

    @Test func listsToolsAndCallsAServer() async {
        let fixture = ShellFixture(respond: Self.mcpServer, installed: [Self.server])
        let listed = await fixture.shell().run("mcp list")
        #expect(listed.standard.contains("test.server\tinstalled\tmcp.example.com"))
        #expect(listed.standard.contains("exa\tbuilt in"))
        let tools = await fixture.shell().run("mcp tools Test")
        #expect(tools.standard == "find q:string\n  Find things\n", "\(tools.errors)")
        let call = await fixture.shell().run("mcp call test.server find q='two words'")
        #expect(call.standard == "found ‹it›\n", "\(call.errors)")
        let missing = await fixture.shell().run("mcp call test.server find")
        #expect(missing.errors.contains("missing argument 'q'"))
        let unknown = await fixture.shell().run("mcp call test.server other")
        #expect(unknown.errors.contains("no tool named"))
    }

    @Test func reachesEveryToolOfAServer() async {
        let entries = (1...9).map { #"{"name":"tool\#($0)","description":"Number \#($0)","inputSchema":{"type":"object","properties":{"tags":{"type":"array","items":{"type":"string"}}}}}"# }.joined(separator: ",")
        let fixture = ShellFixture(respond: { request in
            let body = try JSONSerialization.jsonObject(with: request.httpBody ?? Data()) as? [String: Any] ?? [:]
            guard body["method"] as? String == "tools/list" else { return try await Self.mcpServer(request) }
            return (200, ["Content-Type": "application/json"], "{\"jsonrpc\":\"2.0\",\"id\":\"\(body["id"] as? String ?? "")\",\"result\":{\"tools\":[\(entries)]}}")
        }, installed: [Self.server])
        let tools = await fixture.shell().run("mcp tools test.server")
        #expect(tools.standard.contains("tool9"), "\(tools.errors)")
        let call = await fixture.shell().run(#"mcp call test.server tool9 tags='["a","b"]'"#)
        #expect(call.status == 0, "\(call.errors)")
        let invalid = await fixture.shell().run("mcp call test.server tool9 tags=a")
        #expect(invalid.errors.contains("invalid argument 'tags'"))
    }

    @Test func addsAServerThatNeedsNoSignIn() async {
        var fixture = ShellFixture(respond: Self.mcpServer)
        let added = OSAllocatedUnfairLock(initialState: [Integration]())
        fixture.services.addServer = { item in added.withLock { $0.append(item) } }
        let result = await fixture.shell().run("mcp add https://new.example.com/mcp")
        #expect(result.standard == "added new.example.com/mcp\n", "\(result.errors)")
        #expect(added.withLock { $0.map(\.endpoint?.absoluteString) } == ["https://new.example.com/mcp"])
    }

    @Test func sendsSignInServersToApps() async {
        var fixture = ShellFixture(respond: { _ in (401, [:], "") })
        let added = OSAllocatedUnfairLock(initialState: 0)
        fixture.services.addServer = { _ in added.withLock { $0 += 1 } }
        let result = await fixture.shell().run("mcp add https://locked.example.com/mcp")
        #expect(result.errors.contains("Connect it in Apps"), "\(result.errors)")
        #expect(added.withLock { $0 } == 0)
    }

    @Test(arguments: ["mcp add http://example.com/mcp", "mcp add https://192.168.1.2/mcp", "mcp add https://localhost/mcp", "mcp add https://example.com/mcp?key=1", "mcp add weather"])
    func refusesUnsafeServers(line: String) async {
        let fixture = ShellFixture()
        let result = await fixture.shell().run(line)
        #expect(result.status != 0)
        #expect(fixture.urls.isEmpty)
    }

    @Test func searchesTheRegistry() async {
        let fixture = ShellFixture(respond: { _ in
            (200, [:], #"{"servers":[{"server":{"name":"io.example/trains","description":"Trains","remotes":[{"type":"streamable-http","url":"https://trains.example.com/mcp"}]}}]}"#)
        })
        let result = await fixture.shell().run("mcp search fast trains")
        #expect(result.standard == "io.example/trains\n  https://trains.example.com/mcp\n  Trains\n")
        #expect(fixture.urls.first?.contains("registry.modelcontextprotocol.io") == true)
        #expect(fixture.urls.contains { $0.contains("search=fast-trains") })
    }
}
