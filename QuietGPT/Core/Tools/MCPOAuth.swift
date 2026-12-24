import CryptoKit
import Foundation
import Security

nonisolated struct MCPSignIn: Codable, Equatable, Sendable {
    let clientID: String
    let clientSecret: String?
    let tokenEndpoint: URL
    let resource: String
    var accessToken: String
    var refreshToken: String?
    var expiresAt: Date?

    static let service = "mcp-sign-in"

    private static func credential(_ endpoint: URL) -> ToolCredential {
        ToolCredential(service: service, account: endpoint.absoluteString)
    }

    var expired: Bool { expiresAt.map { $0 < Date.now.addingTimeInterval(60) } ?? false }

    static func read(for endpoint: URL) -> Self? {
        guard let value = credential(endpoint).read() else { return nil }
        return try? JSONDecoder().decode(Self.self, from: Data(value.utf8))
    }

    func save(for endpoint: URL) -> Bool {
        guard let bytes = try? JSONEncoder().encode(self) else { return false }
        return Self.credential(endpoint).save(String(decoding: bytes, as: UTF8.self))
    }

    @discardableResult
    static func remove(for endpoint: URL) -> Bool { credential(endpoint).remove() }

    @discardableResult
    static func removeAll() -> Bool { ToolCredential.removeAll(service: service) }
}

nonisolated enum MCPOAuthError: LocalizedError, Equatable {
    case unsupported, cancelled, failed

    var errorDescription: String? {
        switch self {
        case .unsupported: String(localized: "This service does not let QuietGPT sign in by itself. Add it with an access token.")
        case .cancelled: String(localized: "Sign-in was cancelled.")
        case .failed: String(localized: "Sign-in did not finish. Try again.")
        }
    }
}

nonisolated enum MCPOAuth {
    typealias Fetch = @Sendable (URLRequest) async throws -> (Data, URLResponse)

    static let callbackScheme = "com.pdsdm.quietgpt"
    static let redirect = "com.pdsdm.quietgpt:/oauth"

    struct Server: Equatable, Sendable {
        let authorization: URL
        let token: URL
        let registration: URL?
        let resource: String
        let scope: String?
    }

    private struct ResourceMetadata: Decodable {
        let resource: String?
        let authorization_servers: [String]?
        let scopes_supported: [String]?
    }

    private struct ServerMetadata: Decodable {
        let authorization_endpoint: String
        let token_endpoint: String
        let registration_endpoint: String?
        let code_challenge_methods_supported: [String]?
        let scopes_supported: [String]?
    }

    private struct Registration: Decodable {
        let client_id: String
        let client_secret: String?
    }

    private struct Tokens: Decodable {
        let access_token: String
        let refresh_token: String?
        let expires_in: Double?
    }

    static func challenge(_ header: String?) -> [String: String] {
        guard let header else { return [:] }
        let pattern = #/([A-Za-z_]+)=(?:"([^"]*)"|([^\s,]+))/#
        var values: [String: String] = [:]
        for match in header.matches(of: pattern) {
            values[String(match.output.1).lowercased()] = String(match.output.2 ?? match.output.3 ?? "")
        }
        return values
    }

    static func discover(endpoint: URL, challenge header: String?, fetch: Fetch) async throws -> Server {
        let parameters = challenge(header)
        guard let origin = origin(of: endpoint) else { throw MCPOAuthError.failed }
        var candidates: [URL] = []
        if let text = parameters["resource_metadata"], let url = URL(string: text), secure(url) { candidates.append(url) }
        let path = endpoint.path(percentEncoded: true)
        if !path.isEmpty, path != "/", let url = URL(string: origin.absoluteString + "/.well-known/oauth-protected-resource" + path) {
            candidates.append(url)
        }
        if let url = URL(string: origin.absoluteString + "/.well-known/oauth-protected-resource") { candidates.append(url) }

        var metadata: ResourceMetadata?
        for url in candidates {
            if let found: ResourceMetadata = try? await get(url, fetch: fetch), found.authorization_servers?.isEmpty == false {
                metadata = found
                break
            }
        }

        let resource = metadata?.resource ?? endpoint.absoluteString
        guard matches(resource: resource, endpoint: endpoint) else { throw MCPOAuthError.failed }
        let scope = parameters["scope"] ?? metadata?.scopes_supported.map { $0.joined(separator: " ") }
        let issuer = metadata?.authorization_servers?.lazy.compactMap { URL(string: $0) }.first(where: secure) ?? origin

        for url in serverMetadataURLs(issuer) {
            guard let found: ServerMetadata = try? await get(url, fetch: fetch) else { continue }
            if let methods = found.code_challenge_methods_supported, !methods.contains("S256") { throw MCPOAuthError.unsupported }
            guard let authorization = URL(string: found.authorization_endpoint), secure(authorization),
                  let token = URL(string: found.token_endpoint), secure(token) else { throw MCPOAuthError.failed }
            let registration = found.registration_endpoint.flatMap { URL(string: $0) }.flatMap { secure($0) ? $0 : nil }
            var scopes = scope?.split(separator: " ").map(String.init) ?? []
            if !scopes.isEmpty, !scopes.contains("offline_access"), found.scopes_supported?.contains("offline_access") == true { scopes.append("offline_access") }
            return Server(authorization: authorization, token: token, registration: registration, resource: resource, scope: scopes.isEmpty ? scope : scopes.joined(separator: " "))
        }
        guard metadata == nil else { throw MCPOAuthError.failed }
        return Server(
            authorization: origin.appending(path: "authorize"),
            token: origin.appending(path: "token"),
            registration: origin.appending(path: "register"),
            resource: resource,
            scope: scope
        )
    }

    static func signIn(endpoint: URL, challenge: String?, fetch: Fetch, authorize: @MainActor (URL) async throws -> URL) async throws -> MCPSignIn {
        let server = try await discover(endpoint: endpoint, challenge: challenge, fetch: fetch)
        guard let registration = server.registration else { throw MCPOAuthError.unsupported }
        let client = try await register(at: registration, fetch: fetch)
        let verifier = randomText()
        let state = randomText()
        let codeChallenge = base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
        guard var components = URLComponents(url: server.authorization, resolvingAgainstBaseURL: false) else { throw MCPOAuthError.failed }
        var items = components.queryItems ?? []
        items += [
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "client_id", value: client.client_id),
            URLQueryItem(name: "redirect_uri", value: redirect),
            URLQueryItem(name: "code_challenge", value: codeChallenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "resource", value: server.resource),
        ]
        if let scope = server.scope, !scope.isEmpty { items.append(URLQueryItem(name: "scope", value: scope)) }
        components.queryItems = items
        guard let url = components.url else { throw MCPOAuthError.failed }

        let callback = try await authorize(url)
        let reply = Dictionary(
            (URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []).map { ($0.name, $0.value ?? "") },
            uniquingKeysWith: { first, _ in first }
        )
        guard reply["state"] == state else { throw MCPOAuthError.failed }
        if reply["error"] == "access_denied" { throw MCPOAuthError.cancelled }
        guard let code = reply["code"], !code.isEmpty else { throw MCPOAuthError.failed }

        var form = [
            "grant_type": "authorization_code",
            "code": code,
            "redirect_uri": redirect,
            "client_id": client.client_id,
            "code_verifier": verifier,
            "resource": server.resource,
        ]
        form["client_secret"] = client.client_secret
        let tokens = try await requestTokens(at: server.token, form: form, fetch: fetch)
        return MCPSignIn(
            clientID: client.client_id,
            clientSecret: client.client_secret,
            tokenEndpoint: server.token,
            resource: server.resource,
            accessToken: tokens.access_token,
            refreshToken: tokens.refresh_token,
            expiresAt: tokens.expires_in.map { Date.now.addingTimeInterval($0) }
        )
    }

    static func refresh(_ signIn: MCPSignIn, fetch: Fetch) async throws -> MCPSignIn {
        guard let refreshToken = signIn.refreshToken else { throw MCPOAuthError.failed }
        var form = [
            "grant_type": "refresh_token",
            "refresh_token": refreshToken,
            "client_id": signIn.clientID,
            "resource": signIn.resource,
        ]
        form["client_secret"] = signIn.clientSecret
        let tokens = try await requestTokens(at: signIn.tokenEndpoint, form: form, fetch: fetch)
        var renewed = signIn
        renewed.accessToken = tokens.access_token
        renewed.refreshToken = tokens.refresh_token ?? refreshToken
        renewed.expiresAt = tokens.expires_in.map { Date.now.addingTimeInterval($0) }
        return renewed
    }

    static func serverMetadataURLs(_ issuer: URL) -> [URL] {
        guard let origin = origin(of: issuer)?.absoluteString else { return [] }
        var path = issuer.path(percentEncoded: true)
        while path.hasSuffix("/") { path.removeLast() }
        let texts = path.isEmpty
            ? [origin + "/.well-known/oauth-authorization-server", origin + "/.well-known/openid-configuration"]
            : [origin + "/.well-known/oauth-authorization-server" + path, origin + "/.well-known/openid-configuration" + path, origin + path + "/.well-known/openid-configuration"]
        return texts.compactMap { URL(string: $0) }
    }

    private static func register(at url: URL, fetch: Fetch) async throws -> Registration {
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "client_name": "QuietGPT",
            "redirect_uris": [redirect],
            "grant_types": ["authorization_code", "refresh_token"],
            "response_types": ["code"],
            "token_endpoint_auth_method": "none",
        ])
        let (data, response) = try await fetch(request)
        guard let status = (response as? HTTPURLResponse)?.statusCode else { throw MCPOAuthError.failed }
        guard (200..<300).contains(status) else { throw status == 404 ? MCPOAuthError.unsupported : MCPOAuthError.failed }
        guard let registration = try? JSONDecoder().decode(Registration.self, from: data), !registration.client_id.isEmpty else {
            throw MCPOAuthError.failed
        }
        return registration
    }

    private static func requestTokens(at url: URL, form: [String: String], fetch: Fetch) async throws -> Tokens {
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        request.httpBody = Data(form.sorted { $0.key < $1.key }.map { key, value in
            "\(key)=\(value.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")"
        }.joined(separator: "&").utf8)
        let (data, response) = try await fetch(request)
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let tokens = try? JSONDecoder().decode(Tokens.self, from: data), !tokens.access_token.isEmpty else {
            throw MCPOAuthError.failed
        }
        return tokens
    }

    private static func get<T: Decodable>(_ url: URL, fetch: Fetch) async throws -> T {
        var request = URLRequest(url: url, timeoutInterval: 12)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await fetch(request)
        guard (response as? HTTPURLResponse)?.statusCode == 200, data.count <= 200_000 else { throw MCPOAuthError.failed }
        return try JSONDecoder().decode(T.self, from: data)
    }

    private static func origin(of url: URL) -> URL? {
        var components = URLComponents()
        components.scheme = url.scheme
        components.host = url.host()
        components.port = url.port
        return components.url
    }

    private static func secure(_ url: URL) -> Bool {
        guard let host = url.host(), !host.isEmpty, url.user == nil, url.password == nil else { return false }
        if url.scheme == "https" { return true }
        #if targetEnvironment(simulator)
        if url.scheme == "http", host == "127.0.0.1" || host == "localhost" { return true }
        #endif
        return false
    }

    private static func matches(resource: String, endpoint: URL) -> Bool {
        func trimmed(_ text: String) -> String {
            var text = text
            while text.hasSuffix("/") { text.removeLast() }
            return text
        }
        let target = trimmed(endpoint.absoluteString)
        let declared = trimmed(resource)
        return target == declared || target.hasPrefix(declared + "/")
    }

    private static func randomText() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return base64URL(Data(bytes))
    }

    private static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
