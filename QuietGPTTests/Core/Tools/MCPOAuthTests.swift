import CryptoKit
import Foundation
import os
import Testing
@testable import QuietGPT

struct MCPOAuthTests {
    private static func reply(_ url: URL, _ status: Int, _ body: Any? = nil, headers: [String: String] = [:]) throws -> (Data, URLResponse) {
        let data = try body.map { try JSONSerialization.data(withJSONObject: $0) } ?? Data()
        return (data, HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: headers)!)
    }

    private static func form(_ request: URLRequest) -> [String: String] {
        let text = String(decoding: request.httpBody ?? Data(), as: UTF8.self)
        return Dictionary(uniqueKeysWithValues: text.split(separator: "&").map { pair in
            let parts = pair.split(separator: "=", maxSplits: 1).map { String($0).removingPercentEncoding ?? "" }
            return (parts[0], parts.count > 1 ? parts[1] : "")
        })
    }

    @Test func readsTheBearerChallenge() {
        let values = MCPOAuth.challenge(#"Bearer realm="OAuth", resource_metadata="https://mcp.example.test/.well-known/oauth-protected-resource/mcp", scope="read write""#)
        #expect(values["resource_metadata"] == "https://mcp.example.test/.well-known/oauth-protected-resource/mcp")
        #expect(values["scope"] == "read write")
    }

    @Test func listsServerMetadataAddressesForIssuersWithAPath() {
        let urls = MCPOAuth.serverMetadataURLs(URL(string: "https://auth.example.test/login/oauth")!).map(\.absoluteString)
        #expect(urls == [
            "https://auth.example.test/.well-known/oauth-authorization-server/login/oauth",
            "https://auth.example.test/.well-known/openid-configuration/login/oauth",
            "https://auth.example.test/login/oauth/.well-known/openid-configuration",
        ])
    }

    @Test func signsInWithRegistrationAndPKCE() async throws {
        let endpoint = URL(string: "https://mcp.example.test/mcp")!
        let seen = OSAllocatedUnfairLock(initialState: [String: String]())
        let fetch: MCPOAuth.Fetch = { request in
            let url = request.url!
            switch url.absoluteString {
            case "https://mcp.example.test/.well-known/oauth-protected-resource/mcp":
                return try Self.reply(url, 200, ["resource": "https://mcp.example.test/mcp", "authorization_servers": ["https://auth.example.test"]])
            case "https://auth.example.test/.well-known/oauth-authorization-server":
                return try Self.reply(url, 200, [
                    "authorization_endpoint": "https://auth.example.test/authorize",
                    "token_endpoint": "https://auth.example.test/token",
                    "registration_endpoint": "https://auth.example.test/register",
                    "code_challenge_methods_supported": ["S256"],
                    "scopes_supported": ["read", "offline_access"],
                ])
            case "https://auth.example.test/register":
                let body = try #require(try JSONSerialization.jsonObject(with: request.httpBody ?? Data()) as? [String: Any])
                #expect(body["redirect_uris"] as? [String] == [MCPOAuth.redirect])
                return try Self.reply(url, 201, ["client_id": "fixture-client"])
            case "https://auth.example.test/token":
                seen.withLock { $0 = Self.form(request) }
                return try Self.reply(url, 200, ["access_token": "fixture-access", "refresh_token": "fixture-refresh", "expires_in": 3600])
            default:
                return try Self.reply(url, 404)
            }
        }
        let challengeHeader = #"Bearer resource_metadata="https://mcp.example.test/.well-known/oauth-protected-resource/mcp", scope="read""#
        let sentChallenge = OSAllocatedUnfairLock(initialState: "")
        let signIn = try await MCPOAuth.signIn(endpoint: endpoint, challenge: challengeHeader, fetch: fetch) { url in
            let items = Dictionary(uniqueKeysWithValues: (URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []).map { ($0.name, $0.value ?? "") })
            #expect(url.host() == "auth.example.test")
            #expect(items["client_id"] == "fixture-client")
            #expect(items["code_challenge_method"] == "S256")
            #expect(items["resource"] == "https://mcp.example.test/mcp")
            #expect(items["scope"] == "read offline_access")
            #expect(items["redirect_uri"] == MCPOAuth.redirect)
            sentChallenge.withLock { $0 = items["code_challenge"] ?? "" }
            return URL(string: "\(MCPOAuth.redirect)?code=fixture-code&state=\(items["state"] ?? "")")!
        }
        #expect(signIn.accessToken == "fixture-access")
        #expect(signIn.refreshToken == "fixture-refresh")
        #expect(signIn.clientID == "fixture-client")
        let form = seen.withLock { $0 }
        #expect(form["code"] == "fixture-code")
        #expect(form["grant_type"] == "authorization_code")
        let verifier = try #require(form["code_verifier"])
        let hashed = Data(SHA256.hash(data: Data(verifier.utf8))).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        #expect(hashed == sentChallenge.withLock { $0 })
    }

    @Test func rejectsACallbackWithAnotherState() async throws {
        let fetch: MCPOAuth.Fetch = { request in
            let url = request.url!
            switch url.path() {
            case "/.well-known/oauth-protected-resource/mcp":
                return try Self.reply(url, 200, ["resource": "https://mcp.example.test/mcp", "authorization_servers": ["https://mcp.example.test"]])
            case "/.well-known/oauth-authorization-server":
                return try Self.reply(url, 200, [
                    "authorization_endpoint": "https://mcp.example.test/authorize",
                    "token_endpoint": "https://mcp.example.test/token",
                    "registration_endpoint": "https://mcp.example.test/register",
                ])
            case "/register":
                return try Self.reply(url, 201, ["client_id": "fixture-client"])
            default:
                Issue.record("Unexpected request \(url)")
                return try Self.reply(url, 404)
            }
        }
        await #expect(throws: MCPOAuthError.failed) {
            _ = try await MCPOAuth.signIn(endpoint: URL(string: "https://mcp.example.test/mcp")!, challenge: nil, fetch: fetch) { _ in
                URL(string: "\(MCPOAuth.redirect)?code=fixture-code&state=other")!
            }
        }
    }

    @Test func refusesMetadataForAnotherResource() async {
        let fetch: MCPOAuth.Fetch = { request in
            try Self.reply(request.url!, 200, ["resource": "https://other.example.test/mcp", "authorization_servers": ["https://auth.example.test"]])
        }
        await #expect(throws: MCPOAuthError.failed) {
            _ = try await MCPOAuth.discover(endpoint: URL(string: "https://mcp.example.test/mcp")!, challenge: nil, fetch: fetch)
        }
    }

    @Test func connectorAsksForSignInAndKeepsTheChallenge() async throws {
        let endpoint = URL(string: "https://unsigned-\(UUID().uuidString.lowercased()).example.test/mcp")!
        let connector = MCPConnector(connection: MCPConnection(endpoint: endpoint, token: nil, allowedTools: [])) { request in
            #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
            return try Self.reply(endpoint, 401, headers: ["WWW-Authenticate": #"Bearer resource_metadata="https://x.example.test/meta""#])
        }
        await #expect(throws: MCPConnectorError.signInRequired) { _ = try await connector.tools() }
        #expect(await connector.challenge?.contains("resource_metadata") == true)
    }
}
